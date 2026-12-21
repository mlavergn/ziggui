//! The system's notification banners (UNUserNotificationCenter, the
//! freedesktop notification service, the notification area's balloons),
//! through the installed `UserNotificationBackend`. A click on a banner or on
//! one of its buttons comes back, possibly from another thread, through
//! `respond`, which sends it (`responsesPublisher`; a click that finds no
//! subscriber, the one that launched the app, is held for the first); a
//! change of whether the
//! app may notify is sent too (`authorizationPublisher`). With
//! no backend (headless, in tests, unless a test installs
//! `TestUserNotifications`) nothing is shown and the status is `unsupported`.

const std = @import("std");
const log = std.log.scoped(.ziggui_user_notifications);
const mod = @import("module.zig");
const events = @import("events");
const task = @import("task");

/// A click on a notification, as `UserNotifications.responsesPublisher` sends it.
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

    /// The backend every call goes to, installed by the SDL runtime as its
    /// loop starts; null headless and in tests, unless a test installs one.
    var installed_backend: ?*const mod.UserNotificationBackend = null;
    /// Each click, sent on the thread the backend reported it from.
    var responses: events.PassthroughSubject(UserNotificationResponse) = .{};
    /// Guards `held`.
    var held_lock: events.SpinLock = .{};
    /// The latest click no one heard (the one that launched the app, before
    /// it subscribed), for the first subscriber.
    var held: ?UserNotificationResponse = null;
    /// Whether the app may show notifications, as each change is reported.
    var authorization = events.CurrentValueSubject(mod.UserNotificationAuthorization).init(.unsupported);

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

    /// Each click on a banner or one of its buttons, sent on the thread the
    /// platform reported it from (`.onReceive` brings it to the UI thread).
    /// The latest click no one heard (a click that launched the app comes
    /// before anyone subscribes) is sent on the UI thread at the next pass,
    /// to whoever subscribed by then.
    ///
    /// - Returns: the stream; `error.RuntimeClosed` with no runtime
    ///   (`ziggui.Rx`); `error.OutOfMemory`.
    pub fn responsesPublisher() error{ RuntimeClosed, OutOfMemory }!events.PassthroughSubject(UserNotificationResponse).Publisher {
        const publisher = try responses.publisher();
        held_lock.acquire();
        const holding = held != null;
        held_lock.release();
        if (holding) task.Task.main(.{ .context = null, .function = Self.sendHeld, .task = task.Task{} });
        return publisher;
    }

    /// Whether the app may show notifications, then each change the platform
    /// reports (asked, or changed in the system's settings).
    ///
    /// - Returns: the stream; `error.RuntimeClosed` with no runtime;
    ///   `error.OutOfMemory`.
    pub fn authorizationPublisher() error{ RuntimeClosed, OutOfMemory }!events.CurrentValueSubject(mod.UserNotificationAuthorization).Publisher {
        authorization.send(Self.status());
        return authorization.publisher();
    }

    /// Sends a click to the app; a platform backend calls this from any
    /// thread, once per click.
    ///
    /// - `identifier`: the notification's id; cut to `max_identifier`.
    /// - `action`: the button's id, or `default_action`; cut to `max_identifier`.
    pub fn respond(identifier: []const u8, action: []const u8) void {
        var response: UserNotificationResponse = .{};
        response.identifier_length = @min(identifier.len, max_identifier);
        @memcpy(response.identifier_bytes[0..response.identifier_length], identifier[0..response.identifier_length]);
        response.action_length = @min(action.len, max_identifier);
        @memcpy(response.action_bytes[0..response.action_length], action[0..response.action_length]);
        if (!responses.hasSubscribers()) {
            held_lock.acquire();
            held = response;
            held_lock.release();
            return;
        }
        responses.send(response);
        events.RunLoop.main.wake();
    }

    /// Sends whether the app may notify, as the backend now says, when it
    /// changed; a platform backend calls this from any thread as it learns it.
    pub fn authorizationChanged() void {
        authorization.send(Self.status());
        events.RunLoop.main.wake();
    }
    /// Sends the click held for the first subscriber, on the UI thread
    /// (`responsesPublisher`); kept while no one subscribed yet.
    ///
    /// - `context`: unused.
    fn sendHeld(context: ?*anyopaque) void {
        _ = context;
        if (!responses.hasSubscribers()) return;
        held_lock.acquire();
        const response = held;
        held = null;
        held_lock.release();
        if (response) |click| responses.send(click);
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

/// Records the clicks a test hears.
const Clicks = struct {
    const Self = @This();

    /// The clicks, in order.
    seen: [4]UserNotificationResponse = undefined,
    /// How many arrived.
    count: usize = 0,

    /// Records a click.
    ///
    /// - `self`: the record.
    /// - `response`: the click.
    pub fn call(self: *Self, response: UserNotificationResponse) void {
        self.seen[self.count] = response;
        self.count += 1;
    }
};

test "notifications: clicks are sent in order, each once" {
    const rx = events.Rx.shared();
    try rx.start(std.testing.allocator, std.testing.io);
    defer rx.stop();
    var clicks: Clicks = .{};
    var subscription = try (try UserNotifications.responsesPublisher()).forEach(&clicks);
    defer subscription.release();
    UserNotifications.respond("first", "option:2");
    UserNotifications.respond("second", UserNotifications.default_action);
    try std.testing.expectEqual(@as(usize, 2), clicks.count);
    try std.testing.expectEqualStrings("first", clicks.seen[0].identifier());
    try std.testing.expectEqualStrings("option:2", clicks.seen[0].action());
    try std.testing.expectEqualStrings("second", clicks.seen[1].identifier());
}

test "notifications: a fake backend shows and takes back, and its authorization is sent" {
    const rx = events.Rx.shared();
    try rx.start(std.testing.allocator, std.testing.io);
    defer rx.stop();
    const fake = mod.TestUserNotifications.install();
    defer fake.uninstall();
    const Statuses = struct {
        const Self = @This();

        /// The last status heard.
        last: mod.UserNotificationAuthorization = .unsupported,

        /// Records a status.
        ///
        /// - `self`: the record.
        /// - `status`: the status.
        pub fn call(self: *Self, status: mod.UserNotificationAuthorization) void {
            self.last = status;
        }
    };
    var statuses: Statuses = .{};
    var subscription = try (try UserNotifications.authorizationPublisher()).forEach(&statuses);
    defer subscription.release();
    try std.testing.expectEqual(mod.UserNotificationAuthorization.notDetermined, statuses.last);
    UserNotifications.requestAuthorization();
    UserNotifications.authorizationChanged();
    try std.testing.expectEqual(mod.UserNotificationAuthorization.authorized, statuses.last);
    try std.testing.expect(UserNotifications.post(&.{ .identifier = "id-1", .title = "Flow", .body = "Waiting" }));
    try std.testing.expectEqual(@as(usize, 1), fake.shown);
    try std.testing.expectEqualStrings("Waiting", fake.lastBody());
    UserNotifications.remove("id-1");
    try std.testing.expectEqual(@as(usize, 0), fake.shown);
}

test "user notifications: a click no one heard is sent to the first subscriber at the next pass" {
    const rx = events.Rx.shared();
    try rx.start(std.testing.allocator, std.testing.io);
    defer rx.stop();
    UserNotifications.respond("launch", UserNotifications.default_action);
    var clicks: Clicks = .{};
    var subscription = try (try UserNotifications.responsesPublisher()).forEach(&clicks);
    defer subscription.release();
    try std.testing.expectEqual(@as(usize, 0), clicks.count);
    task.Task.drain();
    try std.testing.expectEqual(@as(usize, 1), clicks.count);
    try std.testing.expectEqualStrings("launch", clicks.seen[0].identifier());
}
