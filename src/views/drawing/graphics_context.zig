//! What a `Canvas` draws with (SwiftUI's `GraphicsContext`).

const std = @import("std");
const log = std.log.scoped(.ziggui_graphics_context);
const views = @import("../module.zig");
const renderer = @import("renderer");

/// What a `Canvas` draws with, as SwiftUI's `GraphicsContext`: a few primitives in the view's own
/// coordinates (points), with the view's opacity applied.
pub const GraphicsContext = struct {
    const Self = @This();

    /// The paint context.
    context: *const views.Context,

    /// Where it draws.
    display_list: *renderer.DisplayList,

    /// Draws a line.
    ///
    /// - `self`: the pen.
    /// - `start`: one end.
    /// - `end`: the other end.
    /// - `width`: the stroke width.
    /// - `color`: the color.
    /// - Returns: nothing; propagates allocation failure.
    pub fn line(self: *Self, start: renderer.Point, end: renderer.Point, width: f32, color: renderer.Color) std.mem.Allocator.Error!void {
        try self.display_list.line(start, end, width, self.tint(color));
    }

    /// Fills a rounded rectangle.
    ///
    /// - `self`: the pen.
    /// - `rect`: the rectangle.
    /// - `radius`: its corner radius.
    /// - `color`: the color.
    /// - Returns: nothing; propagates allocation failure.
    pub fn fill(self: *Self, rect: renderer.Rect, radius: f32, color: renderer.Color) std.mem.Allocator.Error!void {
        try self.display_list.fillRoundedRect(rect, radius, self.tint(color));
    }

    /// Strokes a rounded rectangle's outline, as SwiftUI's `stroke`: a circle
    /// when `radius` is half a square's side. One command, so a translucent
    /// outline blends once all the way round.
    ///
    /// - `self`: the pen.
    /// - `rect`: the rectangle.
    /// - `radius`: its corner radius.
    /// - `width`: the stroke's width.
    /// - `color`: the color.
    /// - Returns: nothing; propagates allocation failure.
    pub fn stroke(self: *Self, rect: renderer.Rect, radius: f32, width: f32, color: renderer.Color) std.mem.Allocator.Error!void {
        try self.display_list.strokeRoundedRect(rect, radius, width, self.tint(color));
    }

    /// Draws a picture from a texture of its own rather than the shared atlas:
    /// an image too large to share it (a photo) or one whose pixels change
    /// (a frame). The GPU backend uploads it once per `generation` of `key`
    /// and draws it through the current clip, so drawing it larger than the
    /// view, offset, zooms and pans it for the cost of a quad; the software
    /// rasterizer draws it as an image. A frame draws at most eight pictures.
    ///
    /// - `self`: the pen.
    /// - `rect`: where the whole picture is drawn, possibly past the view.
    /// - `image`: the pixels, valid until the frame is drawn.
    /// - `key`: what the picture is (its pixels' address will do), stable while shown.
    /// - `generation`: changes whenever the pixels do.
    /// - Returns: nothing; propagates allocation failure.
    pub fn picture(self: *Self, rect: renderer.Rect, image: renderer.Image, key: usize, generation: u64) std.mem.Allocator.Error!void {
        try self.display_list.drawVideoFrame(rect, image, key, generation);
    }

    /// Fills `rect` with `top` at its top edge fading to `bottom` at its bottom edge.
    ///
    /// - `self`: the pen.
    /// - `rect`: the rectangle.
    /// - `top`: the top color.
    /// - `bottom`: the bottom color.
    /// - Returns: nothing; propagates allocation failure.
    pub fn verticalGradient(self: *Self, rect: renderer.Rect, top: renderer.Color, bottom: renderer.Color) std.mem.Allocator.Error!void {
        try self.display_list.push(.{ .linearGradient = .{ .rect = rect, .start = rect.origin(), .end = .{ .x = rect.x, .y = rect.maxY() }, .start_color = self.tint(top), .end_color = self.tint(bottom) } });
    }

    /// Draws one line of text with its top-left at `origin`.
    ///
    /// - `self`: the pen.
    /// - `string`: the text.
    /// - `pixel_size`: its size.
    /// - `color`: its color.
    /// - `origin`: its top-left.
    /// - Returns: nothing; propagates allocation failure.
    pub fn text(self: *Self, string: []const u8, pixel_size: f32, color: renderer.Color, origin: renderer.Point) std.mem.Allocator.Error!void {
        try self.context.drawText(self.display_list, string, pixel_size, self.tint(color), origin);
    }

    /// Formats text in the frame arena (paint runs after the build arena is gone).
    ///
    /// - `self`: the pen.
    /// - `format`: the format string.
    /// - `args`: its arguments.
    /// - Returns: the text; propagates allocation failure.
    pub fn print(self: *const Self, comptime format: []const u8, args: anytype) std.mem.Allocator.Error![]const u8 {
        return self.context.arena.print(format, args);
    }

    /// The width of one line of text.
    ///
    /// - `self`: the pen.
    /// - `string`: the text.
    /// - `pixel_size`: its size.
    /// - Returns: the width, in points.
    pub fn textWidth(self: *const Self, string: []const u8, pixel_size: f32) f32 {
        return renderer.TextShaper.init(self.context.cache.face).measureLineWidth(string, pixel_size);
    }

    /// The height of one line of text.
    ///
    /// - `self`: the pen.
    /// - `pixel_size`: the text size.
    /// - Returns: the height, in points.
    pub fn lineHeight(self: *const Self, pixel_size: f32) f32 {
        return renderer.TextShaper.init(self.context.cache.face).lineHeight(pixel_size);
    }

    /// A color with the view's opacity applied.
    ///
    /// - `self`: the pen.
    /// - `color`: the color.
    /// - Returns: the faded color.
    fn tint(self: *const Self, color: renderer.Color) renderer.Color {
        return color.multiplyAlpha(self.context.opacity);
    }
};

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    // Nothing here does I/O to trace.
    _ = log;
}
