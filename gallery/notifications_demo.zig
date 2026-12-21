//! The Windows section's notifications card: whether the app may show the
//! system's notifications (`UserNotifications.status`), a button that asks
//! (the system's prompt, once), one that posts a notification with two
//! buttons and one that takes it back, and the last click on a banner or a
//! button. Clicks are taken every frame from `Gallery.body` (`update`),
//! whatever section shows. Headless there is no backend, so the card says
//! notifications are not available; on macOS they show only from the app
//! bundle (`make app`).

const std = @import("std");
const log = std.log.scoped(.ziggui_gallery_notifications_demo);
const gallery = @import("module.zig");
const ziggui = @import("ziggui");

/// The sample notification's id: posting again replaces it.
const sample_identifier = "gallery.sample";

/// The sample notification's buttons (Windows' balloons show none).
const sample_actions = [_]ziggui.UserNotificationAction{
    .{ .identifier = "open", .title = "Open" },
    .{ .identifier = "later", .title = "Remind Me Later" },
};

/// The notifications card's state: whether its notification shows and the
/// last click.
pub const NotificationsDemo = struct {
    const Self = @This();

    /// How many notifications the card posted, for their bodies.
    posted: u32 = 0,
    /// Whether the card's notification may still show (posted, not taken back or clicked).
    showing: bool = false,
    /// Whether the last post was refused.
    refused: bool = false,
    /// The last click, until another.
    last_response: ?ziggui.UserNotificationResponse = null,

    /// Hears the clicks that come back: call it every frame, whatever
    /// section shows, as the frame keeps its `.onReceive` subscription only
    /// while each frame asks for it.
    ///
    /// - `self`: the demo.
    pub fn update(self: *Self) void {
        _ = ziggui.Empty().onReceive(ziggui.UserNotifications.responsesPublisher(), .{ .context = @as(?*anyopaque, self), .function = Self.receive });
    }

    /// The card.
    ///
    /// - `self`: the demo.
    /// - `theme`: the theme this frame draws with.
    /// - Returns: the card's view.
    pub fn card(self: *Self, theme: ziggui.Theme) ziggui.View {
        const tokens = ziggui.BuildScope.shared().tokens();
        const authorization = ziggui.UserNotifications.status();
        const clicked = if (self.last_response) |response|
            ziggui.BuildScope.shared().print("Last click: {s} on {s}.", .{ Self.actionTitle(response.action()), response.identifier() })
        else if (self.refused)
            "The system did not take the notification."
        else
            "No click yet.";
        const content = ziggui.VStack(.{
            ziggui.HStack(.{
                ziggui.Icon(.bell, 22, if (authorization.isAuthorized()) tokens.accent else tokens.secondary_label),
                ziggui.WrappedText(Self.statusText(authorization)).frameMaxWidth().frameAlign(.leading),
            }).spacing(10).frameMaxWidth(),
            ziggui.HStack(.{
                ziggui.Button("Ask to Allow", ziggui.Callback.init(Self, self, Self.ask)).disabled(authorization != .notDetermined).help("Show the system's prompt"),
                ziggui.ButtonRoled("Post Notification", .prominent, ziggui.Callback.init(Self, self, Self.post)).disabled(!authorization.isAuthorized()).help("Show a notification with two buttons"),
                ziggui.Button("Take Back", ziggui.Callback.init(Self, self, Self.takeBack)).disabled(!self.showing).help("Remove the notification, shown or pending"),
            }).spacing(8),
            ziggui.Text(clicked).font(.callout).foregroundStyle(tokens.secondary_label),
        }).spacing(12).alignment(.leading).frameMaxWidth();
        return gallery.Card.view(theme, "System notifications", "ziggui.UserNotifications · ziggui.UserNotification · ziggui.UserNotificationAction · ziggui.UserNotificationResponse", content);
    }

    /// A click that came back, on the UI thread.
    ///
    /// - `context`: the demo.
    /// - `response`: the click.
    fn receive(context: ?*anyopaque, response: ziggui.UserNotificationResponse) void {
        const self: *Self = @ptrCast(@alignCast(context.?));
        self.last_response = response;
        if (std.mem.eql(u8, response.identifier(), sample_identifier)) self.showing = false;
    }

    /// The Ask to Allow button: the system's prompt.
    ///
    /// - `self`: the demo.
    fn ask(self: *Self) void {
        _ = self;
        ziggui.UserNotifications.requestAuthorization();
    }

    /// The Post Notification button: the sample, replacing one still shown.
    ///
    /// - `self`: the demo.
    fn post(self: *Self) void {
        self.posted += 1;
        // Holds the body with any `u32`; `post` copies it.
        var body_buffer: [64]u8 = undefined;
        const body = std.mem.print(&body_buffer, "Build {d} finished: every test passed.", .{self.posted}) catch unreachable;
        const notification: ziggui.UserNotification = .{
            .identifier = sample_identifier,
            .title = gallery.product_name,
            .body = body,
            .actions = &sample_actions,
        };
        self.refused = !ziggui.UserNotifications.post(&notification);
        self.showing = !self.refused;
    }

    /// The Take Back button: removes the sample.
    ///
    /// - `self`: the demo.
    fn takeBack(self: *Self) void {
        ziggui.UserNotifications.remove(sample_identifier);
        self.showing = false;
    }

    /// What the card says of the authorization.
    ///
    /// - `authorization`: the authorization.
    /// - Returns: the sentence.
    fn statusText(authorization: ziggui.UserNotificationAuthorization) []const u8 {
        return switch (authorization) {
            .notDetermined => "Not asked yet: Ask to Allow shows the system's prompt.",
            .denied => "Refused: notifications are turned on for the app in the system's settings.",
            .authorized => "Allowed: a posted notification shows as a banner.",
            .provisional => "Allowed quietly: notifications go to the notification list.",
            .unsupported => "Not available here: headless, outside an app bundle on macOS, or with no notification service.",
        };
    }

    /// The name of a clicked action.
    ///
    /// - `action`: the action's id, or `UserNotifications.default_action`.
    /// - Returns: the button's title, or "the banner".
    fn actionTitle(action: []const u8) []const u8 {
        if (std.mem.eql(u8, action, ziggui.UserNotifications.default_action)) return "the banner";
        for (sample_actions) |sample| {
            if (std.mem.eql(u8, action, sample.identifier)) return sample.title;
        }
        return action;
    }
};

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    // Nothing here does I/O to trace.
    _ = log;
}

test "notifications demo: asks, posts with buttons, hears a click, takes back" {
    const rx = ziggui.Rx.shared();
    try rx.start(std.testing.allocator, std.testing.io);
    defer rx.stop();
    defer ziggui.ReceiveTable.shared().clear();
    const fake = ziggui.TestUserNotifications.install();
    defer fake.uninstall();
    const window = try ziggui.TestWindow.create(std.testing.allocator);
    defer window.destroy();
    var demo: NotificationsDemo = .{};

    // Not allowed yet: the post is refused.
    demo.post();
    try std.testing.expect(demo.refused and !demo.showing);
    demo.ask();
    try std.testing.expectEqual(ziggui.UserNotificationAuthorization.authorized, ziggui.UserNotifications.status());

    demo.post();
    try std.testing.expect(demo.showing and !demo.refused);
    try std.testing.expectEqual(sample_actions.len, fake.last_actions);
    try std.testing.expectEqualStrings("Build 2 finished: every test passed.", fake.lastBody());

    // A frame listens; a click on a button is heard as it is sent.
    window.begin(ziggui.MacosTheme.light);
    demo.update();
    window.end();
    ziggui.UserNotifications.respond(sample_identifier, "later");
    try std.testing.expect(!demo.showing);
    try std.testing.expectEqualStrings("Remind Me Later", NotificationsDemo.actionTitle(demo.last_response.?.action()));
    try std.testing.expectEqualStrings("the banner", NotificationsDemo.actionTitle(ziggui.UserNotifications.default_action));

    const shown_before = fake.shown;
    demo.post();
    try std.testing.expect(demo.showing);
    demo.takeBack();
    try std.testing.expect(!demo.showing);
    try std.testing.expectEqual(shown_before, fake.shown);
}
