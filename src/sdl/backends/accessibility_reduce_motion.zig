//! Picks this OS's Reduce Motion at compile time and follows it while the
//! event loop runs, publishing it into `App.accessibilityReduceMotion`:
//! NSWorkspace's display options on macOS, client-area animations on
//! Windows, GNOME's `enable-animations` through the settings portal on Linux.

const std = @import("std");
const log = std.log.scoped(.ziggui_accessibility_reduce_motion);
const sdl = @import("../module.zig");

/// This OS's Reduce Motion, as the event loop follows it: read once as the
/// loop starts, then kept current by the system's own change notice
/// (`NSWorkspaceAccessibilityDisplayOptionsDidChangeNotification`,
/// `WM_SETTINGCHANGE`, the portal's `SettingChanged`), each change waking the
/// loop. Elsewhere (tvOS) it stays false.
pub const AccessibilityReduceMotion = struct {
    const Self = @This();

    /// Reads this OS's setting and follows it; on the UI thread, after `SDL_Init`.
    pub fn start() void {
        switch (sdl.os_tag) {
            .macos => sdl.macos.NsWorkspaceAccessibility.start(),
            .windows => sdl.windows.ClientAreaAnimation.start(),
            .linux => sdl.linux.SettingsPortal.start(),
            else => {},
        }
    }

    /// Stops following it as the loop ends where following holds something
    /// that needs the loop (Windows' hidden window); macOS's observer and
    /// Linux's bus connection stay for the process, as the notifications' do.
    pub fn stop() void {
        if (sdl.os_tag == .windows) sdl.windows.ClientAreaAnimation.stop();
    }
};

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    // Nothing here does I/O to trace.
    _ = log;
}
