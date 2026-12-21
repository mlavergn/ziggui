//! The main run loop, as Core Foundation's: anything on any thread wakes it,
//! the loop takes the wake. One atomic word of wake bits (a change, work
//! for the UI thread); the runtime's poster wakes a sleeping loop once per
//! batch, however many wake it.

const std = @import("std");
const log = std.log.scoped(.ziggui_run_loop);
const mod = @import("module.zig");
const zigrx = @import("zigrx");

/// The main run loop, after Core Foundation's (`CFRunLoopWakeUp`): `wake`
/// from any thread says something the window shows changed; `take`, on the
/// UI thread, says whether anything did since the last take. What changed is
/// carried by streams (zigrx subjects, `RunLoop.main.scheduler()`) and work
/// handed to the UI thread (`Task.main`, which wakes it through zigtask's
/// waker); a wake alone only asks for a pass. A source keeps what changed in
/// its own state and the main thread reads it as the pass builds, so no lock
/// is shared between sources and nothing runs app code on another thread.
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

    /// What woke it since the last take: `changed_bit` (`wake`), `work_bit`
    /// (`wakeForWork`).
    pending: std.atomic.Value(u8) = std.atomic.Value(u8).init(0),

    /// What wakes the loop, installed by the runtime while it runs; null
    /// headless and in tests.
    poster: std.atomic.Value(?*const fn () void) = std.atomic.Value(?*const fn () void).init(null),
    /// How many threads are inside the poster now, so `setPoster` can wait
    /// them out before the runtime tears down what the poster calls.
    posting: std.atomic.Value(u32) = std.atomic.Value(u32).init(0),

    /// `wake`'s bit: something the window shows changed.
    const changed_bit: u8 = 1;
    /// `wakeForWork`'s bit: work waits for the UI thread.
    const work_bit: u8 = 2;

    /// The process's main run loop, the UI thread's: what every source wakes
    /// and the loop takes (Core Foundation's `CFRunLoopGetMain()`).
    pub var main: Self = .{};

    /// Says something the window shows changed, from any thread: records
    /// it, and wakes the loop when nothing was pending (one wake per batch,
    /// as the loop takes the whole batch at once); the pass draws. Never
    /// blocks on another poster.
    ///
    /// - `self`: the run loop.
    pub fn wake(self: *Self) void {
        self.post(changed_bit);
    }

    /// Says work waits for the UI thread (zigtask's waker: work queued with
    /// `Task.main`, a task returned to be reaped), from any thread: the pass
    /// drains it and draws only when the drain ran something.
    ///
    /// - `self`: the run loop.
    pub fn wakeForWork(self: *Self) void {
        self.post(work_bit);
    }

    /// Takes the wakes since the last take, leaving none: the UI thread calls
    /// it once a pass. A wake that comes after it wakes the loop again.
    ///
    /// - `self`: the run loop.
    /// - Returns: what woke it.
    pub fn takeWakes(self: *Self) mod.RunLoopWakes {
        const bits = self.pending.swap(0, .acq_rel);
        return .{ .changed = (bits & changed_bit) != 0, .work = (bits & work_bit) != 0 };
    }

    /// Takes the wakes since the last take, leaving none (`takeWakes`).
    ///
    /// - `self`: the run loop.
    /// - Returns: whether anything woke it.
    pub fn take(self: *Self) bool {
        const wakes = self.takeWakes();
        return wakes.changed or wakes.work;
    }

    /// Whether anything woke it and is not yet taken, without taking it.
    ///
    /// - `self`: the run loop.
    /// - Returns: true when a wake is pending.
    pub fn isPending(self: *const Self) bool {
        return self.pending.load(.acquire) != 0;
    }

    /// A library's change hook that wakes the main run loop, for state a
    /// library keeps and the UI reads: a library cannot import ziggui, so
    /// it declares its own hook type, any struct with
    /// `context: ?*anyopaque` and `function: *const fn (?*anyopaque) void`,
    /// and the app fills it here instead of writing a one-line wake.
    ///
    /// - `Hook`: the library's hook type.
    /// - Returns: the hook, its function waking the main run loop.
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

    /// The run loop as a zigrx scheduler, after Combine's
    /// `.receive(on: RunLoop.main)`: `.observeOn(RunLoop.main.scheduler(), .{})`
    /// delivers a stream on the UI thread, at the next pass, on the loop's
    /// clock (`RunLoopScheduler`).
    ///
    /// - `self`: the run loop; only `main` has one.
    /// - Returns: the scheduler.
    pub fn scheduler(self: *Self) zigrx.Scheduler {
        std.debug.assert(self == &Self.main);
        return mod.RunLoopScheduler.shared().scheduler();
    }

    /// Records `bit`, and wakes the loop when nothing was pending.
    ///
    /// - `self`: the run loop.
    /// - `bit`: what woke it.
    fn post(self: *Self, bit: u8) void {
        if (self.pending.fetchOr(bit, .acq_rel) != 0) return;
        // Counted in before the poster is read, sequentially consistent with
        // `setPoster`'s store and wait: a poster read here is waited for there.
        _ = self.posting.fetchAdd(1, .seq_cst);
        defer _ = self.posting.fetchSub(1, .release);
        if (self.poster.load(.seq_cst)) |poster| poster();
    }

    /// A hook's function: wakes the main run loop.
    ///
    /// - `context`: unused.
    fn wakeMain(context: ?*anyopaque) void {
        _ = context;
        Self.main.wake();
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

    run_loop.wake();
    run_loop.wake();
    run_loop.wake();
    try std.testing.expectEqual(@as(u32, 1), Wakes.count.load(.monotonic));
    try std.testing.expect(run_loop.isPending());

    try std.testing.expect(run_loop.take());
    try std.testing.expect(!run_loop.isPending() and !run_loop.take());

    // Nothing is lost across a take: the next wake wakes it again.
    run_loop.wake();
    try std.testing.expectEqual(@as(u32, 2), Wakes.count.load(.monotonic));
    try std.testing.expect(run_loop.take());
}

test "run loop: a wake for work and a change are told apart, and taken together" {
    var run_loop = RunLoop{};
    Wakes.count.store(0, .monotonic);
    run_loop.setPoster(Wakes.wake);
    run_loop.wakeForWork();
    run_loop.wake();
    try std.testing.expectEqual(@as(u32, 1), Wakes.count.load(.monotonic));
    const wakes = run_loop.takeWakes();
    try std.testing.expect(wakes.changed and wakes.work);
    run_loop.wakeForWork();
    const work_only = run_loop.takeWakes();
    try std.testing.expect(!work_only.changed and work_only.work);
    try std.testing.expect(!run_loop.isPending());
}

test "run loop: without a poster a wake only records" {
    var run_loop = RunLoop{};
    run_loop.wake();
    try std.testing.expect(run_loop.take());
}

test "run loop: threads waking it at once lose nothing" {
    var run_loop = RunLoop{};
    Wakes.count.store(0, .monotonic);
    run_loop.setPoster(Wakes.wake);
    const Poster = struct {
        const Self = @This();

        /// Wakes it a thousand times.
        ///
        /// - `target`: the run loop.
        fn run(target: *RunLoop) void {
            for (0..1000) |_| target.wake();
        }
    };
    var threads: [4]std.Thread = undefined;
    for (&threads) |*thread| thread.* = try std.Thread.spawn(.{}, Poster.run, .{&run_loop});
    for (threads) |thread| thread.join();

    try std.testing.expect(run_loop.take());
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
    try std.testing.expect(RunLoop.main.take());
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
            run_loop.wake();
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
