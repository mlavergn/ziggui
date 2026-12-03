//! The system's notification banners (UNUserNotificationCenter, the
//! freedesktop notification service, the notification area's balloons),
//! through the installed `UserNotificationBackend`. A click on a banner or on
//! one of its buttons comes back, possibly from another thread, through
//! `respond`, and the app takes it on the UI thread with `takeResponse`. With
//! no backend (headless, in tests, unless a test installs
//! `TestUserNotifications`) nothing is shown and the status is `unsupported`.

const std = @import("std");
const log = std.log.scoped(.ziggui_user_notifications);
const mod = @import("module.zig");

/// A click on a notification, as `UserNotifications.takeResponse` hands it over.
pub const UserNotificationResponse = struct {
    const Self = @This();

    /// The notification's id.
    identifier_bytes: [UserNotifications.max_identifier]u8 = undefined,
    /// How much of `identifier_bytes` is used.
    identifier_length: usize = 0,
    /// The button's id, or `UserNotifications.default_action` for the banner itself.
    action_bytes: [UserNotifications.max_identifier]u8 = undefined,
    /// How much of `action_bytes` is used.
    action_length: usize = 0,

    /// The notification's id.
    ///
    /// - `self`: the response.
    /// - Returns: the id, borrowed from the response.
    pub fn identifier(self: *const Self) []const u8 {
        return self.identifier_bytes[0..self.identifier_length];
    }

    /// The clicked button's id, or `UserNotifications.default_action`.
    ///
    /// - `self`: the response.
    /// - Returns: the id, borrowed from the response.
    pub fn action(self: *const Self) []const u8 {
        return self.action_bytes[0..self.action_length];
    }
};

/// The system's notifications. Stateless but for the installed backend and the
/// clicks waiting for the app.
pub const UserNotifications = struct {
    const Self = @This();

    /// The longest notification or button id kept.
    pub const max_identifier: usize = 64;
    /// The most buttons a notification carries.
    pub const max_actions: usize = 10;
    /// The action a click on the banner itself reports.
    pub const default_action: []const u8 = "default";
    /// The most clicks kept until the app takes them; more are dropped.
    const max_pending: usize = 16;

    /// The backend every call goes to, installed by the SDL runtime as its
    /// loop starts; null headless and in tests, unless a test installs one.
    var installed_backend: ?*const mod.UserNotificationBackend = null;
    /// Guards `pending` and `pending_count`, which a platform thread fills.
    var pending_lock: std.atomic.Mutex = .unlocked;
    /// Clicks not yet taken, oldest first.
    var pending: [max_pending]UserNotificationResponse = undefined;
    /// How many of `pending` are used.
    var pending_count: usize = 0;

    /// Installs the backend every call goes to; the SDL runtime calls this as
    /// its loop starts and ends.
    ///
    /// - `backend`: the platform's notifications; null for none.
    pub fn setBackend(backend: ?*const mod.UserNotificationBackend) void {
        installed_backend = backend;
    }

    /// Whether the app may show notifications, as last learnt.
    ///
    /// - Returns: the authorization; `unsupported` without a backend.
    pub fn status() mod.UserNotificationAuthorization {
        const backend = installed_backend orelse return .unsupported;
        return backend.status();
    }

    /// Asks the person to allow notifications; nothing without a backend.
    pub fn requestAuthorization() void {
        const backend = installed_backend orelse return;
        backend.request_authorization();
    }

    /// Shows a notification, replacing one under the same identifier.
    ///
    /// - `notification`: the notification; copied.
    /// - Returns: false without a backend, for an identifier too long, or when the system refused it.
    pub fn post(notification: *const mod.UserNotification) bool {
        const backend = installed_backend orelse {
            log.debug("no notification backend: nothing was shown", .{});
            return false;
        };
        if (notification.identifier.len == 0 or notification.identifier.len > max_identifier) return false;
        return backend.post(notification);
    }

    /// Takes a notification back; nothing without a backend.
    ///
    /// - `identifier`: the notification's id.
    pub fn remove(identifier: []const u8) void {
        const backend = installed_backend orelse return;
        backend.remove(identifier);
    }

    /// Records a click for the app; a platform backend calls this from any
    /// thread, then wakes the loop.
    ///
    /// - `identifier`: the notification's id; cut to `max_identifier`.
    /// - `action`: the button's id, or `default_action`; cut to `max_identifier`.
    pub fn respond(identifier: []const u8, action: []const u8) void {
        var response: UserNotificationResponse = .{};
        response.identifier_length = @min(identifier.len, max_identifier);
        @memcpy(response.identifier_bytes[0..response.identifier_length], identifier[0..response.identifier_length]);
        response.action_length = @min(action.len, max_identifier);
        @memcpy(response.action_bytes[0..response.action_length], action[0..response.action_length]);
        Self.lock();
        defer pending_lock.unlock();
        if (pending_count == max_pending) {
            log.warn("a notification's click was dropped: {d} are waiting", .{max_pending});
            return;
        }
        pending[pending_count] = response;
        pending_count += 1;
    }

    /// Takes the oldest click not yet taken. Call from the UI thread.
    ///
    /// - Returns: the click, or null when none waits.
    pub fn takeResponse() ?UserNotificationResponse {
        Self.lock();
        defer pending_lock.unlock();
        if (pending_count == 0) return null;
        const first = pending[0];
        std.mem.copyForwards(UserNotificationResponse, pending[0 .. pending_count - 1], pending[1..pending_count]);
        pending_count -= 1;
        return first;
    }

    /// Takes `pending_lock`, spinning: it is held only to copy one response.
    fn lock() void {
        while (!pending_lock.tryLock()) std.atomic.spinLoopHint();
    }
};

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
}

test "notifications: nothing shown and unsupported without a backend" {
    UserNotifications.setBackend(null);
    try std.testing.expectEqual(mod.UserNotificationAuthorization.unsupported, UserNotifications.status());
    try std.testing.expect(!UserNotifications.post(&.{ .identifier = "a", .title = "t", .body = "b" }));
    UserNotifications.remove("a");
    UserNotifications.requestAuthorization();
}

test "notifications: clicks come back in order, each once" {
    while (UserNotifications.takeResponse() != null) {}
    UserNotifications.respond("first", "option:2");
    UserNotifications.respond("second", UserNotifications.default_action);
    const first = UserNotifications.takeResponse().?;
    try std.testing.expectEqualStrings("first", first.identifier());
    try std.testing.expectEqualStrings("option:2", first.action());
    try std.testing.expectEqualStrings("second", UserNotifications.takeResponse().?.identifier());
    try std.testing.expect(UserNotifications.takeResponse() == null);
}

test "notifications: a fake backend shows and takes back" {
    const fake = mod.TestUserNotifications.install();
    defer fake.uninstall();
    try std.testing.expectEqual(mod.UserNotificationAuthorization.notDetermined, UserNotifications.status());
    UserNotifications.requestAuthorization();
    try std.testing.expectEqual(mod.UserNotificationAuthorization.authorized, UserNotifications.status());
    try std.testing.expect(UserNotifications.post(&.{ .identifier = "id-1", .title = "Flow", .body = "Waiting" }));
    try std.testing.expectEqual(@as(usize, 1), fake.shown);
    try std.testing.expectEqualStrings("Waiting", fake.lastBody());
    UserNotifications.remove("id-1");
    try std.testing.expectEqual(@as(usize, 0), fake.shown);
}
