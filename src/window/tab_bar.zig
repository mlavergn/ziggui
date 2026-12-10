//! A browser's tab bar: one tab per document, a close button on each, and a
//! new-tab button after them. Pure composition, like `TabView`: tapping a tab
//! sets `selection`, and the app keeps the documents and what each shows.

// View constructors are PascalCase functions, as in SwiftUI (see CLAUDE.md).
// zlint-disable case-convention

const std = @import("std");
const log = std.log.scoped(.ziggui_tab_bar);
const mod = @import("module.zig");
const renderer = @import("renderer");
const views = @import("views");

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

/// The side of the close button's square (its icon and padding), where a
/// changed tab's dot stands instead, in points.
const close_side: f32 = 18;

/// The changed mark's diameter, in points.
const dot_diameter: f32 = 8;

/// The selected tab's outline, in points, where its ground does not show.
const outline_width: f32 = 1;

/// How near, per color channel, the selected tab's ground may come to the
/// window's before it no longer shows and an outline marks the tab instead.
const ground_tolerance: f32 = 0.02;

/// A preview tab's tap, in the frame's build arena: selects it, and a
/// double click keeps it (`TabBarItem.on_keep`).
const PreviewTap = struct {
    const Self = @This();

    /// The selected tab's index.
    selection: views.Binding(i64),

    /// The tab's index.
    index: i64,

    /// What keeps the tab.
    on_keep: views.Callback,

    /// The tab's tap: a plain select unless it is a preview with `on_keep`.
    ///
    /// - `selection`: the selected tab's index.
    /// - `item`: the tab.
    /// - `index`: its index.
    /// - Returns: the callback.
    fn of(selection: views.Binding(i64), item: mod.TabBarItem, index: i64) views.Callback {
        const on_keep = (if (item.preview) item.on_keep else null) orelse return views.Callback.select(selection, index);
        const tap = views.BuildScope.shared().allocator().create(Self) catch @panic("oom");
        tap.* = .{ .selection = selection, .index = index, .on_keep = on_keep };
        return views.Callback.init(Self, tap, Self.fire);
    }

    /// Selects the tab; on a double click's second press, keeps it too.
    ///
    /// - `self`: the tap.
    fn fire(self: *Self) void {
        self.selection.set(self.index);
        if (views.PointerInput.shared().isDoubleClick()) self.on_keep.call();
    }
};

/// What the bar's `GeometryReader` builds from: the arguments, kept in the
/// frame's build arena.
const TabBarContent = struct {
    const Self = @This();

    /// The selected tab's index.
    selection: views.Binding(i64),

    /// The tabs, in order.
    items: []const mod.TabBarItem,

    /// What the new-tab button does; null shows none.
    on_new: ?views.Callback,

    /// The drag state reordering the tabs; null keeps them where they are.
    state: ?*mod.TabBarState,

    /// Builds the row for the width the bar is given, telling the drag state each tab's pitch.
    ///
    /// - `self`: the arguments.
    /// - `size`: the bar's size.
    /// - Returns: the row.
    fn build(self: *const Self, size: renderer.Size) views.View {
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
    fn row(selection: views.Binding(i64), items: []const mod.TabBarItem, on_new: ?views.Callback, state: ?*mod.TabBarState) views.View {
        const arena = views.BuildScope.shared().allocator();
        const tokens = views.BuildScope.shared().tokens();
        const colors = views.BuildScope.shared().theme().colors;
        const ground = colors.control_background;
        // A ground the window's own (high contrast's black or white, where every
        // title is the label's color too) cannot mark the tab: an outline does.
        const outline: ?renderer.Color = if (ground.approxEql(colors.window_background, ground_tolerance)) tokens.label else null;
        const selected: i64 = if (items.len == 0) -1 else std.math.clamp(selection.get(), 0, @as(i64, @intCast(items.len - 1)));
        const cells = arena.alloc(views.View, items.len + 1) catch @panic("oom");
        for (items, cells[0..items.len], 0..) |item, *cell, index| {
            const is_selected = index == selected;
            const color = if (is_selected) tokens.label else tokens.secondary_label;
            const close = Self.closeMark(item, color);
            const symbol = if (item.icon) |icon| views.Icon(icon, 14, color) else views.Empty();
            // A hover scope: a changed tab's close button shows over its dot
            // while the pointer is on the tab, as the frame paints.
            const title = views.Text(item.title).font(.callout).foregroundStyle(color);
            const shaped = views.HStack(.{ symbol, (if (item.preview) title.italic() else title).frameMaxWidth(), close })
                .spacing(6)
                .paddingInsets(.{ .leading = 10, .trailing = 6 })
                .frameHeight(tab_height)
                .frameMinWidth(tab_min_width)
                .frameMaxWidth()
                .background(if (is_selected) ground else renderer.Color.clear)
                .cornerRadius(7);
            const marked = if (is_selected and outline != null) shaped.border(outline.?, outline_width) else shaped;
            const tab = marked.hoverScope();
            const tappable = tab.onTapGesture(PreviewTap.of(selection, item, @intCast(index))).help(if (item.help.len > 0) item.help else item.title);
            // The drag on a wrapper, the tap on the tab inside it: one view's drag
            // region sits over its own tap region and would take every press, where
            // a tap on a tappable view inside a draggable one taps it and arms the drag.
            cell.* = if (state) |tab_bar_state| views.HStack(.{tappable}).spacing(0).frameMinWidth(tab_min_width).frameMaxWidth().onDrag(tab_bar_state.dragCallback(index)) else tappable;
        }
        cells[items.len] = if (on_new) |action| views.Icon(.plus, 14, tokens.secondary_label).padding(7).onTapGesture(action).help("Open a new tab") else views.Empty();
        return views.HStack(cells).spacing(tab_spacing).padding(bar_padding).frameMaxWidth();
    }

    /// A tab's close button; for a tab whose document has unsaved changes,
    /// a dot in its place that gives way to it while the pointer is on the
    /// tab (the tab's hover scope), and closes too.
    ///
    /// - `item`: the tab.
    /// - `color`: the tab's text color, the dot's.
    /// - Returns: the mark; empty for a tab that does not close.
    fn closeMark(item: mod.TabBarItem, color: renderer.Color) views.View {
        const on_close = item.on_close orelse return views.Empty();
        const tokens = views.BuildScope.shared().tokens();
        const button = views.Icon(.x, 12, tokens.secondary_label).padding(3).onTapGesture(on_close).help("Close this tab");
        if (!item.changed) return button;
        // The circle in a stack of its own: a second frame on the circle would replace its first.
        const dot = views.ZStack(.{views.Circle(color).frame(dot_diameter, dot_diameter)}).frame(close_side, close_side);
        return views.ZStack(.{ dot.onTapGesture(on_close).help("Unsaved changes: close this tab").concealOnHover(), button.revealOnHover() });
    }
};

/// A row of equal-width tabs filling the width it is offered, the selected
/// one on the control ground (outlined in the label's color where that
/// ground is the window's, as in high contrast), each with its close button
/// when it has one (a dot in its place for a `changed` tab, while the pointer
/// is elsewhere; a `preview` tab's title in italics, a double click on it
/// calling `on_keep`), then a new-tab button when `on_new` is set. Titles cut off with "…" as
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
pub fn TabBar(selection: views.Binding(i64), items: []const mod.TabBarItem, on_new: ?views.Callback, state: ?*mod.TabBarState) views.View {
    const content = views.BuildScope.shared().allocator().create(TabBarContent) catch @panic("oom");
    content.* = .{ .selection = selection, .items = items, .on_new = on_new, .state = state };
    return views.GeometryReader(TabBarContent, content, TabBarContent.build).frameHeight(tab_height + 2 * bar_padding).frameMaxWidth();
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

    /// How many times a preview tab was kept.
    var kept: usize = 0;

    /// Counts a kept preview.
    fn keep() void {
        kept += 1;
    }

    /// A rectangle's centre.
    ///
    /// - `rect`: the rectangle.
    /// - Returns: its centre.
    fn centre(rect: renderer.Rect) renderer.Point {
        return .{ .x = rect.x + rect.width / 2, .y = rect.y + rect.height / 2 };
    }

    /// Whether two frames of one size draw anything differently inside a rectangle.
    ///
    /// - `first`: one frame.
    /// - `second`: the other, the same size.
    /// - `rect`: the rectangle compared, in pixels.
    /// - Returns: true when a pixel inside it differs.
    fn differsWithin(first: *const renderer.Framebuffer, second: *const renderer.Framebuffer, rect: renderer.Rect) bool {
        const left: usize = @intFromFloat(rect.x);
        const top: usize = @intFromFloat(rect.y);
        const right: usize = @intFromFloat(rect.x + rect.width);
        const bottom: usize = @intFromFloat(rect.y + rect.height);
        for (top..bottom) |y| for (left..right) |x| {
            const at = y * first.width + x;
            if (!std.meta.eql(first.pixels[at], second.pixels[at])) return true;
        };
        return false;
    }

    /// The brightest red channel on a rectangle's left edge, halfway down: its first three columns.
    ///
    /// - `framebuffer`: the frame.
    /// - `rect`: the rectangle, in pixels.
    /// - Returns: the brightness, 0 to 1.
    fn edgeBrightness(framebuffer: *const renderer.Framebuffer, rect: renderer.Rect) f32 {
        const left: usize = @intFromFloat(rect.x);
        const row: usize = @intFromFloat(rect.y + rect.height / 2);
        var brightest: f32 = 0;
        for (left..left + 3) |x| brightest = @max(brightest, framebuffer.pixels[row * framebuffer.width + x].r);
        return brightest;
    }

    /// How many pixels across a rectangle's middle row differ from its leftmost: the width of what is drawn there.
    ///
    /// - `framebuffer`: the frame.
    /// - `rect`: the rectangle, in pixels.
    /// - Returns: the count.
    fn inkWidth(framebuffer: *const renderer.Framebuffer, rect: renderer.Rect) usize {
        const left: usize = @intFromFloat(rect.x);
        const right: usize = @intFromFloat(rect.x + rect.width);
        const row: usize = @intFromFloat(rect.y + rect.height / 2);
        const ground = framebuffer.pixels[row * framebuffer.width + left];
        var count: usize = 0;
        for (left..right) |x| {
            if (!std.meta.eql(framebuffer.pixels[row * framebuffer.width + x], ground)) count += 1;
        }
        return count;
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
    const window = try views.TestWindow.create(allocator);
    defer window.destroy();
    window.begin(renderer.MacosTheme.light);
    const items = [_]mod.TabBarItem{
        .{ .title = "Zig Web", .on_close = views.Callback.action(TestSupport.close) },
        .{ .title = "A page with a long title that will not fit", .on_close = views.Callback.action(TestSupport.close) },
    };
    const view = TabBar(selection.binding(), &items, views.Callback.action(TestSupport.open), null);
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
    const window = try views.TestWindow.create(allocator);
    defer window.destroy();
    window.begin(renderer.MacosTheme.light);
    const items = [_]mod.TabBarItem{ .{ .title = "One" }, .{ .title = "Two" } };
    const view = TabBar(selection.binding(), &items, null, &state);
    window.end();
    var frame = try window.render(view, 600, 44);
    defer frame.deinit();
    const second = window.hits.items[window.hits.items.len - 1].rect;
    try std.testing.expect(window.tap(TestSupport.centre(second)));
    try std.testing.expectEqual(@as(i64, 1), selection.get());
    // The press armed the second tab's drag too.
    try std.testing.expectEqual(@as(?usize, 1), state.dragging);
}

test "a double click on a preview tab keeps it, and a click only selects it" {
    const allocator = std.testing.allocator;
    var selection = renderer.State(i64).init(allocator, 0);
    defer selection.deinit();
    TestSupport.kept = 0;
    defer views.PointerInput.shared().setTapCount(1);
    const window = try views.TestWindow.create(allocator);
    defer window.destroy();
    // Its title is in italics, which the test window's one face cannot show.
    const items = [_]mod.TabBarItem{ .{ .title = "main.zig", .on_keep = views.Callback.action(TestSupport.keep) }, .{ .title = "app.zig", .preview = true, .on_keep = views.Callback.action(TestSupport.keep) } };
    window.begin(renderer.MacosTheme.light);
    const view = TabBar(selection.binding(), &items, null, null);
    window.end();
    var frame = try window.render(view, 600, 44);
    defer frame.deinit();
    const tab = window.hits.items[1].rect;

    // A double click on a tab that is not a preview only selects it.
    const plain = TestSupport.centre(window.hits.items[0].rect);
    try std.testing.expect(window.tap(plain));
    views.PointerInput.shared().setTapCount(2);
    try std.testing.expect(window.tap(plain));
    try std.testing.expectEqual(0, TestSupport.kept);
    views.PointerInput.shared().setTapCount(1);

    // One click selects it; the second press of a double click keeps it too.
    try std.testing.expect(window.tap(TestSupport.centre(tab)));
    try std.testing.expectEqual(@as(i64, 1), selection.get());
    try std.testing.expectEqual(0, TestSupport.kept);
    views.PointerInput.shared().setTapCount(2);
    try std.testing.expect(window.tap(TestSupport.centre(tab)));
    try std.testing.expectEqual(1, TestSupport.kept);
}

test "a changed tab shows a dot for its close button while the pointer is elsewhere, and the dot closes" {
    const allocator = std.testing.allocator;
    var selection = renderer.State(i64).init(allocator, 0);
    defer selection.deinit();
    TestSupport.closed = 0;
    const window = try views.TestWindow.create(allocator);
    defer window.destroy();
    const items = [_]mod.TabBarItem{
        .{ .title = "main.zig", .on_close = views.Callback.action(TestSupport.close), .changed = true },
        .{ .title = "app.zig", .on_close = views.Callback.action(TestSupport.close) },
    };

    window.begin(renderer.MacosTheme.light);
    const dotted = TabBar(selection.binding(), &items, null, null);
    window.end();
    var dotted_frame = try window.render(dotted, 600, 44);
    defer dotted_frame.deinit();
    // The dot sits where the close button would: a square of the button's side, which closes.
    const dot = for (window.hits.items) |hit| {
        if (hit.rect.width == close_side and hit.rect.height == close_side) break hit.rect;
    } else return error.TestUnexpectedResult;
    try std.testing.expect(window.tap(TestSupport.centre(dot)));
    try std.testing.expectEqual(1, TestSupport.closed);
    // The dot keeps its own size inside the square.
    const ink: f32 = @floatFromInt(TestSupport.inkWidth(&dotted_frame, dot));
    try std.testing.expect(ink >= dot_diameter - 2 and ink <= dot_diameter + 2);

    // The pointer on the changed tab: its close button shows in the dot's place.
    const centre = TestSupport.centre(dot);
    window.begin(renderer.MacosTheme.light);
    window.hover_point = .{ .x = centre.x - 60, .y = centre.y };
    const pointed = TabBar(selection.binding(), &items, null, null);
    window.end();
    var pointed_frame = try window.render(pointed, 600, 44);
    defer pointed_frame.deinit();
    try std.testing.expect(TestSupport.differsWithin(&dotted_frame, &pointed_frame, dot));

    // The pointer on the other tab: the dot again, as no state is kept.
    window.begin(renderer.MacosTheme.light);
    window.hover_point = .{ .x = 590, .y = centre.y };
    const elsewhere = TabBar(selection.binding(), &items, null, null);
    window.end();
    var elsewhere_frame = try window.render(elsewhere, 600, 44);
    defer elsewhere_frame.deinit();
    try std.testing.expect(!TestSupport.differsWithin(&dotted_frame, &elsewhere_frame, dot));
}

test "the selected tab is outlined where its ground is the window's, as in high contrast" {
    const allocator = std.testing.allocator;
    var selection = renderer.State(i64).init(allocator, 0);
    defer selection.deinit();
    const window = try views.TestWindow.create(allocator);
    defer window.destroy();
    // High contrast's dark: the control ground and every title as the window's black and the label's white.
    var contrasted = renderer.MacosTheme.dark;
    contrasted.colors.window_background = renderer.Color.black;
    contrasted.colors.control_background = renderer.Color.black;
    contrasted.colors.secondary_label = contrasted.colors.label;
    const items = [_]mod.TabBarItem{ .{ .title = "One" }, .{ .title = "Two" } };

    window.begin(contrasted);
    // On the window's black, as an app draws it (the test window clears to white).
    const first = TabBar(selection.binding(), &items, null, null).background(renderer.Color.black);
    window.end();
    var first_frame = try window.render(first, 600, 44);
    defer first_frame.deinit();
    const tab = window.hits.items[0].rect;
    // The selected tab's left edge is drawn in the label's white (a stroke on the edge, half of it inside).
    try std.testing.expect(TestSupport.edgeBrightness(&first_frame, tab) > 0.25);

    // The other tab selected: the first tab's edge is the window's black again.
    selection.set(1);
    window.begin(contrasted);
    const second = TabBar(selection.binding(), &items, null, null).background(renderer.Color.black);
    window.end();
    var second_frame = try window.render(second, 600, 44);
    defer second_frame.deinit();
    try std.testing.expect(TestSupport.edgeBrightness(&second_frame, tab) < 0.1);
}
