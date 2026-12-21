//! The answer an event asks of whoever hears it (an app handled a key, a
//! quit is refused): ReactiveX has no channel back up a stream, so the event
//! carries a handle on a slot (`EventReplySlot`) the publishing stream reads
//! once delivery ends.

const std = @import("std");
const log = std.log.scoped(.ziggui_event_reply);
const mod = @import("module.zig");

/// The answer an event asks of whoever hears it, carried in the event: a
/// handle (the slot, the event's generation), never a pointer to the stack.
/// Replies count only while the event is being delivered, on the thread
/// that asked (a subscriber with no `observeOn`): one that comes later
/// finds the generation moved on and does nothing (logged once in Debug).
/// Every subscriber hears every event; one that should give way to an
/// earlier one checks `isHandled` first.
pub const EventReply = struct {
    const Self = @This();

    /// The stream's slot; null for an event no one asks about.
    slot: ?*mod.EventReplySlot = null,
    /// The event's generation in the slot.
    generation: u64 = 0,

    /// Says the event was handled (a key consumed, a quit refused): the
    /// stream that asked reads it as delivery ends.
    ///
    /// - `self`: the reply.
    pub fn handle(self: *const Self) void {
        const slot = self.slot orelse return;
        const open = mod.EventReplySlot.openWord(self.generation);
        // Handled only while its event is the one under way; a second reply finds it handled.
        const found = slot.state.cmpxchgStrong(open, open | 1, .acq_rel, .acquire) orelse return;
        if (found == open | 1) return;
        if (!slot.warned.swap(true, .monotonic)) log.debug("a late reply to an event was ignored: reply on the asking thread, with no observeOn", .{});
    }

    /// Whether an earlier subscriber handled the event, so a later one may
    /// leave it alone.
    ///
    /// - `self`: the reply.
    /// - Returns: true once handled, while the event is being delivered.
    pub fn isHandled(self: *const Self) bool {
        const slot = self.slot orelse return false;
        return slot.state.load(.acquire) == mod.EventReplySlot.openWord(self.generation) | 1;
    }
};

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    std.testing.refAllDecls(EventReply);
}

test "event reply: counts only while its event is delivered" {
    var slot: mod.EventReplySlot = .{};
    slot.state.store(mod.EventReplySlot.openWord(3), .release);
    const reply = EventReply{ .slot = &slot, .generation = 3 };
    try std.testing.expect(!reply.isHandled());
    reply.handle();
    try std.testing.expect(reply.isHandled());
    // The next event: this reply is late.
    slot.state.store(mod.EventReplySlot.openWord(4), .release);
    reply.handle();
    try std.testing.expect(!reply.isHandled());
    try std.testing.expectEqual(mod.EventReplySlot.openWord(4), slot.state.load(.acquire));
    // No slot: nothing asked.
    const none = EventReply{};
    none.handle();
    try std.testing.expect(!none.isHandled());
}
