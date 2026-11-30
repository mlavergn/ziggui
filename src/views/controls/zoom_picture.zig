//! The picture a `ZoomableImage` shows, and how its zoom chip reads.

const std = @import("std");
const log = std.log.scoped(.ziggui_zoom_picture);
const renderer = @import("renderer");

/// The picture a `ZoomableImage` shows.
pub const ZoomPicture = struct {
    const Self = @This();

    /// The pixels; borrowed for the frame.
    image: renderer.Image,
    /// The picture's identity for its texture (`GraphicsContext.picture`): its
    /// pixels' address, say.
    key: usize,
    /// Bumped when the pixels behind `key` change, so the texture uploads afresh.
    generation: u64 = 1,
    /// What the zoom chip says after the zoom level.
    fit_hint: []const u8 = "click to fit",
    /// Whether the zoom chip shows while zoomed or panned; an app that fits the
    /// picture its own way (a key, a menu) may leave it out.
    zoom_chip: bool = true,
};

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    // Nothing here does I/O to trace.
    _ = log;
}
