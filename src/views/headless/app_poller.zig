//! Polls an app as its frame hook would, until its background work is done:
//! what an app's tests and its headless `--screenshot` wait with.

const std = @import("std");
const log = std.log.scoped(.ziggui_app_poller);
const mod = @import("module.zig");

/// Polls an app as its frame hook would, until its background work is done or
/// a condition holds. The app is any pointer whose target has `poll()` (the
/// frame hook's work: apply what finished, start what is next) and, for
/// `settle`, `busy()`.
///
/// Each wait polls once at once, then, while the condition does not hold,
/// waits `interval` and polls again, so the condition is always read just
/// after a poll. Past `max_polls` it fails with `error.Timeout`; a caller that
/// draws anyway (a `--screenshot` of whatever has loaded) catches it.
pub const AppPoller = struct {
    const Self = @This();

    /// Polls `app` until `app.busy()` is false.
    ///
    /// - `io`: the I/O implementation the waits sleep on.
    /// - `app`: a pointer to the app; its target has `poll()` and `busy()`.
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
    /// - `app`: a pointer to the app; its target has `poll()`.
    /// - `options`: the poll budget, the wait, a final poll.
    /// - `done`: the condition, given `app`, read after each poll: a function
    ///   or a function pointer.
    /// - Returns: nothing; `error.Timeout` when it does not hold within
    ///   `max_polls`, or a cancelled wait.
    pub fn until(io: std.Io, app: anytype, options: mod.AppPollerOptions, done: anytype) !void {
        app.poll();
        var polls: usize = 1;
        while (!done(app)) : (polls += 1) {
            if (polls >= options.max_polls) return error.Timeout;
            try io.sleep(options.interval, .awake);
            app.poll();
        }
        if (options.final_poll) app.poll();
    }

    /// Whether nothing runs in `app`: `settle`'s condition.
    ///
    /// - `app`: a pointer to the app; its target has `busy()`.
    /// - Returns: true when it is not busy.
    fn idle(app: anytype) bool {
        return !app.busy();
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
    fn poll(self: *Self) void {
        self.polls += 1;
    }

    /// Whether its work still runs.
    ///
    /// - `self`: the counter.
    /// - Returns: true until `work` polls have run.
    fn busy(self: *const Self) bool {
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
