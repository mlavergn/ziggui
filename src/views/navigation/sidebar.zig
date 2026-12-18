//! A macOS-style source-list sidebar of selectable rows.

// View constructors are PascalCase functions, as in SwiftUI.
// zlint-disable case-convention

const std = @import("std");
const log = std.log.scoped(.ziggui_sidebar);
const mod = @import("module.zig");
const views = @import("../module.zig");
const renderer = @import("renderer");

/// The keys a `Sidebar` takes while it has the focus, in the build arena:
/// the arrows, Page Up and Down, Home and End move its selection (`RowMotion`).
const SidebarKeys = struct {
    const Self = @This();

    /// The selected row's index.
    selection: renderer.Binding(i64),
    /// How many rows.
    count: usize,

    /// Moves the selection for a motion key.
    ///
    /// - `self`: the keys.
    /// - `key`: the key.
    /// - Returns: handled when it moved the selection.
    fn press(self: *Self, key: views.Key) views.KeyPressResult {
        const value = self.selection.get();
        const current: ?usize = if (value >= 0 and value < self.count) @intCast(value) else null;
        const next = views.RowMotion.target(key, current, self.count, self.count) orelse return .ignored;
        self.selection.set(@intCast(next));
        return .handled;
    }
};

/// A macOS 26 source-list sidebar: a vertical list of selectable rows with a
/// rounded "liquid glass" selection highlight, a leading icon, and a live hover
/// fill. Pure composition — each row is an `HStack` with an
/// `onTap(Callback.select)` that drives `selection`. Drop it inside a
/// `NavigationSplitView`'s sidebar pane (ideally over a `Material`). It takes
/// the keyboard focus on a press or Tab, and the arrows, Page Up and Down,
/// Home and End then move the selection.
///
/// - `items`: the rows.
/// - `selection`: the selected row's index.
/// - Returns: the sidebar.
pub fn Sidebar(items: []const mod.SidebarItem, selection: renderer.Binding(i64)) views.View {
    return SidebarStyled(items, selection, .neutral);
}

/// `Sidebar` with an explicit selection style (see `SidebarStyle`). Rows with a
/// `detail` subtitle render as two lines (chat-list style).
///
/// - `items`: the rows.
/// - `selection`: the selected row's index.
/// - `style`: how the selection is highlighted.
/// - Returns: the sidebar.
pub fn SidebarStyled(items: []const mod.SidebarItem, selection: renderer.Binding(i64), style: mod.SidebarStyle) views.View {
    const tokens = views.BuildScope.shared().tokens();
    const rows = views.BuildScope.shared().allocator().alloc(views.View, items.len) catch @panic("oom");
    for (items, 0..) |item, index| {
        const is_selected = selection.get() == @as(i64, @intCast(index));
        const prominent_selected = is_selected and style == .prominent;
        // Allocate the row's children in the build arena — `StackBuilder.fromSlice`
        // keeps the slice, so a stack-local array would dangle after we return.
        const contents = views.BuildScope.shared().allocator().alloc(views.View, 3) catch @panic("oom");
        var count: usize = 0;
        if (item.icon) |icon| {
            contents[count] = views.Icon(icon, 16, if (prominent_selected) tokens.on_accent else null);
            count += 1;
        }
        // Truncated, so a label too long for the sidebar never pushes its icon out.
        var title = views.Text(item.label).truncated();
        if (prominent_selected) title = title.foregroundStyle(tokens.on_accent);
        if (item.detail) |detail| {
            var subtitle = views.Text(detail).font(.subheadline).truncated();
            subtitle = subtitle.foregroundStyle(if (prominent_selected) tokens.on_accent.withAlpha(0.75) else tokens.secondary_label);
            contents[count] = views.StackBuilder.make(.vertical, 2, .leading, .{ title, subtitle });
        } else {
            contents[count] = title;
        }
        count += 1;
        contents[count] = views.Spacer();
        count += 1;
        // Native sidebar rows are 32pt tall (16pt line + 8pt above/below).
        const vertical_padding: f32 = if (item.detail != null) 7 else 8;
        var row = views.StackBuilder.fromSlice(.horizontal, 8, .center, contents[0..count])
            .paddingInsets(.{ .top = vertical_padding, .leading = 10, .bottom = vertical_padding, .trailing = 8 })
            .frameMaxWidth()
            .cornerRadius(if (style == .prominent) 10 else 6)
            .onTapGesture(views.Callback.select(selection, @intCast(index)));
        if (is_selected) {
            // Neutral grey wash (settings source lists) or vivid accent
            // (content lists), per the style.
            row = row.background(if (style == .prominent) tokens.selection else tokens.quaternary_fill);
        } else {
            row = row.hoverFill(tokens.hover);
        }
        rows[index] = row;
    }
    const keys = views.BuildScope.shared().allocator().create(SidebarKeys) catch @panic("oom");
    keys.* = .{ .selection = selection, .count = items.len };
    return views.StackBuilder.fromSlice(.vertical, 2, .leading, rows).frameMaxWidth()
        .focusable(true)
        .focusEffectDisabled(true)
        .id(@intFromPtr(selection.context))
        .onKeyPress(views.KeyPressCallback.init(SidebarKeys, keys, SidebarKeys.press));
}

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    // Nothing here does I/O to trace.
    _ = log;
}

test "a sidebar takes the keys on a press, and the arrows move its selection" {
    const window = try views.TestWindow.create(std.testing.allocator);
    defer window.destroy();
    const focus = views.Focus.shared();
    defer focus.clear();
    var selection = renderer.State(i64).init(std.testing.allocator, 0);
    defer selection.deinit();
    const items = [_]mod.SidebarItem{ .{ .label = "Inbox" }, .{ .label = "Sent" }, .{ .label = "Drafts" } };
    window.begin(renderer.MacosTheme.light);
    const view = Sidebar(&items, selection.binding());
    window.end();
    var frame = try window.render(view, 200, 200);
    defer frame.deinit();
    const first = window.hits.items[0].rect;
    try std.testing.expect(window.press(.{ .x = first.midX(), .y = first.midY() }));
    try std.testing.expect(focus.holdsView(selection.binding().context));
    try std.testing.expect(window.key(.{ .name = .down }));
    try std.testing.expectEqual(@as(i64, 1), selection.get());
    try std.testing.expect(window.key(.{ .name = .end }));
    try std.testing.expectEqual(@as(i64, 2), selection.get());
}
