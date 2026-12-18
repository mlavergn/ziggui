//! The round button that shows and hides a drawer: a sidebar's at the
//! leading edge of the top bar, an inspector's at the trailing edge.

// View constructors are PascalCase functions, as in SwiftUI.
// zlint-disable case-convention

const std = @import("std");
const log = std.log.scoped(.ziggui_drawer_toggle);
const mod = @import("module.zig");
const views = @import("../module.zig");
const renderer = @import("renderer");

/// What a `DrawerToggle`'s tap flips, in the build arena.
const Flip = struct {
    const Self = @This();

    /// The drawer's binding.
    shown: renderer.Binding(bool),

    /// Flips the binding.
    ///
    /// - `context`: the `Flip`.
    fn apply(context: ?*anyopaque) void {
        const self: *Self = @ptrCast(@alignCast(context.?));
        self.shown.set(!self.shown.get());
    }
};

/// The glyph a drawer's toggle shows.
const Glyph = struct {
    const Self = @This();

    /// The glyph's side, in points.
    const size: f32 = 16;

    /// The panel glyph for a side (SF Symbols' `sidebar.left`/`.right`).
    ///
    /// - `edge`: the drawer's side.
    /// - Returns: the icon.
    fn icon(edge: views.HorizontalEdge) renderer.IconName {
        return if (edge == .leading) .panelLeft else .panelRight;
    }

    /// What the toggle does, for its hover hint and assistive technology.
    ///
    /// - `edge`: the drawer's side.
    /// - `shown`: whether the drawer shows.
    /// - Returns: the action's title.
    fn title(edge: views.HorizontalEdge, shown: bool) []const u8 {
        return switch (edge) {
            .leading => if (shown) "Hide Sidebar" else "Show Sidebar",
            .trailing => if (shown) "Hide Inspector" else "Show Inspector",
        };
    }
};

/// The button that shows and hides a drawer (the toolbar's sidebar button
/// on a Mac): a square icon button `ControlMetrics.drawer_toggle_side` on
/// a side in the theme family's button style (round in Liquid Glass), its
/// panel glyph on the drawer's side; a tap flips `shown`. `WindowChrome`'s
/// top bar places one for each drawer it is given (`topBarWith`); place it
/// yourself anywhere else. For a sidebar, pass
/// `NavigationSplitViewVisibility.shown(visibility)`; with a `DrawerState`,
/// its `binding()`.
///
/// - `edge`: the drawer's side: `.leading` for a sidebar, `.trailing` for an inspector.
/// - `shown`: whether the drawer shows.
/// - Returns: the button.
pub fn DrawerToggle(edge: views.HorizontalEdge, shown: renderer.Binding(bool)) views.View {
    const flip = views.BuildScope.shared().allocator().create(Flip) catch @panic("oom");
    flip.* = .{ .shown = shown };
    const title = Glyph.title(edge, shown.get());
    var button = views.IconButton(Glyph.icon(edge), Glyph.size, .{ .context = flip, .function = Flip.apply });
    button.kind.iconButton.round_side = views.ControlMetrics.drawer_toggle_side;
    return button
        .help(title)
        .accessibilityLabel(title);
}

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    // Nothing here does I/O to trace.
    _ = log;
}

test "a drawer toggle flips its drawer's binding and names what it will do" {
    const window = try views.TestWindow.create(std.testing.allocator);
    defer window.destroy();
    var state: mod.DrawerState = .{};
    window.begin(renderer.MacosTheme.light);
    const button = DrawerToggle(.trailing, state.binding());
    const row = views.HStack(.{ button, views.Spacer() });
    window.end();
    try std.testing.expectEqualStrings("Hide Inspector", button.modifiers.help);
    var frame = try window.render(row, 200, 40);
    defer frame.deinit();
    try std.testing.expect(window.tap(.{ .x = 10, .y = 20 }));
    try std.testing.expect(!state.shown);
    try std.testing.expect(window.tap(.{ .x = 10, .y = 20 }));
    try std.testing.expect(state.shown);
}
