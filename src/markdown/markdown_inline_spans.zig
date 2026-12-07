//! Markdown inline runs as the spans a `RichText` draws.

const std = @import("std");
const log = std.log.scoped(.ziggui_markdown_inline_spans);
const mod = @import("module.zig");
const views = @import("views");

/// Markdown inline runs as `RichText` spans, styled as `MarkdownView` draws
/// prose: bold semibold, italics, inline code monospaced at 0.92 of the size
/// on the quaternary fill, strikethrough, and links a click opens.
pub const MarkdownInlineSpans = struct {
    const Self = @This();

    /// The spans for `runs`, in the build arena, colored from the theme at
    /// build time.
    ///
    /// - `runs`: the runs; their text is kept, not copied.
    /// - `scale`: the size against the text around (1 for body text; a
    ///   heading's is larger).
    /// - Returns: the spans.
    pub fn of(runs: []const mod.MarkdownInline, scale: f32) []const views.Span {
        return Self.build(runs, scale);
    }

    /// The spans for `runs` as SwiftUI's `Text` draws an
    /// `AttributedString(markdown:)`: as `of` at the size around, but inline
    /// code monospaced at that same size on no fill (`.code` is only its
    /// presentation intent there), and links in their colour, not underlined.
    ///
    /// - `runs`: the runs; their text is kept, not copied.
    /// - Returns: the spans, in the build arena.
    pub fn asText(runs: []const mod.MarkdownInline) []const views.Span {
        const spans = Self.build(runs, 1);
        for (spans) |*span| {
            if (span.mono) {
                span.background = null;
                span.size_scale = 1;
            }
            span.link_underline = false;
        }
        return spans;
    }

    /// The spans `of` returns, open to change in place.
    ///
    /// - `runs`: the runs; their text is kept, not copied.
    /// - `scale`: the size against the text around.
    /// - Returns: the spans, in the build arena.
    fn build(runs: []const mod.MarkdownInline, scale: f32) []views.Span {
        const tokens = views.BuildScope.shared().tokens();
        const spans = views.BuildScope.shared().allocator().alloc(views.Span, runs.len) catch @panic("oom");
        for (runs, spans) |run, *span| span.* = .{
            .text = run.text,
            .weight = if (run.bold) .semibold else null,
            .italic = run.italic,
            .mono = run.code,
            .strike = run.strike,
            .background = if (run.code) tokens.quaternary_fill else null,
            .link = run.link,
            .size_scale = if (run.code) scale * 0.92 else scale,
        };
        return spans;
    }
};

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    // Nothing here does I/O to trace.
    _ = log;
}

test "each run's style becomes its span's" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    views.BuildScope.shared().begin(arena.allocator());
    defer views.BuildScope.shared().end();
    const runs = [_]mod.MarkdownInline{ .{ .text = "a", .bold = true }, .{ .text = "b", .code = true }, .{ .text = "c", .link = "https://c", .strike = true, .italic = true } };
    const spans = MarkdownInlineSpans.of(&runs, 1);
    try std.testing.expect(spans[0].weight.? == .semibold);
    try std.testing.expect(spans[1].mono and spans[1].background != null);
    try std.testing.expectEqual(@as(f32, 0.92), spans[1].size_scale);
    try std.testing.expect(spans[2].strike and spans[2].italic);
    try std.testing.expectEqualStrings("https://c", spans[2].link.?);
    try std.testing.expectEqual(@as(f32, 1.2), MarkdownInlineSpans.of(&runs, 1.2)[0].size_scale);
    // As `Text` draws it: code monospaced at the text's size, on no fill.
    const text = MarkdownInlineSpans.asText(&runs);
    try std.testing.expect(text[1].mono and text[1].background == null);
    try std.testing.expectEqual(@as(f32, 1), text[1].size_scale);
    try std.testing.expect(!text[2].link_underline);
}
