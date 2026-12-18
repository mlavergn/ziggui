//! Blocks of text a reply or a document is drawn with: a code block and a
//! quote. A Markdown view draws them, and so does a chat transcript.

// View constructors are PascalCase functions, as in SwiftUI.
// zlint-disable case-convention

const std = @import("std");
const log = std.log.scoped(.ziggui_text_blocks);
const mod = @import("module.zig");
const views = @import("../module.zig");
const renderer = @import("renderer");

/// Preformatted text — a code block — in a monospaced face, wrapped, on a
/// tinted rounded panel; selectable for ⌘C.
///
/// - `code`: the text.
/// - Returns: the block.
pub fn CodeBlock(code: []const u8) views.View {
    const tokens = views.BuildScope.shared().tokens();
    return mod.WrappedText(code).font(.footnote).monospaced().textSelection(.enabled)
        .frameMaxWidth().frameAlign(.leading)
        .padding(10)
        .background(tokens.row_stripe)
        .border(tokens.separator, 1)
        .cornerRadius(8);
}

/// A quoted block: `content` behind a bar.
///
/// - `content`: what is quoted.
/// - Returns: the block.
pub fn Quote(content: views.View) views.View {
    const tokens = views.BuildScope.shared().tokens();
    return views.HStack(.{
        views.Rectangle(tokens.secondary_label.withAlpha(0.5)).frameWidth(3),
        content.frameMaxWidth().frameAlign(.leading),
    }).spacing(10).alignment(.top).frameMaxWidth();
}

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    // Nothing here does I/O to trace.
    _ = log;
}

test "a code block keeps its text on a tinted panel" {
    const window = try views.TestWindow.create(std.testing.allocator);
    defer window.destroy();
    window.begin(renderer.MacosTheme.light);
    const code = CodeBlock("const x = 1;");
    window.end();
    var frame = try window.render(code, 200, 40);
    defer frame.deinit();
    // The panel is tinted, darker than the white around it.
    try std.testing.expect(frame.at(4, 20).r < 1.0);
}

test "a quote draws its bar beside what it quotes" {
    const window = try views.TestWindow.create(std.testing.allocator);
    defer window.destroy();
    window.begin(renderer.MacosTheme.light);
    const quote = Quote(mod.Text("Quoted"));
    window.end();
    var frame = try window.render(quote, 200, 30);
    defer frame.deinit();
    // The bar at the leading edge is darker than the white past the text.
    try std.testing.expect(frame.at(1, 15).r < frame.at(190, 15).r);
}
