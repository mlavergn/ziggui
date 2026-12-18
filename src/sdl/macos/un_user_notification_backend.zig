//! The macOS notifications for `UserNotifications`: UserNotifications'
//! `UNUserNotificationCenter`, through the Objective-C runtime. A set of
//! buttons is a category (`ziggui.<hash of the buttons>`) every notification
//! with those buttons shares, registered once. A delegate shows banners while the
//! app is in front (macOS hides them otherwise) and hands clicks to
//! `UserNotifications.respond`.
//!
//! The center needs an app bundle with an identifier: run outside one (a test
//! binary, `zig build run` without a bundle) the status is `unsupported` and
//! nothing is shown, rather than the framework raising an exception.

const std = @import("std");
const log = std.log.scoped(.ziggui_un_user_notification_backend);
const mod = @import("module.zig");
const sdl = @import("../module.zig");
const events = @import("events");
const views = @import("views");

/// The macOS notification center.
pub const UnUserNotificationBackend = struct {
    const Self = @This();

    /// The backend `SystemNotificationBackend` installs on macOS.
    pub const backend: views.UserNotificationBackend = .{
        .status = Self.status,
        .request_authorization = Self.requestAuthorization,
        .post = Self.post,
        .remove = Self.remove,
    };

    /// `UNAuthorizationOptionSound | UNAuthorizationOptionAlert`.
    const authorization_options: u64 = 2 | 4;
    /// `UNNotificationPresentationOptionSound | List | Banner`: a banner in front too.
    const presentation_options: u64 = (1 << 1) | (1 << 3) | (1 << 4);
    /// `UNNotificationActionOptionForeground`: a button that brings the app forward.
    const action_foreground: u64 = 1 << 2;
    /// `NSUTF8StringEncoding`.
    const utf8_encoding: u64 = 4;
    /// What a click on the banner itself reports.
    const default_identifier = "com.apple.UNNotificationDefaultActionIdentifier";
    /// What closing a banner reports (only with the category's custom-dismiss option, never set here).
    const dismiss_identifier = "com.apple.UNNotificationDismissActionIdentifier";
    /// A set of buttons' category: this, then the buttons' hash in hex.
    const category_prefix = "ziggui.";
    /// The most sets of buttons kept registered; one more starts the set over
    /// (older notifications' buttons then go), so an app making new buttons
    /// for every notification never grows it without end.
    const max_categories: u64 = 64;
    /// A completion handler taking the settings (`UNNotificationSettings`).
    const SettingsInvoke = fn (*anyopaque, mod.Id) callconv(.c) void;
    /// A completion handler taking whether it was granted and an error.
    const GrantInvoke = fn (*anyopaque, u8, mod.Id) callconv(.c) void;
    /// The presentation completion handler (`UNNotificationPresentationOptions`).
    const PresentInvoke = fn (*anyopaque, u64) callconv(.c) void;
    /// A completion handler taking nothing.
    const DoneInvoke = fn (*anyopaque) callconv(.c) void;

    /// Whether the center can be used here: unknown, yes, or no.
    var usable: ?bool = null;
    /// The authorization as last learnt (`UserNotificationAuthorization`), set from the framework's queue.
    var authorization = std.atomic.Value(u8).init(@backingInt(views.UserNotificationAuthorization.notDetermined));
    /// The delegate, made with the center.
    var delegate: mod.Id = null;
    /// Every set of buttons' category, by category identifier (`NSMutableDictionary`, retained).
    var categories: mod.Id = null;
    /// Whether the settings were asked for once (`status`'s first call);
    /// after that they are asked for again as the app comes to the front.
    var asked: bool = false;

    /// Sets the center's delegate before the app finishes launching (SDL
    /// finishes it in `SDL_Init`), as Apple asks: a click on a notification
    /// that launches the app is handed to the delegate then, and would be
    /// lost were it set later. Nothing, and nothing said, outside an app bundle.
    pub fn prepare() void {
        if (!Self.hasCenter()) return;
        const pool = mod.ObjectiveC.pushPool();
        defer mod.ObjectiveC.popPool(pool);
        _ = Self.notificationCenter();
    }

    /// Reports whether this process can have a notification center: an app
    /// bundle with an identifier, on a macOS that has UserNotifications.
    ///
    /// - Returns: true when it can.
    fn hasCenter() bool {
        const bundle = mod.ObjectiveC.send(mod.Id, mod.ObjectiveC.class("NSBundle"), "mainBundle", .{});
        const identifier = mod.ObjectiveC.send(mod.Id, bundle, "bundleIdentifier", .{});
        return identifier != null and mod.ObjectiveC.class("UNUserNotificationCenter") != null;
    }

    /// The current center, with its delegate set, or null outside an app bundle.
    ///
    /// - Returns: the center.
    fn notificationCenter() mod.Id {
        if (usable == null) {
            usable = Self.hasCenter();
            if (!usable.?) log.info("notifications need an app bundle with an identifier; none are shown", .{});
        }
        if (!usable.?) return null;
        const shared = mod.ObjectiveC.send(mod.Id, mod.ObjectiveC.class("UNUserNotificationCenter"), "currentNotificationCenter", .{});
        if (shared != null and delegate == null) {
            const class = mod.ObjectiveC.defineClass("ZigguiNotificationDelegate", "NSObject", &.{
                .{ .selector = "userNotificationCenter:willPresentNotification:withCompletionHandler:", .implementation = @ptrCast(&Self.willPresent), .types = "v@:@@@?" },
                .{ .selector = "userNotificationCenter:didReceiveNotificationResponse:withCompletionHandler:", .implementation = @ptrCast(&Self.didReceive), .types = "v@:@@@?" },
                .{ .selector = "becameActive:", .implementation = @ptrCast(&Self.becameActive), .types = "v@:@" },
            });
            if (class != null) {
                delegate = mod.ObjectiveC.new("ZigguiNotificationDelegate");
                mod.ObjectiveC.send(void, shared, "setDelegate:", .{delegate});
                // The settings are asked for again as the app comes to the front, never on a timer.
                const notifications = mod.ObjectiveC.send(mod.Id, mod.ObjectiveC.class("NSNotificationCenter"), "defaultCenter", .{});
                mod.ObjectiveC.send(void, notifications, "addObserver:selector:name:object:", .{ delegate, mod.ObjectiveC.selectorNamed("becameActive:"), mod.ObjectiveC.string("NSApplicationDidBecomeActiveNotification"), @as(mod.Id, null) });
            }
        }
        return shared;
    }

    /// Asks the center for its settings; the answer lands in `authorization`.
    ///
    /// - `shared`: the center.
    fn refresh(shared: mod.Id) void {
        // Called from a view's build, outside SDL's event pump and its pool.
        const pool = mod.ObjectiveC.pushPool();
        defer mod.ObjectiveC.popPool(pool);
        var block = mod.ObjectiveCBlock(SettingsInvoke).init(&Self.settingsArrived, null);
        mod.ObjectiveC.send(void, shared, "getNotificationSettingsWithCompletionHandler:", .{@as(*anyopaque, @ptrCast(&block))});
    }

    /// The settings arrived (on the framework's queue): keep their authorization.
    ///
    /// - `block`: the handler; unused.
    /// - `settings`: the `UNNotificationSettings`.
    fn settingsArrived(block: *anyopaque, settings: mod.Id) callconv(.c) void {
        _ = block;
        const raw = mod.ObjectiveC.send(i64, settings, "authorizationStatus", .{});
        const known: views.UserNotificationAuthorization = switch (raw) {
            1 => .denied,
            2, 4 => .authorized,
            3 => .provisional,
            else => .notDetermined,
        };
        const before = authorization.swap(@backingInt(known), .acq_rel);
        if (before != @backingInt(known)) events.RunLoop.main.wake(.notification);
    }

    /// The person answered the prompt: learn the settings again.
    ///
    /// - `block`: the handler; unused.
    /// - `was_granted`: whether it was allowed (Objective-C `BOOL`).
    /// - `failure`: an `NSError`, or nil; unused.
    fn granted(block: *anyopaque, was_granted: u8, failure: mod.Id) callconv(.c) void {
        _ = block;
        _ = failure;
        if (was_granted != 0) authorization.store(@backingInt(views.UserNotificationAuthorization.authorized), .release);
        events.RunLoop.main.wake(.notification);
    }

    /// `-[ZigguiNotificationDelegate userNotificationCenter:willPresentNotification:withCompletionHandler:]`:
    /// a banner even while the app is in front.
    ///
    /// - `receiver`: the delegate; unused.
    /// - `selector`: the message; unused.
    /// - `shared`: the center; unused.
    /// - `notification`: the notification; unused.
    /// - `completion`: the handler taking the presentation options.
    fn willPresent(receiver: mod.Id, selector: mod.Id, shared: mod.Id, notification: mod.Id, completion: *anyopaque) callconv(.c) void {
        _ = receiver;
        _ = selector;
        _ = shared;
        _ = notification;
        mod.ObjectiveCBlock(PresentInvoke).invokerOf(completion)(completion, presentation_options);
    }

    /// `-[ZigguiNotificationDelegate userNotificationCenter:didReceiveNotificationResponse:withCompletionHandler:]`:
    /// a click, handed to `UserNotifications.respond`.
    ///
    /// - `receiver`: the delegate; unused.
    /// - `selector`: the message; unused.
    /// - `shared`: the center; unused.
    /// - `response`: the `UNNotificationResponse`.
    /// - `completion`: the handler, called once the click is recorded.
    fn didReceive(receiver: mod.Id, selector: mod.Id, shared: mod.Id, response: mod.Id, completion: *anyopaque) callconv(.c) void {
        _ = receiver;
        _ = selector;
        _ = shared;
        const action = mod.ObjectiveC.utf8(mod.ObjectiveC.send(mod.Id, response, "actionIdentifier", .{}));
        const notification = mod.ObjectiveC.send(mod.Id, response, "notification", .{});
        const request = mod.ObjectiveC.send(mod.Id, notification, "request", .{});
        const identifier = mod.ObjectiveC.utf8(mod.ObjectiveC.send(mod.Id, request, "identifier", .{}));
        if (!std.mem.eql(u8, action, dismiss_identifier)) {
            views.UserNotifications.respond(identifier, if (std.mem.eql(u8, action, default_identifier)) views.UserNotifications.default_action else action);
            events.RunLoop.main.wake(.notification);
        }
        mod.ObjectiveCBlock(DoneInvoke).invokerOf(completion)(completion);
    }

    /// The category a set of buttons shares: `category_prefix` and a hash of
    /// every button's identifier and title, so the same buttons name the same one.
    ///
    /// - `buffer`: where the name is written.
    /// - `actions`: the buttons, in order.
    /// - Returns: the name, a prefix of `buffer`.
    fn categoryName(buffer: *[category_prefix.len + 16]u8, actions: []const views.UserNotificationAction) []const u8 {
        var hasher = std.hash.Wyhash.init(0);
        for (actions) |action| {
            // Separators keep ("ab", "c") and ("a", "bc") apart.
            hasher.update(action.identifier);
            hasher.update("\x00");
            hasher.update(action.title);
            hasher.update("\x1f");
        }
        @memcpy(buffer[0..category_prefix.len], category_prefix);
        // Sixteen hex digits always fit the sixteen bytes left.
        _ = std.mem.print(buffer[category_prefix.len..], "{x:0>16}", .{hasher.final()}) catch unreachable;
        return buffer;
    }

    /// Registers a set of buttons' category, alongside the others, unless it
    /// is already: the center is handed the whole set only when it grows.
    ///
    /// - `shared`: the center.
    /// - `name`: the category's identifier (`categoryName`).
    /// - `actions`: its buttons.
    fn keepCategory(shared: mod.Id, name: []const u8, actions: []const views.UserNotificationAction) void {
        if (categories == null) categories = mod.ObjectiveC.new("NSMutableDictionary");
        if (categories == null) return;
        if (mod.ObjectiveC.send(mod.Id, categories, "objectForKey:", .{Self.nsString(name)}) != null) return;
        if (mod.ObjectiveC.send(u64, categories, "count", .{}) >= max_categories) {
            log.warn("over {d} sets of notification buttons: starting the set over, so older notifications lose theirs", .{max_categories});
            mod.ObjectiveC.send(void, categories, "removeAllObjects", .{});
        }
        var buttons: [views.UserNotifications.max_actions]mod.Id = undefined;
        var count: usize = 0;
        for (actions[0..@min(actions.len, buttons.len)]) |action| {
            const button = mod.ObjectiveC.send(mod.Id, mod.ObjectiveC.class("UNNotificationAction"), "actionWithIdentifier:title:options:", .{ Self.nsString(action.identifier), Self.nsString(action.title), action_foreground });
            if (button == null) continue;
            buttons[count] = button;
            count += 1;
        }
        const list = mod.ObjectiveC.send(mod.Id, mod.ObjectiveC.class("NSArray"), "arrayWithObjects:count:", .{ @as([*]const mod.Id, &buttons), @as(u64, count) });
        const empty = mod.ObjectiveC.send(mod.Id, mod.ObjectiveC.class("NSArray"), "array", .{});
        const category = mod.ObjectiveC.send(mod.Id, mod.ObjectiveC.class("UNNotificationCategory"), "categoryWithIdentifier:actions:intentIdentifiers:options:", .{ Self.nsString(name), list, empty, @as(u64, 0) });
        if (category == null) return;
        mod.ObjectiveC.send(void, categories, "setObject:forKey:", .{ category, Self.nsString(name) });
        Self.applyCategories(shared);
    }

    /// Hands the center every live category (it replaces the set it had).
    ///
    /// - `shared`: the center.
    fn applyCategories(shared: mod.Id) void {
        const values = mod.ObjectiveC.send(mod.Id, categories, "allValues", .{});
        const set = mod.ObjectiveC.send(mod.Id, mod.ObjectiveC.class("NSSet"), "setWithArray:", .{values});
        mod.ObjectiveC.send(void, shared, "setNotificationCategories:", .{set});
    }

    /// A one-element `NSArray`, autoreleased.
    ///
    /// - `object`: the element.
    /// - Returns: the array.
    fn arrayOf(object: mod.Id) mod.Id {
        return mod.ObjectiveC.send(mod.Id, mod.ObjectiveC.class("NSArray"), "arrayWithObject:", .{object});
    }

    /// An `NSString` of UTF-8 text, autoreleased (no terminator needed):
    /// `initWithBytes:length:encoding:` refuses bytes that are not UTF-8, so
    /// such text has each invalid byte replaced (`DisplayText`) rather than
    /// showing an empty title or body.
    ///
    /// - `text`: the bytes.
    /// - Returns: the string; an empty one only when no copy could be made.
    fn nsString(text: []const u8) mod.Id {
        const cleaned = views.DisplayText.cleanAlloc(std.heap.page_allocator, text) catch |err| {
            log.warn("notification text not cleaned [{t}]", .{err});
            return mod.ObjectiveC.string(views.DisplayText.replacement);
        };
        defer if (cleaned.ptr != text.ptr) std.heap.page_allocator.free(cleaned);
        const allocated = mod.ObjectiveC.send(mod.Id, mod.ObjectiveC.class("NSString"), "alloc", .{});
        const made = mod.ObjectiveC.send(mod.Id, allocated, "initWithBytes:length:encoding:", .{ @as([*]const u8, cleaned.ptr), @as(u64, cleaned.len), utf8_encoding });
        if (made == null) return mod.ObjectiveC.string("");
        mod.ObjectiveC.autorelease(made);
        return made;
    }

    /// `UserNotificationBackend.status`: as last learnt, asked for at the
    /// first call and again each time the app becomes active
    /// (`becameActive`), the only time a change made in System Settings can
    /// have come; a change found signals the loop (`.notification`). Each
    /// ask is a round trip to the notification service, so never per frame.
    ///
    /// - Returns: the authorization.
    fn status() views.UserNotificationAuthorization {
        const center = Self.notificationCenter() orelse return .unsupported;
        if (!asked) {
            asked = true;
            Self.refresh(center);
        }
        return @fromBackingInt(@intCast(authorization.load(.acquire)));
    }

    /// `-[ZigguiNotificationDelegate becameActive:]`: the app came to the
    /// front (`NSApplicationDidBecomeActiveNotification`), perhaps from System
    /// Settings: asks for the settings again.
    ///
    /// - `receiver`: the delegate; unused.
    /// - `selector`: the selector; unused.
    /// - `notification`: the `NSNotification`; unused.
    fn becameActive(receiver: mod.Id, selector: mod.Id, notification: mod.Id) callconv(.c) void {
        _ = receiver;
        _ = selector;
        _ = notification;
        if (!asked) return;
        const center = Self.notificationCenter() orelse return;
        Self.refresh(center);
    }

    /// `UserNotificationBackend.request_authorization`: the system's prompt, once.
    fn requestAuthorization() void {
        // Called from the app's own code, outside SDL's event pump and its pool.
        const pool = mod.ObjectiveC.pushPool();
        defer mod.ObjectiveC.popPool(pool);
        const center = Self.notificationCenter() orelse return;
        var block = mod.ObjectiveCBlock(GrantInvoke).init(&Self.granted, null);
        mod.ObjectiveC.send(void, center, "requestAuthorizationWithOptions:completionHandler:", .{ authorization_options, @as(*anyopaque, @ptrCast(&block)) });
    }

    /// `UserNotificationBackend.post`: a request in its buttons' category.
    ///
    /// - `notification`: the notification.
    /// - Returns: false when the center is not usable here.
    fn post(notification: *const views.UserNotification) bool {
        const center = Self.notificationCenter() orelse return false;
        const pool = mod.ObjectiveC.pushPool();
        defer mod.ObjectiveC.popPool(pool);
        const content = mod.ObjectiveC.new("UNMutableNotificationContent");
        if (content == null) return false;
        defer mod.ObjectiveC.release(content);
        mod.ObjectiveC.send(void, content, "setTitle:", .{Self.nsString(notification.title)});
        mod.ObjectiveC.send(void, content, "setBody:", .{Self.nsString(notification.body)});
        mod.ObjectiveC.send(void, content, "setSound:", .{mod.ObjectiveC.send(mod.Id, mod.ObjectiveC.class("UNNotificationSound"), "defaultSound", .{})});
        if (notification.actions.len > 0) {
            var category_buffer: [category_prefix.len + 16]u8 = undefined;
            const category_name = Self.categoryName(&category_buffer, notification.actions);
            Self.keepCategory(center, category_name, notification.actions);
            mod.ObjectiveC.send(void, content, "setCategoryIdentifier:", .{Self.nsString(category_name)});
        }
        const request = mod.ObjectiveC.send(mod.Id, mod.ObjectiveC.class("UNNotificationRequest"), "requestWithIdentifier:content:trigger:", .{ Self.nsString(notification.identifier), content, @as(mod.Id, null) });
        if (request == null) return false;
        mod.ObjectiveC.send(void, center, "addNotificationRequest:withCompletionHandler:", .{ request, @as(?*anyopaque, null) });
        return true;
    }

    /// `UserNotificationBackend.remove`: shown or pending. Its buttons'
    /// category stays, as others may share it.
    ///
    /// - `identifier`: the notification's id.
    fn remove(identifier: []const u8) void {
        const center = Self.notificationCenter() orelse return;
        const pool = mod.ObjectiveC.pushPool();
        defer mod.ObjectiveC.popPool(pool);
        const identifiers = Self.arrayOf(Self.nsString(identifier));
        mod.ObjectiveC.send(void, center, "removeDeliveredNotificationsWithIdentifiers:", .{identifiers});
        mod.ObjectiveC.send(void, center, "removePendingNotificationRequestsWithIdentifiers:", .{identifiers});
    }
};

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
}

test "notification text that is not UTF-8 keeps its valid part, its bad bytes replaced" {
    if (comptime sdl.os_tag != .macos) return error.SkipZigTest;
    const pool = mod.ObjectiveC.pushPool();
    defer mod.ObjectiveC.popPool(pool);
    try std.testing.expectEqualStrings("Build done", mod.ObjectiveC.utf8(UnUserNotificationBackend.nsString("Build done")));
    try std.testing.expectEqualStrings("caf\u{FFFD} ok", mod.ObjectiveC.utf8(UnUserNotificationBackend.nsString("caf\xe9 ok")));
}

test "outside an app bundle the center is unsupported, and nothing is shown" {
    if (comptime sdl.os_tag != .macos) return error.SkipZigTest;
    // A test binary has no bundle identifier.
    try std.testing.expectEqual(views.UserNotificationAuthorization.unsupported, UnUserNotificationBackend.backend.status());
    try std.testing.expect(!UnUserNotificationBackend.backend.post(&.{ .identifier = "x", .title = "t", .body = "b" }));
}

test "a set of buttons names one category, whichever notification carries it" {
    var first: [UnUserNotificationBackend.category_prefix.len + 16]u8 = undefined;
    var second: [UnUserNotificationBackend.category_prefix.len + 16]u8 = undefined;
    const buttons = [_]views.UserNotificationAction{ .{ .identifier = "open", .title = "Open" }, .{ .identifier = "later", .title = "Later" } };
    const name = UnUserNotificationBackend.categoryName(&first, &buttons);
    try std.testing.expect(std.mem.startsWith(u8, name, UnUserNotificationBackend.category_prefix));
    try std.testing.expectEqualStrings(name, UnUserNotificationBackend.categoryName(&second, &buttons));
    // Another title, or the same text split otherwise, is another category.
    const retitled = [_]views.UserNotificationAction{ .{ .identifier = "open", .title = "Show" }, .{ .identifier = "later", .title = "Later" } };
    try std.testing.expect(!std.mem.eql(u8, name, UnUserNotificationBackend.categoryName(&second, &retitled)));
    const split = [_]views.UserNotificationAction{.{ .identifier = "ab", .title = "c" }};
    const moved = [_]views.UserNotificationAction{.{ .identifier = "a", .title = "bc" }};
    try std.testing.expect(!std.mem.eql(u8, UnUserNotificationBackend.categoryName(&first, &split), UnUserNotificationBackend.categoryName(&second, &moved)));
}
