//! Encoded images (PNG, JPEG) into RGBA pixels, through the installed
//! `ImageDecoderBackend`, scaled down to a largest side.

const std = @import("std");
const log = std.log.scoped(.ziggui_image_decoder);
const mod = @import("module.zig");
const renderer = @import("renderer");

/// An encoded image's size, as its header gives it.
pub const ImageDecoderSize = struct {
    const Self = @This();

    /// Its width, in pixels.
    width: u32,
    /// Its height, in pixels.
    height: u32,
};

/// Decodes PNG and JPEG bytes (a logo, a poster fetched by the app) into an
/// `Image`'s pixels, scaled down to fit a largest side with a box filter.
/// The decoding is the platform's (SDL's, installed as its loop starts);
/// without a backend (headless, in tests) nothing decodes. Safe on any
/// thread, so a task decodes off the UI thread.
pub const ImageDecoder = struct {
    const Self = @This();

    /// The most encoded bytes it decodes: a larger input is refused unread.
    pub const byte_limit: usize = 4 * 1024 * 1024;
    /// The largest side it decodes: past it the image is refused, from its
    /// header where the format has one (PNG, BMP) before any pixel is decoded.
    pub const side_limit: u32 = 4096;

    /// The backend decoding goes to, installed by the SDL runtime as its
    /// loop starts; null headless and in tests, unless a test installs one.
    /// Atomic: tasks read it on their threads while the runtime installs it.
    var installed_backend: std.atomic.Value(?*const mod.ImageDecoderBackend) = .init(null);
    /// How many threads are inside the backend now, so `setBackend` can
    /// wait them out before the runtime tears down what it decodes with.
    var decoding: std.atomic.Value(u32) = .init(0);

    /// Installs the backend decoding goes to; the SDL runtime calls this as
    /// its loop starts and ends. Returns once no thread is still decoding
    /// through the backend it replaced, so the runtime may quit SDL as soon
    /// as it returns though an app's task still decodes (that decode, and any
    /// later one, finds no backend and decodes nothing).
    ///
    /// - `backend`: the platform's decoder; null for none.
    pub fn setBackend(backend: ?*const mod.ImageDecoderBackend) void {
        installed_backend.store(backend, .seq_cst);
        // Sequentially consistent, as `decode`'s count and read are: a
        // backend read there is waited for here.
        while (decoding.load(.seq_cst) != 0) std.atomic.spinLoopHint();
    }

    /// Whether a backend is installed, so a caller fetches nothing it could
    /// not decode (headless, in tests).
    ///
    /// - Returns: true when one is.
    pub fn hasBackend() bool {
        return installed_backend.load(.acquire) != null;
    }

    /// Decodes an image and scales it down to fit `max_side` (never up).
    ///
    /// - `allocator`: owns the returned pixels (`free`).
    /// - `bytes`: the encoded image, untrusted.
    /// - `max_side`: the largest width or height kept, in pixels.
    /// - Returns: the image, or null when it does not decode (or no backend is installed).
    pub fn decode(allocator: std.mem.Allocator, bytes: []const u8, max_side: u32) ?renderer.Image {
        if (!Self.hasBackend()) return null;
        if (bytes.len == 0 or bytes.len > byte_limit) return null;
        // A few compressed bytes can name an image of gigabytes: its header first.
        const size = Self.headerSize(bytes);
        if (size) |header| if (header.width > side_limit or header.height > side_limit) return null;
        // A PNG whose small declared size hides a stream that inflates far
        // past it (a decompression bomb) is refused before the platform's
        // decoder, which grows its buffer as the stream asks, inflates it.
        if (size) |header| if (Self.isPng(bytes) and !Self.pngInflatesWithin(allocator, bytes, header)) return null;
        const decoded = Self.decodeThroughBackend(allocator, bytes) orelse return null;
        if (decoded.width == 0 or decoded.height == 0 or decoded.width > side_limit or decoded.height > side_limit or !decoded.isWhole()) {
            Self.free(allocator, decoded);
            return null;
        }
        if (@max(decoded.width, decoded.height) <= max_side or max_side == 0) return decoded;
        defer Self.free(allocator, decoded);
        return Self.scaled(allocator, decoded, max_side) catch |err| {
            log.warn("image not scaled: {s}", .{@errorName(err)});
            return null;
        };
    }

    /// Decodes through the installed backend, counted in before the backend
    /// is read and out once it returns, so `setBackend` waits for it.
    ///
    /// - `allocator`: owns the returned pixels.
    /// - `bytes`: the encoded image, checked already.
    /// - Returns: the image, or null when it does not decode or no backend is installed.
    fn decodeThroughBackend(allocator: std.mem.Allocator, bytes: []const u8) ?renderer.Image {
        _ = decoding.fetchAdd(1, .seq_cst);
        defer _ = decoding.fetchSub(1, .release);
        const backend = installed_backend.load(.seq_cst) orelse return null;
        return backend.decode(allocator, bytes);
    }

    /// Whether `bytes` start as a PNG.
    ///
    /// - `bytes`: the encoded image.
    /// - Returns: true for a PNG signature.
    fn isPng(bytes: []const u8) bool {
        return std.mem.startsWith(u8, bytes, "\x89PNG\r\n\x1a\n");
    }

    /// Whether a PNG's image data inflates to no more than its declared size
    /// can need: every row's filter byte and eight bytes a pixel (16-bit
    /// RGBA, the widest), plus Adam7 interlacing's extra filter bytes. The
    /// IDAT chunks are joined and inflated with the output discarded, so the
    /// check holds no more than the encoded bytes and a window. A stream
    /// that does not inflate is refused too, as the decoder would fail it.
    ///
    /// - `allocator`: holds the joined data and the window while checking.
    /// - `bytes`: the PNG.
    /// - `size`: its declared size (IHDR).
    /// - Returns: true when it inflates within the bound.
    fn pngInflatesWithin(allocator: std.mem.Allocator, bytes: []const u8, size: ImageDecoderSize) bool {
        const width: u64 = size.width;
        const height: u64 = size.height;
        const bound = height * (1 + width * 8) + 8 * height + 64;
        var data: std.ArrayList(u8) = .empty;
        defer data.deinit(allocator);
        // Chunks follow the 8-byte signature: length, type, data, CRC.
        var at: usize = 8;
        while (at + 8 <= bytes.len) {
            const length = std.mem.readInt(u32, bytes[at..][0..4], .big);
            const kind = bytes[at + 4 .. at + 8];
            const data_start = at + 8;
            if (length > bytes.len - data_start) return false;
            if (std.mem.eql(u8, kind, "IDAT")) data.appendSlice(allocator, bytes[data_start .. data_start + length]) catch |err| {
                log.warn("image not checked: {s}", .{@errorName(err)});
                return false;
            };
            if (std.mem.eql(u8, kind, "IEND")) break;
            at = data_start + length + 4;
        }
        const window = allocator.alloc(u8, std.compress.flate.max_window_len) catch |err| {
            log.warn("image not checked: {s}", .{@errorName(err)});
            return false;
        };
        defer allocator.free(window);
        var input: std.Io.Reader = .fixed(data.items);
        var inflate = std.compress.flate.Decompress.init(&input, .zlib, window);
        const inflated = inflate.reader.discard(.limited64(bound + 1)) catch |err| {
            log.debug("image refused, its data does not inflate: {s}", .{@errorName(err)});
            return false;
        };
        return inflated <= bound;
    }

    /// An image's size from its header, before decoding: PNG's IHDR, BMP's
    /// info header.
    ///
    /// - `bytes`: the encoded image.
    /// - Returns: its size, or null for another format (or a header cut short).
    pub fn headerSize(bytes: []const u8) ?ImageDecoderSize {
        if (bytes.len >= 24 and std.mem.startsWith(u8, bytes, "\x89PNG\r\n\x1a\n") and std.mem.eql(u8, bytes[12..16], "IHDR")) {
            return .{ .width = std.mem.readInt(u32, bytes[16..20], .big), .height = std.mem.readInt(u32, bytes[20..24], .big) };
        }
        if (bytes.len >= 26 and std.mem.startsWith(u8, bytes, "BM")) {
            // A bottom-up bitmap gives its height negative.
            return .{ .width = @abs(std.mem.readInt(i32, bytes[18..22], .little)), .height = @abs(std.mem.readInt(i32, bytes[22..26], .little)) };
        }
        return null;
    }

    /// Frees an image `decode` made.
    ///
    /// - `allocator`: the allocator `decode` was given.
    /// - `image`: the image.
    pub fn free(allocator: std.mem.Allocator, image: renderer.Image) void {
        allocator.free(image.pixels);
    }

    /// An image scaled down to fit a largest side: each pixel the average of
    /// the source pixels it covers, their colors weighted by their alpha (so
    /// a transparent pixel's hidden color never haloes an edge).
    ///
    /// - `allocator`: owns the result's pixels.
    /// - `image`: the source, larger than `max_side`.
    /// - `max_side`: the largest side.
    /// - Returns: the scaled image; propagates allocation failure.
    fn scaled(allocator: std.mem.Allocator, image: renderer.Image, max_side: u32) !renderer.Image {
        const larger = @max(image.width, image.height);
        const width: u32 = @max(1, @as(u32, @intCast(@as(u64, image.width) * max_side / larger)));
        const height: u32 = @max(1, @as(u32, @intCast(@as(u64, image.height) * max_side / larger)));
        const pixels = try allocator.alloc(u8, @as(usize, width) * height * 4);
        for (0..height) |y| {
            const y0 = y * image.height / height;
            const y1 = @max(y0 + 1, (y + 1) * image.height / height);
            for (0..width) |x| {
                const x0 = x * image.width / width;
                const x1 = @max(x0 + 1, (x + 1) * image.width / width);
                // Colors weighted by alpha, so a transparent pixel's color
                // (often black or white behind a logo) never tints an edge.
                var color_sums = [3]u64{ 0, 0, 0 };
                var alpha_sum: u64 = 0;
                for (y0..y1) |source_y| {
                    for (x0..x1) |source_x| {
                        const at = (source_y * image.width + source_x) * 4;
                        const alpha: u64 = image.pixels[at + 3];
                        for (0..3) |channel| color_sums[channel] += @as(u64, image.pixels[at + channel]) * alpha;
                        alpha_sum += alpha;
                    }
                }
                const count: u64 = (y1 - y0) * (x1 - x0);
                const out = (y * width + x) * 4;
                for (0..3) |channel| pixels[out + channel] = if (alpha_sum == 0) 0 else @intCast(color_sums[channel] / alpha_sum);
                pixels[out + 3] = @intCast(alpha_sum / count);
            }
        }
        return .{ .width = width, .height = height, .pixels = pixels };
    }
};

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    // Nothing here does I/O to trace.
    _ = log;
}

/// A decoder for the tests: any input decodes to a 4 × 2 image, its left
/// half white and its right half black.
const TestDecoder = struct {
    const Self = @This();

    /// The backend.
    const backend: mod.ImageDecoderBackend = .{ .decode = Self.decodeOf };

    /// Makes the image.
    ///
    /// - `allocator`: owns the pixels.
    /// - `bytes`: ignored.
    /// - Returns: the image.
    fn decodeOf(allocator: std.mem.Allocator, bytes: []const u8) ?renderer.Image {
        _ = bytes;
        const pixels = allocator.alloc(u8, 4 * 2 * 4) catch return null;
        for (0..2) |y| for (0..4) |x| {
            const value: u8 = if (x < 2) 255 else 0;
            @memcpy(pixels[(y * 4 + x) * 4 ..][0..4], &[4]u8{ value, value, value, 255 });
        };
        return .{ .width = 4, .height = 2, .pixels = pixels };
    }
};

test "image decoder decodes nothing without a backend" {
    ImageDecoder.setBackend(null);
    try std.testing.expect(ImageDecoder.decode(std.testing.allocator, "png", 64) == null);
}

test "image decoder keeps a small image and scales a large one down by averaging" {
    ImageDecoder.setBackend(&TestDecoder.backend);
    defer ImageDecoder.setBackend(null);
    const kept = ImageDecoder.decode(std.testing.allocator, "png", 8).?;
    defer ImageDecoder.free(std.testing.allocator, kept);
    try std.testing.expectEqual(@as(u32, 4), kept.width);
    const small = ImageDecoder.decode(std.testing.allocator, "png", 2).?;
    defer ImageDecoder.free(std.testing.allocator, small);
    try std.testing.expectEqual(@as(u32, 2), small.width);
    try std.testing.expectEqual(@as(u32, 1), small.height);
    try std.testing.expectEqual(@as(u8, 255), small.pixels[0]);
    try std.testing.expectEqual(@as(u8, 0), small.pixels[4]);
    try std.testing.expect(ImageDecoder.decode(std.testing.allocator, "", 2) == null);
}

/// PNGs made for the tests: a declared size over image data of any length,
/// compressed as a PNG's IDAT is (CRCs left zero: the check reads none).
const TestPng = struct {
    const Self = @This();

    /// A PNG declaring `width` × `height` (8-bit RGBA) over `raw` as its image data.
    ///
    /// - `width`: the declared width.
    /// - `height`: the declared height.
    /// - `raw`: the image data before compression.
    /// - Returns: the PNG, the testing allocator's; propagates failures.
    fn make(width: u32, height: u32, raw: []const u8) ![]u8 {
        const allocator = std.testing.allocator;
        var compressed: std.Io.Writer.Allocating = try .initCapacity(allocator, 64);
        defer compressed.deinit();
        const window = try allocator.alloc(u8, std.compress.flate.max_window_len);
        defer allocator.free(window);
        var deflate = try std.compress.flate.Compress.init(&compressed.writer, window, .zlib, .default);
        try deflate.writer.writeAll(raw);
        try deflate.finish();
        const data = compressed.written();
        var png: std.ArrayList(u8) = .empty;
        errdefer png.deinit(allocator);
        try png.appendSlice(allocator, "\x89PNG\r\n\x1a\n");
        var header: [13]u8 = undefined;
        std.mem.writeInt(u32, header[0..4], width, .big);
        std.mem.writeInt(u32, header[4..8], height, .big);
        header[8..13].* = .{ 8, 6, 0, 0, 0 };
        try Self.chunk(&png, "IHDR", &header);
        try Self.chunk(&png, "IDAT", data);
        try Self.chunk(&png, "IEND", "");
        return png.toOwnedSlice(allocator);
    }

    /// Appends one chunk: its length, type, data and a zero CRC.
    ///
    /// - `png`: the PNG being made.
    /// - `kind`: the chunk's type.
    /// - `data`: its data.
    /// - Returns: nothing; propagates allocation failure.
    fn chunk(png: *std.ArrayList(u8), kind: []const u8, data: []const u8) !void {
        var length: [4]u8 = undefined;
        std.mem.writeInt(u32, &length, @intCast(data.len), .big);
        try png.appendSlice(std.testing.allocator, &length);
        try png.appendSlice(std.testing.allocator, kind);
        try png.appendSlice(std.testing.allocator, data);
        try png.appendSlice(std.testing.allocator, &.{ 0, 0, 0, 0 });
    }
};

test "image decoder refuses an image whose header names one too large, before decoding it" {
    ImageDecoder.setBackend(&TestDecoder.backend);
    defer ImageDecoder.setBackend(null);
    var raw: [64 * (1 + 64 * 4)]u8 = @splat(0);
    const huge = try TestPng.make(16384, 16383, &raw);
    defer std.testing.allocator.free(huge);
    try std.testing.expectEqual(ImageDecoderSize{ .width = 16384, .height = 16383 }, ImageDecoder.headerSize(huge).?);
    try std.testing.expect(ImageDecoder.decode(std.testing.allocator, huge, 64) == null);
    // Within the limit, its data the size it says, the backend decodes it.
    const fair = try TestPng.make(64, 64, &raw);
    defer std.testing.allocator.free(fair);
    const kept = ImageDecoder.decode(std.testing.allocator, fair, 64).?;
    ImageDecoder.free(std.testing.allocator, kept);
    try std.testing.expect(ImageDecoder.headerSize("not an image") == null);
}

test "image decoder refuses a small PNG whose data inflates far past its size, before decoding it" {
    ImageDecoder.setBackend(&TestDecoder.backend);
    defer ImageDecoder.setBackend(null);
    // One pixel declared, a megabyte of data: a decompression bomb, a few KB compressed.
    const raw = try std.testing.allocator.alloc(u8, 1024 * 1024);
    defer std.testing.allocator.free(raw);
    @memset(raw, 0);
    const bomb = try TestPng.make(1, 1, raw);
    defer std.testing.allocator.free(bomb);
    try std.testing.expect(bomb.len < 8 * 1024);
    try std.testing.expect(ImageDecoder.decode(std.testing.allocator, bomb, 64) == null);
    // Data that does not inflate at all is refused too.
    const broken = try std.testing.allocator.dupe(u8, bomb);
    defer std.testing.allocator.free(broken);
    @memset(broken[41..45], 0xFF);
    try std.testing.expect(ImageDecoder.decode(std.testing.allocator, broken, 64) == null);
}

test "image decoder scales by coverage: a transparent pixel's color does not tint its neighbour" {
    // A 2 × 1 image: transparent black beside opaque white, halved to 1 × 1.
    var pixels = [_]u8{ 0, 0, 0, 0, 255, 255, 255, 255 };
    const scaled = try ImageDecoder.scaled(std.testing.allocator, .{ .width = 2, .height = 1, .pixels = &pixels }, 1);
    defer ImageDecoder.free(std.testing.allocator, scaled);
    // White at half coverage, not grey.
    try std.testing.expectEqualSlices(u8, &.{ 255, 255, 255, 127 }, scaled.pixels);
}

/// A decoder backend that dawdles, to catch `setBackend` returning while a
/// decode is inside it.
const SlowDecoder = struct {
    const Self = @This();

    /// The backend.
    const backend: mod.ImageDecoderBackend = .{ .decode = Self.decodeOf };

    /// Whether a decode is inside the backend.
    var inside: std.atomic.Value(bool) = .init(false);
    /// Whether one was inside it once `setBackend(null)` returned.
    var overlapped: std.atomic.Value(bool) = .init(false);

    /// Marks itself inside for a moment, then decodes nothing.
    ///
    /// - `allocator`: unused.
    /// - `bytes`: unused.
    /// - Returns: null.
    fn decodeOf(allocator: std.mem.Allocator, bytes: []const u8) ?renderer.Image {
        _ = allocator;
        _ = bytes;
        _ = Self.reached.fetchAdd(1, .monotonic);
        Self.inside.store(true, .seq_cst);
        for (0..2000) |_| std.atomic.spinLoopHint();
        Self.inside.store(false, .seq_cst);
        return null;
    }

    /// How many decodes reached the backend.
    var reached: std.atomic.Value(u32) = .init(0);

    /// Decodes over and over, as an app's task would while the loop ends:
    /// bytes in no format the checks read, so each reaches the backend.
    fn hammer() void {
        for (0..2000) |_| _ = ImageDecoder.decode(std.testing.allocator, "no header the checks read", 64);
    }
};

test "image decoder: once the backend is cleared, no decode is still inside it" {
    ImageDecoder.setBackend(&SlowDecoder.backend);
    const thread = try std.Thread.spawn(.{}, SlowDecoder.hammer, .{});
    for (0..20_000) |_| std.atomic.spinLoopHint();
    ImageDecoder.setBackend(null);
    if (SlowDecoder.inside.load(.seq_cst)) SlowDecoder.overlapped.store(true, .seq_cst);
    thread.join();
    // The decodes did reach the backend, and none was inside it after the clear.
    try std.testing.expect(SlowDecoder.reached.load(.monotonic) > 0);
    try std.testing.expect(!SlowDecoder.overlapped.load(.seq_cst));
}
