//! The one thread that waits on file descriptors for the Linux loop: GLib's
//! (GTK's, WebKit's) once GTK runs, the D-Bus connections (the tray item,
//! the notifications) and `AppInstance`'s activation pipe. SDL's wait wakes
//! only for SDL's events, so around each wait the loop calls `beforeWait`,
//! which runs what the sources have ready and hands their descriptors to
//! the watcher, and `afterWait`, which takes them back and runs what came.
//! The watcher polls them while SDL waits, and when one is ready (or a
//! source's timer is due) posts an SDL event of its own (`isWake`), which
//! ends the wait without asking for a frame. Every source's work runs on
//! the UI thread; a source that changed something the window shows
//! signals the loop itself (`RunLoop`).
//!
//! The two threads hand over through eventfds: `go` (the descriptors are
//! the watcher's), `done` (they are the loop's again) and `interrupt` (stop
//! polling now), so the descriptor set is only ever read by one of them.

const std = @import("std");
const log = std.log.scoped(.ziggui_descriptor_watcher);
const mod = @import("module.zig");
const sdl = @import("../module.zig");
const sdl_c = @import("sdl_c");

/// The Linux loop's descriptor watcher. One per process (`shared`); its
/// thread starts at the first wait with a source registered.
pub const DescriptorWatcher = struct {
    const Self = @This();

    /// The most sources watched.
    const max_sources = 8;

    /// How long a wait lasts at most when the watcher's thread did not
    /// start, in milliseconds: the sources are then run around every wait,
    /// on this timer.
    const unwatched_wait_ms = 10;

    /// `EFD_CLOEXEC`.
    const eventfd_cloexec: c_uint = 0o2000000;

    /// `EFD_NONBLOCK`.
    const eventfd_nonblock: c_uint = 0o4000;

    /// The descriptors the watcher polls during a wait.
    set: mod.DescriptorSet = .{},

    /// The sources; the first `source_count` are set.
    sources: [max_sources]mod.WatchedSource = undefined,

    /// How many of `sources` are set.
    source_count: usize = 0,

    /// Signalled when the descriptors are the watcher's to poll.
    go: c_int = -1,

    /// Signalled when the watcher is done with them.
    done: c_int = -1,

    /// Signalled to cut the watcher's poll short.
    interrupt: c_int = -1,

    /// The SDL event type the watcher posts; 0 while it is not running.
    wake_type: u32 = 0,

    /// Whether the thread's start was tried (once).
    start_tried: bool = false,

    /// The watcher holds the descriptors now.
    watching: bool = false,

    /// The process's watcher.
    var shared_watcher: Self = .{};

    /// The process's watcher.
    ///
    /// - Returns: the shared watcher.
    pub fn shared() *Self {
        return &shared_watcher;
    }

    /// Watches a source from the next wait on, on the UI thread. One past
    /// `max_sources` is dropped, logged.
    ///
    /// - `self`: the watcher.
    /// - `source`: the source.
    pub fn register(self: *Self, source: mod.WatchedSource) void {
        if (self.source_count == max_sources) return log.warn("a source is not watched: {d} are already", .{max_sources});
        self.sources[self.source_count] = source;
        self.source_count += 1;
    }

    /// Runs what the sources have ready, then lets the watcher poll their
    /// descriptors while SDL waits. The loop calls it before each wait. When
    /// the thread did not start, the sources run around every wait instead,
    /// and the wait is kept short so their sockets and timers are still served.
    ///
    /// - `self`: the watcher.
    /// - Returns: the longest the wait may last, in milliseconds, or null for
    ///   no limit (the watcher wakes the loop).
    pub fn beforeWait(self: *Self) ?u32 {
        if (self.source_count == 0) return null;
        if (!self.start_tried) self.start();
        if (self.wake_type == 0) {
            self.dispatchAll();
            return unwatched_wait_ms;
        }
        if (self.watching) return null;
        self.dispatchAll();
        self.set = .{};
        for (self.sources[0..self.source_count]) |source| source.prepare(source.context, &self.set);
        self.set.descriptors[self.set.count] = .{ .fd = self.interrupt, .events = mod.DescriptorSet.poll_in, .revents = 0 };
        self.watching = true;
        Self.signal(self.go);
        return null;
    }

    /// Takes the descriptors back from the watcher, then runs what the
    /// sources have ready (only the latter when the thread did not start).
    /// The loop calls it after each wait.
    ///
    /// - `self`: the watcher.
    pub fn afterWait(self: *Self) void {
        if (self.source_count == 0) return;
        if (self.wake_type == 0) return self.dispatchAll();
        if (!self.watching) return;
        Self.signal(self.interrupt);
        Self.take(self.done);
        // The watcher is done: whatever it left of the interrupt goes.
        Self.take(self.interrupt);
        self.watching = false;
        self.dispatchAll();
    }

    /// Reports whether an SDL event is the watcher's: it ends a wait for the
    /// sources and asks for no frame.
    ///
    /// - `self`: the watcher.
    /// - `event_type`: the event's type.
    /// - Returns: true for the watcher's event.
    pub fn isWake(self: *const Self, event_type: u32) bool {
        return self.wake_type != 0 and event_type == self.wake_type;
    }

    /// Makes the eventfds and the wake event and starts the thread, once; a
    /// failure is logged, and the sources then run on a timer.
    ///
    /// - `self`: the watcher.
    fn start(self: *Self) void {
        self.start_tried = true;
        log.debug("{s}:{d} :: {s}", .{ @src().file, @src().line, @src().fn_name });
        const event_type = sdl_c.SDL_RegisterEvents(1);
        if (event_type == 0) return log.warn("the descriptor watcher has no event type; its sources run on a timer", .{});
        self.go = std.c.eventfd(0, eventfd_cloexec);
        self.done = std.c.eventfd(0, eventfd_cloexec);
        self.interrupt = std.c.eventfd(0, eventfd_cloexec | eventfd_nonblock);
        if (self.go < 0 or self.done < 0 or self.interrupt < 0) {
            log.warn("the descriptor watcher has no eventfds; its sources run on a timer", .{});
            return self.closeDescriptors();
        }
        const thread = std.Thread.spawn(.{}, Self.watch, .{self}) catch |err| {
            log.warn("the descriptor watcher has no thread ({s}); its sources run on a timer", .{@errorName(err)});
            return self.closeDescriptors();
        };
        thread.detach();
        // Set last: the sources run on a timer unless the thread runs.
        self.wake_type = event_type;
    }

    /// Runs every source's ready work.
    ///
    /// - `self`: the watcher.
    fn dispatchAll(self: *Self) void {
        for (self.sources[0..self.source_count]) |source| source.dispatch(source.context);
    }

    /// The watcher thread: polls each set of descriptors it is handed,
    /// posting the wake event when a source has work or a timer is due (not
    /// when interrupted), and hands them back.
    ///
    /// - `self`: the watcher.
    fn watch(self: *Self) void {
        while (true) {
            Self.take(self.go);
            const result = std.c.poll(@ptrCast(&self.set.descriptors), @intCast(self.set.count + 1), self.set.timeout_ms);
            const interrupted = result > 0 and (self.set.descriptors[self.set.count].revents & mod.DescriptorSet.poll_in) != 0;
            if (!interrupted) {
                var event = std.mem.zeroes(sdl_c.SDL_Event);
                event.type = self.wake_type;
                _ = sdl_c.SDL_PushEvent(&event);
            }
            Self.signal(self.done);
        }
    }

    /// Closes the eventfds a failed start made, leaving none open.
    ///
    /// - `self`: the watcher.
    fn closeDescriptors(self: *Self) void {
        for ([_]*c_int{ &self.go, &self.done, &self.interrupt }) |descriptor| {
            if (descriptor.* >= 0 and std.c.close(descriptor.*) != 0) log.warn("an eventfd was not closed: {s}", .{@tagName(std.c.errno(@as(c_int, -1)))});
            descriptor.* = -1;
        }
    }

    /// Adds one to an eventfd's count, waking a reader.
    ///
    /// - `descriptor`: the eventfd.
    fn signal(descriptor: c_int) void {
        const one: u64 = 1;
        _ = std.c.write(descriptor, std.mem.asBytes(&one), @sizeOf(u64));
    }

    /// Reads an eventfd's count to zero, blocking until it is set unless the
    /// eventfd is non-blocking.
    ///
    /// - `descriptor`: the eventfd.
    fn take(descriptor: c_int) void {
        var count: u64 = 0;
        _ = std.c.read(descriptor, std.mem.asBytes(&count), @sizeOf(u64));
    }
};

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
}

test "the watcher does nothing with no source" {
    // Its eventfds and poll are Linux's.
    if (comptime sdl.os_tag != .linux) return error.SkipZigTest;
    var watcher = DescriptorWatcher{};
    try std.testing.expectEqual(@as(?u32, null), watcher.beforeWait());
    watcher.afterWait();
    try std.testing.expect(!watcher.watching and !watcher.start_tried);
    try std.testing.expect(!watcher.isWake(sdl_c.SDL_EVENT_USER));
}

test "the watcher wakes for a readable source and runs it on the calling thread" {
    if (comptime sdl.os_tag != .linux) return error.SkipZigTest;
    const Pipe = struct {
        const Self = @This();

        /// The pipe: read end, then write end.
        ends: [2]std.c.fd_t = .{ -1, -1 },
        /// The bytes `dispatch` read.
        read_bytes: usize = 0,

        /// Adds the read end.
        ///
        /// - `context`: the pipe.
        /// - `set`: the wait's descriptors.
        fn prepare(context: ?*anyopaque, set: *mod.DescriptorSet) void {
            const self: *Self = @ptrCast(@alignCast(context.?));
            set.add(self.ends[0], mod.DescriptorSet.poll_in);
        }

        /// Reads what came, without blocking.
        ///
        /// - `context`: the pipe.
        fn dispatch(context: ?*anyopaque) void {
            const self: *Self = @ptrCast(@alignCast(context.?));
            var sink: [8]u8 = undefined;
            while (true) {
                const count = std.c.read(self.ends[0], &sink, sink.len);
                if (count <= 0) return;
                self.read_bytes += @intCast(count);
            }
        }
    };
    var pipe = Pipe{};
    try std.testing.expectEqual(@as(c_int, 0), std.c.pipe(&pipe.ends));
    defer for (pipe.ends) |end| {
        _ = std.c.close(end);
    };
    try std.testing.expect(std.c.fcntl(pipe.ends[0], std.c.F.SETFL, @as(c_int, @bitCast(std.c.O{ .NONBLOCK = true }))) == 0);

    var watcher = DescriptorWatcher{};
    watcher.register(.{ .context = &pipe, .prepare = Pipe.prepare, .dispatch = Pipe.dispatch });
    try std.testing.expectEqual(@as(?u32, null), watcher.beforeWait());
    try std.testing.expect(watcher.watching);
    try std.testing.expect(std.c.write(pipe.ends[1], "ab", 2) == 2);
    watcher.afterWait();
    try std.testing.expect(!watcher.watching);
    try std.testing.expectEqual(@as(usize, 2), pipe.read_bytes);
}
