//! A stream of events that ask for an answer (`EventReply`): sent on the UI
//! thread, the answer read once every subscriber has heard the event.

const std = @import("std");
const log = std.log.scoped(.ziggui_reply_subject);
const mod = @import("module.zig");

/// A stream of events that ask for an answer, the way an app's key handler
/// answered whether it took a key: `ask` sends the event, its `reply` field
/// set to this stream's slot, and returns whether a subscriber handled it.
/// The runtime delivers synchronously, so every subscriber without an
/// `observeOn` hears the event, in subscription order, before `ask`
/// returns; one with an `observeOn` hears it later, too late to answer.
/// On the UI thread only. An event asked from inside its own delivery
/// (a key handler sending a key) is refused and logged.
///
/// - `Event`: the event type, with a `reply: EventReply` field.
/// - Returns: the subject type.
pub fn ReplySubject(comptime Event: type) type {
    if (!@hasField(Event, "reply")) @compileError("ReplySubject: " ++ @typeName(Event) ++ " needs a `reply: EventReply` field");
    return struct {
        const Self = @This();

        /// The stream subscribers take.
        subject: mod.PassthroughSubject(Event) = .{},
        /// Where the event under way's replies land.
        slot: mod.EventReplySlot = .{},
        /// Whether an `ask` is under way, so one asked from inside its own
        /// delivery is refused (and logged) rather than cross the first.
        asking: bool = false,

        /// What `publisher` returns.
        pub const Publisher = mod.PassthroughSubject(Event).Publisher;

        /// Lets the stream's subject go (`PassthroughSubject.deinit`).
        ///
        /// - `self`: the subject.
        pub fn deinit(self: *Self) void {
            self.subject.deinit();
        }

        /// The events, each with its reply (Combine's `eraseToAnyPublisher()`);
        /// on the UI thread. Reply only from a subscriber with no `observeOn`.
        ///
        /// - `self`: the subject.
        /// - Returns: the stream; `error.RuntimeClosed` when no runtime runs;
        ///   `error.OutOfMemory`.
        pub fn publisher(self: *Self) error{ RuntimeClosed, OutOfMemory }!Publisher {
            return self.subject.publisher();
        }

        /// Sends `event` to every subscriber and returns whether one handled
        /// it; false when no one listens (or no runtime runs). On the UI thread.
        ///
        /// - `self`: the subject.
        /// - `event`: the event; its `reply` is set here.
        /// - Returns: true when a subscriber handled it.
        pub fn ask(self: *Self, event: Event) bool {
            if (self.asking) {
                log.warn("an event asked from inside its own delivery was dropped", .{});
                return false;
            }
            self.asking = true;
            defer self.asking = false;
            self.slot.generation +%= 1;
            const generation = self.slot.generation;
            self.slot.state.store(mod.EventReplySlot.openWord(generation), .release);
            var asked = event;
            asked.reply = .{ .slot = &self.slot, .generation = generation };
            self.subject.send(asked);
            // Closed in one step, so a reply after it lands on no event.
            self.slot.generation +%= 1;
            const answered = self.slot.state.swap(mod.EventReplySlot.openWord(self.slot.generation), .acq_rel);
            return answered == mod.EventReplySlot.openWord(generation) | 1;
        }

        /// Whether anyone listens.
        ///
        /// - `self`: the subject.
        /// - Returns: true while a subscriber is live.
        pub fn hasSubscribers(self: *Self) bool {
            return self.subject.hasSubscribers();
        }
    };
}

// -----------------------------------------------------------------------------
// Unit Tests

/// An event for the tests: a number and the reply.
const Probe = struct {
    const Self = @This();

    /// The number.
    value: u32,
    /// The reply.
    reply: mod.EventReply = .{},
};

test {
    std.testing.refAllDecls(@This());
    std.testing.refAllDecls(ReplySubject(Probe));
}

/// A subscriber that handles even numbers, unless an earlier one did.
const Evens = struct {
    const Self = @This();

    /// How many events it heard.
    heard: usize = 0,
    /// How many it handled.
    handled: usize = 0,

    /// Hears an event.
    ///
    /// - `self`: the subscriber.
    /// - `event`: the event.
    pub fn call(self: *Self, event: Probe) void {
        self.heard += 1;
        if (event.reply.isHandled() or event.value % 2 != 0) return;
        event.reply.handle();
        self.handled += 1;
    }
};

test "reply subject: every subscriber hears the event, the first to handle it wins, and no one listening is unhandled" {
    const rx = mod.Rx.shared();
    try rx.start(std.testing.allocator, std.testing.io);
    defer rx.stop();
    var subject: ReplySubject(Probe) = .{};
    try std.testing.expect(!subject.ask(.{ .value = 2 }));
    var first: Evens = .{};
    var second: Evens = .{};
    var first_handle = try (try subject.publisher()).forEach(&first);
    defer first_handle.release();
    var second_handle = try (try subject.publisher()).forEach(&second);
    defer second_handle.release();
    try std.testing.expect(subject.ask(.{ .value = 4 }));
    try std.testing.expect(!subject.ask(.{ .value = 5 }));
    try std.testing.expectEqual(@as(usize, 2), first.heard);
    try std.testing.expectEqual(@as(usize, 2), second.heard);
    // The first handled it; the second gave way.
    try std.testing.expectEqual(@as(usize, 1), first.handled);
    try std.testing.expectEqual(@as(usize, 0), second.handled);
}

/// Keeps an event's reply to answer after its delivery.
const Late = struct {
    const Self = @This();

    /// The reply kept.
    kept: mod.EventReply = .{},

    /// Keeps the reply without answering.
    ///
    /// - `self`: the subscriber.
    /// - `event`: the event.
    pub fn call(self: *Self, event: Probe) void {
        self.kept = event.reply;
    }
};

test "reply subject: a reply after the event's delivery counts for nothing" {
    const rx = mod.Rx.shared();
    try rx.start(std.testing.allocator, std.testing.io);
    defer rx.stop();
    var subject: ReplySubject(Probe) = .{};
    var late: Late = .{};
    var handle = try (try subject.publisher()).forEach(&late);
    defer handle.release();
    try std.testing.expect(!subject.ask(.{ .value = 1 }));
    late.kept.handle();
    try std.testing.expect(!late.kept.isHandled());
    try std.testing.expect(!subject.ask(.{ .value = 2 }));
}
