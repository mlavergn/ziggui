//! A pane's title row over a divider, in the accent while the pane has the keys.

// View constructors are PascalCase functions, as in SwiftUI.
// zlint-disable case-convention

const std = @import("std");
const log = std.log.scoped(.ziggui_pane_title);
const views = @import("../module.zig");
const renderer = @import("renderer");

/// A pane's title, in the theme's `.subheadline` and semibold, then `trailing` at the far edge, over
/// a divider. The title grows with the interface size the app published
/// (`BuildScope.setFonts`, `FontSettings.uiScale`), as every text style does.
///
/// - `title`: the title; cleaned for drawing.
/// - `focused`: the pane has the keys: the title takes the accent.
/// - `trailing`: what sits at the right (a count, a button), or `Empty()`.
/// - Returns: the view, as wide as it is given.
pub fn PaneTitle(title: []const u8, focused: bool, trailing: views.View) views.View {
    const scope = views.BuildScope.shared();
    const tokens = scope.tokens();
    const allocator = scope.allocator();
    return views.VStack(.{
        views.HStack(.{
            views.Text(views.DisplayText.clean(allocator, title)).font(views.Font.system(scope.contentTheme().typography.subheadline.size)).fontWeight(.semibold).foregroundStyle(if (focused) tokens.accent_text else tokens.secondary_label).truncated(),
            views.Spacer(),
            trailing,
        }).spacing(8).paddingInsets(.{ .top = 5, .leading = 10, .bottom = 5, .trailing = 10 }),
        views.Divider(),
    }).spacing(0).frameMaxWidth();
}

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    // Nothing here does I/O to trace.
    _ = log;
}

test "pane title sets its title row over a divider" {
    const window = try views.TestWindow.create(std.testing.allocator);
    defer window.destroy();
    window.begin(renderer.MacosTheme.light);
    const view = PaneTitle("Files", true, views.Empty());
    window.end();
    try std.testing.expectEqual(@as(usize, 2), view.kind.stack.children.len);
}

test "a pane title grows with the interface size the app published" {
    const window = try views.TestWindow.create(std.testing.allocator);
    defer window.destroy();
    const scope = views.BuildScope.shared();
    defer scope.setFonts(.{});
    for ([_]f32{ 13, 19.5 }) |ui_size| {
        scope.setFonts(.{ .ui_size = ui_size });
        window.begin(renderer.MacosTheme.light);
        const view = PaneTitle("Files", false, views.Empty());
        window.end();
        const text = view.kind.stack.children[0].kind.stack.children[0];
        try std.testing.expectEqual(@as(?f32, renderer.MacosTheme.light.typography.subheadline.size * ui_size / 13), text.modifiers.size);
    }
}
