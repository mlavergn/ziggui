//! `MarkdownViewOptions`: how a `MarkdownViewWith` draws a document's images.

const std = @import("std");
const log = std.log.scoped(.ziggui_markdown_view_options);
const mod = @import("module.zig");

/// How a `MarkdownViewWith` draws a document's images.
pub const MarkdownViewOptions = struct {
    const Self = @This();

    /// Where the images' pixels come from; null shows each image's description.
    images: ?mod.MarkdownImageSource = null,
    /// The widest an image draws, in points: a wider one is scaled down to
    /// it, as one wider than the view is scaled down to the view's width.
    image_max_width: f32 = 640,
};

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    // Nothing here does I/O to trace.
    _ = log;
}

test "markdown view options: no source and a 640-point cap by default" {
    const options: MarkdownViewOptions = .{};
    try std.testing.expect(options.images == null);
    try std.testing.expectEqual(@as(f32, 640), options.image_max_width);
}
