//! The Concurrency section's card: a task started from the UI on a background
//! thread (`Task.init`, or `Task.detached`), its progress handed back to the
//! UI thread (`Task.main`), and Cancel.

const std = @import("std");
const log = std.log.scoped(.ziggui_gallery_task_demo);
const gallery = @import("module.zig");
const ziggui = @import("ziggui");

/// Where a run of the counting task has got, as the card shows it.
const TaskDemoStatus = enum {
    const Self = @This();

    /// Nothing started yet.
    idle,
    /// Counting.
    running,
    /// Counted every step.
    done,
    /// Canceled before the last step.
    canceled,
};

/// One step the task reached, handed to the UI thread and owned by whoever
/// ends up with it: the card adopts it, or the queue frees it unrun.
const TaskDemoStep = struct {
    const Self = @This();

    /// Thread-safe: steps are made on the task's thread and freed on the UI's.
    const allocator = std.heap.smp_allocator;

    /// The run the step belongs to, so a step from an earlier run is ignored.
    run: u32,
    /// The step reached, from 1.
    step: u32,

    /// Frees a step the UI thread never took (its task canceled, the card gone).
    ///
    /// - `self`: the step.
    pub fn deinit(self: *Self) void {
        Self.allocator.destroy(self);
    }
};

/// The Observable card's count: which run of the counting task, and how far
/// it got. A run's steps land only while it is the current run, so a
/// canceled run's last step, coming after a restart, changes nothing.
const TaskDemoCount = struct {
    const Self = @This();

    /// Which run counts now.
    run: u32 = 0,
    /// How far it got.
    value: u32 = 0,

    /// One step of a run, kept only while that run is current (`Observable.update`).
    ///
    /// - `step`: the run and its value.
    /// - `count`: the observable's value, in place.
    fn advance(step: Self, count: *Self) void {
        if (count.run == step.run) count.value = step.value;
    }
};

/// The Concurrency section's card: Start runs a counting task with
/// `Task.init` (canceled if the card goes), Start Detached with
/// `Task.detached`; each step sleeps on the app's `std.Io` and hands its count
/// to the UI thread with `Task.main`; Cancel stops it at its next sleep.
pub const TaskDemo = struct {
    const Self = @This();

    /// The steps a run counts.
    pub const steps: u32 = 20;
    /// How long each step sleeps.
    const step_ms: i64 = 100;
    /// How long the reminder waits.
    const reminder_ms: u64 = 2000;

    /// The card a run's steps land on, set as a run starts and cleared as
    /// the card goes: a detached run outlives its card, so its steps carry
    /// no pointer to it and find it here, or nothing (UI thread only).
    var shown: ?*Self = null;
    /// What the Observable card's task counts to.
    pub const count_to: u32 = 50;
    /// How long each of its counts sleeps.
    const count_ms: i64 = 20;

    /// The scheduler tasks run on, set by `main.zig`; null headless and in
    /// tests, where the card says so.
    io: ?std.Io = null,
    /// The running task, to cancel by.
    task: ziggui.Task = .{},
    /// Which run the card shows; a step of another is ignored.
    run: u32 = 0,
    /// The last step the UI thread took.
    step: u32 = 0,
    /// Where the run has got.
    status: TaskDemoStatus = .idle,
    /// Whether the run was started detached.
    detached: bool = false,
    /// The reminder queued for later on the UI thread (`Task.main` with `.after_ms`).
    reminder: ziggui.Task = .{},
    /// Whether a reminder waits.
    reminding: bool = false,
    /// How many reminders came.
    reminders: u32 = 0,
    /// The Observable card's count, set by its task, read as the card builds.
    counted: ziggui.Observable(TaskDemoCount) = ziggui.Observable(TaskDemoCount).init(.{}),
    /// The task counting into `counted`.
    counter: ziggui.Task = .{},

    /// Cancels the card's tasks and drops their steps: the card is going. The
    /// counting task writes `counted`, which lives here, so it is waited for
    /// (after the loop, where waiting holds no window).
    ///
    /// - `self`: the demo.
    pub fn deinit(self: *Self) void {
        if (Self.shown == self) Self.shown = null;
        self.counter.cancel();
        self.counter.wait();
        ziggui.Task.forget(self);
        self.counted.deinit();
    }

    /// The Observable card: a task counting to `count_to`, each step a
    /// `counted.set(n)` (no `Task.main` per step), the card reading
    /// `counted.get()` as it builds; a set wakes the loop, a burst once.
    ///
    /// - `self`: the demo, at a stable address while drawn.
    /// - `theme`: the theme this frame draws with.
    /// - Returns: the card.
    pub fn observableCard(self: *Self, theme: ziggui.Theme) ziggui.View {
        const scope = ziggui.BuildScope.shared();
        const value = self.counted.get().value;
        const words = if (self.io == null) "No std.Io here (headless): Count starts nothing." else scope.print("counted.get().value = {d} of {d}", .{ value, Self.count_to });
        return gallery.Card.view(theme, "Observable: a value a task sets and the card reads", "ziggui.Observable · .set · .get · .update · .borrow · App.waker", ziggui.VStack(.{
            ziggui.HStack(.{
                ziggui.Button("Count", ziggui.Callback.init(Self, self, Self.startCounting)).disabled(self.io == null),
                ziggui.Text(words).monospaced().foregroundStyle(theme.colors.secondary_label),
                ziggui.Spacer(),
            }).spacing(8),
            ziggui.ProgressView(@as(f32, @floatFromInt(value)) / @as(f32, @floatFromInt(Self.count_to))).frameMaxWidth(),
        }).spacing(10).alignment(.leading).frameMaxWidth());
    }

    /// The card.
    ///
    /// - `self`: the demo, at a stable address while drawn.
    /// - `theme`: the theme this frame draws with.
    /// - Returns: the card.
    pub fn card(self: *Self, theme: ziggui.Theme) ziggui.View {
        const names = "ziggui.Task · Task.init · Task.detached · Task.main · .after_ms · task.cancel · Task.forget";
        const scope = ziggui.BuildScope.shared();
        const running = self.status == .running;
        const can_start = self.io != null and !running;
        const status = switch (self.status) {
            .idle => if (self.io == null) "No std.Io here (headless): the buttons start nothing." else "Idle: Start counts to 20 on a background thread.",
            .running => scope.print("{s}: step {d} of {d}", .{ if (self.detached) "Running detached" else "Running", self.step, Self.steps }),
            .done => scope.print("Done: {d} steps, each handed to the UI thread by Task.main.", .{self.step}),
            .canceled => scope.print("Canceled after {d} of {d} steps.", .{ self.step, Self.steps }),
        };
        const fraction = @as(f32, @floatFromInt(self.step)) / @as(f32, @floatFromInt(Self.steps));
        return gallery.Card.view(theme, "Background work: start, progress on the UI thread, cancel", names, ziggui.VStack(.{
            ziggui.HStack(.{
                ziggui.Button("Start", ziggui.Callback.init(Self, self, Self.start)).disabled(!can_start),
                ziggui.Button("Start Detached", ziggui.Callback.init(Self, self, Self.startDetached)).disabled(!can_start),
                ziggui.Button("Cancel", ziggui.Callback.init(Self, self, Self.cancel)).disabled(!running),
                ziggui.Spacer(),
            }).spacing(8),
            ziggui.ProgressView(fraction).frameMaxWidth(),
            ziggui.Text(status).foregroundStyle(theme.colors.secondary_label),
            ziggui.HStack(.{
                ziggui.Button("Remind in 2 s", ziggui.Callback.init(Self, self, Self.remind)).disabled(self.reminding),
                ziggui.Button("Cancel Reminder", ziggui.Callback.init(Self, self, Self.cancelReminder)).disabled(!self.reminding),
                ziggui.Text(if (self.reminding) "Task.main(.{ .callback, .after_ms = 2000 }) waits; no thread does." else scope.print("Reminders: {d}", .{self.reminders})).foregroundStyle(theme.colors.secondary_label),
                ziggui.Spacer(),
            }).spacing(8),
        }).spacing(10).alignment(.leading).frameMaxWidth());
    }

    /// Start: a counting task canceled if the card goes.
    ///
    /// - `self`: the demo.
    fn start(self: *Self) void {
        self.begin(false);
    }

    /// Start Detached: a counting task that runs on whatever happens to the card.
    ///
    /// - `self`: the demo.
    fn startDetached(self: *Self) void {
        self.begin(true);
    }

    /// Cancel: stops the running task at its next sleep; steps it hands over
    /// from now on are dropped.
    ///
    /// - `self`: the demo.
    fn cancel(self: *Self) void {
        self.task.cancel();
        self.status = .canceled;
    }

    /// Count: restarts the counting task, the count back at 0. The run
    /// before is canceled, not waited for (the UI thread never waits on a
    /// task): a step it still makes belongs to its run and is ignored.
    ///
    /// - `self`: the demo.
    fn startCounting(self: *Self) void {
        const io = self.io orelse return;
        self.counter.cancel();
        const run = self.counted.get().run +% 1;
        self.counted.set(.{ .run = run });
        self.counter = ziggui.Task.init(io, self, Self.countInto, .{ io, &self.counted, run });
    }

    /// The counting task: counts its run from 1 to `count_to`, sleeping
    /// between; nothing is queued for the UI thread.
    ///
    /// - `io`: the scheduler it sleeps on.
    /// - `counted`: where it counts.
    /// - `run`: which run it is.
    /// - Returns: nothing; `error.Canceled` once canceled.
    fn countInto(io: std.Io, counted: *ziggui.Observable(TaskDemoCount), run: u32) !void {
        for (1..Self.count_to + 1) |value| {
            try io.sleep(std.Io.Duration.fromMilliseconds(Self.count_ms), .awake);
            counted.update(TaskDemoCount{ .run = run, .value = @intCast(value) }, TaskDemoCount.advance);
        }
    }

    /// Remind in 2 s: queues the reminder for later on the UI thread.
    ///
    /// - `self`: the demo.
    fn remind(self: *Self) void {
        self.reminder = ziggui.Task.main(.{ .callback = ziggui.Callback.init(Self, self, Self.reminded), .after_ms = Self.reminder_ms });
        self.reminding = true;
    }

    /// Cancel Reminder: drops the reminder before it comes.
    ///
    /// - `self`: the demo.
    fn cancelReminder(self: *Self) void {
        self.reminder.cancel();
        self.reminding = false;
    }

    /// The reminder came, on the UI thread.
    ///
    /// - `self`: the demo.
    fn reminded(self: *Self) void {
        self.reminding = false;
        self.reminders += 1;
    }

    /// Starts a run.
    ///
    /// - `self`: the demo.
    /// - `detached`: whether no owner's death cancels it.
    fn begin(self: *Self, detached: bool) void {
        const io = self.io orelse return;
        self.run +%= 1;
        self.step = 0;
        self.status = .running;
        self.detached = detached;
        Self.shown = self;
        self.task = if (detached)
            ziggui.Task.detached(io, Self.count, .{ io, self.run })
        else
            ziggui.Task.init(io, self, Self.count, .{ io, self.run });
    }

    /// The task: sleeps a step at a time, handing each step to the UI thread.
    /// It holds nothing of the card: a detached run may outlive it, and its
    /// steps find the card through `shown`. It takes its own handle (zigtask
    /// passes it, the caller leaving it out) and tags each step with it, so a
    /// canceled run's steps are dropped on any `Io`, a fiber one too.
    ///
    /// - `handle`: the task's own handle.
    /// - `io`: the scheduler it sleeps on.
    /// - `run`: the run it counts for.
    /// - Returns: nothing; `error.Canceled` once canceled.
    fn count(handle: ziggui.Task, io: std.Io, run: u32) !void {
        for (1..Self.steps + 1) |step| {
            try io.sleep(std.Io.Duration.fromMilliseconds(Self.step_ms), .awake);
            try io.checkCancel();
            const payload = try TaskDemoStep.allocator.create(TaskDemoStep);
            payload.* = .{ .run = run, .step = @intCast(step) };
            ziggui.Task.main(.{ .payload = payload, .function = Self.reached, .task = handle });
        }
    }

    /// A step, on the UI thread: shows it, and frees it.
    ///
    /// - `step`: the step, now the card's.
    fn reached(step: *TaskDemoStep) void {
        defer step.deinit();
        // The card went (a detached run outlives it): the step lands nowhere.
        const self = Self.shown orelse return;
        if (step.run != self.run or self.status != .running) return;
        self.step = step.step;
        if (step.step == Self.steps) self.status = .done;
    }
};

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    // Nothing here does I/O to trace.
    _ = log;
}

test "task demo: a run's steps reach the card through the UI thread, and cancel stops it" {
    var demo = TaskDemo{ .io = std.testing.io };
    defer demo.deinit();
    demo.start();
    try ziggui.AppPoller.settle(std.testing.io, &demo, .{ .max_polls = 10_000 });
    try std.testing.expectEqual(TaskDemoStatus.done, demo.status);
    try std.testing.expectEqual(TaskDemo.steps, demo.step);

    demo.startDetached();
    while (demo.step == 0) {
        ziggui.Task.drain();
        try std.testing.io.sleep(std.Io.Duration.fromMilliseconds(5), .awake);
    }
    demo.cancel();
    const stopped_at = demo.step;
    try ziggui.AppPoller.settle(std.testing.io, &demo, .{ .max_polls = 10_000 });
    try std.testing.expectEqual(TaskDemoStatus.canceled, demo.status);
    try std.testing.expectEqual(stopped_at, demo.step);
}

test "task demo: a reminder comes after its delay, and a cancelled one never" {
    var demo = TaskDemo{};
    defer demo.deinit();
    defer ziggui.App.setTimestamp(0);
    ziggui.App.setTimestamp(1000);
    demo.remind();
    try std.testing.expect(demo.reminding);
    ziggui.App.setTimestamp(1000 + TaskDemo.reminder_ms - 1);
    ziggui.Task.drain();
    try std.testing.expectEqual(@as(u32, 0), demo.reminders);
    ziggui.App.setTimestamp(1000 + TaskDemo.reminder_ms);
    ziggui.Task.drain();
    try std.testing.expectEqual(@as(u32, 1), demo.reminders);
    try std.testing.expect(!demo.reminding);

    demo.remind();
    demo.cancelReminder();
    ziggui.App.setTimestamp(10_000);
    ziggui.Task.drain();
    try std.testing.expectEqual(@as(u32, 1), demo.reminders);
}

test "task demo: a task's sets reach the Observable card" {
    var demo = TaskDemo{ .io = std.testing.io };
    defer demo.deinit();
    demo.startCounting();
    demo.counter.wait();
    try std.testing.expectEqual(TaskDemo.count_to, demo.counted.get().value);
    // The task returned: the next pass reaps it.
    ziggui.Task.drain();
}

test "task demo: a canceled run's late step leaves the restarted count alone" {
    var counted = ziggui.Observable(TaskDemoCount).init(.{ .run = 2 });
    defer counted.deinit();
    counted.update(TaskDemoCount{ .run = 1, .value = 9 }, TaskDemoCount.advance);
    try std.testing.expectEqual(@as(u32, 0), counted.get().value);
    counted.update(TaskDemoCount{ .run = 2, .value = 3 }, TaskDemoCount.advance);
    try std.testing.expectEqual(@as(u32, 3), counted.get().value);
}

test "task demo: a step that comes after its card is gone lands nowhere" {
    {
        var demo = TaskDemo{};
        TaskDemo.shown = &demo;
        demo.deinit();
    }
    try std.testing.expectEqual(@as(?*TaskDemo, null), TaskDemo.shown);
    const step = try TaskDemoStep.allocator.create(TaskDemoStep);
    step.* = .{ .run = 1, .step = 1 };
    // The card is gone: the step is freed and touches nothing.
    TaskDemo.reached(step);
}
