//! What `WindowButtons` do: minimize, maximize or restore, and close.

const std = @import("std");
const log = std.log.scoped(.ziggui_window_actions);
const views = @import("../module.zig");

/// What `WindowButtons` do: minimize, maximize or restore, and close (the
/// app's runtime calls: `Window.miniaturize`, `Window.zoom`, `Window.performClose`).
pub const WindowActions = struct {
    const Self = @This();

    /// Minimizes the window.
    minimize: views.Callback,

    /// Maximizes the window, or restores it when maximized.
    maximize: views.Callback,

    /// Asks to close the window (the quit handler may refuse).
    close: views.Callback,
};

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    // Nothing here does I/O to trace.
    _ = log;
}
