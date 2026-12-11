//! `MarkdownImagePixels`: an image's pixels as a `MarkdownImageSource`
//! answers them, with their scale.

const std = @import("std");
const log = std.log.scoped(.ziggui_markdown_image_pixels);
const renderer = @import("renderer");

/// An image's pixels as a `MarkdownImageSource` answers them, with how many
/// of them make a point (SwiftUI's `Image(_:scale:label:)`): a @2x image's
/// pixels, given `scale` 2, draw at half their count in points, as their
/// author meant. The Markdown itself says nothing of it (a browser draws a
/// pixel as a point too), so only the app, which knows where its images come
/// from, can tell.
pub const MarkdownImagePixels = struct {
    const Self = @This();

    /// The pixels, alive while the frame draws.
    image: renderer.Image,
    /// Pixels per point on each side: 1 for an image drawn pixel for point,
    /// 2 for a @2x one. A scale that is not a positive number reads as 1.
    scale: f32 = 1,

    /// The image's size in points: its pixels over its scale.
    ///
    /// - `self`: the pixels.
    /// - Returns: the size.
    pub fn size(self: *const Self) renderer.Size {
        const scale = if (std.math.isFinite(self.scale) and self.scale > 0) self.scale else 1;
        return .{
            .width = @as(f32, @floatFromInt(self.image.width)) / scale,
            .height = @as(f32, @floatFromInt(self.image.height)) / scale,
        };
    }
};

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    // Nothing here does I/O to trace.
    _ = log;
}

test "markdown image pixels: their size in points is their pixels over their scale" {
    const image: renderer.Image = .{ .width = 240, .height = 40, .pixels = &.{} };
    try std.testing.expectEqual(renderer.Size{ .width = 240, .height = 40 }, (MarkdownImagePixels{ .image = image }).size());
    try std.testing.expectEqual(renderer.Size{ .width = 120, .height = 20 }, (MarkdownImagePixels{ .image = image, .scale = 2 }).size());
    // A scale that is no positive number is 1.
    try std.testing.expectEqual(renderer.Size{ .width = 240, .height = 40 }, (MarkdownImagePixels{ .image = image, .scale = 0 }).size());
    try std.testing.expectEqual(renderer.Size{ .width = 240, .height = 40 }, (MarkdownImagePixels{ .image = image, .scale = std.math.nan(f32) }).size());
}
