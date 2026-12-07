//! SDL3's image loading (PNG and JPEG, through its bundled stb_image), as
//! the `ImageDecoderBackend` the event loop installs for `ImageDecoder`.

const std = @import("std");
const log = std.log.scoped(.ziggui_sdl_image_decoder);
const views = @import("views");
const renderer = @import("renderer");
const sdl_c = @import("sdl_c");

/// SDL's image loading as an `ImageDecoderBackend`.
pub const SdlImageDecoder = struct {
    const Self = @This();

    /// The backend the event loop installs.
    pub const backend: views.ImageDecoderBackend = .{ .decode = Self.decode };

    /// Installs SDL's decoder as the one `ImageDecoder` goes to.
    pub fn install() void {
        views.ImageDecoder.setBackend(&backend);
    }

    /// Uninstalls it; the loop calls this as it ends.
    pub fn uninstall() void {
        views.ImageDecoder.setBackend(null);
    }

    /// Decodes PNG or JPEG bytes into RGBA pixels (`SDL_LoadSurface_IO`,
    /// then converted to RGBA32); safe on any thread.
    ///
    /// - `allocator`: owns the returned pixels.
    /// - `bytes`: the encoded image, untrusted.
    /// - Returns: the image, or null when SDL cannot decode it.
    fn decode(allocator: std.mem.Allocator, bytes: []const u8) ?renderer.Image {
        const stream = sdl_c.SDL_IOFromConstMem(bytes.ptr, bytes.len) orelse return null;
        const loaded = sdl_c.SDL_LoadSurface_IO(stream, true) orelse {
            log.debug("image not decoded: {s}", .{sdl_c.SDL_GetError()});
            return null;
        };
        defer sdl_c.SDL_DestroySurface(loaded);
        const surface = sdl_c.SDL_ConvertSurface(loaded, sdl_c.SDL_PIXELFORMAT_RGBA32) orelse {
            log.debug("image not converted: {s}", .{sdl_c.SDL_GetError()});
            return null;
        };
        defer sdl_c.SDL_DestroySurface(surface);
        if (surface.*.w <= 0 or surface.*.h <= 0 or surface.*.pixels == null) return null;
        const width: usize = @intCast(surface.*.w);
        const height: usize = @intCast(surface.*.h);
        const pitch: usize = @intCast(surface.*.pitch);
        if (pitch < width * 4) return null;
        const pixels = allocator.alloc(u8, width * height * 4) catch |err| {
            log.warn("image not kept: {s}", .{@errorName(err)});
            return null;
        };
        const source: [*]const u8 = @ptrCast(surface.*.pixels.?);
        for (0..height) |row| @memcpy(pixels[row * width * 4 ..][0 .. width * 4], source[row * pitch ..][0 .. width * 4]);
        return .{ .width = @intCast(width), .height = @intCast(height), .pixels = pixels };
    }
};

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
}

test "sdl image decoder decodes a PNG and refuses what is not an image" {
    // A 1 × 1 red PNG.
    const png = [_]u8{
        0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x00, 0x00, 0x00, 0x0D, 0x49, 0x48, 0x44, 0x52,
        0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01, 0x08, 0x02, 0x00, 0x00, 0x00, 0x90, 0x77, 0x53,
        0xDE, 0x00, 0x00, 0x00, 0x0C, 0x49, 0x44, 0x41, 0x54, 0x78, 0x9C, 0x63, 0xF8, 0xCF, 0xC0, 0x00,
        0x00, 0x03, 0x01, 0x01, 0x00, 0xC9, 0xFE, 0x92, 0xEF, 0x00, 0x00, 0x00, 0x00, 0x49, 0x45, 0x4E,
        0x44, 0xAE, 0x42, 0x60, 0x82,
    };
    SdlImageDecoder.install();
    defer SdlImageDecoder.uninstall();
    const image = views.ImageDecoder.decode(std.testing.allocator, &png, 64) orelse return error.TestUnexpectedResult;
    defer views.ImageDecoder.free(std.testing.allocator, image);
    try std.testing.expectEqual(@as(u32, 1), image.width);
    try std.testing.expectEqual(@as(u8, 255), image.pixels[0]);
    try std.testing.expect(views.ImageDecoder.decode(std.testing.allocator, "not an image", 64) == null);
}
