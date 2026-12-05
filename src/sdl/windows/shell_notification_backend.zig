//! The Windows notifications for `UserNotifications`: a balloon from an icon
//! of the app's own in the notification area (`Shell_NotifyIconW`), which
//! Windows 10 and 11 show as a toast under the app's name. The icon is there
//! only while its balloon is: added with a notification, and taken away when
//! the balloon is clicked, times out, is closed or taken back, and as the
//! event loop ends. One notification shows at a time, a newer one replacing
//! it under an icon of its own (so a late word about the old balloon is told
//! apart), and a balloon has no buttons: a click on it is reported as
//! `UserNotifications.default_action`.

const std = @import("std");
const log = std.log.scoped(.ziggui_shell_notification_backend);
const mod = @import("module.zig");
const events = @import("events");
const views = @import("views");

/// The notification area's balloons.
pub const ShellNotificationBackend = struct {
    const Self = @This();

    /// The backend `SystemNotificationBackend` installs on Windows.
    pub const backend: views.UserNotificationBackend = .{
        .status = Self.status,
        .request_authorization = Self.requestAuthorization,
        .post = Self.post,
        .remove = Self.remove,
    };

    const NIF_INFO = 0x10;
    const NIIF_INFO = 0x1;
    const NIN_BALLOONHIDE = 0x403;
    const NIN_BALLOONTIMEOUT = 0x404;
    const NIN_BALLOONUSERCLICK = 0x405;
    /// The first icon's number; each notification takes the next, up to
    /// the largest a message's high word carries, then starts again.
    const first_icon: u32 = 2;
    const last_icon: u32 = 0xFFFF;
    const WM_NOTIFICATION = 0x8000 + 2; // WM_APP + 2, apart from the status item's.
    const IDI_APPLICATION: usize = 32512;

    /// `LoadIconW`, the name a MAKEINTRESOURCE integer.
    extern "user32" fn LoadIconW(instance: ?*anyopaque, name: usize) callconv(.winapi) ?*anyopaque;

    /// The icon's registration with the shell; `hWnd` null until the first notification.
    var icon: mod.NOTIFYICONDATAW = .{ .uID = first_icon };
    /// The icon is in the notification area.
    var added: bool = false;
    /// The notification showing, NUL-terminated (empty for none).
    var current: [views.UserNotifications.max_identifier + 1]u8 = @splat(0);

    /// `UserNotificationBackend.status`: the shell asks nobody's permission.
    ///
    /// - Returns: `authorized`.
    fn status() views.UserNotificationAuthorization {
        return .authorized;
    }

    /// `UserNotificationBackend.request_authorization`: nothing to ask.
    fn requestAuthorization() void {}

    /// `UserNotificationBackend.post`: a new icon, then its balloon; the
    /// icon of the one showing goes first.
    ///
    /// - `notification`: the notification.
    /// - Returns: false when Win32 refused.
    fn post(notification: *const views.UserNotification) bool {
        if (!Self.ensureWindow()) return false;
        Self.withdraw();
        icon.uID = Self.nextIcon(icon.uID);
        icon.uFlags = mod.Win32.NIF_MESSAGE | mod.Win32.NIF_ICON | mod.Win32.NIF_TIP | NIF_INFO;
        icon.dwInfoFlags = NIIF_INFO;
        Self.widen(&icon.szInfoTitle, notification.title);
        Self.widen(&icon.szInfo, if (notification.body.len > 0) notification.body else " ");
        if (mod.Win32.Shell_NotifyIconW(mod.Win32.NIM_ADD, &icon) == 0) return false;
        icon.uVersion = mod.Win32.NOTIFYICON_VERSION_4;
        _ = mod.Win32.Shell_NotifyIconW(mod.Win32.NIM_SETVERSION, &icon);
        added = true;
        const length = @min(notification.identifier.len, current.len - 1);
        @memcpy(current[0..length], notification.identifier[0..length]);
        current[length] = 0;
        return true;
    }

    /// `UserNotificationBackend.remove`: the showing one goes, with the icon.
    ///
    /// - `identifier`: the notification's id.
    fn remove(identifier: []const u8) void {
        if (!added or !std.mem.eql(u8, std.mem.sliceTo(&current, 0), identifier)) return;
        Self.withdraw();
    }

    /// Takes the icon, and the balloon showing with it, out of the
    /// notification area: what the event loop does as it ends, so no icon
    /// outlives the app. Nothing when none shows.
    pub fn withdraw() void {
        if (!added) return;
        // Cleared first: the shell may report the balloon hidden from inside the call.
        added = false;
        current = @splat(0);
        _ = mod.Win32.Shell_NotifyIconW(mod.Win32.NIM_DELETE, &icon);
    }

    /// The number the next notification's icon takes.
    ///
    /// - `previous`: the last icon's number.
    /// - Returns: the one after it, back to `first_icon` past `last_icon`.
    fn nextIcon(previous: u32) u32 {
        return if (previous >= last_icon or previous < first_icon) first_icon else previous + 1;
    }

    /// Makes the message-only window the icon reports to, and loads the app's icon, once.
    ///
    /// - Returns: false when Win32 refused.
    fn ensureWindow() bool {
        if (icon.hWnd != null) return true;
        const class = std.unicode.utf8ToUtf16LeStringLiteral("ZigguiNotifications");
        const instance = mod.Win32.GetModuleHandleW(null);
        // Registered already when an earlier window could not be made: reused.
        if (!mod.Win32.registerClass(&.{ .lpfnWndProc = Self.windowProcedure, .hInstance = instance, .lpszClassName = class })) return false;
        const hwnd = mod.Win32.CreateWindowExW(0, class, class, 0, 0, 0, 0, 0, mod.Win32.HWND_MESSAGE, null, instance, null) orelse return false;
        // The executable's own icon (resource 1, as the app's .rc declares), else Windows' generic one.
        const loaded = LoadIconW(instance, 1) orelse LoadIconW(null, IDI_APPLICATION);
        icon = .{ .hWnd = hwnd, .uID = last_icon, .uCallbackMessage = WM_NOTIFICATION, .hIcon = loaded };
        return true;
    }

    /// The window's procedure: a click on the balloon goes to the app, and
    /// the balloon ending (clicked, timed out, closed) takes its icon away.
    /// Word about an icon already replaced is ignored.
    ///
    /// - `hwnd`: the window.
    /// - `message`: the message.
    /// - `wparam`: its first parameter.
    /// - `lparam`: its second parameter.
    /// - Returns: the message's result.
    fn windowProcedure(hwnd: mod.HWND, message: u32, wparam: mod.WPARAM, lparam: mod.LPARAM) callconv(.winapi) mod.LRESULT {
        if (message == WM_NOTIFICATION) {
            // Version 4: the event in the low word of lParam, the icon's number in the high one.
            const bits: usize = @bitCast(lparam);
            const event: u16 = @truncate(bits);
            const from: u16 = @truncate(bits >> 16);
            if (!added or from != icon.uID) return 0;
            switch (event) {
                NIN_BALLOONUSERCLICK => {
                    const identifier = std.mem.sliceTo(&current, 0);
                    if (identifier.len > 0) views.UserNotifications.respond(identifier, views.UserNotifications.default_action);
                    Self.withdraw();
                    events.LoopSignal.shared().post(.notification);
                },
                NIN_BALLOONTIMEOUT, NIN_BALLOONHIDE => Self.withdraw(),
                else => {},
            }
            return 0;
        }
        return mod.Win32.DefWindowProcW(hwnd, message, wparam, lparam);
    }

    /// Writes UTF-8 text into a NUL-terminated UTF-16 field, cut to fit on a
    /// character (never half a surrogate pair).
    ///
    /// - `field`: the field.
    /// - `text`: the text; each byte that is not part of valid UTF-8 shows as U+FFFD.
    fn widen(field: []u16, text: []const u8) void {
        var used: usize = 0;
        // A character needs at most three bytes for each unit it takes (four
        // for a surrogate pair), so three bytes a unit fill the largest field
        // (`szInfo`, 256 units).
        var cleaned_buffer: [3 * 256]u8 = undefined;
        const cleaned = views.DisplayText.cleanInto(cleaned_buffer[0..@min(cleaned_buffer.len, 3 * field.len)], text);
        var view = std.unicode.Utf8View.initUnchecked(cleaned);
        var iterator = view.iterator();
        while (iterator.nextCodepoint()) |codepoint| {
            var pair: [2]u16 = undefined;
            const units: usize = if (codepoint >= 0x10000) 2 else 1;
            if (used + units >= field.len) break;
            if (units == 2) {
                const shifted = codepoint - 0x10000;
                pair = .{ @intCast(0xD800 + (shifted >> 10)), @intCast(0xDC00 + (shifted & 0x3FF)) };
            } else pair[0] = @intCast(codepoint);
            @memcpy(field[used .. used + units], pair[0..units]);
            used += units;
        }
        field[used] = 0;
    }
};

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    // Nothing here does I/O to trace.
    _ = log;
}

test "a balloon's text is widened to UTF-16 and cut to fit" {
    var field: [5]u16 = undefined;
    ShellNotificationBackend.widen(&field, "héllo world");
    try std.testing.expectEqualSlices(u16, &.{ 'h', 0xE9, 'l', 'l', 0 }, &field);
    ShellNotificationBackend.widen(&field, "a\u{1F600}");
    try std.testing.expectEqualSlices(u16, &.{ 'a', 0xD83D, 0xDE00, 0 }, field[0..4]);
    // No room for both units of a pair: the character is left out whole.
    ShellNotificationBackend.widen(&field, "abc\u{1F600}");
    try std.testing.expectEqualSlices(u16, &.{ 'a', 'b', 'c', 0 }, field[0..4]);
}

test "each notification's icon takes the next number, starting again past the last" {
    try std.testing.expectEqual(ShellNotificationBackend.first_icon, ShellNotificationBackend.nextIcon(ShellNotificationBackend.last_icon));
    try std.testing.expectEqual(@as(u32, 3), ShellNotificationBackend.nextIcon(2));
    try std.testing.expectEqual(ShellNotificationBackend.first_icon, ShellNotificationBackend.nextIcon(0));
}

test "a balloon's text that is not UTF-8 keeps its valid part, its bad bytes replaced" {
    var field: [8]u16 = undefined;
    ShellNotificationBackend.widen(&field, "caf\xe9 ok");
    try std.testing.expectEqualSlices(u16, &.{ 'c', 'a', 'f', 0xFFFD, ' ', 'o', 'k', 0 }, &field);
}
