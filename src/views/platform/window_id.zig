//! Which of an app's windows: the main one `App.run` opens, or one opened at run time.

const std = @import("std");
const log = std.log.scoped(.ziggui_window_id);

/// Names one of the app's windows: `.main`, the window `App.run` opens, or
/// one `App.openWindow` opened (its number is the platform's window number,
/// never reused while the app runs, and never 0). A plain value: an app keeps
/// it in its own state to address the window later (`Window.init(id)`, then
/// `close`, `makeKeyAndOrderFront`, `setTitle`, `place`) and compares it with
/// `App.shared().keyWindow()`'s to act on the window in front. A window's
/// number is also the one its frames are built under (`BuildScope.window`).
pub const WindowId = enum(u32) {
    const Self = @This();

    /// The window `App.run` opens.
    main = 0,
    _,

    /// The window with a platform window number.
    ///
    /// - `number_value`: the number; 0 is the main window.
    /// - Returns: the window's identifier.
    pub fn fromNumber(number_value: u32) Self {
        return @fromBackingInt(number_value);
    }

    /// The window's number: what `BuildScope.beginWindow` and `Focus.park` take.
    ///
    /// - `self`: the window.
    /// - Returns: the number, 0 for the main window.
    pub fn number(self: *const Self) u32 {
        return @backingInt(self.*);
    }
};

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    // A value only: nothing here does I/O to trace.
    _ = log;
}

test "a window's identifier carries its number, the main window's 0" {
    try std.testing.expectEqual(@as(u32, 0), WindowId.main.number());
    const opened = WindowId.fromNumber(42);
    try std.testing.expectEqual(@as(u32, 42), opened.number());
    try std.testing.expect(opened != .main);
    try std.testing.expectEqual(WindowId.main, WindowId.fromNumber(0));
}
