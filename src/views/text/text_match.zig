//! Where a search's match must stand against the words around it: anywhere,
//! a whole word, or the start or end of one.

const std = @import("std");
const log = std.log.scoped(.ziggui_text_match);

/// Where a match must stand against the words around it, as Xcode's find
/// offers it. A word edge is where a word byte (`TextSearch.isWordByte`)
/// meets one that is not, or the text's start or end.
pub const TextMatch = enum {
    const Self = @This();

    /// Anywhere.
    contains,
    /// A whole word: a word edge at both ends.
    matchesWord,
    /// The start of a word: a word edge where the match starts.
    startsWith,
    /// The end of a word: a word edge where the match ends.
    endsWith,

    /// The choices' titles, in the enum's order, for a picker.
    pub const titles = [_][]const u8{ "Contains", "Matches Word", "Starts With", "Ends With" };
};

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    // Nothing here does I/O to trace.
    _ = log;
}

test "a text match has a title for each choice, in order" {
    try std.testing.expectEqual(TextMatch.titles.len, std.enums.values(TextMatch).len);
    try std.testing.expectEqualStrings("Matches Word", TextMatch.titles[@backingInt(TextMatch.matchesWord)]);
}
