//! Picks this OS's notifications at compile time and installs them for
//! `UserNotifications` as the event loop starts: UserNotifications'
//! `UNUserNotificationCenter` on macOS, the freedesktop notification service
//! on Linux, the notification area's balloons on Windows.
//!
//! Left installed as the loop ends, as the keychain is: a notification an app
//! takes back at shutdown still goes. What shows only while the app runs (the
//! icon a Windows balloon needs in the notification area) goes as the loop
//! ends (`withdraw`).

const std = @import("std");
const log = std.log.scoped(.ziggui_system_notification_backend);
const sdl = @import("../module.zig");
const views = @import("views");

/// This OS's notifications, as the event loop installs them.
pub const SystemNotificationBackend = struct {
    const Self = @This();

    /// The platform's notifications, or null where there are none.
    const platform: ?*const views.UserNotificationBackend = switch (sdl.os_tag) {
        .macos => &sdl.macos.UnUserNotificationBackend.backend,
        .linux => &sdl.linux.FreedesktopNotificationBackend.backend,
        .windows => &sdl.windows.ShellNotificationBackend.backend,
        else => null,
    };

    /// Readies this OS's notifications before SDL starts, which on macOS
    /// finishes launching the app: the center's delegate must be in place by
    /// then, or a click that launched the app is lost.
    pub fn prepare() void {
        if (sdl.os_tag == .macos) sdl.macos.UnUserNotificationBackend.prepare();
    }

    /// Installs this OS's notifications as the ones `UserNotifications` shows through.
    pub fn install() void {
        views.UserNotifications.setBackend(platform);
    }

    /// Uninstalls them, so nothing is shown.
    pub fn uninstall() void {
        views.UserNotifications.setBackend(null);
    }

    /// Takes away what shows only while the app runs, as the event loop
    /// ends: on Windows, the notification-area icon of the balloon showing,
    /// which would otherwise stay until the pointer passes over it. A
    /// notification shown by the system itself (macOS, Linux) stays.
    pub fn withdraw() void {
        if (sdl.os_tag == .windows) sdl.windows.ShellNotificationBackend.withdraw();
    }
};

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    // Nothing here does I/O to trace.
    _ = log;
}
