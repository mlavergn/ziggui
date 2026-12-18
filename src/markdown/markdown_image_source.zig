//! `MarkdownImageSource`: what a `MarkdownViewWith` draws a document's
//! images from, the app's function, so the fetching (a file beside the
//! document, a URL) and the caching stay the app's (an `ImageLoader`).

const std = @import("std");
const log = std.log.scoped(.ziggui_markdown_image_source);
const mod = @import("module.zig");

/// Where a `MarkdownViewWith` gets an image's pixels: the app's function,
/// asked on the UI thread as the view builds, each frame, for each image
/// shown. It answers at once: the pixels when it has them, with their scale,
/// else null (still loading, or none), when the view shows the image's
/// description instead.
pub const MarkdownImageSource = struct {
    const Self = @This();

    /// What the function gets back.
    context: *anyopaque,
    /// An image's pixels, by its address as the Markdown gives it.
    ///
    /// - `context`: `context`.
    /// - `url`: the image's address (a path beside the document, or a URL).
    /// - Returns: the pixels and their scale, alive while the frame draws; null for none yet.
    function: *const fn (context: *anyopaque, url: []const u8) ?mod.MarkdownImagePixels,

    /// A source over a method.
    ///
    /// - `T`: the context's type.
    /// - `context`: the context, alive while the view draws.
    /// - `method`: answers an address with its pixels and their scale, or null.
    /// - Returns: the source.
    pub fn init(comptime T: type, context: *T, comptime method: fn (*T, []const u8) ?mod.MarkdownImagePixels) Self {
        const Bound = struct {
            const Self = @This();

            /// Calls `method` on the typed context.
            ///
            /// - `erased`: the context.
            /// - `url`: the image's address.
            /// - Returns: the method's answer.
            fn call(erased: *anyopaque, url: []const u8) ?mod.MarkdownImagePixels {
                return method(@ptrCast(@alignCast(erased)), url);
            }
        };
        const self = Self{ .context = context, .function = Bound.call };
        return self;
    }

    /// An image's pixels, as the app's function answers.
    ///
    /// - `self`: the source.
    /// - `url`: the image's address.
    /// - Returns: the pixels and their scale, or null for none yet.
    pub fn image(self: *const Self, url: []const u8) ?mod.MarkdownImagePixels {
        return self.function(self.context, url);
    }
};

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    // Nothing here does I/O to trace.
    _ = log;
}

test "markdown image source: a method answers by address" {
    const Pictures = struct {
        const Self = @This();

        /// One pixel.
        pixels: [4]u8 = .{ 1, 2, 3, 255 },
        /// How many times it was asked.
        asked: usize = 0,

        /// The pixel for `logo.png`, nothing for any other address.
        ///
        /// - `self`: the pictures.
        /// - `url`: the address asked for.
        /// - Returns: the pixel, or null.
        fn image(self: *Self, url: []const u8) ?mod.MarkdownImagePixels {
            self.asked += 1;
            if (!std.mem.eql(u8, url, "logo.png")) return null;
            return .{ .image = .{ .width = 1, .height = 1, .pixels = &self.pixels } };
        }
    };
    var pictures: Pictures = .{};
    const source = MarkdownImageSource.init(Pictures, &pictures, Pictures.image);
    try std.testing.expectEqual(@as(u32, 1), source.image("logo.png").?.image.width);
    try std.testing.expectEqual(null, source.image("other.png"));
    try std.testing.expectEqual(@as(usize, 2), pictures.asked);
}
