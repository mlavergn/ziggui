//! The main run loop, as Core Foundation's: a source wakes it from any
//! thread, the loop takes what woke it. One atomic word holds the sources;
//! the runtime's poster wakes a sleeping loop once per batch, however many
//! wake it.

const std = @import("std");
const log = std.log.scoped(.ziggui_run_loop);
const mod = @import("module.zig");

/// The main run loop, after Core Foundation's (a source signalled, then
/// `CFRunLoopWakeUp`): `wake` from any thread says a source changed; `take`,
/// on the UI thread, says which since the last take. Scheduling work on it,
/// which Foundation's `RunLoop` also does (`perform`, timers), is `Task.main`
/// and its `.after_ms`. A source
/// keeps what changed in its own state (an atomic, a mailbox with its own
/// lock) and the main thread reads it after `take`, so no lock is shared
/// between sources and nothing runs app code on another thread.
///
/// The runtime installs the poster (`setPoster`), which wakes a loop asleep
/// in its wait; headless and in tests there is none and `wake` only records.
/// One per process (`main`).
///
/// Never wake it from a real-time thread (an audio callback): the poster takes
/// the runtime's event-queue lock. Sources that change continuously (a
/// playback position, recording levels) ask for frames at their rate
/// (`FrameClock.requestFrameAt`) instead.
pub const RunLoop = struct {
    const Self = @This();

    /// The sources that woke it since the last `take`, one bit each.
    pending: std.atomic.Value(u32) = std.atomic.Value(u32).init(0),

    /// What wakes the loop, installed by the runtime while it runs; null
    /// headless and in tests.
    poster: std.atomic.Value(?*const fn () void) = std.atomic.Value(?*const fn () void).init(null),
    /// How many threads are inside the poster now, so `setPoster` can wait
    /// them out before the runtime tears down what the poster calls.
    posting: std.atomic.Value(u32) = std.atomic.Value(u32).init(0),

    /// The process's main run loop, the UI thread's: what every source wakes
    /// and the loop takes (Core Foundation's `CFRunLoopGetMain()`).
    pub var main: Self = .{};

    /// Says `source` changed, from any thread: records it, and wakes the
    /// loop when nothing was pending (one wake per batch, as the loop takes
    /// the whole batch at once). Never blocks on another poster.
    ///
    /// - `self`: the run loop.
    /// - `source`: what changed.
    pub fn wake(self: *Self, source: mod.RunLoopSource) void {
        const previous = self.pending.fetchOr(source.bit(), .acq_rel);
        if (previous != 0) return;
        // Counted in before the poster is read, sequentially consistent with
        // `setPoster`'s store and wait: a poster read here is waited for there.
        _ = self.posting.fetchAdd(1, .seq_cst);
        defer _ = self.posting.fetchSub(1, .release);
        if (self.poster.load(.seq_cst)) |poster| poster();
    }

    /// Takes the sources that woke it since the last take, leaving none: the
    /// UI thread calls it once a pass, before reading what changed. A wake that
    /// comes after it wakes the loop again.
    ///
    /// - `self`: the run loop.
    /// - Returns: the sources.
    pub fn take(self: *Self) mod.RunLoopSources {
        return .{ .bits = self.pending.swap(0, .acq_rel) };
    }

    /// Whether anything woke it and is not yet taken, without taking it.
    ///
    /// - `self`: the run loop.
    /// - Returns: true when a source is pending.
    pub fn isPending(self: *const Self) bool {
        return self.pending.load(.acquire) != 0;
    }

    /// A library's change hook that wakes the main run loop (`.app`), for state
    /// a library keeps and the UI reads: a library cannot import ziggui, so
    /// it declares its own hook type, any struct with
    /// `context: ?*anyopaque` and `function: *const fn (?*anyopaque) void`,
    /// and the app fills it here instead of writing a one-line wake.
    ///
    /// - `Hook`: the library's hook type.
    /// - Returns: the hook, its function waking the main run loop (`.app`).
    pub fn waker(comptime Hook: type) Hook {
        return .{ .context = null, .function = Self.wakeMain };
    }

    /// Installs what wakes the loop; the runtime sets it as its loop starts
    /// and clears it as the loop ends. Returns once no thread is still in the
    /// poster it replaced, so the runtime may tear down what that poster
    /// calls (SDL's event queue) as soon as this returns, though a task
    /// still running wakes the loop meanwhile.
    ///
    /// - `self`: the run loop.
    /// - `poster`: wakes the loop from any thread; null for none.
    pub fn setPoster(self: *Self, poster: ?*const fn () void) void {
        self.poster.store(poster, .seq_cst);
        // Sequentially consistent, as the store above and `wake`'s count and read are: an
        // acquire load here could be ordered before the store and miss a wake in flight.
        while (self.posting.load(.seq_cst) != 0) std.atomic.spinLoopHint();
    }

    /// A hook's function: wakes the main run loop (`.app`).
    ///
    /// - `context`: unused.
    fn wakeMain(context: ?*anyopaque) void {
        _ = context;
        Self.main.wake(.app);
    }
};

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    std.testing.refAllDecls(RunLoop);
    // Nothing here does I/O to trace.
    _ = log;
}

/// Counts the wakes a test's run loop's poster makes.
const Wakes = struct {
    const Self = @This();

    /// How many wakes.
    var count = std.atomic.Value(u32).init(0);

    /// One wake: the test's poster.
    fn wake() void {
        _ = Self.count.fetchAdd(1, .monotonic);
    }
};

test "run loop: wakes before a take wake it once, and a wake after it wakes it again" {
    var run_loop = RunLoop{};
    Wakes.count.store(0, .monotonic);
    run_loop.setPoster(Wakes.wake);

    run_loop.wake(.player);
    run_loop.wake(.tray);
    run_loop.wake(.player);
    try std.testing.expectEqual(@as(u32, 1), Wakes.count.load(.monotonic));
    try std.testing.expect(run_loop.isPending());

    const taken = run_loop.take();
    try std.testing.expect(taken.contains(.player) and taken.contains(.tray) and !taken.contains(.app));
    try std.testing.expect(!run_loop.isPending() and run_loop.take().isEmpty());

    // Nothing is lost across a take: the next wake wakes it again.
    run_loop.wake(.app);
    try std.testing.expectEqual(@as(u32, 2), Wakes.count.load(.monotonic));
    try std.testing.expect(run_loop.take().contains(.app));
}

test "run loop: without a poster a wake only records" {
    var run_loop = RunLoop{};
    run_loop.wake(.notification);
    try std.testing.expect(run_loop.take().contains(.notification));
}

test "run loop: threads waking it at once lose nothing" {
    var run_loop = RunLoop{};
    Wakes.count.store(0, .monotonic);
    run_loop.setPoster(Wakes.wake);
    const Poster = struct {
        const Self = @This();

        /// Wakes it as `source` a thousand times.
        ///
        /// - `target`: the run loop.
        /// - `source`: who wakes it.
        fn run(target: *RunLoop, source: mod.RunLoopSource) void {
            for (0..1000) |_| target.wake(source);
        }
    };
    const sources = [_]mod.RunLoopSource{ .player, .sound, .web, .window };
    var threads: [sources.len]std.Thread = undefined;
    for (&threads, sources) |*thread, source| thread.* = try std.Thread.spawn(.{}, Poster.run, .{ &run_loop, source });
    for (threads) |thread| thread.join();

    const taken = run_loop.take();
    for (sources) |source| try std.testing.expect(taken.contains(source));
    // Never taken meanwhile, so the batch woke the loop once.
    try std.testing.expectEqual(@as(u32, 1), Wakes.count.load(.monotonic));
}

test "run loop: a waker fills a library's hook type with a wake" {
    // A library's change hook, as a library declares it.
    const Hook = struct {
        const Self = @This();

        // What `function` gets back.
        context: ?*anyopaque = null,
        // Told of a change.
        function: *const fn (?*anyopaque) void,
    };
    const hook = RunLoop.waker(Hook);
    _ = RunLoop.main.take();
    hook.function(hook.context);
    try std.testing.expect(RunLoop.main.take().contains(.app));
}

/// A poster that dawdles, to catch `setPoster` returning while one is inside it.
const SlowPoster = struct {
    const Self = @This();

    /// Whether a post is inside the poster.
    var inside = std.atomic.Value(bool).init(false);
    /// Whether a post was inside it once `setPoster(null)` returned.
    var overlapped = std.atomic.Value(bool).init(false);

    /// The poster: marks itself inside for a moment.
    fn post() void {
        Self.inside.store(true, .seq_cst);
        for (0..200) |_| std.atomic.spinLoopHint();
        Self.inside.store(false, .seq_cst);
    }

    /// Wakes `run_loop` many times, taking between so each wake posts.
    ///
    /// - `run_loop`: the run loop.
    fn hammer(run_loop: *RunLoop) void {
        for (0..2000) |_| {
            run_loop.wake(.app);
            _ = run_loop.take();
        }
    }
};

test "run loop: once the poster is cleared, no wake is still inside it" {
    var run_loop = RunLoop{};
    run_loop.setPoster(SlowPoster.post);
    const thread = try std.Thread.spawn(.{}, SlowPoster.hammer, .{&run_loop});
    for (0..2000) |_| std.atomic.spinLoopHint();
    run_loop.setPoster(null);
    if (SlowPoster.inside.load(.seq_cst)) SlowPoster.overlapped.store(true, .seq_cst);
    thread.join();
    try std.testing.expect(!SlowPoster.overlapped.load(.seq_cst));
}
