//! A browser's tab bar: one tab per document, a close button on each, and a
//! new-tab button after them. Pure composition, like `TabView`: tapping a tab
//! sets `selection`, and the app keeps the documents and what each shows.

// View constructors are PascalCase functions, as in SwiftUI (see CLAUDE.md).
// zlint-disable case-convention

const std = @import("std");
const log = std.log.scoped(.ziggui_tab_bar);
const mod = @import("module.zig");
const renderer = @import("renderer");

/// The narrowest a tab gets before the bar scrolls sideways, in points.
const tab_min_width: f32 = 96;

/// A tab's height, in points.
const tab_height: f32 = 28;

/// The gap between tabs, in points.
const tab_spacing: f32 = 4;

/// The padding round the row, in points.
const bar_padding: f32 = 4;

/// The new-tab button's width, in points: its glyph and padding.
const new_button_width: f32 = 28;

/// What the bar's `GeometryReader` builds from: the arguments, kept in the
/// frame's build arena.
const TabBarContent = struct {
    const Self = @This();

    /// The selected tab's index.
    selection: mod.Binding(i64),

    /// The tabs, in order.
    items: []const mod.TabBarItem,

    /// What the new-tab button does; null shows none.
    on_new: ?mod.Callback,

    /// The drag state reordering the tabs; null keeps them where they are.
    state: ?*mod.TabBarState,

    /// Builds the row for the width the bar is given, telling the drag state each tab's pitch.
    ///
    /// - `self`: the arguments.
    /// - `size`: the bar's size.
    /// - Returns: the row.
    fn build(self: *const Self, size: renderer.Size) mod.View {
        if (self.state) |state| {
            const count: f32 = @floatFromInt(@max(self.items.len, 1));
            const new_width: f32 = if (self.on_new != null) new_button_width + tab_spacing else 0;
            state.count = self.items.len;
            state.stride = @max((size.width - 2 * bar_padding - new_width + tab_spacing) / count, tab_min_width + tab_spacing);
        }
        return Self.row(self.selection, self.items, self.on_new, self.state);
    }

    /// The row of tabs and the new-tab button.
    ///
    /// - `selection`: the selected tab's index.
    /// - `items`: the tabs, in order.
    /// - `on_new`: what the new-tab button does; null shows none.
    /// - `state`: the drag state; null for none.
    /// - Returns: the row.
    fn row(selection: mod.Binding(i64), items: []const mod.TabBarItem, on_new: ?mod.Callback, state: ?*mod.TabBarState) mod.View {
        const arena = mod.BuildScope.shared().allocator();
        const tokens = mod.BuildScope.shared().tokens();
        const ground = mod.BuildScope.shared().theme().colors.control_background;
        const selected: i64 = if (items.len == 0) -1 else std.math.clamp(selection.get(), 0, @as(i64, @intCast(items.len - 1)));
        const cells = arena.alloc(mod.View, items.len + 1) catch @panic("oom");
        for (items, cells[0..items.len], 0..) |item, *cell, index| {
            const is_selected = index == selected;
            const color = if (is_selected) tokens.label else tokens.secondary_label;
            const close = if (item.on_close) |on_close| mod.Icon(.x, 12, tokens.secondary_label).padding(3).onTapGesture(on_close).help("Close this tab") else mod.Empty();
            const symbol = if (item.icon) |icon| mod.Icon(icon, 14, color) else mod.Empty();
            const tab = mod.HStack(.{ symbol, mod.Text(item.title).font(.callout).foregroundStyle(color).frameMaxWidth(), close })
                .spacing(6)
                .paddingInsets(.{ .leading = 10, .trailing = 6 })
                .frameHeight(tab_height)
                .frameMinWidth(tab_min_width)
                .frameMaxWidth()
                .background(if (is_selected) ground else renderer.Color.clear)
                .cornerRadius(7);
            const tappable = tab.onTapGesture(mod.Callback.select(selection, @intCast(index))).help(if (item.help.len > 0) item.help else item.title);
            // The drag on a wrapper, the tap on the tab inside it: one view's drag
            // region sits over its own tap region and would take every press, where
            // a tap on a tappable view inside a draggable one taps it and arms the drag.
            cell.* = if (state) |tab_bar_state| mod.HStack(.{tappable}).spacing(0).frameMinWidth(tab_min_width).frameMaxWidth().onDrag(tab_bar_state.dragCallback(index)) else tappable;
        }
        cells[items.len] = if (on_new) |action| mod.Icon(.plus, 14, tokens.secondary_label).padding(7).onTapGesture(action).help("Open a new tab") else mod.Empty();
        return mod.HStack(cells).spacing(tab_spacing).padding(bar_padding).frameMaxWidth();
    }
};

/// A row of equal-width tabs filling the width it is offered, the selected
/// one on the control ground, each with its close button when it has one,
/// then a new-tab button when `on_new` is set. Titles cut off with "…" as
/// tabs narrow; past `tab_min_width` each, the row scrolls sideways. With a
/// `state`, a tab dragged past the middle of a neighbour changes places with
/// it (`TabBarState.on_move`, which keeps `selection` on the tab it chose);
/// a press on a tab selects it either way.
///
/// - `selection`: the selected tab's index.
/// - `items`: the tabs, in order.
/// - `on_new`: what the new-tab button does; null shows none.
/// - `state`: the app's drag state, to reorder the tabs; null keeps them where they are.
/// - Returns: the bar.
pub fn TabBar(selection: mod.Binding(i64), items: []const mod.TabBarItem, on_new: ?mod.Callback, state: ?*mod.TabBarState) mod.View {
    const content = mod.BuildScope.shared().allocator().create(TabBarContent) catch @panic("oom");
    content.* = .{ .selection = selection, .items = items, .on_new = on_new, .state = state };
    return mod.GeometryReader(TabBarContent, content, TabBarContent.build).frameHeight(tab_height + 2 * bar_padding).frameMaxWidth();
}

// -----------------------------------------------------------------------------
// Unit Tests

/// Helpers shared by the tests below.
const TestSupport = struct {
    const Self = @This();

    /// How many times a close button was tapped.
    var closed: usize = 0;

    /// How many times the new-tab button was tapped.
    var opened: usize = 0;

    /// Counts a close.
    fn close() void {
        closed += 1;
    }

    /// Counts a new tab.
    fn open() void {
        opened += 1;
    }

    /// A rectangle's centre.
    ///
    /// - `rect`: the rectangle.
    /// - Returns: its centre.
    fn centre(rect: renderer.Rect) renderer.Point {
        return .{ .x = rect.x + rect.width / 2, .y = rect.y + rect.height / 2 };
    }
};

test {
    std.testing.refAllDecls(@This());
    // Nothing here does I/O to trace.
    _ = log;
}

test "tab bar selects a tapped tab, closes on its button, and opens a new one" {
    const allocator = std.testing.allocator;
    var selection = renderer.State(i64).init(allocator, 0);
    defer selection.deinit();
    TestSupport.closed = 0;
    TestSupport.opened = 0;
    const window = try mod.TestWindow.create(allocator);
    defer window.destroy();
    window.begin(renderer.MacosTheme.light);
    const items = [_]mod.TabBarItem{
        .{ .title = "Zig Web", .on_close = mod.Callback.action(TestSupport.close) },
        .{ .title = "A page with a long title that will not fit", .on_close = mod.Callback.action(TestSupport.close) },
    };
    const view = TabBar(selection.binding(), &items, mod.Callback.action(TestSupport.open), null);
    window.end();
    var frame = try window.render(view, 600, 44);
    defer frame.deinit();
    try window.expectHitsWithin(.{ .x = 0, .y = 0, .width = 600, .height = 44 });

    // Two equal tabs, each with its close button inside, then the new-tab button.
    const hits = window.hits.items;
    try std.testing.expectEqual(5, hits.len);
    try std.testing.expectEqual(hits[0].rect.width, hits[2].rect.width);
    // The second tab, away from its close button, selects it.
    try std.testing.expect(window.tap(.{ .x = hits[2].rect.x + 20, .y = hits[2].rect.y + hits[2].rect.height / 2 }));
    try std.testing.expectEqual(@as(i64, 1), selection.get());
    // The first tab's close button closes, and selects nothing.
    try std.testing.expect(window.tap(TestSupport.centre(hits[1].rect)));
    try std.testing.expectEqual(1, TestSupport.closed);
    try std.testing.expectEqual(@as(i64, 1), selection.get());
    // The new-tab button, last.
    try std.testing.expect(window.tap(TestSupport.centre(hits[4].rect)));
    try std.testing.expectEqual(1, TestSupport.opened);
}

test "tab bar selects a tapped tab while its tabs can be dragged too" {
    const allocator = std.testing.allocator;
    var selection = renderer.State(i64).init(allocator, 0);
    defer selection.deinit();
    var state: mod.TabBarState = .{};
    const window = try mod.TestWindow.create(allocator);
    defer window.destroy();
    window.begin(renderer.MacosTheme.light);
    const items = [_]mod.TabBarItem{ .{ .title = "One" }, .{ .title = "Two" } };
    const view = TabBar(selection.binding(), &items, null, &state);
    window.end();
    var frame = try window.render(view, 600, 44);
    defer frame.deinit();
    const second = window.hits.items[window.hits.items.len - 1].rect;
    try std.testing.expect(window.tap(.{ .x = second.x + second.width / 2, .y = second.y + second.height / 2 }));
    try std.testing.expectEqual(@as(i64, 1), selection.get());
    // The press armed the second tab's drag too.
    try std.testing.expectEqual(@as(?usize, 1), state.dragging);
}
