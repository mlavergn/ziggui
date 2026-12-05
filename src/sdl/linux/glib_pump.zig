//! Runs GLib's default main context (GTK's, WebKit's) inside the SDL loop.
//! GLib needs its sources dispatched on the thread that owns them, the UI
//! thread, but SDL's wait only wakes for SDL's events. So the pump is a
//! source of the `DescriptorWatcher`: before each wait it hands the watcher
//! GLib's descriptors and next timeout (`g_main_context_query`), and around
//! each wait it runs what GLib has ready, on the UI thread.

const std = @import("std");
const log = std.log.scoped(.ziggui_glib_pump);
const mod = @import("module.zig");

/// The GLib main-context pump. One per process (`shared`), started with GTK.
pub const GlibPump = struct {
    const Self = @This();

    /// How many ready sources one dispatch runs before it lets SDL in.
    const max_dispatches = 64;

    /// GLib's default main context, owned by the UI thread.
    context: ?*anyopaque = null,

    /// The process's pump.
    var shared_pump: Self = .{};

    /// The process's pump.
    ///
    /// - Returns: the shared pump.
    pub fn shared() *Self {
        return &shared_pump;
    }

    /// Takes GLib's default context for the UI thread and has the
    /// `DescriptorWatcher` watch it. GTK must be running; the calling thread
    /// is the UI thread.
    ///
    /// - `self`: the pump.
    /// - `api`: GTK's entry points.
    /// - Returns: false when the context is not to be had; GLib then runs
    ///   only as SDL events come.
    pub fn start(self: *Self, api: *const mod.GtkApi) bool {
        if (self.context != null) return true;
        log.debug("{s}:{d} :: {s}", .{ @src().file, @src().line, @src().fn_name });
        const context = api.g_main_context_default() orelse return false;
        if (api.g_main_context_acquire(context) == 0) return false;
        self.context = context;
        mod.DescriptorWatcher.shared().register(.{ .context = self, .prepare = Self.prepare, .dispatch = Self.dispatch });
        return true;
    }

    /// `WatchedSource.prepare`: GLib's descriptors and its next timeout.
    ///
    /// - `context`: the pump.
    /// - `set`: the wait's descriptors.
    fn prepare(context: ?*anyopaque, set: *mod.DescriptorSet) void {
        const self: *Self = @ptrCast(@alignCast(context.?));
        const api = mod.Gtk.running() orelse return;
        var priority: c_int = 0;
        _ = api.g_main_context_prepare(self.context, &priority);
        var timeout: c_int = -1;
        const room = set.room();
        const wanted = api.g_main_context_query(self.context, priority, &timeout, room.ptr, @intCast(room.len));
        set.claim(@intCast(@max(wanted, 0)));
        set.limit(timeout);
    }

    /// `WatchedSource.dispatch`: runs GLib's ready sources, a bounded number of them.
    ///
    /// - `context`: the pump.
    fn dispatch(context: ?*anyopaque) void {
        const self: *Self = @ptrCast(@alignCast(context.?));
        const api = mod.Gtk.running() orelse return;
        var runs: usize = 0;
        while (runs < max_dispatches and api.g_main_context_iteration(self.context, 0) != 0) runs += 1;
    }
};

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    // Nothing here does I/O to trace.
    _ = log;
}

test "the pump holds no context before GTK runs" {
    try std.testing.expect(GlibPump.shared().context == null);
}
