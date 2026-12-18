//! A keyboard key drawn as a small cap.

// View constructors are PascalCase functions, as in SwiftUI.
// zlint-disable case-convention

const std = @import("std");
const log = std.log.scoped(.ziggui_key_cap);
const mod = @import("module.zig");
const views = @import("../module.zig");
const renderer = @import("renderer");

/// A keyboard key's glyph (`⌘K`, `esc`, `↩`): medium monospaced text in
/// the theme's `.subheadline`, in the secondary label color on the neutral soft ground, 5pt by 1pt of
/// padding, corner radius 4 (as the theme scales corners, so it matches the
/// cap a `ButtonKeyed` paints), a hairline border. As wide as its text.
///
/// - `key`: the key's text.
/// - Returns: the key cap.
pub fn KeyCap(key: []const u8) views.View {
    const tokens = views.BuildScope.shared().tokens();
    return mod.Text(key)
        .font(views.Font.of(.subheadline))
        .monospaced()
        .fontWeight(.medium)
        .foregroundStyle(tokens.secondary_label)
        .paddingInsets(.{
            .top = views.ControlMetrics.key_cap_vertical_padding,
            .leading = views.ControlMetrics.key_cap_horizontal_padding,
            .bottom = views.ControlMetrics.key_cap_vertical_padding,
            .trailing = views.ControlMetrics.key_cap_horizontal_padding,
        })
        .background(tokens.neutral_soft)
        .border(tokens.separator, 1)
        .cornerRadius(views.BuildScope.shared().theme().metrics.radius(views.ControlMetrics.key_cap_radius));
}

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    // Nothing here does I/O to trace.
    _ = log;
}

test "a key cap is mono text on the neutral ground, with a border" {
    const window = try views.TestWindow.create(std.testing.allocator);
    defer window.destroy();
    window.begin(renderer.MacosTheme.light);
    const tokens = views.BuildScope.shared().tokens();
    const cap = KeyCap("esc");
    const row = views.HStack(.{ cap, views.Spacer() });
    window.end();
    try std.testing.expect(cap.modifiers.mono);
    try std.testing.expectEqual(tokens.neutral_soft, cap.modifiers.background.?.color);
    try std.testing.expect(cap.modifiers.border_color != null);

    var frame = try window.render(row, 120, 20);
    defer frame.deinit();
    // Grey ground at the leading edge, white beyond the cap.
    try std.testing.expect(frame.at(3, 10).r < 0.99);
    try std.testing.expect(frame.at(110, 10).r > 0.99);
}
