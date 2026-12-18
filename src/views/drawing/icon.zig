//! Glyphs from the bundled icon font, plain and tappable.

// View constructors are PascalCase functions, as in SwiftUI.
// zlint-disable case-convention

const std = @import("std");
const log = std.log.scoped(.ziggui_icon);
const views = @import("../module.zig");
const renderer = @import("renderer");

/// A glyph from the bundled icon set, laid out as a `size`×`size` square and
/// tinted `color` (pass `null` to inherit the surrounding `.foregroundStyle`). Call
/// sites lean on enum-literal inference: `Icon(.heart, 18, null)`.
///
/// - `icon`: the glyph.
/// - `size`: the square's side.
/// - `color`: the tint; null inherits the foreground.
/// - Returns: the view.
pub fn Icon(icon: renderer.IconName, size: f32, color: ?renderer.Color) views.View {
    return .{ .kind = .{ .icon = .{ .icon = icon, .size = size, .color = color } } };
}

/// A tappable icon (toolbar/affordance style): the glyph centered in a square
/// control with a tap callback. The icon inherits the environment foreground;
/// compose `.foregroundStyle`/`.padding`/`.background` for styling.
///
/// - `icon`: the glyph.
/// - `size`: the glyph's side.
/// - `on_tap`: what a tap calls.
/// - Returns: the view.
pub fn IconButton(icon: renderer.IconName, size: f32, on_tap: views.Callback) views.View {
    return .{ .kind = .{ .iconButton = .{ .icon = icon, .size = size, .action = on_tap } } };
}

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    // Nothing here does I/O to trace.
    _ = log;
}

/// Draws one icon button headless and returns its pixels, for the tests.
const StyleProbe = struct {
    const Self = @This();

    /// Does nothing; the button's tap.
    fn tapped() void {}

    /// Draws `IconButton(.plus)` in macOS dark in a 40 × 40 test window (whose ground is white), styled `style`.
    ///
    /// - `style`: the subtree's button style, or null for none.
    /// - Returns: the pixels, owned by the caller; propagates allocation failure.
    fn draw(style: ?views.ButtonStyle) ![]renderer.Color {
        const window = try views.TestWindow.create(std.testing.allocator);
        defer window.destroy();
        window.begin(renderer.MacosTheme.dark);
        var view = IconButton(.plus, 14, views.Callback.action(Self.tapped)).frame(40, 40);
        if (style) |chosen| view = view.buttonStyle(chosen);
        window.end();
        var frame = try window.render(view, 40, 40);
        defer frame.deinit();
        return std.testing.allocator.dupe(renderer.Color, frame.pixels);
    }
};

test "a borderless icon button paints its glyph without the theme's chrome" {
    const automatic = try StyleProbe.draw(null);
    defer std.testing.allocator.free(automatic);
    const borderless = try StyleProbe.draw(.borderless);
    defer std.testing.allocator.free(borderless);
    // Beside the glyph, inside the button: the theme's ground, or the bare window.
    const at = 20 * 40 + 8;
    try std.testing.expect(borderless[at].approxEql(renderer.Color.white, 0.01));
    try std.testing.expect(!automatic[at].approxEql(renderer.Color.white, 0.05));
}
