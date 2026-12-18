//! Sleep held off on Linux for `PowerAssertions`, over D-Bus: GNOME's session
//! manager (`org.gnome.SessionManager.Inhibit` with the Suspend flag, let go
//! by `Uninhibit`) where it runs, else the XDG inhibit portal
//! (`org.freedesktop.portal.Inhibit`, which KDE and others pass to their power
//! managers; let go by closing the request it returns). GNOME is asked
//! directly because its portal hands an app that is not sandboxed the app ID
//! of the systemd scope it runs in, empty for one started from a terminal,
//! and gnome-session refuses an inhibit with no ID while the portal still
//! answers as if it held. The screensaver's inhibit is SDL's
//! (`SDL_DisableScreenSaver`: the freedesktop screensaver service, Wayland's
//! idle inhibitor or XScreenSaver).
//!
//! Everything runs on the UI thread. The session bus is reached the first
//! time sleep is not allowed (`DbusSource.connect`, synchronous: at once on a
//! desktop); after that the thread never waits on the bus: the connection is
//! a source of the `DescriptorWatcher` and each reply is taken as it comes (a
//! pending call). Both services drop the inhibit when the connection closes,
//! so one held at quit goes with the process.

const std = @import("std");
const log = std.log.scoped(.ziggui_sleep_inhibitor);
const mod = @import("module.zig");
const sdl = @import("../module.zig");
const sdl_c = @import("sdl_c");

/// Which service holds sleep off.
const SleepInhibitorRoute = enum {
    const Self = @This();

    /// None: sleep is the system's.
    none,
    /// GNOME's session manager, by a cookie.
    sessionManager,
    /// The inhibit portal, by a request.
    portal,
};

/// The one inhibit that keeps the computer from sleeping when idle, held
/// while sleep is not allowed. A desktop with neither service, or one that
/// refuses, leaves sleep to the system, logged.
pub const SleepInhibitor = struct {
    const Self = @This();

    /// GNOME's session manager's bus name, and its interface.
    const session_manager = "org.gnome.SessionManager";
    /// Its object.
    const session_manager_path = "/org/gnome/SessionManager";
    /// The portal's bus name.
    const portal = "org.freedesktop.portal.Desktop";
    /// Its object.
    const portal_path = "/org/freedesktop/portal/desktop";
    /// The portal's inhibit interface.
    const portal_interface = "org.freedesktop.portal.Inhibit";
    /// The interface of the request the portal's `Inhibit` returns, closed to let go.
    const request_interface = "org.freedesktop.portal.Request";
    /// The Suspend flag, the same bit in both services' `Inhibit`.
    const flag_suspend: u32 = 4;
    /// How long a reply may take, in milliseconds: the service may be started for it.
    const reply_timeout_ms: c_int = 5000;
    /// What the desktop lists the inhibit as.
    const reason = "Allow sleep is off in the app's settings";
    /// The app ID named when nothing gives one (gnome-session refuses an empty one).
    const fallback_app_id = "ziggui";
    /// The longest request path kept, its NUL included.
    const max_handle: usize = 256;

    /// Whether the bus was reached: unknown, yes, or no.
    var connected: ?bool = null;
    /// libdbus's entry points (`Libdbus.load`), once `connect` loaded them.
    var api: *const mod.LibdbusApi = undefined;
    /// The connection on the `DescriptorWatcher`.
    var source: mod.DbusSource = .{ .name = "the sleep inhibitor" };
    /// Whether the app wants sleep held off.
    var wanted = false;
    /// Whether an `Inhibit` waits for its reply.
    var asking = false;
    /// Which service holds sleep off now.
    var held_by: SleepInhibitorRoute = .none;
    /// The session manager's cookie, while it holds sleep off.
    var cookie: u32 = 0;
    /// The portal's request, NUL-terminated, while it holds sleep off.
    var handle: [max_handle]u8 = undefined;
    /// The request's length.
    var handle_length: usize = 0;

    /// Asks for sleep to be held off, or lets go of what holds it; nothing
    /// when it already stands as asked, or a reply is awaited (which lets go
    /// at once if sleep is allowed again when it comes).
    ///
    /// - `prevent`: whether the computer is kept awake.
    pub fn holdSleep(prevent: bool) void {
        wanted = prevent;
        Self.forgetDroppedBus();
        if (prevent) {
            if (held_by == .none and !asking) Self.inhibit();
        } else if (held_by != .none) {
            Self.release();
            Self.flush();
        }
    }

    /// Connects to the session bus once and watches the connection.
    ///
    /// - Returns: whether the bus was reached.
    fn connect() bool {
        log.debug("{s}:{d} :: {s}", .{ @src().file, @src().line, @src().fn_name });
        if (connected) |reached| return reached;
        connected = false;
        api = mod.Libdbus.load() orelse return false;
        _ = source.connect(api) orelse return false;
        source.watch();
        connected = true;
        return true;
    }

    /// Forgets what the bus held once its connection went (`DbusSource`
    /// drops it then): the inhibit went with it, and a reply awaited will
    /// never come. Not reconnected: the session bus goes with the session.
    fn forgetDroppedBus() void {
        if (connected != true or source.connection != null) return;
        if (asking or held_by != .none) log.info("sleep is no longer held off: the session bus went away", .{});
        asking = false;
        held_by = .none;
        handle_length = 0;
    }

    /// Asks GNOME's session manager first; its reply falls back to the portal.
    fn inhibit() void {
        if (!Self.connect()) return log.info("sleep is not held off: no session bus", .{});
        const connection = source.connection orelse return log.info("sleep is not held off: the session bus went away", .{});
        const message = api.dbus_message_new_method_call(session_manager, session_manager_path, session_manager, "Inhibit") orelse
            return log.info("sleep is not held off: no call to send", .{});
        defer api.dbus_message_unref(message);
        var buffer: [4096]u8 = undefined;
        const app_id = Self.appId(&buffer);
        var arguments: mod.DbusMessageIter = .{};
        api.dbus_message_iter_init_append(message, &arguments);
        // No window to name (an X11 window ID): 0.
        const toplevel_xid: u32 = 0;
        const reason_text: [*:0]const u8 = reason;
        const flags: u32 = flag_suspend;
        _ = api.dbus_message_iter_append_basic(&arguments, mod.Dbus.type_string, @ptrCast(&app_id));
        _ = api.dbus_message_iter_append_basic(&arguments, mod.Dbus.type_uint32, @ptrCast(&toplevel_xid));
        _ = api.dbus_message_iter_append_basic(&arguments, mod.Dbus.type_string, @ptrCast(&reason_text));
        _ = api.dbus_message_iter_append_basic(&arguments, mod.Dbus.type_uint32, @ptrCast(&flags));
        Self.ask(connection, message, Self.sessionManagerReplied);
    }

    /// Asks the inhibit portal (not GNOME, or GNOME's session manager refused).
    fn inhibitThroughPortal() void {
        const connection = source.connection orelse return log.info("sleep is not held off: the session bus went away", .{});
        const message = api.dbus_message_new_method_call(portal, portal_path, portal_interface, "Inhibit") orelse
            return log.info("sleep is not held off: no call to send", .{});
        defer api.dbus_message_unref(message);
        var arguments: mod.DbusMessageIter = .{};
        api.dbus_message_iter_init_append(message, &arguments);
        // No window to name: the portal takes an empty identifier.
        const parent_window: [*:0]const u8 = "";
        const flags: u32 = flag_suspend;
        _ = api.dbus_message_iter_append_basic(&arguments, mod.Dbus.type_string, @ptrCast(&parent_window));
        _ = api.dbus_message_iter_append_basic(&arguments, mod.Dbus.type_uint32, @ptrCast(&flags));
        var options: mod.DbusMessageIter = .{};
        _ = api.dbus_message_iter_open_container(&arguments, mod.Dbus.type_array, "{sv}", &options);
        var entry: mod.DbusMessageIter = .{};
        _ = api.dbus_message_iter_open_container(&options, mod.Dbus.type_dict_entry, null, &entry);
        const option_key: [*:0]const u8 = "reason";
        _ = api.dbus_message_iter_append_basic(&entry, mod.Dbus.type_string, @ptrCast(&option_key));
        var value: mod.DbusMessageIter = .{};
        _ = api.dbus_message_iter_open_container(&entry, mod.Dbus.type_variant, "s", &value);
        const reason_text: [*:0]const u8 = reason;
        _ = api.dbus_message_iter_append_basic(&value, mod.Dbus.type_string, @ptrCast(&reason_text));
        _ = api.dbus_message_iter_close_container(&entry, &value);
        _ = api.dbus_message_iter_close_container(&options, &entry);
        _ = api.dbus_message_iter_close_container(&arguments, &options);
        Self.ask(connection, message, Self.portalReplied);
    }

    /// Sends a call whose reply is taken as it comes.
    ///
    /// - `connection`: the bus.
    /// - `message`: the call; the caller keeps it.
    /// - `replied`: what takes the reply.
    fn ask(connection: *mod.DbusConnection, message: *mod.DbusMessage, replied: *const fn (*anyopaque, ?*anyopaque) callconv(.c) void) void {
        var pending: ?*anyopaque = null;
        if (api.dbus_connection_send_with_reply(connection, message, &pending, reply_timeout_ms) == 0 or pending == null)
            return log.info("sleep is not held off: the call was not sent", .{});
        defer api.dbus_pending_call_unref(pending.?);
        if (api.dbus_pending_call_set_notify(pending.?, replied, null, null) == 0)
            return log.info("sleep is not held off: the reply would be lost", .{});
        asking = true;
    }

    /// The session manager's reply: its cookie, let go at once when sleep is
    /// allowed again; a refusal, or no session manager (not GNOME), asks the
    /// portal instead.
    ///
    /// - `pending`: the pending call.
    /// - `context`: unused.
    fn sessionManagerReplied(pending: *anyopaque, context: ?*anyopaque) callconv(.c) void {
        _ = context;
        asking = false;
        const reply = api.dbus_pending_call_steal_reply(pending) orelse return log.info("sleep is not held off: the session manager did not answer", .{});
        defer api.dbus_message_unref(reply);
        var results: mod.DbusMessageIter = .{};
        const answered = api.dbus_message_get_type(reply) == mod.Dbus.message_type_method_return and
            api.dbus_message_iter_init(reply, &results) != 0 and
            api.dbus_message_iter_get_arg_type(&results) == mod.Dbus.type_uint32;
        if (!answered) {
            if (wanted) Self.inhibitThroughPortal();
            return;
        }
        api.dbus_message_iter_get_basic(&results, @ptrCast(&cookie));
        held_by = .sessionManager;
        if (!wanted) Self.release();
    }

    /// The portal's reply: the request it returned, closed at once when
    /// sleep is allowed again; a refusal is logged.
    ///
    /// - `pending`: the pending call.
    /// - `context`: unused.
    fn portalReplied(pending: *anyopaque, context: ?*anyopaque) callconv(.c) void {
        _ = context;
        asking = false;
        const reply = api.dbus_pending_call_steal_reply(pending) orelse return log.info("sleep is not held off: the portal did not answer", .{});
        defer api.dbus_message_unref(reply);
        if (api.dbus_message_get_type(reply) != mod.Dbus.message_type_method_return)
            return log.info("sleep is not held off: neither the session manager nor the inhibit portal took it", .{});
        var results: mod.DbusMessageIter = .{};
        if (api.dbus_message_iter_init(reply, &results) == 0 or api.dbus_message_iter_get_arg_type(&results) != mod.Dbus.type_object_path)
            return log.info("sleep is not held off: the portal answered with no request", .{});
        var request_path: [*:0]const u8 = undefined;
        api.dbus_message_iter_get_basic(&results, @ptrCast(&request_path));
        const request = std.mem.span(request_path);
        if (request.len == 0 or request.len >= max_handle) return log.info("sleep is not held off: the portal's request path cannot be kept", .{});
        @memcpy(handle[0..request.len], request);
        handle[request.len] = 0;
        handle_length = request.len;
        held_by = .portal;
        if (!wanted) Self.release();
    }

    /// Lets go of what holds sleep off: the session manager's `Uninhibit`,
    /// or the portal's request closed; with the bus gone, it went with it.
    /// Queued only: from a reply, the dispatch writes it as it ends.
    fn release() void {
        const route = held_by;
        held_by = .none;
        const connection = source.connection orelse return;
        const message = switch (route) {
            .none => return,
            .sessionManager => api.dbus_message_new_method_call(session_manager, session_manager_path, session_manager, "Uninhibit"),
            .portal => api.dbus_message_new_method_call(portal, handle[0..handle_length :0], request_interface, "Close"),
        } orelse return log.info("sleep is still held off: no call to send", .{});
        defer api.dbus_message_unref(message);
        if (route == .sessionManager) {
            var arguments: mod.DbusMessageIter = .{};
            api.dbus_message_iter_init_append(message, &arguments);
            _ = api.dbus_message_iter_append_basic(&arguments, mod.Dbus.type_uint32, @ptrCast(&cookie));
        }
        handle_length = 0;
        if (api.dbus_connection_send(connection, message, null) == 0) log.info("sleep is still held off: the call was not sent", .{});
    }

    /// Writes what is queued now, without blocking, so a release made as the
    /// loop ends (when the watcher writes no more) still reaches the bus.
    /// Never from a reply: libdbus is dispatching then.
    fn flush() void {
        const connection = source.connection orelse return;
        if (api.dbus_connection_read_write(connection, 0) == 0) log.info("sleep inhibitor: the session bus went away", .{});
    }

    /// The app ID the session manager lists the inhibit under: SDL's app
    /// metadata, else the executable's basename (SDL's default, the one its
    /// desktop entry is named for), else `fallback_app_id`.
    ///
    /// - `buffer`: holds the executable's path.
    /// - Returns: the ID, NUL-terminated.
    fn appId(buffer: *[4096]u8) [*:0]const u8 {
        if (sdl_c.SDL_GetAppMetadataProperty(sdl_c.SDL_PROP_APP_METADATA_IDENTIFIER_STRING)) |identifier| if (identifier[0] != 0) return identifier;
        const id = mod.DesktopInstall.appId(buffer) orelse return fallback_app_id;
        // The basename ends the path, so the byte after it is free for the NUL.
        const end = @intFromPtr(id.ptr) + id.len - @intFromPtr(buffer);
        if (id.len == 0 or end >= buffer.len) return fallback_app_id;
        buffer[end] = 0;
        return buffer[end - id.len .. end :0];
    }
};

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
}

test "sleep inhibitor: nothing to let go of before anything is held" {
    if (comptime sdl.os_tag != .linux) return error.SkipZigTest;
    SleepInhibitor.holdSleep(false);
    try std.testing.expect(!SleepInhibitor.wanted);
    try std.testing.expectEqual(SleepInhibitorRoute.none, SleepInhibitor.held_by);
    try std.testing.expect(!SleepInhibitor.asking);
}

test "sleep inhibitor: the app ID is never empty" {
    if (comptime sdl.os_tag != .linux) return error.SkipZigTest;
    var buffer: [4096]u8 = undefined;
    const id = std.mem.span(SleepInhibitor.appId(&buffer));
    try std.testing.expect(id.len > 0);
    try std.testing.expect(std.mem.findScalar(u8, id, '/') == null);
}
