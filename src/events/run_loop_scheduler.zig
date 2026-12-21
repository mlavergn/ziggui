//! The main run loop as a zigrx scheduler: work any thread schedules runs on
//! the UI thread, in `Task.drain`, on the loop's clock.

const std = @import("std");
const log = std.log.scoped(.ziggui_run_loop_scheduler);
const mod = @import("module.zig");
const task = @import("task");
const zigrx = @import("zigrx");

/// The drain a `RunLoopScheduler` queues on zigtask, as a payload: run, it
/// drains; dropped unrun (the loop's queue discarded as it ends, no room to
/// queue it), it clears the scheduler's `drain_queued` so the next request
/// asks again rather than wait on a drain that will never come.
const RunLoopDrain = struct {
    const Self = @This();

    /// The scheduler it drains.
    scheduler: *RunLoopScheduler,

    /// Clears the request, as the drain will not come.
    ///
    /// - `self`: the drain.
    pub fn deinit(self: *Self) void {
        self.scheduler.drain_queued.store(false, .release);
    }

    /// Drains the scheduler on the UI thread.
    ///
    /// - `self`: the drain.
    fn run(self: *Self) void {
        self.scheduler.drain_queued.store(false, .release);
        _ = self.scheduler.drain();
    }
};

/// The main run loop as a zigrx scheduler (`RunLoop.main.scheduler()`), after
/// Combine's `.receive(on: RunLoop.main)`: `observeOn` with it moves a
/// stream's delivery to the UI thread, so a callback may touch app and view
/// state without a lock.
///
/// Any thread may schedule. Work goes into a queue ordered by due time; the
/// first item queued since the last drain asks zigtask for a drain on the UI
/// thread (`Task.main`), which wakes the loop through zigtask's waker, the
/// only wake path. The drain runs what was queued and due as it began, then
/// sets a timer (`Task.main` with `.after_ms`) for the earliest later item,
/// so delayed work wakes the loop as it falls due and nothing asks for a
/// frame meanwhile. Its clock is the loop's (`Task.time()`, the frame's
/// time), so headless runs and screenshots are deterministic; off the UI
/// thread it is that time plus what the monotonic clock says passed since
/// the UI thread last read it, so a delay asked for there counts from then,
/// not from the last pass.
///
/// `isCurrent` is true on the UI thread (`bind`), which drains this queue and
/// so must never wait on it.
pub const RunLoopScheduler = struct {
    const Self = @This();

    /// Guards `queue`, `sequence` and `stopping`; held only to change them.
    lock: mod.SpinLock = .{},
    /// The work waiting for the UI thread, earliest first.
    queue: Queue = .{},
    /// Scheduling order, breaking ties between items due at once.
    sequence: u64 = 0,
    /// Set by `stop`: new work is refused (its action released at once).
    stopping: bool = false,
    /// Whether a drain is queued on zigtask and not yet run, so a burst asks
    /// for one drain.
    drain_queued: std.atomic.Value(bool) = std.atomic.Value(bool).init(false),
    /// The timer that drains again as the earliest later item falls due;
    /// the UI thread's alone.
    timer: task.Task = .{},
    /// When `timer` is due, on the scheduler's clock; null with no timer.
    timer_due_ns: ?i96 = null,
    /// The drain queued on zigtask (`requestDrain`), one at a time.
    drain_request: RunLoopDrain = .{ .scheduler = &shared_scheduler },
    /// The `Io` the monotonic clock is read through, off the UI thread; set by `start`.
    io: ?std.Io = null,
    /// The loop's time as the UI thread last read it, in milliseconds.
    anchor_loop_ms: std.atomic.Value(u64) = std.atomic.Value(u64).init(0),
    /// The monotonic clock at that reading, in nanoseconds.
    anchor_real_ns: std.atomic.Value(i64) = std.atomic.Value(i64).init(0),

    /// The queue's ordering: due time, then scheduling order.
    const Queue = zigrx.TimerHeap(zigrx.ScheduledItem, zigrx.ScheduledItem.less);

    /// The dispatch table behind each queued item's handle.
    const item_delegate: zigrx.DisposableDelegate = .{ .dispose = Self.cancel, .destroy = Self.destroyItem };

    /// The scheduler's dispatch table.
    const delegate: zigrx.SchedulerDelegate = .{ .now = Self.now, .schedule = Self.schedule, .is_current = Self.isCurrent };

    /// Whether the calling thread is the UI thread (`bind`).
    threadlocal var bound: bool = false;

    /// The process's scheduler, the main run loop's.
    var shared_scheduler: Self = .{};

    /// The process's scheduler, the main run loop's (`RunLoop.main.scheduler()`).
    ///
    /// - Returns: the singleton.
    pub fn shared() *Self {
        return &shared_scheduler;
    }

    /// The scheduler as zigrx's interface, for `observeOn` and the time
    /// operators.
    ///
    /// - `self`: the scheduler.
    /// - Returns: the interface.
    pub fn scheduler(self: *Self) zigrx.Scheduler {
        return .{ .ctx = self, .delegate = &Self.delegate };
    }

    /// Accepts work again after a `stop`, and marks the calling thread as the
    /// UI thread: the one whose passes drain it. `Rx.start` calls it.
    ///
    /// - `self`: the scheduler.
    /// - `io`: the `Io` the monotonic clock is read through off the UI thread.
    pub fn start(self: *Self, io: std.Io) void {
        self.io = io;
        self.drain_queued.store(false, .release);
        self.lock.acquire();
        self.stopping = false;
        self.lock.release();
        Self.bound = true;
        self.anchor();
    }

    /// Refuses new work and releases whatever is queued, unrun, on the UI
    /// thread: `Rx.stop` calls it before the runtime ends, so nothing the
    /// runtime waits for is left queued here.
    ///
    /// - `self`: the scheduler.
    pub fn stop(self: *Self) void {
        log.debug("{s}:{d} :: {s}", .{ @src().file, @src().line, @src().fn_name });
        // Refused first, so nothing scheduled meanwhile asks for a drain.
        self.lock.acquire();
        self.stopping = true;
        self.lock.release();
        // The timer calls back into the scheduler; a queued drain is
        // dropped, which clears its request.
        task.Task.forget(self);
        task.Task.forget(&self.drain_request);
        self.timer = .{};
        self.timer_due_ns = null;
        // One at a time under the lock: a handle disposed on another thread
        // meanwhile runs `cancel`, which removes its item from this same queue.
        while (true) {
            self.lock.acquire();
            const item = self.queue.deleteMin() orelse {
                self.lock.release();
                break;
            };
            item.state = .finished;
            self.lock.release();
            item.action.release();
            item.disposable.release();
        }
        Self.bound = false;
    }

    /// Runs, on the UI thread, every action queued and due as the call
    /// began, then sets the timer for the earliest item left. Work scheduled
    /// meanwhile waits for the next drain, even when due at once, so a busy
    /// stream cannot hold a pass.
    ///
    /// - `self`: the scheduler.
    /// - Returns: how many actions ran.
    pub fn drain(self: *Self) usize {
        self.anchor();
        const ran = self.runDue();
        self.armTimer();
        return ran;
    }

    /// Whether the calling thread is the UI thread, the one whose passes
    /// drain this scheduler (`start`).
    ///
    /// - Returns: true on the UI thread.
    pub fn isMainThread() bool {
        return Self.bound;
    }

    /// Reports whether any work is queued, due or not.
    ///
    /// - `self`: the scheduler.
    /// - Returns: whether the queue holds anything.
    pub fn hasPending(self: *Self) bool {
        self.lock.acquire();
        defer self.lock.release();
        return !self.queue.isEmpty();
    }

    /// Runs every action queued and due as the call began (`drain`).
    ///
    /// - `self`: the scheduler.
    /// - Returns: how many actions ran.
    fn runDue(self: *Self) usize {
        const horizon = self.nowNanoseconds();
        var ran: usize = 0;
        self.lock.acquire();
        defer self.lock.release();
        // Items queued from here on have a later sequence number.
        const last_sequence = self.sequence;
        while (!self.stopping) {
            const top = self.queue.peek() orelse break;
            if (top.due > horizon or top.seq > last_sequence) break;
            _ = self.queue.deleteMin();
            top.state = .running;
            self.lock.release();
            const again = top.action.run();
            ran += 1;
            self.lock.acquire();
            if (again and !top.disposable.isDisposed() and !self.stopping) {
                if (top.period) |period| {
                    // Past the horizon, so this drain does not run it again.
                    top.due = @max(top.due + period, horizon + 1);
                    top.state = .queued;
                    self.queue.insert(top);
                    continue;
                }
            }
            top.state = .finished;
            self.lock.release();
            top.action.release();
            top.disposable.release();
            self.lock.acquire();
        }
        return ran;
    }

    /// Sets the timer for the earliest queued item not yet due, replacing
    /// the last; none with nothing queued. On the UI thread.
    ///
    /// - `self`: the scheduler.
    fn armTimer(self: *Self) void {
        const next_due: ?i96 = due: {
            self.lock.acquire();
            defer self.lock.release();
            const top = self.queue.peek() orelse break :due null;
            break :due top.due;
        };
        // The timer set already falls due then: it stands.
        if (next_due != null and self.timer_due_ns == next_due) return;
        self.timer.cancel();
        self.timer = .{};
        self.timer_due_ns = null;
        const due_ns = next_due orelse return;
        const now_ns = self.nowNanoseconds();
        // Due already (queued meanwhile): the drain it asked for runs it.
        if (due_ns <= now_ns) return;
        self.timer_due_ns = due_ns;
        const after_ms: u64 = @intCast(@divFloor(due_ns - now_ns + std.time.ns_per_ms - 1, std.time.ns_per_ms));
        self.timer = task.Task.main(.{ .context = @as(?*anyopaque, self), .function = Self.fallDue, .after_ms = after_ms, .task = task.Task{} });
    }

    /// Asks zigtask for a drain on the UI thread, once per burst: any thread.
    /// The request belongs to no task (`.task`), so a task that schedules
    /// here and is canceled never takes the drain with it.
    ///
    /// - `self`: the scheduler.
    fn requestDrain(self: *Self) void {
        if (self.drain_queued.swap(true, .acq_rel)) return;
        task.Task.main(.{ .payload = &self.drain_request, .function = RunLoopDrain.run, .task = task.Task{} });
    }

    /// The timer: the earliest item fell due, so drain (which sets the next).
    ///
    /// - `context`: the scheduler.
    fn fallDue(context: ?*anyopaque) void {
        const self: *Self = @ptrCast(@alignCast(context.?));
        self.timer = .{};
        self.timer_due_ns = null;
        _ = self.drain();
    }

    /// Notes the loop's time against the monotonic clock, on the UI thread,
    /// for `nowNanoseconds` off it.
    ///
    /// - `self`: the scheduler.
    fn anchor(self: *Self) void {
        const io = self.io orelse return;
        self.anchor_real_ns.store(@intCast(std.Io.Timestamp.now(io, .awake).nanoseconds), .release);
        self.anchor_loop_ms.store(task.Task.time(), .release);
    }

    /// The loop's clock in nanoseconds: the frame's time (`Task.time()`) on
    /// the UI thread; off it, the time the UI thread last read plus what the
    /// monotonic clock says passed since.
    ///
    /// - `self`: the scheduler.
    /// - Returns: the time.
    fn nowNanoseconds(self: *const Self) i96 {
        const loop_ns = @as(i96, task.Task.time()) * std.time.ns_per_ms;
        if (Self.bound) return loop_ns;
        const io = self.io orelse return loop_ns;
        const passed = @as(i96, std.Io.Timestamp.now(io, .awake).nanoseconds) - self.anchor_real_ns.load(.acquire);
        const anchored = @as(i96, self.anchor_loop_ms.load(.acquire)) * std.time.ns_per_ms + @max(passed, 0);
        return @max(loop_ns, anchored);
    }

    /// The scheduler's clock: the loop's, so timing follows the frame clock
    /// and stands still headless.
    ///
    /// - `context`: the scheduler.
    /// - Returns: the time.
    fn now(context: *anyopaque) std.Io.Timestamp {
        const self: *Self = @ptrCast(@alignCast(context));
        return .{ .nanoseconds = self.nowNanoseconds() };
    }

    /// Whether the calling thread must not wait for this scheduler: the UI
    /// thread, which drains it.
    ///
    /// - `context`: the scheduler.
    /// - Returns: true on the UI thread.
    fn isCurrent(context: *anyopaque) bool {
        _ = context;
        return Self.bound;
    }

    /// Queues `action` for the UI thread, from any thread.
    ///
    /// - `context`: the scheduler.
    /// - `after`: how long to wait first.
    /// - `period`: the interval between runs, or null to run once.
    /// - `action`: the work; taken over, and released even on failure.
    /// - Returns: a handle that cancels the work; an empty one once stopped;
    ///   `error.OutOfMemory` when it cannot be queued.
    fn schedule(context: *anyopaque, after: std.Io.Duration, period: ?std.Io.Duration, action: zigrx.Action) error{OutOfMemory}!zigrx.Subscription {
        const self: *Self = @ptrCast(@alignCast(context));
        // Work asked for at once is due at once, whatever the thread's clock
        // says; a delay counts from now, as this thread reads it.
        const due: i96 = if (after.nanoseconds <= 0) 0 else self.nowNanoseconds() + after.nanoseconds;
        const period_ns: ?i96 = if (period) |every| @max(every.nanoseconds, 1) else null;
        // Allocated off the lock; its sequence is set as it is queued.
        const item = zigrx.ScheduledItem.create(std.heap.smp_allocator, &Self.item_delegate, self, action, due, period_ns, 0) catch |err| {
            action.release();
            return err;
        };
        self.lock.acquire();
        if (self.stopping) {
            self.lock.release();
            item.state = .finished;
            action.release();
            // Both references: the queue's and the handle's, none handed out.
            item.disposable.release();
            item.disposable.release();
            return .empty;
        }
        self.sequence += 1;
        item.seq = self.sequence;
        self.queue.insert(item);
        self.lock.release();
        self.requestDrain();
        return zigrx.Subscription.adopt(&item.disposable);
    }

    /// Removes a queued item when its handle is disposed; a running one sees
    /// the disposal when its action returns.
    ///
    /// - `disposable`: the item's handle.
    fn cancel(disposable: *zigrx.Disposable) void {
        const item = zigrx.ScheduledItem.fromDisposable(disposable);
        const self: *Self = @ptrCast(@alignCast(item.owner));
        self.lock.acquire();
        if (item.state != .queued) {
            self.lock.release();
            return;
        }
        self.queue.remove(item);
        item.state = .finished;
        self.lock.release();
        item.action.release();
        item.disposable.release();
    }

    /// Frees an item once its last reference is gone.
    ///
    /// - `disposable`: the item's handle.
    fn destroyItem(disposable: *zigrx.Disposable) void {
        zigrx.ScheduledItem.fromDisposable(disposable).destroy();
    }
};

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    std.testing.refAllDecls(RunLoopScheduler);
}

/// An action recording its runs into a shared log.
const Probe = struct {
    const Self = @This();

    /// Where runs are recorded.
    order: *std.ArrayList(u8),
    /// The tag it records.
    tag: u8,
    /// How many runs before it stops repeating.
    limit: u32 = 1,
    /// How many times it ran.
    runs: u32 = 0,
    /// Whether it was released.
    released: bool = false,

    /// Records a run.
    ///
    /// - `self`: the probe.
    /// - Returns: whether it wants to run again (a periodic action).
    pub fn run(self: *Self) bool {
        self.order.appendAssumeCapacity(self.tag);
        self.runs += 1;
        return self.runs < self.limit;
    }

    /// Records its release.
    ///
    /// - `self`: the probe.
    pub fn release(self: *Self) void {
        self.released = true;
    }
};

test "run loop scheduler: work runs at the next drain, on the loop's clock, in order" {
    const scheduler = RunLoopScheduler.shared();
    scheduler.start(std.testing.io);
    defer scheduler.stop();
    task.Task.setTime(1000);
    defer task.Task.setTime(0);
    var buffer: [8]u8 = undefined;
    var order = std.ArrayList(u8).initBuffer(&buffer);
    var first = Probe{ .order = &order, .tag = 'a' };
    var second = Probe{ .order = &order, .tag = 'b' };
    var later = Probe{ .order = &order, .tag = 'z' };
    var first_handle = try scheduler.scheduler().schedule(zigrx.Action.from(Probe, &first));
    defer first_handle.release();
    var second_handle = try scheduler.scheduler().schedule(zigrx.Action.from(Probe, &second));
    defer second_handle.release();
    var later_handle = try scheduler.scheduler().scheduleAfter(std.Io.Duration.fromMilliseconds(500), zigrx.Action.from(Probe, &later));
    defer later_handle.release();
    try std.testing.expect(scheduler.scheduler().isCurrent());

    // Never inline: the pass's drain runs them, and sets the timer for the later one.
    try std.testing.expectEqual(@as(usize, 0), order.items.len);
    task.Task.drain();
    try std.testing.expectEqualStrings("ab", order.items);
    try std.testing.expect(first.released and second.released and !later.released);
    try std.testing.expectEqual(@as(?u64, 1500), task.Task.nextDue());
    task.Task.setTime(1500);
    task.Task.drain();
    try std.testing.expectEqualStrings("abz", order.items);
    try std.testing.expect(later.released);
    try std.testing.expectEqual(@as(?u64, null), task.Task.nextDue());
}

test "run loop scheduler: a disposed handle releases its action unrun, and a stop releases the rest" {
    const scheduler = RunLoopScheduler.shared();
    scheduler.start(std.testing.io);
    task.Task.setTime(0);
    var buffer: [4]u8 = undefined;
    var order = std.ArrayList(u8).initBuffer(&buffer);
    var dropped = Probe{ .order = &order, .tag = 'd' };
    var kept = Probe{ .order = &order, .tag = 'k' };
    var dropped_handle = try scheduler.scheduler().schedule(zigrx.Action.from(Probe, &dropped));
    dropped_handle.unsubscribe();
    try std.testing.expect(dropped.released);
    var kept_handle = try scheduler.scheduler().scheduleAfter(std.Io.Duration.fromSeconds(60), zigrx.Action.from(Probe, &kept));
    defer kept_handle.release();
    scheduler.stop();
    try std.testing.expect(kept.released);
    try std.testing.expectEqual(@as(usize, 0), order.items.len);
    // Stopped: new work is released at once.
    var refused = Probe{ .order = &order, .tag = 'r' };
    var refused_handle = try scheduler.scheduler().schedule(zigrx.Action.from(Probe, &refused));
    defer refused_handle.release();
    try std.testing.expect(refused.released);
    task.Task.drain();
    try std.testing.expectEqual(@as(usize, 0), order.items.len);
}

test "run loop scheduler: a periodic action runs once a drain until it stops" {
    const scheduler = RunLoopScheduler.shared();
    scheduler.start(std.testing.io);
    defer scheduler.stop();
    task.Task.setTime(0);
    defer task.Task.setTime(0);
    var buffer: [8]u8 = undefined;
    var order = std.ArrayList(u8).initBuffer(&buffer);
    var probe = Probe{ .order = &order, .tag = 'p', .limit = 3 };
    var handle = try scheduler.scheduler().schedulePeriodic(std.Io.Duration.zero, std.Io.Duration.fromMilliseconds(10), zigrx.Action.from(Probe, &probe));
    defer handle.release();
    task.Task.drain();
    for (1..3) |step| {
        task.Task.setTime(10 * step);
        task.Task.drain();
    }
    try std.testing.expectEqualStrings("ppp", order.items);
    try std.testing.expect(probe.released);
}

/// Schedules from its own thread.
const OffThread = struct {
    const Self = @This();

    /// Schedules `probe` on the run loop's scheduler.
    ///
    /// - `probe`: the action.
    /// - `handle`: where its handle goes.
    fn run(probe: *Probe, handle: *zigrx.Subscription) void {
        handle.* = RunLoopScheduler.shared().scheduler().schedule(zigrx.Action.from(Probe, probe)) catch return;
    }
};

test "run loop scheduler: work scheduled on another thread wakes the loop and runs on the UI thread" {
    const scheduler = RunLoopScheduler.shared();
    scheduler.start(std.testing.io);
    defer scheduler.stop();
    var buffer: [4]u8 = undefined;
    var order = std.ArrayList(u8).initBuffer(&buffer);
    var probe = Probe{ .order = &order, .tag = 'o' };
    var handle: zigrx.Subscription = .empty;
    const thread = try std.Thread.spawn(.{}, OffThread.run, .{ &probe, &handle });
    thread.join();
    defer handle.release();
    try std.testing.expect(task.Task.pending());
    task.Task.drain();
    try std.testing.expectEqualStrings("o", order.items);
}

test "run loop scheduler: a drain request dropped with zigtask's queue does not stop later drains" {
    const scheduler = RunLoopScheduler.shared();
    scheduler.start(std.testing.io);
    defer scheduler.stop();
    var buffer: [4]u8 = undefined;
    var order = std.ArrayList(u8).initBuffer(&buffer);
    var lost = Probe{ .order = &order, .tag = 'l' };
    var kept = Probe{ .order = &order, .tag = 'k' };
    var lost_handle = try scheduler.scheduler().schedule(zigrx.Action.from(Probe, &lost));
    defer lost_handle.release();
    // The loop ends: what zigtask held is dropped, the drain request with it.
    task.Task.discardQueued();
    var kept_handle = try scheduler.scheduler().schedule(zigrx.Action.from(Probe, &kept));
    defer kept_handle.release();
    task.Task.drain();
    try std.testing.expectEqualStrings("lk", order.items);
}
