//! Where an event's replies land, owned by the stream that asks.

const std = @import("std");
const log = std.log.scoped(.ziggui_event_reply_slot);

/// The slot an event's replies land in, owned by the stream that asks
/// (`ReplySubject`): one atomic word holding the generation of the event
/// under way and whether it was handled, so a reply from any thread either
/// lands on that event or, late, on none.
pub const EventReplySlot = struct {
    const Self = @This();

    /// The event under way and its answer: its generation shifted left
    /// one, the low bit set once handled; a generation no event is under
    /// way at once its delivery ends.
    state: std.atomic.Value(u64) = std.atomic.Value(u64).init(0),
    /// The last generation handed out; the asking thread's alone.
    generation: u64 = 0,
    /// Whether a late reply was logged, so it is logged once.
    warned: std.atomic.Value(bool) = std.atomic.Value(bool).init(false),

    /// The word an open, unanswered event's `state` holds.
    ///
    /// - `generation`: the event's generation.
    /// - Returns: the word.
    pub fn openWord(generation: u64) u64 {
        return generation << 1;
    }
};

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    // Nothing here does I/O to trace.
    _ = log;
}
