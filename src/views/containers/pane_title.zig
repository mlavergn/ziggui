//! A pane's title row over a divider, in the accent while the pane has the keys.

// View constructors are PascalCase functions, as in SwiftUI (see CLAUDE.md).
// zlint-disable case-convention

const std = @import("std");
const log = std.log.scoped(.ziggui_pane_title);
const mod = @import("module.zig");
const renderer = @import("renderer");

/// The title's size, in points, at the default interface size.
const title_size: f32 = 11;

/// A pane's title, small and semibold, then `trailing` at the far edge, over
/// a divider. The title grows with the interface size the app published
/// (`BuildScope.setFonts`, `FontSettings.uiScale`), as every text style does.
///
/// - `title`: the title; cleaned for drawing.
/// - `focused`: the pane has the keys: the title takes the accent.
/// - `trailing`: what sits at the right (a count, a button), or `Empty()`.
/// - Returns: the view, as wide as it is given.
pub fn PaneTitle(title: []const u8, focused: bool, trailing: mod.View) mod.View {
    const scope = mod.BuildScope.shared();
    const tokens = scope.tokens();
    const allocator = scope.allocator();
    return mod.VStack(.{
        mod.HStack(.{
            mod.Text(mod.DisplayText.clean(allocator, title)).font(.system(title_size * scope.fonts().uiScale())).fontWeight(.semibold).foregroundStyle(if (focused) tokens.accent_text else tokens.secondary_label).truncated(),
            mod.Spacer(),
            trailing,
        }).spacing(8).paddingInsets(.{ .top = 5, .leading = 10, .bottom = 5, .trailing = 10 }),
        mod.Divider(),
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
    const window = try mod.TestWindow.create(std.testing.allocator);
    defer window.destroy();
    window.begin(renderer.MacosTheme.light);
    const view = PaneTitle("Files", true, mod.Empty());
    window.end();
    try std.testing.expectEqual(@as(usize, 2), view.kind.stack.children.len);
}

test "a pane title grows with the interface size the app published" {
    const window = try mod.TestWindow.create(std.testing.allocator);
    defer window.destroy();
    const scope = mod.BuildScope.shared();
    defer scope.setFonts(.{});
    for ([_]f32{ 13, 19.5 }) |ui_size| {
        scope.setFonts(.{ .ui_size = ui_size });
        window.begin(renderer.MacosTheme.light);
        const view = PaneTitle("Files", false, mod.Empty());
        window.end();
        const text = view.kind.stack.children[0].kind.stack.children[0];
        try std.testing.expectEqual(@as(?f32, title_size * ui_size / 13), text.modifiers.size);
    }
}
