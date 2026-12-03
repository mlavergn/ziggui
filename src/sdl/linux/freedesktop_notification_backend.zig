//! The Linux notifications for `UserNotifications`: the freedesktop
//! notification service (`org.freedesktop.Notifications`) over D-Bus, each
//! button an action of the notification, and `ActionInvoked` handed to
//! `UserNotifications.respond`.
//!
//! libdbus is loaded at run time (as `StatusNotifier` does), so the build
//! needs no D-Bus headers and a system without it reports `unsupported`. One
//! detached thread owns the connection: the UI thread only queues what to
//! show or take back, so it never waits on the bus, and the service's ids,
//! which it hands out, stay on that thread. That thread sleeps until the bus
//! has something or a request is queued (a wake pipe), never on a timer, and
//! believes only signals from the service's own unique name, as its replies
//! carry it: any client may send a signal by the service's name.

const std = @import("std");
const log = std.log.scoped(.ziggui_freedesktop_notification_backend);
const mod = @import("module.zig");
const views = @import("views");

/// The libdbus entry points used, each named for its C function.
const DbusApi = struct {
    const Self = @This();

    /// `dbus_error_init`.
    dbus_error_init: *const fn (*mod.DbusError) callconv(.c) void,
    /// `dbus_error_free`.
    dbus_error_free: *const fn (*mod.DbusError) callconv(.c) void,
    /// `dbus_bus_get_private`.
    dbus_bus_get_private: *const fn (c_int, *mod.DbusError) callconv(.c) ?*mod.DbusConnection,
    /// `dbus_connection_set_exit_on_disconnect`.
    dbus_connection_set_exit_on_disconnect: *const fn (*mod.DbusConnection, mod.DbusBool) callconv(.c) void,
    /// `dbus_bus_add_match`.
    dbus_bus_add_match: *const fn (*mod.DbusConnection, [*:0]const u8, ?*mod.DbusError) callconv(.c) void,
    /// `dbus_connection_add_filter`.
    dbus_connection_add_filter: *const fn (*mod.DbusConnection, mod.DbusMessageFn, ?*anyopaque, ?*const anyopaque) callconv(.c) mod.DbusBool,
    /// `dbus_connection_get_unix_fd`.
    dbus_connection_get_unix_fd: *const fn (*mod.DbusConnection, *c_int) callconv(.c) mod.DbusBool,
    /// `dbus_connection_get_dispatch_status`.
    dbus_connection_get_dispatch_status: *const fn (*mod.DbusConnection) callconv(.c) c_int,
    /// `dbus_connection_dispatch`.
    dbus_connection_dispatch: *const fn (*mod.DbusConnection) callconv(.c) c_int,
    /// `dbus_connection_read_write`.
    dbus_connection_read_write: *const fn (*mod.DbusConnection, c_int) callconv(.c) mod.DbusBool,
    /// `dbus_connection_flush`.
    dbus_connection_flush: *const fn (*mod.DbusConnection) callconv(.c) void,
    /// `dbus_connection_close`.
    dbus_connection_close: *const fn (*mod.DbusConnection) callconv(.c) void,
    /// `dbus_connection_unref`.
    dbus_connection_unref: *const fn (*mod.DbusConnection) callconv(.c) void,
    /// `dbus_message_get_sender`.
    dbus_message_get_sender: *const fn (*mod.DbusMessage) callconv(.c) ?[*:0]const u8,
    /// `dbus_connection_send_with_reply_and_block`.
    dbus_connection_send_with_reply_and_block: *const fn (*mod.DbusConnection, *mod.DbusMessage, c_int, *mod.DbusError) callconv(.c) ?*mod.DbusMessage,
    /// `dbus_connection_send`.
    dbus_connection_send: *const fn (*mod.DbusConnection, *mod.DbusMessage, ?*u32) callconv(.c) mod.DbusBool,
    /// `dbus_message_new_method_call`.
    dbus_message_new_method_call: *const fn ([*:0]const u8, [*:0]const u8, [*:0]const u8, [*:0]const u8) callconv(.c) ?*mod.DbusMessage,
    /// `dbus_message_unref`.
    dbus_message_unref: *const fn (*mod.DbusMessage) callconv(.c) void,
    /// `dbus_message_is_signal`.
    dbus_message_is_signal: *const fn (*mod.DbusMessage, [*:0]const u8, [*:0]const u8) callconv(.c) mod.DbusBool,
    /// `dbus_message_iter_init`.
    dbus_message_iter_init: *const fn (*mod.DbusMessage, *mod.DbusMessageIter) callconv(.c) mod.DbusBool,
    /// `dbus_message_iter_init_append`.
    dbus_message_iter_init_append: *const fn (*mod.DbusMessage, *mod.DbusMessageIter) callconv(.c) void,
    /// `dbus_message_iter_get_arg_type`.
    dbus_message_iter_get_arg_type: *const fn (*mod.DbusMessageIter) callconv(.c) c_int,
    /// `dbus_message_iter_get_basic`.
    dbus_message_iter_get_basic: *const fn (*mod.DbusMessageIter, *anyopaque) callconv(.c) void,
    /// `dbus_message_iter_next`.
    dbus_message_iter_next: *const fn (*mod.DbusMessageIter) callconv(.c) mod.DbusBool,
    /// `dbus_message_iter_append_basic`.
    dbus_message_iter_append_basic: *const fn (*mod.DbusMessageIter, c_int, *const anyopaque) callconv(.c) mod.DbusBool,
    /// `dbus_message_iter_open_container`.
    dbus_message_iter_open_container: *const fn (*mod.DbusMessageIter, c_int, ?[*:0]const u8, *mod.DbusMessageIter) callconv(.c) mod.DbusBool,
    /// `dbus_message_iter_close_container`.
    dbus_message_iter_close_container: *const fn (*mod.DbusMessageIter, *mod.DbusMessageIter) callconv(.c) mod.DbusBool,
};

/// What the UI thread asked of the D-Bus thread.
const Request = struct {
    const Self = @This();

    /// Show (or replace) a notification, or take one back.
    kind: enum { post, remove } = .post,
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

/// A notification the service shows, by the id it handed out (the D-Bus thread's).
const Shown = struct {
    const Self = @This();

    /// The service's id; 0 for a free slot.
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
    /// The most requests waiting for the D-Bus thread; more are dropped.
    const max_queued: usize = 8;
    /// The most notifications followed at once.
    const max_shown: usize = 32;
    /// `DBUS_DISPATCH_DATA_REMAINS`: messages read and not yet dispatched.
    const dispatch_data_remains: c_int = 0;
    /// The longest unique bus name kept (`:1.42`, as the bus hands them out).
    const max_bus_name: usize = 64;

    /// The running executable's name (glibc's), which desktops match to its entry.
    extern "c" var program_invocation_short_name: [*:0]const u8;

    /// Whether the bus was reached: unknown, yes, or no (UI thread).
    var started: ?bool = null;
    /// The resolved libdbus entry points.
    var api: DbusApi = undefined;
    /// Guards `queue` and `queued`.
    var queue_lock: std.atomic.Mutex = .unlocked;
    /// Requests for the D-Bus thread, oldest first.
    var queue: [max_queued]Request = undefined;
    /// How many of `queue` are used.
    var queued: usize = 0;
    /// The notifications shown (the D-Bus thread's).
    var shown: [max_shown]Shown = @splat(.{});
    /// The service's unique bus name, from its last reply, NUL-terminated
    /// (the D-Bus thread's): only its signals are believed.
    var service_owner: [max_bus_name + 1]u8 = @splat(0);
    /// The pipe the UI thread wakes the D-Bus thread through: read end, then
    /// the write end (non-blocking: a full pipe has a wake waiting already).
    var wake_pipe: [2]std.c.fd_t = .{ -1, -1 };

    /// `UserNotificationBackend.status`: allowed whenever the bus is there
    /// (the service asks nobody's permission).
    ///
    /// - Returns: the authorization.
    fn status() views.UserNotificationAuthorization {
        return if (Self.start()) .authorized else .unsupported;
    }

    /// `UserNotificationBackend.request_authorization`: connects; there is nothing to ask.
    fn requestAuthorization() void {
        _ = Self.start();
    }

    /// `UserNotificationBackend.post`: queued for the D-Bus thread.
    ///
    /// - `notification`: the notification; copied.
    /// - Returns: false without a bus, or with the queue full.
    fn post(notification: *const views.UserNotification) bool {
        if (!Self.start()) return false;
        var request: Request = .{ .kind = .post };
        Self.copyTerminated(&request.identifier, notification.identifier);
        Self.copyTerminated(&request.title, notification.title);
        Self.copyTerminated(&request.body, notification.body);
        for (notification.actions[0..@min(notification.actions.len, views.UserNotifications.max_actions)], 0..) |action, index| {
            Self.copyTerminated(&request.action_identifiers[index], action.identifier);
            Self.copyTerminated(&request.action_titles[index], action.title);
            request.action_count = index + 1;
        }
        return Self.enqueue(&request);
    }

    /// `UserNotificationBackend.remove`: queued for the D-Bus thread.
    ///
    /// - `identifier`: the notification's id.
    fn remove(identifier: []const u8) void {
        if (started != true) return;
        var request: Request = .{ .kind = .remove };
        Self.copyTerminated(&request.identifier, identifier);
        _ = Self.enqueue(&request);
    }

    /// Loads libdbus and connects to the session bus once, then hands the
    /// connection to its thread.
    ///
    /// - Returns: true when the bus is there.
    fn start() bool {
        if (started) |known| return known;
        started = false;
        if (!mod.DynamicApi.load(DbusApi, &api, &.{"libdbus-1.so.3"}, Self.libraryOf, "notifications")) return false;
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
        if (std.c.pipe(&wake_pipe) != 0) {
            log.warn("notifications unavailable: no wake pipe: {s}", .{@tagName(std.c.errno(@as(c_int, -1)))});
            wake_pipe = .{ -1, -1 };
            return Self.abandon(opened);
        }
        if (std.c.fcntl(wake_pipe[1], std.c.F.SETFL, @as(c_int, @bitCast(std.c.O{ .NONBLOCK = true }))) != 0) {
            log.warn("notifications unavailable: the wake pipe would block: {s}", .{@tagName(std.c.errno(@as(c_int, -1)))});
            return Self.abandon(opened);
        }
        // Only the notification service's own signals: any client on the bus could send one by that name.
        api.dbus_bus_add_match(opened, "type='signal',sender='" ++ service ++ "',interface='" ++ service ++ "',member='ActionInvoked'", null);
        api.dbus_bus_add_match(opened, "type='signal',sender='" ++ service ++ "',interface='" ++ service ++ "',member='NotificationClosed'", null);
        _ = api.dbus_connection_add_filter(opened, Self.signalArrived, null, null);
        const thread = std.Thread.spawn(.{}, Self.serve, .{ opened, bus_fd }) catch |err| {
            log.warn("notifications unavailable: {s}", .{@errorName(err)});
            return Self.abandon(opened);
        };
        thread.detach();
        started = true;
        return true;
    }

    /// Lets go of what `start` made before it gave up: the private
    /// connection (closed, then released, as libdbus asks of one) and the
    /// wake pipe, when there is one.
    ///
    /// - `opened`: the connection.
    /// - Returns: false, for `start` to return.
    fn abandon(opened: *mod.DbusConnection) bool {
        api.dbus_connection_close(opened);
        api.dbus_connection_unref(opened);
        for (&wake_pipe) |*end| {
            if (end.* < 0) continue;
            if (std.c.close(end.*) != 0) log.warn("a wake pipe end was not closed: {s}", .{@tagName(std.c.errno(@as(c_int, -1)))});
            end.* = -1;
        }
        return false;
    }

    /// Every entry point is libdbus's.
    ///
    /// - `name`: the entry point.
    /// - Returns: 0, the one library.
    fn libraryOf(comptime name: []const u8) usize {
        _ = name;
        return 0;
    }

    /// Queues a request for the D-Bus thread, and wakes it.
    ///
    /// - `request`: the request; copied.
    /// - Returns: false with the queue full.
    fn enqueue(request: *const Request) bool {
        if (!Self.push(request)) return false;
        Self.wake();
        return true;
    }

    /// Adds a request to the queue.
    ///
    /// - `request`: the request; copied.
    /// - Returns: false with the queue full.
    fn push(request: *const Request) bool {
        while (!queue_lock.tryLock()) std.atomic.spinLoopHint();
        defer queue_lock.unlock();
        if (queued == max_queued) return false;
        queue[queued] = request.*;
        queued += 1;
        return true;
    }

    /// The D-Bus thread: dispatches signals and carries out what was queued,
    /// until the bus drops. Asleep in between, until the bus has something
    /// or the UI thread queues a request (`wake`): it never polls on a timer.
    ///
    /// - `bus`: the connection.
    /// - `bus_fd`: its socket.
    fn serve(bus: *mod.DbusConnection, bus_fd: c_int) void {
        var watched = [2]std.c.pollfd{
            .{ .fd = bus_fd, .events = std.c.POLL.IN, .revents = 0 },
            .{ .fd = wake_pipe[0], .events = std.c.POLL.IN, .revents = 0 },
        };
        while (true) {
            // What libdbus has read already, signals that came while a call waited for its reply included.
            while (api.dbus_connection_get_dispatch_status(bus) == dispatch_data_remains) _ = api.dbus_connection_dispatch(bus);
            while (Self.takeRequest()) |request| {
                switch (request.kind) {
                    .post => Self.notify(bus, &request),
                    .remove => Self.close(bus, std.mem.sliceTo(&request.identifier, 0)),
                }
            }
            // A CloseNotification is only queued by `close`: written before sleeping.
            api.dbus_connection_flush(bus);
            const ready = std.c.poll(&watched, watched.len, -1);
            if (ready < 0) {
                if (std.c.errno(ready) == .INTR) continue;
                log.warn("notifications stopped: waiting failed: {s}", .{@tagName(std.c.errno(ready))});
                return;
            }
            if (watched[1].revents != 0) Self.drainWake();
            if (watched[0].revents != 0 and api.dbus_connection_read_write(bus, 0) == 0) {
                log.info("notifications stopped: the session bus went away", .{});
                return;
            }
        }
    }

    /// Wakes the D-Bus thread for a request just queued.
    fn wake() void {
        if (std.c.write(wake_pipe[1], "!", 1) >= 0) return;
        // A full pipe already holds a wake the thread has yet to read.
        const failure = std.c.errno(@as(c_int, -1));
        if (failure != .AGAIN) log.warn("the notifications' thread was not woken: {s}", .{@tagName(failure)});
    }

    /// Empties the wake pipe once the D-Bus thread is awake (it reads only
    /// when `poll` says there is something, so it never blocks).
    fn drainWake() void {
        var sink: [64]u8 = undefined;
        if (std.c.read(wake_pipe[0], &sink, sink.len) < 0) log.warn("the notifications' wake pipe was not read: {s}", .{@tagName(std.c.errno(@as(c_int, -1)))});
    }

    /// Takes the oldest queued request.
    ///
    /// - Returns: the request, or null.
    fn takeRequest() ?Request {
        while (!queue_lock.tryLock()) std.atomic.spinLoopHint();
        defer queue_lock.unlock();
        if (queued == 0) return null;
        const first = queue[0];
        std.mem.copyForwards(Request, queue[0 .. queued - 1], queue[1..queued]);
        queued -= 1;
        return first;
    }

    /// Sends `Notify`, replacing the notification shown under the same id, and keeps the service's id.
    ///
    /// - `bus`: the connection.
    /// - `request`: what to show.
    fn notify(bus: *mod.DbusConnection, request: *const Request) void {
        const identifier = std.mem.sliceTo(&request.identifier, 0);
        const slot = Self.slotOf(identifier);
        const message = api.dbus_message_new_method_call(service, service_path, service, "Notify") orelse return;
        defer api.dbus_message_unref(message);
        var arguments: mod.DbusMessageIter = .{};
        api.dbus_message_iter_init_append(message, &arguments);
        // The executable's name, from outside too: as valid UTF-8 as the rest.
        var name_buffer: [256]u8 = undefined;
        Self.copyTerminated(&name_buffer, std.mem.span(program_invocation_short_name));
        const app_name: [*:0]const u8 = @ptrCast(&name_buffer);
        const replaces: u32 = if (slot) |found| found.server_id else 0;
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

        var dbus_error: mod.DbusError = .{};
        api.dbus_error_init(&dbus_error);
        defer api.dbus_error_free(&dbus_error);
        const reply = api.dbus_connection_send_with_reply_and_block(bus, message, 2000, &dbus_error) orelse {
            log.info("a notification was not shown: {s}", .{if (dbus_error.message) |text| std.mem.span(text) else "no reply"});
            return;
        };
        defer api.dbus_message_unref(reply);
        // The service answers from its unique name: the one its signals carry.
        if (api.dbus_message_get_sender(reply)) |owner| Self.copyTerminated(&service_owner, std.mem.span(owner));
        var results: mod.DbusMessageIter = .{};
        if (api.dbus_message_iter_init(reply, &results) == 0 or api.dbus_message_iter_get_arg_type(&results) != mod.Dbus.type_uint32) return;
        var server_id: u32 = 0;
        api.dbus_message_iter_get_basic(&results, @ptrCast(&server_id));
        const kept = slot orelse Self.freeSlot() orelse return;
        kept.server_id = server_id;
        Self.copyTerminated(&kept.identifier, identifier);
    }

    /// Sends `CloseNotification` for a notification shown, and forgets it.
    ///
    /// - `bus`: the connection.
    /// - `identifier`: the notification's id.
    fn close(bus: *mod.DbusConnection, identifier: []const u8) void {
        const slot = Self.slotOf(identifier) orelse return;
        const message = api.dbus_message_new_method_call(service, service_path, service, "CloseNotification") orelse return;
        defer api.dbus_message_unref(message);
        var arguments: mod.DbusMessageIter = .{};
        api.dbus_message_iter_init_append(message, &arguments);
        _ = api.dbus_message_iter_append_basic(&arguments, mod.Dbus.type_uint32, @ptrCast(&slot.server_id));
        _ = api.dbus_connection_send(bus, message, null);
        slot.* = .{};
    }

    /// The service's signals: a click (`ActionInvoked`) goes to the app; a closed notification is forgotten.
    ///
    /// - `bus`: the connection; unused.
    /// - `message`: the message.
    /// - `context`: unused.
    /// - Returns: whether it was one of ours.
    fn signalArrived(bus: *mod.DbusConnection, message: *mod.DbusMessage, context: ?*anyopaque) callconv(.c) mod.DbusHandlerResult {
        _ = bus;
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
            if (candidate.server_id != 0 and candidate.server_id == server_id) break candidate;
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
        mod.App.shared().wake();
        return .handled;
    }

    /// The slot of a notification shown under an id.
    ///
    /// - `identifier`: the notification's id.
    /// - Returns: the slot, or null.
    fn slotOf(identifier: []const u8) ?*Shown {
        for (&shown) |*slot| {
            if (slot.server_id != 0 and std.mem.eql(u8, std.mem.sliceTo(&slot.identifier, 0), identifier)) return slot;
        }
        return null;
    }

    /// A free slot, else the oldest one (its notification is no longer followed).
    ///
    /// - Returns: the slot.
    fn freeSlot() ?*Shown {
        for (&shown) |*slot| if (slot.server_id == 0) return slot;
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
