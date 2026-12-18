//! This OS's power assertions, as the `PowerAssertionBackend` the event loop
//! installs for `PowerAssertions` as it starts: the screensaver through SDL
//! (`SDL_DisableScreenSaver`: IOKit's display assertion, the freedesktop
//! screensaver service, Wayland's idle inhibitor or XScreenSaver, the last
//! kept up by `X11ScreensaverPump`), sleep through `NSProcessInfo` (macOS) or
//! GNOME's session manager and the XDG inhibit portal (Linux, `SleepInhibitor`),
//! both on Windows through the UI thread's execution state, and both on tvOS
//! through UIKit's one idle timer, which SDL's screensaver call sets.

const std = @import("std");
const log = std.log.scoped(.ziggui_system_power_assertions);
const sdl = @import("../module.zig");
const views = @import("views");
const sdl_c = @import("sdl_c");

/// This OS's power assertions as a `PowerAssertionBackend`.
pub const SystemPowerAssertions = struct {
    const Self = @This();

    /// The backend the event loop installs.
    pub const backend: views.PowerAssertionBackend = .{ .apply = Self.apply };

    /// Installs this OS's power assertions as the ones `PowerAssertions` goes
    /// to, holding what the app asked for before the loop started.
    pub fn install() void {
        views.PowerAssertions.setBackend(&backend);
    }

    /// Uninstalls them, letting go of what they hold; the loop calls this as it ends.
    pub fn uninstall() void {
        views.PowerAssertions.setBackend(null);
    }

    /// Keeps away what the settings do not allow and lets go of the rest.
    ///
    /// - `settings`: what to allow, sleep not allowed while the screensaver is not.
    fn apply(settings: views.PowerSettings) void {
        // Windows' execution state is one value a thread sets whole, so both go
        // in one call; SDL's own sets it too and would drop the sleep flag.
        if (comptime sdl.os_tag == .windows) return Self.setExecutionState(settings);
        // tvOS has one idle timer for the screensaver and sleep alike
        // (`UIApplication.idleTimerDisabled`), so either kept away holds it.
        if (comptime sdl.os_tag == .tvos) return Self.holdScreensaver(!settings.allow_screensaver or !settings.allow_sleep);
        Self.holdScreensaver(!settings.allow_screensaver);
        switch (comptime sdl.os_tag) {
            .macos => sdl.macos.NsProcessInfoActivity.holdSleep(!settings.allow_sleep),
            .linux => {
                sdl.linux.X11ScreensaverPump.follow(!settings.allow_screensaver);
                sdl.linux.SleepInhibitor.holdSleep(!settings.allow_sleep);
            },
            else => if (!settings.allow_sleep) log.info("sleep is not held off on this OS", .{}),
        }
    }

    /// Holds the screensaver off through SDL, or leaves it to the system.
    ///
    /// - `prevent`: whether the screensaver is kept away.
    fn holdScreensaver(prevent: bool) void {
        const done = if (prevent) sdl_c.SDL_DisableScreenSaver() else sdl_c.SDL_EnableScreenSaver();
        if (!done) log.warn("the screensaver was not {s}: {s}", .{ if (prevent) "held off" else "let go", sdl_c.SDL_GetError() });
    }

    /// Sets the UI thread's execution state (Windows): the display required
    /// keeps the screensaver off, the system required keeps it from sleeping.
    ///
    /// - `settings`: what to allow.
    fn setExecutionState(settings: views.PowerSettings) void {
        var flags: u32 = sdl.windows.Win32.ES_CONTINUOUS;
        if (!settings.allow_screensaver) flags |= sdl.windows.Win32.ES_DISPLAY_REQUIRED;
        if (!settings.allow_sleep) flags |= sdl.windows.Win32.ES_SYSTEM_REQUIRED;
        if (sdl.windows.Win32.SetThreadExecutionState(flags) == 0) log.warn("the execution state was not set: error {d}", .{sdl.windows.Win32.GetLastError()});
    }
};

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
}

test "system power assertions hold what is asked as they are installed, and let go as they go" {
    if (!sdl_c.SDL_InitSubSystem(sdl_c.SDL_INIT_VIDEO)) return error.SkipZigTest;
    defer sdl_c.SDL_QuitSubSystem(sdl_c.SDL_INIT_VIDEO);
    defer views.PowerAssertions.apply(.{});
    views.PowerAssertions.apply(.{ .allow_screensaver = false });
    SystemPowerAssertions.install();
    try std.testing.expect(views.PowerAssertions.isAvailable());
    try std.testing.expect(!sdl_c.SDL_ScreenSaverEnabled() or sdl.os_tag == .windows);
    SystemPowerAssertions.uninstall();
    try std.testing.expect(sdl_c.SDL_ScreenSaverEnabled());
}
