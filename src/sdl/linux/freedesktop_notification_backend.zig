//! The Linux notifications for `UserNotifications`: the freedesktop
//! notification service (`org.freedesktop.Notifications`) over D-Bus, each
//! button an action of the notification, and `ActionInvoked` handed to
//! `UserNotifications.respond`.
//!
//! libdbus is loaded at run time (`Libdbus`, shared with `StatusNotifier`),
//! so the build needs no D-Bus headers and a system without it reports
//! `unsupported`.
//! Everything runs on the UI thread, which never waits on the bus: the
//! connection is a source of the `DescriptorWatcher`, which wakes the loop
//! when the bus has something, `Notify` is sent with its reply (the
//! service's id) taken as it comes (a pending call), and only signals from
//! the service's own unique name, as its replies carry it, are believed:
//! any client may send a signal by the service's name.

const std = @import("std");
const log = std.log.scoped(.ziggui_freedesktop_notification_backend);
const mod = @import("module.zig");
const events = @import("events");
const views = @import("views");

/// A notification to show, its text copied NUL-terminated and valid UTF-8,
/// as libdbus takes it.
const Request = struct {
    const Self = @This();

    /// The notification's id, NUL-terminated.
    identifier: [views.UserNotifications.max_identifier + 1]u8 = @splat(0),
    /// Its title, NUL-terminated.
    title: [256]u8 = @splat(0),
    /// Its body, NUL-terminated.
    body: [1024]u8 = @splat(0),
    /// Its buttons' ids, each NUL-terminated.
    action_identifiers: [views.UserNotifications.max_actions][views.UserNotifications.max_identifier + 1]u8 = @splat(@splat(0)),
    /// Its buttons' labels, each NUL-terminated.
    action_titles: [views.UserNotifications.max_actions][96]u8 = @splat(@splat(0)),
    /// How many buttons.
    action_count: usize = 0,
};

/// Whose `Notify` reply a pending call waits for: libdbus holds it until the
/// reply comes (or the call ends) and frees it through `forgetAwaited`.
const AwaitedReply = struct {
    const Self = @This();

    /// The notification's own id, NUL-terminated.
    identifier: [views.UserNotifications.max_identifier + 1]u8 = @splat(0),
};

/// A notification shown, or sent and awaiting its id: the id the service
/// handed out (0 until its reply comes) and its own.
const Shown = struct {
    const Self = @This();

    /// Whether the slot holds a notification.
    used: bool = false,
    /// The service's id; 0 until `Notify`'s reply comes.
    server_id: u32 = 0,
    /// The notification's own id, NUL-terminated.
    identifier: [views.UserNotifications.max_identifier + 1]u8 = @splat(0),
};

/// The freedesktop notification service.
pub const FreedesktopNotificationBackend = struct {
    const Self = @This();

    /// The backend `SystemNotificationBackend` installs on Linux.
    pub const backend: views.UserNotificationBackend = .{
        .status = Self.status,
        .request_authorization = Self.requestAuthorization,
        .post = Self.post,
        .remove = Self.remove,
    };

    /// The service.
    const service = "org.freedesktop.Notifications";
    /// Its object.
    const service_path = "/org/freedesktop/Notifications";
    /// How long `Notify`'s reply may take, in milliseconds.
    const reply_timeout_ms: c_int = 2000;
    /// `DBUS_MESSAGE_TYPE_METHOD_RETURN`.
    const message_type_method_return: c_int = 2;
    /// The most notifications followed at once.
    const max_shown: usize = 32;
    /// The longest unique bus name kept (`:1.42`, as the bus hands them out).
    const max_bus_name: usize = 64;

    /// The running executable's name (glibc's), which desktops match to its entry.
    extern "c" var program_invocation_short_name: [*:0]const u8;

    /// Whether the bus was reached: unknown, yes, or no.
    var started: ?bool = null;
    /// libdbus's entry points (`Libdbus.load`), once `start` loaded them.
    var api: *const mod.LibdbusApi = undefined;
    /// The connection on the `DescriptorWatcher`.
    var source: mod.DbusSource = .{ .name = "notifications" };
    /// The notifications shown.
    var shown: [max_shown]Shown = @splat(.{});
    /// The service's unique bus name, from its last reply, NUL-terminated:
    /// only its signals are believed.
    var service_owner: [max_bus_name + 1]u8 = @splat(0);

    /// `UserNotificationBackend.status`: allowed whenever the bus is there
    /// (the service asks nobody's permission); unsupported without one, and
    /// once the bus went away (`DbusSource` let the connection go), when a
    /// post could no longer be shown.
    ///
    /// - Returns: the authorization.
    fn status() views.UserNotificationAuthorization {
        return if (Self.start() and source.connection != null) .authorized else .unsupported;
    }

    /// `UserNotificationBackend.request_authorization`: connects; there is nothing to ask.
    fn requestAuthorization() void {
        _ = Self.start();
    }

    /// `UserNotificationBackend.post`: sends `Notify`, its reply taken as it comes.
    ///
    /// - `notification`: the notification; copied.
    /// - Returns: false without a bus, or when the call could not be sent.
    fn post(notification: *const views.UserNotification) bool {
        if (!Self.start()) return false;
        var request: Request = .{};
        Self.copyTerminated(&request.identifier, notification.identifier);
        Self.copyTerminated(&request.title, notification.title);
        Self.copyTerminated(&request.body, notification.body);
        for (notification.actions[0..@min(notification.actions.len, views.UserNotifications.max_actions)], 0..) |action, index| {
            Self.copyTerminated(&request.action_identifiers[index], action.identifier);
            Self.copyTerminated(&request.action_titles[index], action.title);
            request.action_count = index + 1;
        }
        return Self.notify(&request);
    }

    /// `UserNotificationBackend.remove`: sends `CloseNotification`.
    ///
    /// - `identifier`: the notification's id.
    fn remove(identifier: []const u8) void {
        if (started != true) return;
        var terminated: [views.UserNotifications.max_identifier + 1]u8 = @splat(0);
        Self.copyTerminated(&terminated, identifier);
        Self.close(std.mem.sliceTo(&terminated, 0));
    }

    /// Loads libdbus and connects to the session bus once, then has the
    /// `DescriptorWatcher` watch the connection.
    ///
    /// - Returns: true when the bus is there.
    fn start() bool {
        if (started) |known| return known;
        started = false;
        api = mod.Libdbus.load() orelse return false;
        var dbus_error: mod.DbusError = .{};
        api.dbus_error_init(&dbus_error);
        defer api.dbus_error_free(&dbus_error);
        const opened = api.dbus_bus_get_private(mod.Dbus.bus_session, &dbus_error) orelse {
            log.info("notifications unavailable: no session bus", .{});
            return false;
        };
        api.dbus_connection_set_exit_on_disconnect(opened, 0);
        var bus_fd: c_int = -1;
        if (api.dbus_connection_get_unix_fd(opened, &bus_fd) == 0) {
            log.info("notifications unavailable: the session bus has no socket to wait on", .{});
            return Self.abandon(opened);
        }
        // Only the notification service's own signals: any client on the bus could send one by that name.
        api.dbus_bus_add_match(opened, "type='signal',sender='" ++ service ++ "',interface='" ++ service ++ "',member='ActionInvoked'", null);
        api.dbus_bus_add_match(opened, "type='signal',sender='" ++ service ++ "',interface='" ++ service ++ "',member='NotificationClosed'", null);
        _ = api.dbus_connection_add_filter(opened, Self.signalArrived, null, null);
        source.watch(api, opened, bus_fd);
        started = true;
        return true;
    }

    /// Lets go of what `start` made before it gave up: the private
    /// connection, closed, then released, as libdbus asks of one.
    ///
    /// - `opened`: the connection.
    /// - Returns: false, for `start` to return.
    fn abandon(opened: *mod.DbusConnection) bool {
        api.dbus_connection_close(opened);
        api.dbus_connection_unref(opened);
        return false;
    }

    /// Sends `Notify`, replacing the notification shown under the same id;
    /// its slot is taken now, so a second post before the first reply finds
    /// it, and the service's id is kept as the reply comes (`notifyReplied`).
    ///
    /// - `request`: what to show.
    /// - Returns: false when the call could not be made or sent.
    fn notify(request: *const Request) bool {
        const connection = source.connection orelse return false;
        const identifier = std.mem.sliceTo(&request.identifier, 0);
        const slot = Self.slotOf(identifier) orelse Self.freeSlot();
        const claimed = !slot.used;
        if (claimed) {
            slot.* = .{ .used = true };
            Self.copyTerminated(&slot.identifier, identifier);
        }
        // A slot claimed for a call that never went out is let go.
        var sent = false;
        defer if (claimed and !sent) {
            slot.* = .{};
        };
        const message = api.dbus_message_new_method_call(service, service_path, service, "Notify") orelse return false;
        defer api.dbus_message_unref(message);
        var arguments: mod.DbusMessageIter = .{};
        api.dbus_message_iter_init_append(message, &arguments);
        // The executable's name, from outside too: as valid UTF-8 as the rest.
        var name_buffer: [256]u8 = undefined;
        Self.copyTerminated(&name_buffer, std.mem.span(program_invocation_short_name));
        const app_name: [*:0]const u8 = @ptrCast(&name_buffer);
        const replaces: u32 = slot.server_id;
        const icon: [*:0]const u8 = "";
        const title: [*:0]const u8 = @ptrCast(&request.title);
        const body: [*:0]const u8 = @ptrCast(&request.body);
        const timeout: i32 = -1;
        _ = api.dbus_message_iter_append_basic(&arguments, mod.Dbus.type_string, @ptrCast(&app_name));
        _ = api.dbus_message_iter_append_basic(&arguments, mod.Dbus.type_uint32, @ptrCast(&replaces));
        _ = api.dbus_message_iter_append_basic(&arguments, mod.Dbus.type_string, @ptrCast(&icon));
        _ = api.dbus_message_iter_append_basic(&arguments, mod.Dbus.type_string, @ptrCast(&title));
        _ = api.dbus_message_iter_append_basic(&arguments, mod.Dbus.type_string, @ptrCast(&body));
        // Actions: id then label, pair by pair; "default" is a click on the banner.
        var actions: mod.DbusMessageIter = .{};
        _ = api.dbus_message_iter_open_container(&arguments, mod.Dbus.type_array, "s", &actions);
        const default_key: [*:0]const u8 = "default";
        const default_label: [*:0]const u8 = "Open";
        _ = api.dbus_message_iter_append_basic(&actions, mod.Dbus.type_string, @ptrCast(&default_key));
        _ = api.dbus_message_iter_append_basic(&actions, mod.Dbus.type_string, @ptrCast(&default_label));
        for (0..request.action_count) |index| {
            const key: [*:0]const u8 = @ptrCast(&request.action_identifiers[index]);
            const label: [*:0]const u8 = @ptrCast(&request.action_titles[index]);
            _ = api.dbus_message_iter_append_basic(&actions, mod.Dbus.type_string, @ptrCast(&key));
            _ = api.dbus_message_iter_append_basic(&actions, mod.Dbus.type_string, @ptrCast(&label));
        }
        _ = api.dbus_message_iter_close_container(&arguments, &actions);
        // Hints: the desktop entry, so the desktop shows the app's name and icon.
        var hints: mod.DbusMessageIter = .{};
        _ = api.dbus_message_iter_open_container(&arguments, mod.Dbus.type_array, "{sv}", &hints);
        var entry: mod.DbusMessageIter = .{};
        _ = api.dbus_message_iter_open_container(&hints, mod.Dbus.type_dict_entry, null, &entry);
        const hint_key: [*:0]const u8 = "desktop-entry";
        _ = api.dbus_message_iter_append_basic(&entry, mod.Dbus.type_string, @ptrCast(&hint_key));
        var value: mod.DbusMessageIter = .{};
        _ = api.dbus_message_iter_open_container(&entry, mod.Dbus.type_variant, "s", &value);
        _ = api.dbus_message_iter_append_basic(&value, mod.Dbus.type_string, @ptrCast(&app_name));
        _ = api.dbus_message_iter_close_container(&entry, &value);
        _ = api.dbus_message_iter_close_container(&hints, &entry);
        _ = api.dbus_message_iter_close_container(&arguments, &hints);
        _ = api.dbus_message_iter_append_basic(&arguments, mod.Dbus.type_int32, @ptrCast(&timeout));

        // The reply comes while the loop runs: whose it is travels with it.
        const awaited = std.heap.c_allocator.create(AwaitedReply) catch |err| {
            log.warn("a notification was not shown: {s}", .{@errorName(err)});
            return false;
        };
        awaited.* = .{};
        Self.copyTerminated(&awaited.identifier, identifier);
        var pending: ?*anyopaque = null;
        if (api.dbus_connection_send_with_reply(connection, message, &pending, reply_timeout_ms) == 0 or pending == null) {
            log.info("a notification was not shown: the call was not sent", .{});
            std.heap.c_allocator.destroy(awaited);
            return false;
        }
        defer api.dbus_pending_call_unref(pending.?);
        if (api.dbus_pending_call_set_notify(pending.?, Self.notifyReplied, awaited, Self.forgetAwaited) == 0) {
            std.heap.c_allocator.destroy(awaited);
            return false;
        }
        sent = true;
        return true;
    }

    /// `Notify`'s reply came (as the loop dispatched the connection): keeps
    /// the service's id for the notification, and the service's unique name.
    ///
    /// - `pending`: the pending call.
    /// - `context`: the `AwaitedReply`.
    fn notifyReplied(pending: *anyopaque, context: ?*anyopaque) callconv(.c) void {
        const awaited: *AwaitedReply = @ptrCast(@alignCast(context.?));
        const reply = api.dbus_pending_call_steal_reply(pending) orelse return;
        defer api.dbus_message_unref(reply);
        if (api.dbus_message_get_type(reply) != message_type_method_return) return log.info("a notification was not shown: the service refused it", .{});
        // The service answers from its unique name: the one its signals carry.
        if (api.dbus_message_get_sender(reply)) |owner| Self.copyTerminated(&service_owner, std.mem.span(owner));
        var results: mod.DbusMessageIter = .{};
        if (api.dbus_message_iter_init(reply, &results) == 0 or api.dbus_message_iter_get_arg_type(&results) != mod.Dbus.type_uint32) return;
        var server_id: u32 = 0;
        api.dbus_message_iter_get_basic(&results, @ptrCast(&server_id));
        // Taken back while the call was out: its banner goes too.
        const slot = Self.slotOf(std.mem.sliceTo(&awaited.identifier, 0)) orelse return Self.sendClose(server_id);
        // Posted again before an earlier reply: the earlier banner was not replaced.
        if (slot.server_id != 0 and slot.server_id != server_id) Self.sendClose(slot.server_id);
        slot.server_id = server_id;
    }

    /// Frees an `AwaitedReply` once libdbus is done with its pending call.
    ///
    /// - `context`: the `AwaitedReply`.
    fn forgetAwaited(context: ?*anyopaque) callconv(.c) void {
        const awaited: *AwaitedReply = @ptrCast(@alignCast(context.?));
        std.heap.c_allocator.destroy(awaited);
    }

    /// Takes back a notification shown or awaiting its id, and forgets it;
    /// one still awaiting is closed as its reply comes.
    ///
    /// - `identifier`: the notification's id.
    fn close(identifier: []const u8) void {
        const slot = Self.slotOf(identifier) orelse return;
        if (slot.server_id != 0) Self.sendClose(slot.server_id);
        slot.* = .{};
    }

    /// Sends `CloseNotification` for the service's id.
    ///
    /// - `server_id`: the id the service handed out.
    fn sendClose(server_id: u32) void {
        const connection = source.connection orelse return;
        const message = api.dbus_message_new_method_call(service, service_path, service, "CloseNotification") orelse return;
        defer api.dbus_message_unref(message);
        var arguments: mod.DbusMessageIter = .{};
        api.dbus_message_iter_init_append(message, &arguments);
        _ = api.dbus_message_iter_append_basic(&arguments, mod.Dbus.type_uint32, @ptrCast(&server_id));
        _ = api.dbus_connection_send(connection, message, null);
    }

    /// The service's signals: a click (`ActionInvoked`) goes to the app; a closed notification is forgotten.
    ///
    /// - `connection`: the connection; unused.
    /// - `message`: the message.
    /// - `context`: unused.
    /// - Returns: whether it was one of ours.
    fn signalArrived(connection: *mod.DbusConnection, message: *mod.DbusMessage, context: ?*anyopaque) callconv(.c) mod.DbusHandlerResult {
        _ = connection;
        _ = context;
        const invoked = api.dbus_message_is_signal(message, service, "ActionInvoked") != 0;
        const closed = api.dbus_message_is_signal(message, service, "NotificationClosed") != 0;
        if (!invoked and !closed) return .notYetHandled;
        // Only the service's own: any client may send a signal by its name straight to this connection.
        const sender = api.dbus_message_get_sender(message) orelse return .handled;
        if (service_owner[0] == 0 or !std.mem.eql(u8, std.mem.span(sender), std.mem.sliceTo(&service_owner, 0))) return .handled;
        var arguments: mod.DbusMessageIter = .{};
        if (api.dbus_message_iter_init(message, &arguments) == 0 or api.dbus_message_iter_get_arg_type(&arguments) != mod.Dbus.type_uint32) return .handled;
        var server_id: u32 = 0;
        api.dbus_message_iter_get_basic(&arguments, @ptrCast(&server_id));
        const slot = for (&shown) |*candidate| {
            if (candidate.used and candidate.server_id != 0 and candidate.server_id == server_id) break candidate;
        } else return .handled;
        if (closed) {
            slot.* = .{};
            return .handled;
        }
        if (api.dbus_message_iter_next(&arguments) == 0 or api.dbus_message_iter_get_arg_type(&arguments) != mod.Dbus.type_string) return .handled;
        var key: [*:0]const u8 = "";
        api.dbus_message_iter_get_basic(&arguments, @ptrCast(&key));
        const action = std.mem.span(key);
        views.UserNotifications.respond(std.mem.sliceTo(&slot.identifier, 0), if (std.mem.eql(u8, action, "default")) views.UserNotifications.default_action else action);
        events.LoopSignal.shared().post(.notification);
        return .handled;
    }

    /// The slot of a notification shown, or awaiting its id, under an id.
    ///
    /// - `identifier`: the notification's id.
    /// - Returns: the slot, or null.
    fn slotOf(identifier: []const u8) ?*Shown {
        for (&shown) |*slot| {
            if (slot.used and std.mem.eql(u8, std.mem.sliceTo(&slot.identifier, 0), identifier)) return slot;
        }
        return null;
    }

    /// A free slot; with none, one whose reply has come (its notification is
    /// then no longer followed, its banner left as it is), rather than one
    /// awaiting its reply, which would close the banner that reply brings;
    /// with every slot awaiting, the first.
    ///
    /// - Returns: the slot.
    fn freeSlot() *Shown {
        for (&shown) |*slot| if (!slot.used) return slot;
        for (&shown) |*slot| if (slot.server_id != 0) return slot;
        return &shown[0];
    }

    /// Copies text into a NUL-terminated buffer as valid UTF-8, cut on a
    /// character to fit and ending at a NUL inside: libdbus aborts the
    /// process on a string argument that is not UTF-8, so every invalid byte
    /// becomes U+FFFD (`DisplayText.cleanInto`).
    ///
    /// - `buffer`: where it goes.
    /// - `text`: the text.
    fn copyTerminated(buffer: []u8, text: []const u8) void {
        const end = std.mem.findScalar(u8, text, 0) orelse text.len;
        const cleaned = views.DisplayText.cleanInto(buffer[0 .. buffer.len - 1], text[0..end]);
        buffer[cleaned.len] = 0;
    }
};

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
}

test "requests carry their text NUL-terminated and cut to fit" {
    var buffer: [4]u8 = undefined;
    FreedesktopNotificationBackend.copyTerminated(&buffer, "abcdef");
    try std.testing.expectEqualStrings("abc", std.mem.sliceTo(&buffer, 0));
    FreedesktopNotificationBackend.copyTerminated(&buffer, "a\x00b");
    try std.testing.expectEqualStrings("a", std.mem.sliceTo(&buffer, 0));
}

test "requests carry valid UTF-8 only, cut on a character" {
    var buffer: [6]u8 = undefined;
    // Bad bytes become U+FFFD, which libdbus accepts.
    FreedesktopNotificationBackend.copyTerminated(&buffer, "a\xffb");
    try std.testing.expectEqualStrings("a\u{FFFD}b", std.mem.sliceTo(&buffer, 0));
    // Five bytes of room: "ab" and "é" (two), never the first byte of the next "é".
    FreedesktopNotificationBackend.copyTerminated(&buffer, "abéé");
    try std.testing.expectEqualStrings("abé", std.mem.sliceTo(&buffer, 0));
    // A title cut at the limit of the real buffer stays valid.
    var title: [256]u8 = undefined;
    const accents: [400]u8 = @bitCast(@as([200][2]u8, @splat("é".*)));
    FreedesktopNotificationBackend.copyTerminated(&title, &accents);
    try std.testing.expect(std.unicode.utf8ValidateSlice(std.mem.sliceTo(&title, 0)));
    try std.testing.expectEqual(@as(usize, 254), std.mem.sliceTo(&title, 0).len);
}
