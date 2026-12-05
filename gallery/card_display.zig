//! What every gallery card reads as it builds: whether the gallery shows
//! every state (the top bar's Every State switch), and what the sidebar's
//! search typed, which each card marks.

const std = @import("std");
const log = std.log.scoped(.ziggui_gallery_card_display);
const ziggui = @import("ziggui");

/// What every card reads as it builds, set by the gallery at the top of each
/// frame: whether to draw every state, and what to mark. One per process
/// (`shared`).
pub const CardDisplay = struct {
    const Self = @This();

    /// How long a search must be before it expands a card to every state
    /// (`showsEvery`): shorter ones match nearly every card's names.
    pub const min_expanding_query: usize = 3;

    /// Draw each card's every state side by side, its options hidden (the
    /// top bar's Every State switch, `--every-state`), as screenshots compare.
    every_state: bool = false,

    /// What the sidebar's search typed, marked in each card's headline,
    /// names and sample names; empty for nothing. Borrowed from the search
    /// field for the frame.
    query: []const u8 = "",

    /// The process's card display.
    var shared_display: Self = .{};

    /// The process's card display.
    ///
    /// - Returns: the shared display.
    pub fn shared() *Self {
        return &shared_display;
    }

    /// Whether a card draws its every state: while the gallery shows every
    /// state, or while a search of `min_expanding_query` characters or more
    /// matches the card's names, so a match behind an option is drawn,
    /// marked, without choosing it.
    ///
    /// - `self`: the display.
    /// - `names`: the card's names line.
    /// - Returns: true when the card draws every state, its options hidden.
    pub fn showsEvery(self: *const Self, names: []const u8) bool {
        if (self.every_state) return true;
        return self.query.len >= min_expanding_query and std.ascii.findIgnoreCase(names, self.query) != null;
    }

    /// Where the query falls in a text, case aside, left to right and not
    /// overlapping.
    ///
    /// - `self`: the display.
    /// - `allocator`: where the ranges are allocated (the build arena).
    /// - `text`: the text searched.
    /// - Returns: the ranges, empty when nothing is typed or nothing matches.
    pub fn matches(self: *const Self, allocator: std.mem.Allocator, text: []const u8) []const ziggui.TextRange {
        if (self.query.len == 0) return &.{};
        var ranges: std.ArrayList(ziggui.TextRange) = .empty;
        var start: usize = 0;
        while (std.ascii.findIgnoreCasePos(text, start, self.query)) |found| {
            ranges.append(allocator, .{ .start = found, .end = found + self.query.len }) catch @panic("oom");
            start = found + self.query.len;
        }
        return ranges.items;
    }
};

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    std.testing.refAllDecls(CardDisplay);
    // Nothing here does I/O to trace.
    _ = log;
}

test "the search's matches are found case aside, each once" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    var display: CardDisplay = .{ .query = "button" };
    const ranges = display.matches(arena.allocator(), "ziggui.Button · ziggui.IconButton");
    try std.testing.expectEqual(@as(usize, 2), ranges.len);
    try std.testing.expectEqual(@as(usize, 7), ranges[0].start);
    try std.testing.expectEqual(@as(usize, 13), ranges[0].end);
    try std.testing.expectEqual(@as(usize, 28), ranges[1].start);

    display.query = "";
    try std.testing.expectEqual(@as(usize, 0), display.matches(arena.allocator(), "ziggui.Button").len);
}

test "a card draws every state while the gallery asks, or while the search matches its names" {
    var display: CardDisplay = .{};
    try std.testing.expect(!display.showsEvery("ziggui.Button"));
    display.query = "BUTTON";
    try std.testing.expect(display.showsEvery("ziggui.Button"));
    try std.testing.expect(!display.showsEvery("ziggui.Toggle"));
    // Two characters mark but do not expand.
    display.query = "bu";
    try std.testing.expect(!display.showsEvery("ziggui.Button"));
    display = .{ .every_state = true };
    try std.testing.expect(display.showsEvery("ziggui.Toggle"));
}
