//! A run of Markdown inline text in one style.

const std = @import("std");
const log = std.log.scoped(.ziggui_markdown_inline);

/// A run of inline text in one style: what `MarkdownInlineParser.runs` and
/// `MarkdownDocument`'s prose, headings and table cells are made of.
pub const MarkdownInline = struct {
    const Self = @This();

    /// The text.
    text: []const u8,
    /// Strong emphasis (`**…**`).
    bold: bool = false,
    /// Emphasis (`*…*`).
    italic: bool = false,
    /// Inline code (`` `…` ``).
    code: bool = false,
    /// Struck through (`~~…~~`, or `~…~`).
    strike: bool = false,
    /// Where a link goes; null for text that is not one.
    link: ?[]const u8 = null,

    /// Whether two runs are drawn alike: the same styles and the same link.
    ///
    /// - `self`: one run.
    /// - `other`: the other.
    /// - Returns: true when only their text differs.
    pub fn sameStyle(self: *const Self, other: *const Self) bool {
        if (self.bold != other.bold or self.italic != other.italic or self.code != other.code or self.strike != other.strike) return false;
        if (self.link == null or other.link == null) return self.link == null and other.link == null;
        return std.mem.eql(u8, self.link.?, other.link.?);
    }
};

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    // Nothing here does I/O to trace.
    _ = log;
}

test "runs with the same styles and link are alike, whatever their text" {
    const plain = MarkdownInline{ .text = "a" };
    try std.testing.expect(plain.sameStyle(&.{ .text = "b" }));
    try std.testing.expect(!plain.sameStyle(&.{ .text = "a", .bold = true }));
    const linked = MarkdownInline{ .text = "a", .link = "https://a" };
    try std.testing.expect(linked.sameStyle(&.{ .text = "b", .link = "https://a" }));
    try std.testing.expect(!linked.sameStyle(&.{ .text = "a", .link = "https://b" }));
    try std.testing.expect(!linked.sameStyle(&plain));
}
