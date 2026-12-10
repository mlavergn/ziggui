//! What a `ChatTranscript` keeps across frames: its scroll position and each
//! message's measured height.

const std = @import("std");
const log = std.log.scoped(.ziggui_chat_transcript_state);
const views = @import("views");

/// One message's height, measured or estimated, and what it was taken for.
pub const ChatMeasure = struct {
    const Self = @This();

    /// What the message held (`ChatMessage.contentKey`, with whether it bore the busy mark).
    key: u64 = 0,

    /// Its height, in points: measured when `exact`, else an estimate (its
    /// height before the width or its content changed, or the transcript's
    /// average) until it comes near the viewport and is measured.
    height: f32 = 0,

    /// Whether `height` was measured at the transcript's width for `key`.
    exact: bool = false,
};

/// A `ChatTranscript`'s state, app-owned at a stable address: the scroll
/// position, each message's height (measured near the viewport, estimated
/// elsewhere, so a frame measures only what is new, changed and in sight),
/// and whether the view keeps the newest message in sight.
pub const ChatTranscriptState = struct {
    const Self = @This();

    /// Owns `measures`.
    allocator: std.mem.Allocator,

    /// The transcript's scroll position.
    scroll: views.ScrollState = .{},

    /// Each message's measure, by its index.
    measures: std.ArrayList(ChatMeasure) = .empty,

    /// The width the measures were taken at; a new width makes every measure an estimate again.
    width: f32 = 0,

    /// Whether the view keeps the newest message in sight: true until the
    /// reader scrolls up, and again once they scroll back to the end.
    following: bool = true,

    /// The messages the last frame built (those in view and one either side).
    built: views.RowRange = .{ .start = 0, .end = 0 },

    /// A state at the top, following, measuring nothing yet.
    ///
    /// - `allocator`: owns the measures.
    /// - Returns: the state.
    pub fn init(allocator: std.mem.Allocator) Self {
        log.debug("{s}:{d} :: {s}", .{ @src().file, @src().line, @src().fn_name });
        const self = Self{ .allocator = allocator };
        return self;
    }

    /// Frees the measures.
    ///
    /// - `self`: the state.
    pub fn deinit(self: *Self) void {
        self.measures.deinit(self.allocator);
    }

    /// Scrolls to the newest message and keeps it in sight again.
    ///
    /// - `self`: the state.
    pub fn followNewest(self: *Self) void {
        self.following = true;
        self.scroll.scrollToBottom();
    }
};

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    // Nothing here does I/O to trace.
    _ = log;
}

test "a new state follows and has measured nothing" {
    var state = ChatTranscriptState.init(std.testing.allocator);
    defer state.deinit();
    try std.testing.expect(state.following);
    try std.testing.expectEqual(@as(usize, 0), state.measures.items.len);
}
