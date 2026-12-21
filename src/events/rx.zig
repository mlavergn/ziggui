//! The process's zigrx runtime: the one ziggui's streams and an app's run on,
//! started with the loop (or a test) and ended before the loop's teardown.

const std = @import("std");
const log = std.log.scoped(.ziggui_rx);
const mod = @import("module.zig");
const zigrx = @import("zigrx");

/// The process's zigrx runtime (`Rx.shared()`), which ziggui's subjects
/// (`PassthroughSubject`, `CurrentValueSubject`, `Observable.publisher`) and
/// an app's own streams make their subjects on.
///
/// `App.run` starts it from the app's `std.Io` as its loop starts, and stops
/// it as the loop ends, after the backends that publish from other threads
/// are gone; an app that subscribes before the loop (`App`'s publishers)
/// starts it itself first, on the thread that runs the loop, and stops it
/// after `App.run` returns, the loop leaving it running. A test starts its
/// own over `std.testing.io`. Its default
/// scheduler is the main run loop's (`RunLoop.main.scheduler()`), so time
/// operators given no scheduler run on the UI thread on the loop's clock,
/// and its subjects deliver synchronously, as RxJS's do: on the publishing
/// thread, a subscriber asking for the UI thread with
/// `.observeOn(RunLoop.main.scheduler(), .{})`. The UI thread is told never
/// to wait for room in a full queue (`zigrx.Backlog.forbidWaiting`), as it
/// drains the scheduler a waiting thread would wait on.
///
/// Before `start` and after `stop` there is none: publishers return
/// `error.RuntimeClosed` and sends do nothing, as a service without its
/// backend does nothing.
pub const Rx = struct {
    const Self = @This();

    /// The runtime, valid while `running`; at one address for its life.
    runtime_storage: zigrx.Runtime = undefined,
    /// Whether the runtime runs: set by `start`, cleared first by `stop`.
    running: std.atomic.Value(bool) = std.atomic.Value(bool).init(false),
    /// How many threads are inside a send (`enter` to `leave`), so `stop`
    /// waits them out before the runtime frees the subjects they send into.
    inside: std.atomic.Value(u32) = std.atomic.Value(u32).init(0),
    /// Bumped by each `start`: a subject made on an earlier runtime is
    /// known stale by it and made again.
    generation: std.atomic.Value(u64) = std.atomic.Value(u64).init(0),

    /// The process's runtime.
    var shared_rx: Self = .{};

    /// The process's runtime.
    ///
    /// - Returns: the singleton.
    pub fn shared() *Self {
        return &shared_rx;
    }

    /// Starts the runtime on the calling thread, the UI thread: its default
    /// scheduler the main run loop's, its subjects delivering synchronously.
    ///
    /// - `self`: the runtime.
    /// - `allocator`: allocator for the runtime; thread-safe.
    /// - `io`: the app's `std.Io`.
    /// - Returns: nothing; propagates the runtime's start-up failure.
    pub fn start(self: *Self, allocator: std.mem.Allocator, io: std.Io) !void {
        log.debug("{s}:{d} :: {s}", .{ @src().file, @src().line, @src().fn_name });
        std.debug.assert(!self.running.load(.acquire));
        const scheduler = mod.RunLoopScheduler.shared();
        scheduler.start(io);
        errdefer scheduler.stop();
        self.runtime_storage = try zigrx.Runtime.init(allocator, io, .{ .scheduler = scheduler.scheduler(), .delivery = .synchronous });
        zigrx.Backlog.forbidWaiting();
        _ = self.generation.fetchAdd(1, .acq_rel);
        self.running.store(true, .seq_cst);
    }

    /// Stops the runtime, on the thread that started it: no send starts
    /// after it begins, it waits out those in flight, releases the work
    /// queued on the main run loop's scheduler, then ends the runtime, which
    /// cancels every subscription still live. Does nothing when not running.
    ///
    /// - `self`: the runtime.
    pub fn stop(self: *Self) void {
        log.debug("{s}:{d} :: {s}", .{ @src().file, @src().line, @src().fn_name });
        if (!self.running.swap(false, .seq_cst)) return;
        // Sequentially consistent with `enter`'s count and read, as
        // `RunLoop.setPoster` is with `wake`: a send that saw it running is
        // waited for here.
        while (self.inside.load(.seq_cst) != 0) std.atomic.spinLoopHint();
        mod.RunLoopScheduler.shared().stop();
        self.runtime_storage.deinit();
        zigrx.Backlog.allowWaiting();
    }

    /// The runtime, to make subjects and streams on, on the UI thread.
    ///
    /// - `self`: the runtime.
    /// - Returns: it; `error.RuntimeClosed` when none runs.
    pub fn runtime(self: *Self) error{RuntimeClosed}!*zigrx.Runtime {
        if (!self.running.load(.acquire)) return error.RuntimeClosed;
        return &self.runtime_storage;
    }

    /// Whether the runtime runs.
    ///
    /// - `self`: the runtime.
    /// - Returns: true between `start` and `stop`.
    pub fn isRunning(self: *const Self) bool {
        return self.running.load(.acquire);
    }

    /// The runtime's generation: bumped by each `start`, so a subject made
    /// on an earlier runtime is known stale.
    ///
    /// - `self`: the runtime.
    /// - Returns: the generation.
    pub fn currentGeneration(self: *const Self) u64 {
        return self.generation.load(.acquire);
    }

    /// Enters a send from any thread: the runtime stays up until `leave`.
    ///
    /// - `self`: the runtime.
    /// - Returns: the runtime's generation while it runs, to check a subject
    ///   against; null when none runs (nothing entered).
    pub fn enter(self: *Self) ?u64 {
        // Counted in before the flag is read, sequentially consistent with
        // `stop`'s store and wait.
        _ = self.inside.fetchAdd(1, .seq_cst);
        if (!self.running.load(.seq_cst)) {
            _ = self.inside.fetchSub(1, .release);
            return null;
        }
        return self.generation.load(.acquire);
    }

    /// Leaves a send `enter` began.
    ///
    /// - `self`: the runtime.
    pub fn leave(self: *Self) void {
        _ = self.inside.fetchSub(1, .release);
    }
};

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    std.testing.refAllDecls(Rx);
}

test "rx: no runtime before start or after stop, and each start is a new generation" {
    const rx = Rx.shared();
    try std.testing.expectError(error.RuntimeClosed, rx.runtime());
    try std.testing.expectEqual(@as(?u64, null), rx.enter());
    try rx.start(std.testing.allocator, std.testing.io);
    const first = rx.currentGeneration();
    try std.testing.expect(rx.isRunning());
    _ = try rx.runtime();
    try std.testing.expectEqual(@as(?u64, first), rx.enter());
    rx.leave();
    // The UI thread never waits for room.
    try std.testing.expect(zigrx.Backlog.isWaitingForbidden());
    rx.stop();
    try std.testing.expect(!zigrx.Backlog.isWaitingForbidden());
    try std.testing.expectError(error.RuntimeClosed, rx.runtime());
    try rx.start(std.testing.allocator, std.testing.io);
    defer rx.stop();
    try std.testing.expect(rx.currentGeneration() != first);
}
