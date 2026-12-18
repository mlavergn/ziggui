//! A list row that shows its selection and whether its list has the focus.

// View constructors are PascalCase functions, as in SwiftUI.
// zlint-disable case-convention

const std = @import("std");
const log = std.log.scoped(.ziggui_selectable_row);
const mod = @import("module.zig");
const views = @import("../module.zig");
const renderer = @import("renderer");

/// A selectable row's measures.
const RowShape = struct {
    const Self = @This();

    /// Whether it is a dense list's row (`SelectableRowStyle.compactHeight`), else a list's (`height`).
    dense: bool,
    /// The padding at each side, in points.
    padding: f32,
    /// The corner radius of its fills, in points.
    radius: f32,

    /// `SelectableRow`'s.
    const regular: Self = .{ .dense = false, .padding = 8, .radius = 6 };
    /// `SelectableCompactRow`'s.
    const compact: Self = .{ .dense = true, .padding = 6, .radius = 4 };

    /// The row in these measures.
    ///
    /// - `self`: the measures.
    /// - `content`: the row's content.
    /// - `selected`: whether the row is selected.
    /// - `focused`: whether its list has the keyboard focus.
    /// - `on_tap`: what a tap calls.
    /// - Returns: the row.
    fn row(self: *const Self, content: views.View, selected: bool, focused: bool, on_tap: views.Callback) views.View {
        const tokens = views.BuildScope.shared().tokens();
        const shaped = views.StackBuilder.make(.horizontal, 0, .center, .{content})
            .paddingInsets(.{ .leading = self.padding, .trailing = self.padding })
            .frameHeight(if (self.dense) mod.SelectableRowStyle.compactHeight() else mod.SelectableRowStyle.height())
            .frameMaxWidth()
            .frameAlign(.leading)
            .cornerRadius(self.radius)
            .onTapGesture(on_tap);
        if (!selected) return shaped.hoverFill(tokens.hover);
        return shaped.background(if (focused) tokens.accent else tokens.quaternary_fill);
    }
};

/// A selectable list row: `content` pinned leading in a full-width row as
/// high as `SelectableRowStyle.height` (the theme's 28 points, grown with the
/// interface size), with 8pt of side padding and corner radius 6. A selected row of the
/// focused list fills with the accent (color the content with
/// `SelectableRowStyle.selectionText`, `on_accent` there); a selected row of
/// an unfocused list with `quaternary_fill`; an unselected row shows a hover
/// fill. Tapping it calls `on_tap`.
///
/// - `content`: the row's content.
/// - `selected`: whether the row is selected.
/// - `focused`: whether its list has the keyboard focus.
/// - `on_tap`: what a tap calls.
/// - Returns: the row.
pub fn SelectableRow(content: views.View, selected: bool, focused: bool, on_tap: views.Callback) views.View {
    return RowShape.regular.row(content, selected, focused, on_tap);
}

/// A `SelectableRow` for a dense list, as an editor's file tree or a
/// sidebar draws one: as high as `SelectableRowStyle.compactHeight` (the
/// theme's 22 points, grown with the interface size), 6pt of side padding,
/// corner radius 4;
/// otherwise the same (the selection in the accent while its list has the
/// focus, a hover fill, `on_tap`).
///
/// - `content`: the row's content.
/// - `selected`: whether the row is selected.
/// - `focused`: whether its list has the keyboard focus.
/// - `on_tap`: what a tap calls.
/// - Returns: the row.
pub fn SelectableCompactRow(content: views.View, selected: bool, focused: bool, on_tap: views.Callback) views.View {
    return RowShape.compact.row(content, selected, focused, on_tap);
}

/// A `SelectableRow` of a label and a value, as SwiftUI's `LabeledContent`
/// in a selectable `List`: an optional leading icon and the title, then the
/// value in a footnote at the trailing edge, each truncated to fit and colored
/// by `SelectableRowStyle` (`on_accent` on the focused list's selection).
///
/// - `icon`: the leading icon, if any.
/// - `title`: what the row is.
/// - `value`: what it says about it, at the trailing edge; may be empty.
/// - `selected`: whether the row is selected.
/// - `focused`: whether its list has the keyboard focus.
/// - `on_tap`: what a tap calls.
/// - Returns: the row.
pub fn SelectableLabeledRow(icon: ?renderer.IconName, title: []const u8, value: []const u8, selected: bool, focused: bool, on_tap: views.Callback) views.View {
    const ink = mod.SelectableRowStyle.selectionText(selected, focused);
    const soft = mod.SelectableRowStyle.secondaryText(selected, focused);
    const label = views.Text(title).foregroundStyle(ink).truncated();
    const detail = views.Text(value).font(.footnote).foregroundStyle(soft).truncated();
    const content = if (icon) |glyph|
        views.HStack(.{ views.Icon(glyph, mod.SelectableRowStyle.iconSize(), soft), label, views.Spacer(), detail }).spacing(6)
    else
        views.HStack(.{ label, views.Spacer(), detail }).spacing(6);
    return SelectableRow(content, selected, focused, on_tap);
}

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    // Nothing here does I/O to trace.
    _ = log;
}

test "a selectable row fills by selection and focus, and taps" {
    const window = try views.TestWindow.create(std.testing.allocator);
    defer window.destroy();
    const Probe = struct {
        const Self = @This();
        taps: usize = 0,
        /// Counts a tap.
        ///
        /// - `self`: the probe.
        fn onTap(self: *Self) void {
            self.taps += 1;
        }
    };
    var probe: Probe = .{};
    const callback = views.Callback.init(Probe, &probe, Probe.onTap);
    window.begin(renderer.MacosTheme.light);
    const tokens = views.BuildScope.shared().tokens();
    const focused = SelectableRow(views.Text("a"), true, true, callback);
    const unfocused = SelectableRow(views.Text("b"), true, false, callback);
    const plain = SelectableRow(views.Text("c"), false, true, callback);
    window.end();
    try std.testing.expectEqual(tokens.accent, focused.modifiers.background.?.color);
    try std.testing.expectEqual(tokens.quaternary_fill, unfocused.modifiers.background.?.color);
    try std.testing.expect(plain.modifiers.background == null and plain.modifiers.hover_fill != null);

    var frame = try window.render(focused, 300, 28);
    defer frame.deinit();
    // The accent fills the row to its far end.
    const far = frame.at(290, 14);
    try std.testing.expect(far.b > far.r + 0.3);
    try std.testing.expect(window.tap(.{ .x = 200, .y = 14 }));
    try std.testing.expectEqual(@as(usize, 1), probe.taps);
}

test "a selectable labeled row puts its value at the trailing edge" {
    const window = try views.TestWindow.create(std.testing.allocator);
    defer window.destroy();
    const Probe = struct {
        const Self = @This();
        /// A tap that does nothing.
        fn noop(_: ?*anyopaque) void {}
    };
    const callback: views.Callback = .{ .function = Probe.noop };
    window.begin(renderer.MacosTheme.light);
    const tokens = views.BuildScope.shared().tokens();
    const chosen = SelectableLabeledRow(.mapPin, "Pole 12", "app capture", true, true, callback);
    const plain = SelectableLabeledRow(null, "Pole 13", "MMMM", false, true, callback);
    window.end();
    try std.testing.expectEqual(tokens.accent, chosen.modifiers.background.?.color);
    try std.testing.expect(plain.modifiers.background == null and plain.modifiers.hover_fill != null);

    var frame = try window.render(plain, 300, 28);
    defer frame.deinit();
    // The value's ink is near the row's right end, past the middle.
    var rightmost: u32 = 0;
    for (0..28) |y| for (150..300) |x| {
        const pixel = frame.at(@intCast(x), @intCast(y));
        if (pixel.r < 0.7) rightmost = @max(rightmost, @as(u32, @intCast(x)));
    };
    try std.testing.expect(rightmost > 270);
}

test "a compact selectable row is 22 points high, a regular one 28" {
    const window = try views.TestWindow.create(std.testing.allocator);
    defer window.destroy();
    const Probe = struct {
        const Self = @This();

        /// Does nothing: the rows are only measured.
        fn nothing() void {}
    };
    window.begin(renderer.MacosTheme.light);
    const rows = views.VStack(.{
        SelectableCompactRow(views.Text("compact"), true, true, views.Callback.action(Probe.nothing)),
        SelectableRow(views.Text("regular"), false, false, views.Callback.action(Probe.nothing)),
    }).spacing(0);
    window.end();
    var frame = try window.render(rows, 300, 100);
    defer frame.deinit();
    try std.testing.expectEqual(@as(f32, 22), window.hits.items[0].rect.height);
    try std.testing.expectEqual(@as(f32, 28), window.hits.items[1].rect.height);
}
