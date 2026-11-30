//! What a frame's views ask of their window's width (`BuildScope.requestWindowWidth`).

const std = @import("std");
const log = std.log.scoped(.ziggui_window_width_request);

/// The window width a frame's views asked for, in points: what the app
/// runtime applies to the window after the frame is laid out.
pub const WindowWidthRequest = struct {
    const Self = @This();

    /// The narrowest the window should be; 0 for no wish.
    minimum: f32 = 0,
    /// The width a narrower window widens to; 0 for none.
    wanted: f32 = 0,
};

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    // Nothing here does I/O to trace.
    _ = log;
}
