//! A fake `UserNotificationBackend` for tests, the views' and an app's: the
//! authorization it reports (granted by `requestAuthorization`, as a person
//! clicking Allow), and the notifications shown, counted and the last kept,
//! rather than shown. Its state is one shared value, since a backend's
//! pointers carry no context.

const std = @import("std");
const log = std.log.scoped(.ziggui_test_user_notifications);
const mod = @import("module.zig");

/// The fake notifications: install it, drive it, uninstall it.
pub const TestUserNotifications = struct {
    const Self = @This();

    /// The one fake.
    var instance: Self = .{};

    /// The fake's backend.
    const backend: mod.UserNotificationBackend = .{
        .status = Self.statusOf,
        .request_authorization = Self.requestOf,
        .post = Self.postOf,
        .remove = Self.removeOf,
    };

    /// The authorization reported; `requestAuthorization` turns `notDetermined` into `authorized`.
    authorization: mod.UserNotificationAuthorization = .notDetermined,
    /// How many times authorization was asked for.
    requests: usize = 0,
    /// How many notifications are showing (posted and not removed).
    shown: usize = 0,
    /// How many were posted in all.
    posted: usize = 0,
    /// How many buttons the last one carried.
    last_actions: usize = 0,
    /// The last one's body, cut to the buffer.
    body_buffer: [1024]u8 = undefined,
    /// How much of `body_buffer` holds it.
    body_length: usize = 0,

    /// Installs the fake, with nothing shown and authorization not asked, as
    /// the backend `UserNotifications` goes to.
    ///
    /// - Returns: the fake, to drive.
    pub fn install() *Self {
        instance = .{};
        mod.UserNotifications.setBackend(&backend);
        return &instance;
    }

    /// Uninstalls the fake.
    ///
    /// - `self`: the fake.
    pub fn uninstall(self: *Self) void {
        _ = self;
        mod.UserNotifications.setBackend(null);
    }

    /// The last notification's body.
    ///
    /// - `self`: the fake.
    /// - Returns: the body, as far as the buffer holds; empty for none.
    pub fn lastBody(self: *const Self) []const u8 {
        return self.body_buffer[0..self.body_length];
    }

    /// `UserNotificationBackend.status`: the authorization set.
    ///
    /// - Returns: the authorization.
    fn statusOf() mod.UserNotificationAuthorization {
        return instance.authorization;
    }

    /// `UserNotificationBackend.request_authorization`: allowed, unless refused before.
    fn requestOf() void {
        instance.requests += 1;
        if (instance.authorization == .notDetermined) instance.authorization = .authorized;
    }

    /// `UserNotificationBackend.post`: counted and kept when authorized.
    ///
    /// - `notification`: the notification.
    /// - Returns: false unless authorized.
    fn postOf(notification: *const mod.UserNotification) bool {
        if (!instance.authorization.isAuthorized()) return false;
        instance.shown += 1;
        instance.posted += 1;
        instance.last_actions = notification.actions.len;
        instance.body_length = @min(notification.body.len, instance.body_buffer.len);
        @memcpy(instance.body_buffer[0..instance.body_length], notification.body[0..instance.body_length]);
        return true;
    }

    /// `UserNotificationBackend.remove`: one fewer showing.
    ///
    /// - `identifier`: ignored.
    fn removeOf(identifier: []const u8) void {
        _ = identifier;
        if (instance.shown > 0) instance.shown -= 1;
    }
};

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    // Nothing here does I/O to trace.
    _ = log;
}
