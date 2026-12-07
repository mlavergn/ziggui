//! `MarkdownInlineText`: Markdown inline runs drawn as one paragraph.

// View constructors are PascalCase functions, as in SwiftUI (see CLAUDE.md).
// zlint-disable case-convention

const std = @import("std");
const log = std.log.scoped(.ziggui_markdown_inline_text);
const mod = @import("module.zig");
const views = @import("views");
const renderer = @import("renderer");

/// Markdown inline runs (`MarkdownInlineParser.runs`) drawn as one wrapping
/// `RichText` paragraph at the size around it, as SwiftUI's `Text` draws an
/// `AttributedString(markdown:)` (`MarkdownInlineSpans.asText`): bold
/// semibold, italics, inline code monospaced at that size on no fill,
/// strikethrough, links a click opens; its lines as far apart as a
/// `Text`'s (the font's own line height, where `RichText` spaces prose
/// 1.25 times wider); add `.textSelection(.enabled)` to let it be selected.
///
/// - `runs`: the runs, alive while the view is drawn.
/// - Returns: the view.
pub fn MarkdownInlineText(runs: []const mod.MarkdownInline) views.View {
    return views.RichTextSpaced(mod.MarkdownInlineSpans.asText(runs), 1);
}

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    // Nothing here does I/O to trace.
    _ = log;
}

test "inline runs draw as one paragraph and select as one" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    const runs = try mod.MarkdownInlineParser.runs(arena.allocator(), "**Bold** and `code`");
    const window = try views.TestWindow.create(std.testing.allocator);
    defer window.destroy();
    window.begin(renderer.MacosTheme.light);
    const view = MarkdownInlineText(runs).textSelection(.enabled);
    window.end();
    try std.testing.expect(view.kind == .richText);
    try std.testing.expectEqual(@as(usize, 3), view.kind.richText.spans.len);
    try std.testing.expect(view.modifiers.selectable);
    var frame = try window.render(view, 200, 40);
    defer frame.deinit();
    // A line as tall as a `Text`'s, as SwiftUI's `Text` stands.
    var environment = views.TestEnvironment.init();
    environment.setup();
    defer environment.deinit();
    var context = environment.context();
    const line = try views.ViewRenderer.measure(&context, views.Text("Bold and code"), .unspecified);
    const inline_line = try views.ViewRenderer.measure(&context, MarkdownInlineText(&.{.{ .text = "Bold and code" }}), .unspecified);
    try std.testing.expectApproxEqAbs(line.height, inline_line.height, 0.01);
    const first = frame.pixels[0];
    var varied = false;
    for (frame.pixels) |pixel| varied = varied or !std.meta.eql(pixel, first);
    try std.testing.expect(varied);
}
