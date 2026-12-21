//! A value any thread sets and anyone may read or follow, Combine's
//! `CurrentValueSubject`: a service's state as a publisher.

const std = @import("std");
const log = std.log.scoped(.ziggui_current_value_subject);
const mod = @import("module.zig");
const zigrx = @import("zigrx");

/// A value any thread sets (`send`) and anyone reads (`value`) or follows
/// (`publisher`), after Combine's `CurrentValueSubject`: a new subscriber
/// gets the current value first, then each change.
///
/// The value is kept here, so `value` reads it without a runtime, and its
/// zigrx `BehaviorSubject` is made on the shared runtime (`Rx`) the first
/// time a publisher is asked for (seeded with the value then), and again
/// after the runtime restarted; it is disposable, as `PassthroughSubject`'s
/// is: `deinit` lets it go, and the publisher is its weak handle, safe to
/// subscribe after. A send runs subscribers on the sending
/// thread and never waits for room, as `PassthroughSubject`'s does; a send
/// that changes nothing (`std.meta.eql`) reaches no one. Sends racing from
/// several threads may skip a value between, but the last value delivered
/// is always the latest: a sender that finds a newer change landed while it
/// delivered sends that one too.
///
/// - `T`: the value type, copied.
/// - Returns: the subject type.
pub fn CurrentValueSubject(comptime T: type) type {
    return struct {
        const Self = @This();

        /// Guards everything below.
        lock: mod.SpinLock = .{},
        /// The current value.
        latest: T,
        /// The zigrx subject, once a publisher was asked for.
        subject: ?*Subject = null,
        /// The runtime generation `subject` was made on.
        generation: u64 = 0,
        /// Bumped by each change, so a sender can tell one landed while it delivered.
        version: u64 = 0,

        /// The zigrx subject behind it.
        pub const Subject = zigrx.BehaviorSubject(T, error{});
        /// What `publisher` returns: the current value, then each change.
        pub const Publisher = zigrx.Observable(T, Subject.Error);

        /// A subject holding `initial`.
        ///
        /// - `initial`: the first value.
        /// - Returns: the subject.
        pub fn init(initial: T) Self {
            const self = Self{ .latest = initial };
            return self;
        }

        /// Lets the subject go: freed now, or as its last subscriber ends;
        /// the value stays readable. From the owner's `deinit`, on any
        /// thread; a send in flight keeps it until that send returns.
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

        /// The current value, from any thread.
        ///
        /// - `self`: the subject.
        /// - Returns: the value.
        pub fn value(self: *Self) T {
            self.lock.acquire();
            defer self.lock.release();
            return self.latest;
        }

        /// The current value, then each change (Combine's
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
            self.lock.acquire();
            const seed = self.latest;
            self.lock.release();
            const made = try runtime.disposableBehaviorSubject(T, error{}, seed);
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
            // Set meanwhile: the subject starts from the value now (no one listens yet).
            if (!std.meta.eql(seed, self.latest)) made.onNext(self.latest);
            self.lock.release();
            return made.shared();
        }

        /// Sets the value from any thread, and sends it to every subscriber
        /// when it changed.
        ///
        /// - `self`: the subject.
        /// - `next`: the value.
        pub fn send(self: *Self, next: T) void {
            _ = self.set(next);
        }

        /// Sets the value from any thread, and sends it to every subscriber
        /// when it changed (`send`, saying whether it did).
        ///
        /// - `self`: the subject.
        /// - `next`: the value.
        /// - Returns: true when it changed.
        pub fn set(self: *Self, next: T) bool {
            self.lock.acquire();
            if (std.meta.eql(self.latest, next)) {
                self.lock.release();
                return false;
            }
            self.latest = next;
            self.version +%= 1;
            self.lock.release();
            self.deliver();
            return true;
        }

        /// Changes the value in place under the lock, from any thread, and
        /// sends it when it changed (compared before and after).
        ///
        /// - `self`: the subject.
        /// - `context`: what `function` gets back.
        /// - `function`: changes the value; runs under the lock, so kept short.
        /// - Returns: true when it changed.
        pub fn update(self: *Self, context: anytype, comptime function: fn (@TypeOf(context), *T) void) bool {
            self.lock.acquire();
            const before = self.latest;
            function(context, &self.latest);
            const changed = !std.meta.eql(before, self.latest);
            if (changed) self.version +%= 1;
            self.lock.release();
            if (changed) self.deliver();
            return changed;
        }

        /// Sends the latest value to the subscribers, off the lock, again
        /// while a newer change landed meanwhile, so the last delivered is
        /// always the latest.
        ///
        /// - `self`: the subject.
        fn deliver(self: *Self) void {
            const rx = mod.Rx.shared();
            const generation = rx.enter() orelse return;
            defer rx.leave();
            zigrx.Backlog.forbidWaiting();
            defer zigrx.Backlog.allowWaiting();
            const subject = self.retained(generation) orelse return;
            defer subject.release();
            while (true) {
                self.lock.acquire();
                const value_now = self.latest;
                const version = self.version;
                self.lock.release();
                subject.onNext(value_now);
                self.lock.acquire();
                const settled = self.version == version;
                self.lock.release();
                if (settled) return;
            }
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
    std.testing.refAllDecls(CurrentValueSubject(bool));
    // Nothing here does I/O to trace.
    _ = log;
}

/// Records what a subscriber was sent.
const Recorder = struct {
    const Self = @This();

    /// The values, in order.
    values: [8]bool = undefined,
    /// How many arrived.
    count: usize = 0,

    /// Records a value.
    ///
    /// - `self`: the recorder.
    /// - `next`: the value.
    pub fn call(self: *Self, next: bool) void {
        self.values[self.count] = next;
        self.count += 1;
    }
};

test "current value subject: the value reads without a runtime, and a subscriber gets it first, then changes" {
    var subject = CurrentValueSubject(bool).init(false);
    subject.send(true);
    try std.testing.expect(subject.value());
    const rx = mod.Rx.shared();
    try rx.start(std.testing.allocator, std.testing.io);
    defer rx.stop();
    var recorder: Recorder = .{};
    var subscription = try (try subject.publisher()).forEach(&recorder);
    defer subscription.release();
    // A send that changes nothing reaches no one.
    subject.send(true);
    subject.send(false);
    try std.testing.expectEqualSlices(bool, &.{ true, false }, recorder.values[0..recorder.count]);
    try std.testing.expect(!subject.value());
}
