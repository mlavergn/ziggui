//! Keeps SDL's X11 screensaver reset going while the screensaver is held off.
//! Where no D-Bus screensaver service took SDL's inhibit, SDL holds the
//! screensaver off by resetting X's screensaver and telling the desktop of
//! activity every 30 seconds, from its event pump; an event-driven loop that
//! sleeps until something happens may not pump for minutes, and a daemon
//! that ignores X's suspend (xscreensaver) then blanks the screen. While it
//! is held, the loop's idle wait is capped (`waitCapMs`): SDL's wait returns
//! and pumps often enough for its reset to stay within 30 seconds, and the
//! loop sleeps again, queueing nothing and drawing nothing.

const std = @import("std");
const log = std.log.scoped(.ziggui_x11_screensaver_pump);
const sdl = @import("../module.zig");
const sdl_c = @import("sdl_c");

/// The cap on the loop's idle wait on X11 while the screensaver is held off;
/// on the UI thread.
pub const X11ScreensaverPump = struct {
    const Self = @This();

    /// The longest idle wait while held: SDL resets the screensaver at a pump
    /// 30 seconds or more after its last, so waits this long keep each gap
    /// under 40 seconds, well inside the shortest screensaver timeout (a minute).
    const interval_ms: c_int = 10_000;

    /// Whether the screensaver is held off on X11.
    var held_on_x11: bool = false;

    /// Caps the loop's idle wait while the screensaver is held off on X11,
    /// and lifts the cap when it is let go; nothing on another video driver.
    ///
    /// - `held`: whether the screensaver is held off.
    pub fn follow(held: bool) void {
        held_on_x11 = held and Self.onX11();
    }

    /// The longest the loop's idle wait may last, so SDL's pump runs.
    ///
    /// - Returns: milliseconds while held on X11; -1 for no cap.
    pub fn waitCapMs() c_int {
        return if (held_on_x11) interval_ms else -1;
    }

    /// Whether SDL draws through X11 (not Wayland, whose idle inhibitor needs no pump).
    ///
    /// - Returns: true on X11.
    fn onX11() bool {
        const driver = sdl_c.SDL_GetCurrentVideoDriver();
        if (driver == null) return false;
        return std.mem.eql(u8, std.mem.span(driver), "x11");
    }
};

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    // Nothing here does I/O to trace.
    _ = log;
}

test "x11 screensaver pump: no cap off X11 and none once let go" {
    if (comptime sdl.os_tag != .linux) return error.SkipZigTest;
    // No video started: no driver, so no timer.
    X11ScreensaverPump.follow(true);
    try std.testing.expectEqual(@as(c_int, -1), X11ScreensaverPump.waitCapMs());
    X11ScreensaverPump.follow(false);
    try std.testing.expectEqual(@as(c_int, -1), X11ScreensaverPump.waitCapMs());
}
