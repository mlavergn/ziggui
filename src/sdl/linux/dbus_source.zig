//! A libdbus connection as a source of the `DescriptorWatcher`: its socket
//! polled while SDL waits, its messages read, dispatched and written on the
//! UI thread, and libdbus's timeouts (a call's reply deadline) kept, so a
//! call no one answers still ends.

const std = @import("std");
const log = std.log.scoped(.ziggui_dbus_source);
const mod = @import("module.zig");
const sdl_c = @import("sdl_c");

/// One libdbus timeout a `DbusSource` keeps: when it is next due.
const DbusTimer = struct {
    const Self = @This();

    /// libdbus's `DBusTimeout`; null for a free slot.
    timeout: ?*anyopaque = null,
    /// When it is next due (`SDL_GetTicks`).
    due_ms: u64 = 0,
    /// Whether libdbus has it enabled.
    armed: bool = false,
};

/// A D-Bus connection on the `DescriptorWatcher`. Kept at a stable address
/// (a client's static state): libdbus and the watcher hold pointers to it.
pub const DbusSource = struct {
    const Self = @This();

    /// The most messages one dispatch handles before it lets the window in;
    /// the rest come at once after (the wait asks for no time).
    const max_dispatches = 64;

    /// The most timeouts kept; libdbus asks for one per call awaiting a reply.
    const max_timers = 16;

    /// `DBUS_DISPATCH_DATA_REMAINS`: messages read and not yet dispatched.
    const dispatch_data_remains: c_int = 0;

    /// libdbus's entry points (`Libdbus.load`); set by `watch`.
    api: *const mod.LibdbusApi = undefined,

    /// What the logs call it ("the tray item", "notifications").
    name: []const u8 = "a D-Bus connection",

    /// The connection, while the bus is there.
    connection: ?*mod.DbusConnection = null,

    /// The connection's socket, which the watcher polls.
    socket: c_int = -1,

    /// libdbus's timeouts.
    timers: [max_timers]DbusTimer = @splat(.{}),

    /// Opens a private connection to the session bus for this source: one
    /// that never ends the process when the bus goes, and its socket, which
    /// the watcher will poll. Synchronous, on the UI thread: libdbus connects
    /// and says `Hello` to the bus before it returns (at once on a desktop),
    /// the one wait on the bus a client makes; everything after goes through
    /// the watcher. A step that fails is logged and the connection let go.
    /// The client then adds its match rules and filters, and `watch`es.
    ///
    /// - `self`: the source, at its lasting address, `name` set.
    /// - `api`: libdbus's entry points.
    /// - Returns: the connection, also kept in `connection`; null without a session bus.
    pub fn connect(self: *Self, api: *const mod.LibdbusApi) ?*mod.DbusConnection {
        self.api = api;
        var dbus_error: mod.DbusError = .{};
        api.dbus_error_init(&dbus_error);
        defer api.dbus_error_free(&dbus_error);
        const connection = api.dbus_bus_get_private(mod.Dbus.bus_session, &dbus_error) orelse {
            log.info("{s} unavailable: no session bus", .{self.name});
            return null;
        };
        api.dbus_connection_set_exit_on_disconnect(connection, 0);
        var socket: c_int = -1;
        if (api.dbus_connection_get_unix_fd(connection, &socket) == 0) {
            log.info("{s} unavailable: the session bus has no socket to wait on", .{self.name});
            api.dbus_connection_close(connection);
            api.dbus_connection_unref(connection);
            return null;
        }
        self.connection = connection;
        self.socket = socket;
        return connection;
    }

    /// Lets go of a connection `connect` opened that the client gave up on
    /// before it `watch`ed it: closed, then released, as libdbus asks of a
    /// private connection.
    ///
    /// - `self`: the source.
    pub fn abandon(self: *Self) void {
        const connection = self.connection orelse return;
        self.connection = null;
        self.socket = -1;
        self.api.dbus_connection_close(connection);
        self.api.dbus_connection_unref(connection);
    }

    /// Watches the connection `connect` opened from the next wait on: keeps
    /// libdbus's timeouts and registers with the `DescriptorWatcher`.
    ///
    /// - `self`: the source, at its lasting address, connected.
    pub fn watch(self: *Self) void {
        const connection = self.connection orelse return;
        if (self.api.dbus_connection_set_timeout_functions(connection, Self.addTimer, Self.removeTimer, Self.toggleTimer, self, null) == 0)
            log.warn("{s}: libdbus took no timeout functions; a call no one answers waits for ever", .{self.name});
        mod.DescriptorWatcher.shared().register(.{ .context = self, .prepare = Self.prepare, .dispatch = Self.serve });
    }

    /// `WatchedSource.prepare`: the socket, for reading, and for writing
    /// while messages wait to go; the wait no longer than the soonest
    /// timeout, and no wait at all while messages read wait to be dispatched.
    ///
    /// - `context`: the source.
    /// - `set`: the wait's descriptors.
    fn prepare(context: ?*anyopaque, set: *mod.DescriptorSet) void {
        const self: *Self = @ptrCast(@alignCast(context.?));
        const connection = self.connection orelse return;
        const writing = self.api.dbus_connection_has_messages_to_send(connection) != 0;
        set.add(self.socket, mod.DescriptorSet.poll_in | (if (writing) mod.DescriptorSet.poll_out else 0));
        if (self.api.dbus_connection_get_dispatch_status(connection) == dispatch_data_remains) set.limit(0);
        const now = sdl_c.SDL_GetTicks();
        for (self.timers) |timer| {
            if (timer.timeout == null or !timer.armed) continue;
            set.limit(@intCast(@min(timer.due_ms -| now, std.math.maxInt(c_int))));
        }
    }

    /// `WatchedSource.dispatch`: reads and writes what the socket allows,
    /// without blocking, runs the timeouts that are due, handles up to
    /// `max_dispatches` messages read, and writes what they queued; on the
    /// UI thread. A dropped bus's connection is closed and released.
    ///
    /// - `context`: the source.
    fn serve(context: ?*anyopaque) void {
        const self: *Self = @ptrCast(@alignCast(context.?));
        const connection = self.connection orelse return;
        if (self.api.dbus_connection_read_write(connection, 0) == 0) {
            log.info("{s} stopped: the session bus went away", .{self.name});
            self.connection = null;
            // A private connection is closed, then released, as libdbus asks of one.
            self.api.dbus_connection_close(connection);
            self.api.dbus_connection_unref(connection);
            return;
        }
        self.runDueTimers();
        var dispatched: usize = 0;
        while (dispatched < max_dispatches and self.api.dbus_connection_get_dispatch_status(connection) == dispatch_data_remains) : (dispatched += 1) {
            _ = self.api.dbus_connection_dispatch(connection);
        }
        // What the handlers queued (replies, calls), written as far as the socket takes it.
        _ = self.api.dbus_connection_read_write(connection, 0);
    }

    /// Runs each armed timeout that is due, then arms it again for its
    /// interval (libdbus's timeouts repeat until removed or disabled).
    ///
    /// - `self`: the source.
    fn runDueTimers(self: *Self) void {
        const now = sdl_c.SDL_GetTicks();
        for (&self.timers) |*timer| {
            const timeout = timer.timeout orelse continue;
            if (!timer.armed or timer.due_ms > now) continue;
            timer.due_ms = now + Self.intervalOf(self, timeout);
            _ = self.api.dbus_timeout_handle(timeout);
        }
    }

    /// A timeout's interval, at least a millisecond.
    ///
    /// - `self`: the source.
    /// - `timeout`: libdbus's timeout.
    /// - Returns: the interval, in milliseconds.
    fn intervalOf(self: *const Self, timeout: *anyopaque) u64 {
        return @intCast(@max(self.api.dbus_timeout_get_interval(timeout), 1));
    }

    /// libdbus's add-timeout function: keeps the timeout, armed when enabled.
    ///
    /// - `timeout`: libdbus's timeout.
    /// - `data`: the source.
    /// - Returns: whether it is kept; libdbus fails the call that wanted it otherwise.
    fn addTimer(timeout: *anyopaque, data: ?*anyopaque) callconv(.c) mod.DbusBool {
        const self: *Self = @ptrCast(@alignCast(data.?));
        for (&self.timers) |*timer| {
            if (timer.timeout != null) continue;
            timer.* = .{ .timeout = timeout };
            self.arm(timer);
            return 1;
        }
        log.warn("{s}: more than {d} timeouts; a call is refused", .{ self.name, max_timers });
        return 0;
    }

    /// libdbus's remove-timeout function: lets the timeout go.
    ///
    /// - `timeout`: libdbus's timeout.
    /// - `data`: the source.
    fn removeTimer(timeout: *anyopaque, data: ?*anyopaque) callconv(.c) void {
        const self: *Self = @ptrCast(@alignCast(data.?));
        for (&self.timers) |*timer| if (timer.timeout == timeout) {
            timer.* = .{};
        };
    }

    /// libdbus's toggle-timeout function: arms or disarms it, restarting its interval.
    ///
    /// - `timeout`: libdbus's timeout.
    /// - `data`: the source.
    fn toggleTimer(timeout: *anyopaque, data: ?*anyopaque) callconv(.c) void {
        const self: *Self = @ptrCast(@alignCast(data.?));
        for (&self.timers) |*timer| if (timer.timeout == timeout) self.arm(timer);
    }

    /// Arms a kept timeout for its interval from now when libdbus has it
    /// enabled, else disarms it.
    ///
    /// - `self`: the source.
    /// - `timer`: the kept timeout.
    fn arm(self: *Self, timer: *DbusTimer) void {
        const timeout = timer.timeout orelse return;
        timer.armed = self.api.dbus_timeout_get_enabled(timeout) != 0;
        if (timer.armed) timer.due_ms = sdl_c.SDL_GetTicks() + self.intervalOf(timeout);
    }
};

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    std.testing.refAllDecls(DbusSource);
    // Nothing here does I/O to trace.
    _ = log;
}
