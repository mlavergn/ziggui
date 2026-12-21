//! The platform's notification banners, as function pointers: the SDL runtime
//! installs its own as its loop starts (UserNotifications on macOS, the
//! freedesktop notification service on Linux, the notification area's
//! balloons on Windows), so `UserNotifications` stays free of platform code
//! and an app's headless tests can name it, and tests install
//! `TestUserNotifications`.

const std = @import("std");
const log = std.log.scoped(.ziggui_user_notification_backend);

/// Whether the app may show notifications.
pub const UserNotificationAuthorization = enum {
    const Self = @This();

    /// Not asked yet.
    notDetermined,
    /// The person refused.
    denied,
    /// Allowed.
    authorized,
    /// Allowed, delivered quietly.
    provisional,
    /// The system has no notifications to show (headless, or no notification service).
    unsupported,

    /// Whether banners may be shown.
    ///
    /// - `self`: the authorization.
    /// - Returns: true when authorized or provisional.
    pub fn isAuthorized(self: *const Self) bool {
        return self.* == .authorized or self.* == .provisional;
    }
};

/// One button on a notification.
pub const UserNotificationAction = struct {
    const Self = @This();

    /// What `UserNotifications.responsesPublisher` sends when it is clicked.
    identifier: []const u8,
    /// The button's label.
    title: []const u8,
};

/// A notification to show.
pub const UserNotification = struct {
    const Self = @This();

    /// The notification's own id: showing another under it replaces it, and
    /// `UserNotifications.remove` takes it back by it. ASCII, at most 64 bytes.
    identifier: []const u8,
    /// The title.
    title: []const u8,
    /// The body.
    body: []const u8,
    /// Its buttons, at most `UserNotifications.max_actions` (Windows' balloons show none).
    actions: []const UserNotificationAction = &.{},
};

/// One platform's notifications. Every pointer runs on the UI thread and
/// returns without waiting on the system: a click comes back later, through
/// `UserNotifications.respond`, from whatever thread the platform calls on.
pub const UserNotificationBackend = struct {
    const Self = @This();

    /// The authorization as last learnt; asking the system again may update it later.
    ///
    /// - Returns: the authorization.
    status: *const fn () UserNotificationAuthorization,
    /// Asks the person to allow notifications (the system's prompt, once).
    request_authorization: *const fn () void,
    /// Shows a notification, replacing one under the same identifier.
    ///
    /// - `notification`: the notification; copied, so it need not outlive the call.
    /// - Returns: false when it could not be handed to the system.
    post: *const fn (notification: *const UserNotification) bool,
    /// Takes a notification back, shown or still pending; nothing when there is none.
    ///
    /// - `identifier`: the notification's id.
    remove: *const fn (identifier: []const u8) void,
};

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    // Nothing here does I/O to trace.
    _ = log;
}

test "only authorized and provisional show banners" {
    try std.testing.expect(UserNotificationAuthorization.authorized.isAuthorized());
    try std.testing.expect(UserNotificationAuthorization.provisional.isAuthorized());
    try std.testing.expect(!UserNotificationAuthorization.denied.isAuthorized());
    try std.testing.expect(!UserNotificationAuthorization.unsupported.isAuthorized());
}
