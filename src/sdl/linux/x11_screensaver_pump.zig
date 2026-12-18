//! Keeps SDL's X11 screensaver reset going while the screensaver is held off.
//! Where no D-Bus screensaver service took SDL's inhibit, SDL holds the
//! screensaver off by resetting X's screensaver and telling the desktop of
//! activity every 30 seconds, from its event pump; an event-driven loop that
//! sleeps until something happens may not pump for minutes, and a daemon
//! that ignores X's suspend (xscreensaver) then blanks the screen. A timer
//! wakes the loop often enough for SDL's reset to stay within 30 seconds.

const std = @import("std");
const log = std.log.scoped(.ziggui_x11_screensaver_pump);
const sdl = @import("../module.zig");
const sdl_c = @import("sdl_c");
const task = @import("task");

/// The timer that wakes the loop on X11 while the screensaver is held off;
/// on the UI thread.
pub const X11ScreensaverPump = struct {
    const Self = @This();

    /// How often the loop is woken: SDL resets the screensaver at a pump 30
    /// seconds or more after its last, so wakes this far apart keep each gap
    /// under 40 seconds, well inside the shortest screensaver timeout (a minute).
    const interval_ms: u64 = 10_000;

    /// The timer, while the screensaver is held off on X11.
    var timer: ?task.Task = null;

    /// Starts the timer while the screensaver is held off on X11, and stops
    /// it when it is let go; nothing on another video driver.
    ///
    /// - `held`: whether the screensaver is held off.
    pub fn follow(held: bool) void {
        if (held == (timer != null)) return;
        if (!held) {
            timer.?.cancel();
            timer = null;
            return;
        }
        if (!Self.onX11()) return;
        Self.schedule();
    }

    /// Sets the next wake.
    fn schedule() void {
        timer = task.Task.main(.{ .context = null, .function = Self.tick, .after_ms = interval_ms });
    }

    /// The wake: SDL's pump, which the loop runs as it wakes, resets the
    /// screensaver when its 30 seconds are up; sets the next.
    ///
    /// - `context`: unused.
    fn tick(context: ?*anyopaque) void {
        _ = context;
        Self.schedule();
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

test "x11 screensaver pump: no timer off X11 and none once let go" {
    if (comptime sdl.os_tag != .linux) return error.SkipZigTest;
    // No video started: no driver, so no timer.
    X11ScreensaverPump.follow(true);
    try std.testing.expect(X11ScreensaverPump.timer == null);
    X11ScreensaverPump.follow(false);
    try std.testing.expect(X11ScreensaverPump.timer == null);
}
