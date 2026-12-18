//! Polls an app as the loop's passes would, until its background work is
//! done: what an app's tests and its headless `--screenshot` wait with.

const std = @import("std");
const log = std.log.scoped(.ziggui_app_poller);
const mod = @import("module.zig");
const views = @import("../module.zig");
const task = @import("task");

/// Polls an app as the loop's passes would, until its background work is done
/// or a condition holds. Each poll runs the work tasks scheduled on the UI
/// thread (`Task.drain`), then the app's `poll()` when it has one (the frame
/// hook's work: apply what finished, start what is next). `settle` waits for
/// `Task.pending()` to clear and, when the app has one, `busy()` too.
///
/// Each wait polls once at once, then, while the condition does not hold,
/// waits `interval` and polls again, so the condition is always read just
/// after a poll. Each wait moves the timers' clock on by `interval`
/// (`Task.setTime`), as a window's passes would move it, so work given
/// `Task.main` with `.after_ms` comes due headless too; the frame's own clock
/// (`FrameClock`) stays where it is, so what a screenshot draws from it
/// (a spinner's turn) does not depend on how many polls it took. Past `max_polls` it fails with `error.Timeout`; a caller that
/// draws anyway (a `--screenshot` of whatever has loaded) catches it.
pub const AppPoller = struct {
    const Self = @This();

    /// Polls `app` until no task work is pending and, when it has `busy()`,
    /// `app.busy()` is false.
    ///
    /// - `io`: the I/O implementation the waits sleep on.
    /// - `app`: a pointer to the app; its target may have `poll()` and `busy()`.
    /// - `options`: the poll budget, the wait, a final poll.
    /// - Returns: nothing; `error.Timeout` when it is still busy after
    ///   `max_polls`, or a cancelled wait.
    pub fn settle(io: std.Io, app: anytype, options: mod.AppPollerOptions) !void {
        return Self.until(io, app, options, Self.idle);
    }

    /// Polls `app` until `done(app)` holds: a condition other than `busy()`,
    /// such as one kind of work being idle, or a result landing.
    ///
    /// - `io`: the I/O implementation the waits sleep on.
    /// - `app`: a pointer to the app; its target may have `poll()`.
    /// - `options`: the poll budget, the wait, a final poll.
    /// - `done`: the condition, given `app`, read after each poll: a function
    ///   or a function pointer.
    /// - Returns: nothing; `error.Timeout` when it does not hold within
    ///   `max_polls`, or a cancelled wait.
    pub fn until(io: std.Io, app: anytype, options: mod.AppPollerOptions, done: anytype) !void {
        Self.poll(app);
        // The waits added up in nanoseconds, so intervals under a millisecond
        // move the timers' clock too.
        const start_ms = task.Task.time();
        const interval_ns: u64 = @intCast(@max(options.interval.nanoseconds, 0));
        var waited_ns: u64 = 0;
        var polls: usize = 1;
        while (!done(app)) : (polls += 1) {
            if (polls >= options.max_polls) return error.Timeout;
            try io.sleep(options.interval, .awake);
            waited_ns +|= interval_ns;
            task.Task.setTime(start_ms +| waited_ns / std.time.ns_per_ms);
            Self.poll(app);
        }
        if (options.final_poll) Self.poll(app);
    }

    /// One pass: the work tasks scheduled on the UI thread, then the app's
    /// `poll()` when it has one.
    ///
    /// - `app`: a pointer to the app.
    fn poll(app: anytype) void {
        task.Task.drain();
        if (@hasDecl(@typeInfo(@TypeOf(app)).pointer.child, "poll")) app.poll();
    }

    /// Whether nothing runs in `app`: `settle`'s condition.
    ///
    /// - `app`: a pointer to the app; its target may have `busy()`.
    /// - Returns: true when no task work is pending and the app is not busy.
    fn idle(app: anytype) bool {
        if (@hasDecl(@typeInfo(@TypeOf(app)).pointer.child, "busy") and app.busy()) return false;
        return !task.Task.pending();
    }
};

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    // Nothing here does I/O to trace.
    _ = log;
}

/// An app whose work ends after `work` polls, counting them.
const Counter = struct {
    const Self = @This();

    /// The polls its work takes.
    work: usize,
    /// The polls so far.
    polls: usize = 0,

    /// One frame hook's poll.
    ///
    /// - `self`: the counter.
    pub fn poll(self: *Self) void {
        self.polls += 1;
    }

    /// Whether its work still runs.
    ///
    /// - `self`: the counter.
    /// - Returns: true until `work` polls have run.
    pub fn busy(self: *const Self) bool {
        return self.polls < self.work;
    }

    /// Whether at least three polls ran, `until`'s condition in the tests.
    ///
    /// - `self`: the counter.
    /// - Returns: true from the third poll on.
    fn third(self: *const Self) bool {
        return self.polls >= 3;
    }
};

test "app poller settles after the poll that ends the work, and once more on request" {
    const quick = mod.AppPollerOptions{ .interval = .zero };

    var idle = Counter{ .work = 0 };
    try AppPoller.settle(std.testing.io, &idle, quick);
    try std.testing.expectEqual(@as(usize, 1), idle.polls);

    var working = Counter{ .work = 4 };
    try AppPoller.settle(std.testing.io, &working, quick);
    try std.testing.expectEqual(@as(usize, 4), working.polls);

    var finishing = Counter{ .work = 4 };
    try AppPoller.settle(std.testing.io, &finishing, .{ .interval = .zero, .final_poll = true });
    try std.testing.expectEqual(@as(usize, 5), finishing.polls);
}

test "app poller fails with Timeout past its budget, and waits on any condition" {
    var endless = Counter{ .work = std.math.maxInt(usize) };
    try std.testing.expectError(error.Timeout, AppPoller.settle(std.testing.io, &endless, .{ .interval = .zero, .max_polls = 10 }));
    try std.testing.expectEqual(@as(usize, 10), endless.polls);

    var counter = Counter{ .work = std.math.maxInt(usize) };
    try AppPoller.until(std.testing.io, &counter, .{ .interval = .zero }, Counter.third);
    try std.testing.expectEqual(@as(usize, 3), counter.polls);
}

test "app poller takes the condition as a function pointer, its app as const" {
    var counter = Counter{ .work = std.math.maxInt(usize) };
    const done: *const fn (*const Counter) bool = Counter.third;
    try AppPoller.until(std.testing.io, &counter, .{ .interval = .zero }, done);
    try std.testing.expectEqual(@as(usize, 3), counter.polls);
}

/// An app with no `poll` or `busy` of its own, whose task hands it a result.
const Waiter = struct {
    const Self = @This();

    /// The result, once it landed on the UI thread.
    landed: bool = false,

    /// A task's work: schedules the landing on the UI thread.
    ///
    /// - `self`: the waiter.
    fn work(self: *Self) void {
        task.Task.main(views.Callback.init(Self, self, Self.land));
    }

    /// Takes the result, on the UI thread.
    ///
    /// - `self`: the waiter.
    fn land(self: *Self) void {
        self.landed = true;
    }

    /// Whether the result landed: `until`'s condition.
    ///
    /// - `self`: the waiter.
    /// - Returns: true once it landed.
    fn hasLanded(self: *const Self) bool {
        return self.landed;
    }
};

test "app poller settles once a task and the work it scheduled have run" {
    var waiter = Waiter{};
    _ = task.Task.init(std.testing.io, &waiter, Waiter.work, .{&waiter});
    try AppPoller.settle(std.testing.io, &waiter, .{});
    try std.testing.expect(waiter.landed);
    try std.testing.expect(!task.Task.pending());
    task.Task.forget(&waiter);
}

test "app poller moves the timers' clock, so delayed work comes due headless" {
    var waiter = Waiter{};
    views.FrameClock.shared().setTime(1000);
    defer views.FrameClock.shared().setTime(0);
    _ = task.Task.main(.{ .callback = views.Callback.init(Waiter, &waiter, Waiter.land), .after_ms = 20 });
    try AppPoller.until(std.testing.io, &waiter, .{ .interval = std.Io.Duration.fromMilliseconds(5) }, Waiter.hasLanded);
    try std.testing.expect(waiter.landed);
    // The timers' clock moved past the due time; the frame's did not.
    try std.testing.expect(task.Task.time() >= 1020);
    try std.testing.expectEqual(@as(u64, 1000), views.FrameClock.shared().time());
    task.Task.forget(&waiter);
}

test "app poller: intervals under a millisecond add up on the timers' clock" {
    var waiter = Waiter{};
    views.FrameClock.shared().setTime(0);
    defer views.FrameClock.shared().setTime(0);
    _ = task.Task.main(.{ .callback = views.Callback.init(Waiter, &waiter, Waiter.land), .after_ms = 2 });
    try AppPoller.until(std.testing.io, &waiter, .{ .interval = std.Io.Duration.fromMicroseconds(500) }, Waiter.hasLanded);
    try std.testing.expect(waiter.landed);
    task.Task.forget(&waiter);
}
