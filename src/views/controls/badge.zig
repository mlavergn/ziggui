//! A badge: a short label on a soft ground in its tone's strong color.

// View constructors are PascalCase functions, as in SwiftUI.
// zlint-disable case-convention

const std = @import("std");
const log = std.log.scoped(.ziggui_badge);
const mod = @import("module.zig");
const views = @import("../module.zig");
const renderer = @import("renderer");

/// A short label on its tone's soft ground, in the tone's strong color:
/// the theme's `.subheadline` in medium, 6pt by 2pt of padding, corner radius 4. As wide as its text,
/// never stretched. Chain `.monospaced()` for codes (`-32601`, `HTTP 404`).
///
/// - `text`: the label.
/// - `tone`: what the badge says.
/// - Returns: the badge.
pub fn Badge(text: []const u8, tone: mod.BadgeTone) views.View {
    const tokens = views.BuildScope.shared().tokens();
    return mod.Text(text)
        .font(views.Font.of(.subheadline))
        .fontWeight(.medium)
        .foregroundStyle(tone.text(tokens))
        .paddingInsets(.{ .top = 2, .leading = 6, .bottom = 2, .trailing = 6 })
        .background(tone.ground(tokens))
        .cornerRadius(4);
}

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    // Nothing here does I/O to trace.
    _ = log;
}

test "a badge takes its tone's ground and text, and hugs its text" {
    const window = try views.TestWindow.create(std.testing.allocator);
    defer window.destroy();
    window.begin(renderer.MacosTheme.light);
    const tokens = views.BuildScope.shared().tokens();
    const danger = Badge("failed", .danger);
    const code = Badge("-32601", .neutral).monospaced();
    const row = views.HStack(.{ Badge("ok", .success), views.Spacer() });
    window.end();
    try std.testing.expectEqual(tokens.danger_soft, danger.modifiers.background.?.color);
    try std.testing.expectEqual(tokens.removed, danger.modifiers.foreground.?);
    try std.testing.expect(code.modifiers.mono);

    var frame = try window.render(row, 200, 20);
    defer frame.deinit();
    // The ground is tinted green at the leading edge and absent far right.
    const inside = frame.at(2, 10);
    try std.testing.expect(inside.g > inside.r and inside.g > inside.b);
    try std.testing.expect(frame.at(190, 10).r > 0.99);
}
