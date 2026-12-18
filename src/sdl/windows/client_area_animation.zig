//! Windows' client-area animations, which `App.accessibilityReduceMotion`
//! follows: turned off (Settings → Accessibility → Visual effects →
//! Animation effects), motion is reduced. Read as the loop starts and again
//! on each `WM_SETTINGCHANGE`.

const std = @import("std");
const log = std.log.scoped(.ziggui_client_area_animation);
const mod = @import("module.zig");
const sdl = @import("../module.zig");

/// Windows' Animation effects, published into `App.accessibilityReduceMotion`
/// and kept current: a hidden top-level window on the UI thread (a
/// message-only window hears no broadcasts) reads it again on each
/// `WM_SETTINGCHANGE`, which SDL's event pump dispatches to it, so a frame
/// never asks the system.
pub const ClientAreaAnimation = struct {
    const Self = @This();

    /// `SPI_GETCLIENTAREAANIMATION`: whether client-area animations are on.
    const spi_get_client_area_animation: u32 = 0x1042;
    /// `WM_SETTINGCHANGE`: a system setting changed, broadcast to top-level windows.
    const wm_setting_change: u32 = 0x001A;
    /// `WS_EX_NOACTIVATE`: never activated.
    const ws_ex_no_activate: u32 = 0x0800_0000;

    /// `SystemParametersInfoW`.
    extern "user32" fn SystemParametersInfoW(action: u32, parameter: u32, value: ?*anyopaque, update: u32) callconv(.winapi) i32;

    /// The hidden window hearing `WM_SETTINGCHANGE`, while the loop runs.
    var listener: mod.HWND = null;

    /// Reads the setting and follows it until `stop`; on the UI thread, as
    /// the loop starts. A window that cannot be made is logged, and the
    /// setting is then read only once.
    pub fn start() void {
        log.debug("{s}:{d} :: {s}", .{ @src().file, @src().line, @src().fn_name });
        if (listener != null) return;
        Self.publish();
        const class = std.unicode.utf8ToUtf16LeStringLiteral("ZigguiSettingsListener");
        const instance = mod.Win32.GetModuleHandleW(null);
        if (!mod.Win32.registerClass(&.{ .lpfnWndProc = Self.windowProcedure, .hInstance = instance, .lpszClassName = class }))
            return log.info("no settings window class [{d}]: Animation effects are read once", .{mod.Win32.GetLastError()});
        listener = mod.Win32.CreateWindowExW(mod.Win32.WS_EX_TOOLWINDOW | ws_ex_no_activate, class, class, mod.Win32.WS_POPUP, 0, 0, 0, 0, null, null, instance, null);
        if (listener == null) log.info("no settings window [{d}]: Animation effects are read once", .{mod.Win32.GetLastError()});
    }

    /// Stops following the setting: the hidden window goes, as the loop
    /// ends, so a broadcast never waits on a thread no longer pumping.
    pub fn stop() void {
        log.debug("{s}:{d} :: {s}", .{ @src().file, @src().line, @src().fn_name });
        const window = listener orelse return;
        listener = null;
        _ = mod.Win32.DestroyWindow(window);
    }

    /// Whether the person turned client-area animations off.
    ///
    /// - Returns: true when they are off; false when on or unreadable.
    pub fn reduces() bool {
        var animates: i32 = 1;
        if (SystemParametersInfoW(spi_get_client_area_animation, 0, &animates, 0) == 0) {
            log.info("Animation effects unreadable [{d}]: motion is not reduced", .{mod.Win32.GetLastError()});
            return false;
        }
        return animates == 0;
    }

    /// Reads the setting and hands it to the app, which wakes the loop on a change.
    fn publish() void {
        sdl.App.setAccessibilityReduceMotion(Self.reduces());
    }

    /// The hidden window's procedure: any setting changed (Animation effects
    /// among them, `SPI_SETCLIENTAREAANIMATION`, or one sent with no
    /// parameter): reads it again.
    ///
    /// - `hwnd`: the window.
    /// - `message`: the message.
    /// - `wparam`: its first parameter.
    /// - `lparam`: its second parameter.
    /// - Returns: the message's result.
    fn windowProcedure(hwnd: mod.HWND, message: u32, wparam: mod.WPARAM, lparam: mod.LPARAM) callconv(.winapi) mod.LRESULT {
        if (message == wm_setting_change) Self.publish();
        return mod.Win32.DefWindowProcW(hwnd, message, wparam, lparam);
    }
};

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
}

test "client area animation is read, and its window comes and goes" {
    if (comptime sdl.os_tag != .windows) return error.SkipZigTest;
    defer sdl.App.setAccessibilityReduceMotion(false);
    ClientAreaAnimation.start();
    try std.testing.expectEqual(ClientAreaAnimation.reduces(), sdl.App.accessibilityReduceMotion());
    ClientAreaAnimation.stop();
    try std.testing.expect(ClientAreaAnimation.listener == null);
}
