//! A stream any thread sends values into, Combine's `PassthroughSubject`:
//! what a service's `…Publisher()` hands out.

const std = @import("std");
const log = std.log.scoped(.ziggui_passthrough_subject);
const mod = @import("module.zig");
const task = @import("task");
const zigrx = @import("zigrx");

/// A stream any thread sends values into (`send`), after Combine's
/// `PassthroughSubject`: each subscriber gets the values sent after it
/// subscribed. What a service's `…Publisher()` hands out (`publisher`).
///
/// Its zigrx subject is made on the shared runtime (`Rx`) the first time a
/// publisher is asked for, and again after the runtime restarted, so a
/// value lives at a stable address from before `App.run` and sends do
/// nothing until someone listens. A send runs every subscriber on the
/// sending thread (the runtime delivers synchronously) and never waits for
/// room (`zigrx.Backlog.forbidWaiting` around it), so a platform callback
/// sending returns at once; a subscriber asks for the UI thread with
/// `.observeOn(RunLoop.main.scheduler(), .{})`. Never send from a real-time
/// audio thread: a send takes locks and may allocate.
///
/// Its zigrx subject is disposable (`Runtime.disposableSubject`): `deinit`
/// lets it go, so a value made and freed again and again (one per player,
/// per page) frees its subject each time, the subject living on only while
/// someone still listens; a value never deinited (a service's, the app's)
/// keeps it until the runtime stops. Its publisher is the subject's weak
/// handle (`shared()`), so a publisher kept past `deinit` stays safe to
/// subscribe (it completes at once), at the cost of a few dozen bytes the
/// runtime keeps until it stops.
///
/// - `T`: the value type, copied as it is sent (a slice's bytes are not).
/// - Returns: the subject type.
pub fn PassthroughSubject(comptime T: type) type {
    return struct {
        const Self = @This();

        /// Guards `subject` and `generation`.
        lock: mod.SpinLock = .{},
        /// The zigrx subject, once a publisher was asked for.
        subject: ?*Subject = null,
        /// The runtime generation `subject` was made on (`Rx.currentGeneration`).
        generation: u64 = 0,

        /// The zigrx subject behind it.
        pub const Subject = zigrx.Subject(T, error{});
        /// What `publisher` returns: the stream subscribers take.
        pub const Publisher = zigrx.Observable(T, Subject.Error);

        /// Lets the subject go: freed now, or as its last subscriber ends.
        /// From the owner's `deinit`, on any thread; a send in flight keeps
        /// it until that send returns, and later sends reach no one.
        ///
        /// - `self`: the subject.
        pub fn deinit(self: *Self) void {
            self.lock.acquire();
            const held = self.subject;
            const generation = self.generation;
            self.subject = null;
            self.lock.release();
            const subject = held orelse return;
            const rx = mod.Rx.shared();
            // A subject of a runtime since stopped went with it.
            const current_generation = rx.enter() orelse return;
            defer rx.leave();
            if (current_generation != generation) return;
            subject.dispose();
        }

        /// The stream of values sent from now on (Combine's
        /// `eraseToAnyPublisher()`); on the UI thread.
        ///
        /// - `self`: the subject.
        /// - Returns: the stream; `error.RuntimeClosed` when no runtime runs;
        ///   `error.OutOfMemory` when its subject cannot be made.
        pub fn publisher(self: *Self) error{ RuntimeClosed, OutOfMemory }!Publisher {
            const rx = mod.Rx.shared();
            const runtime = try rx.runtime();
            const generation = rx.currentGeneration();
            if (self.retained(generation)) |subject| {
                defer subject.release();
                return subject.shared();
            }
            const made = try runtime.disposableSubject(T, error{});
            self.lock.acquire();
            // Made meanwhile on another thread: that one stands, this one goes.
            if (self.subject != null and self.generation == generation) {
                const standing = self.subject.?;
                self.lock.release();
                made.dispose();
                return standing.shared();
            }
            // One made on a runtime since stopped went with it: replaced, not disposed.
            self.subject = made;
            self.generation = generation;
            self.lock.release();
            return made.shared();
        }

        /// Sends `value` to every subscriber, from any thread; nothing when no
        /// one ever asked for a publisher or no runtime runs.
        ///
        /// - `self`: the subject.
        /// - `value`: the value.
        pub fn send(self: *Self, value: T) void {
            const rx = mod.Rx.shared();
            const generation = rx.enter() orelse return;
            defer rx.leave();
            const subject = self.retained(generation) orelse return;
            defer subject.release();
            zigrx.Backlog.forbidWaiting();
            defer zigrx.Backlog.allowWaiting();
            subject.onNext(value);
        }

        /// Whether anyone listens: a send then reaches someone.
        ///
        /// - `self`: the subject.
        /// - Returns: true while a subscriber is live.
        pub fn hasSubscribers(self: *Self) bool {
            const rx = mod.Rx.shared();
            const generation = rx.enter() orelse return false;
            defer rx.leave();
            const subject = self.retained(generation) orelse return false;
            defer subject.release();
            return subject.hasObservers();
        }

        /// The subject with a reference taken for the caller, when it was
        /// made on the runtime of `generation` and is not let go.
        ///
        /// - `self`: the subject.
        /// - `generation`: the runtime's generation.
        /// - Returns: the subject, which the caller `release`s; or null.
        fn retained(self: *Self, generation: u64) ?*Subject {
            self.lock.acquire();
            defer self.lock.release();
            if (self.generation != generation) return null;
            const subject = self.subject orelse return null;
            return if (subject.tryRetain()) subject else null;
        }
    };
}

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    std.testing.refAllDecls(PassthroughSubject(u32));
    // Nothing here does I/O to trace.
    _ = log;
}

/// Records what a subscriber was sent.
const Recorder = struct {
    const Self = @This();

    /// The values, in order.
    values: [8]u32 = undefined,
    /// How many arrived.
    count: usize = 0,

    /// Records a value.
    ///
    /// - `self`: the recorder.
    /// - `value`: the value.
    pub fn call(self: *Self, value: u32) void {
        self.values[self.count] = value;
        self.count += 1;
    }
};

test "passthrough subject: sends reach subscribers at once, on the sending thread, and nothing before a runtime" {
    var subject: PassthroughSubject(u32) = .{};
    // No runtime: no publisher, and a send does nothing.
    try std.testing.expectError(error.RuntimeClosed, subject.publisher());
    subject.send(1);
    const rx = mod.Rx.shared();
    try rx.start(std.testing.allocator, std.testing.io);
    defer rx.stop();
    var recorder: Recorder = .{};
    const stream = try subject.publisher();
    var subscription = try stream.forEach(&recorder);
    defer subscription.release();
    try std.testing.expect(subject.hasSubscribers());
    subject.send(2);
    subject.send(3);
    try std.testing.expectEqualSlices(u32, &.{ 2, 3 }, recorder.values[0..recorder.count]);
}

test "passthrough subject: on the UI thread through the run loop's scheduler, at the next pass" {
    var subject: PassthroughSubject(u32) = .{};
    const rx = mod.Rx.shared();
    try rx.start(std.testing.allocator, std.testing.io);
    defer rx.stop();
    var recorder: Recorder = .{};
    var subscription = try (try subject.publisher()).observeOn(mod.RunLoop.main.scheduler(), .{}).forEach(&recorder);
    defer subscription.release();
    subject.send(7);
    try std.testing.expectEqual(@as(usize, 0), recorder.count);
    task.Task.drain();
    try std.testing.expectEqualSlices(u32, &.{7}, recorder.values[0..recorder.count]);
}

test "passthrough subject: a restarted runtime makes the subject again" {
    var subject: PassthroughSubject(u32) = .{};
    const rx = mod.Rx.shared();
    try rx.start(std.testing.allocator, std.testing.io);
    _ = try subject.publisher();
    rx.stop();
    // Stale: sends do nothing until a publisher is asked for again.
    subject.send(1);
    try rx.start(std.testing.allocator, std.testing.io);
    defer rx.stop();
    try std.testing.expect(!subject.hasSubscribers());
    var recorder: Recorder = .{};
    var subscription = try (try subject.publisher()).forEach(&recorder);
    defer subscription.release();
    subject.send(4);
    try std.testing.expectEqualSlices(u32, &.{4}, recorder.values[0..recorder.count]);
}

test "passthrough subject: deinit frees its subject, a subscriber keeping it until it ends, and a publisher kept after stays safe" {
    const rx = mod.Rx.shared();
    try rx.start(std.testing.allocator, std.testing.io);
    defer rx.stop();
    // Made and freed again and again: each subject goes with its owner (the
    // testing allocator sees a leak or a double free).
    for (0..3) |_| {
        var owner: PassthroughSubject(u32) = .{};
        _ = try owner.publisher();
        owner.send(1);
        owner.deinit();
    }
    var subject: PassthroughSubject(u32) = .{};
    const publisher = try subject.publisher();
    var recorder: Recorder = .{};
    var subscription = try publisher.forEach(&recorder);
    subject.send(1);
    subject.deinit();
    // Let go: sends reach no one.
    subject.send(2);
    subscription.unsubscribe();
    try std.testing.expectEqualSlices(u32, &.{1}, recorder.values[0..recorder.count]);
    // Subscribing through the kept publisher completes at once.
    var late: Recorder = .{};
    var late_subscription = try publisher.forEach(&late);
    defer late_subscription.release();
    try std.testing.expectEqual(@as(usize, 0), late.count);
}
