//! `List`: a SwiftUI-style scrolling vertical container with hairline dividers
//! between rows and grouped-row padding.

// View constructors are PascalCase functions, as in SwiftUI (see CLAUDE.md).
// zlint-disable case-convention

const std = @import("std");
const log = std.log.scoped(.ziggui_list);
const mod = @import("module.zig");
const renderer = @import("renderer");

/// A selecting outline `List`'s keys, in the build arena: `OutlineState.handleKey`
/// over the selected node's index, and Return activating the row.
const OutlineListKeys = struct {
    const Self = @This();

    /// The outline.
    outline: mod.ListOutline,
    /// The selected node's index, app-owned.
    selection: mod.Binding(?u64),
    /// The flat list's keys, for Return.
    flat: mod.ListKeys(ListRowIds),

    /// Moves or folds for an outline key; Return as a flat list's.
    ///
    /// - `self`: the keys.
    /// - `key`: the key.
    /// - Returns: handled when the key was the list's.
    fn press(self: *Self, key: mod.Key) mod.KeyPressResult {
        if (key.name == .enter) return self.flat.press(key);
        if (self.outline.nodes.len == 0 or self.flat.count == 0) return .ignored;
        // Nothing selected: the first motion key picks a row shown, as a flat list's does.
        const selected = self.selection.get() orelse {
            const name = key.name orelse return .ignored;
            const row: usize = switch (name) {
                .down, .home, .pageDown => 0,
                .up, .end, .pageUp => self.flat.count - 1,
                else => return .ignored,
            };
            self.selection.set(self.flat.idAt(row));
            if (self.flat.reveals_in) |list| mod.ScrollTarget.shared().request(list, self.flat.idAt(row));
            return .handled;
        };
        var index: usize = @intCast(@min(selected, self.outline.nodes.len - 1));
        const taken = self.outline.state.handleKey(self.outline.nodes, &index, key) catch |err| {
            log.warn("outline not folded: {s}", .{@errorName(err)});
            return .handled;
        };
        if (!taken) return .ignored;
        self.selection.set(index);
        if (self.flat.reveals_in) |list| mod.ScrollTarget.shared().request(list, index);
        return .handled;
    }
};

/// The rows' IDs, for a selecting `List`'s keys (`ListKeys`).
const ListRowIds = struct {
    const Self = @This();

    /// Each row's ID, in order.
    ids: []const u64,

    /// Row `index`'s ID.
    ///
    /// - `self`: the IDs.
    /// - `index`: the row.
    /// - Returns: its ID.
    fn idAt(self: *const Self, index: usize) u64 {
        return self.ids[index];
    }
};

/// A SwiftUI-style List: a scrolling vertical container with hairline dividers
/// between rows and grouped-background styling.
///
/// With `options.selection` (one row) or `options.selections` (several,
/// SwiftUI's `List(selection:)` over a `Set`) a tap selects a row, drawn
/// filled (the accent while the list has the keyboard focus, a grey
/// otherwise), and the list takes the focus on a press or Tab: the arrows,
/// Page Up and Down, Home and End move the selection, Return (and a double
/// click) calls `options.on_activate`. Over several rows ⇧ with a tap or a
/// motion key extends the run, ⌘-tap toggles a row, ⌘A selects every row. A row is named by its
/// `.id(…)`, else by its position. With `options.outline` the rows are an
/// outline's shown nodes, each `.id(node index)`, and → and ← fold it.
///
/// - `options`: how it selects; `.{}` for a list that selects nothing.
/// - `rows`: a tuple literal or a slice of views.
/// - Returns: the list.
pub fn List(options: mod.ListOptions, rows: anytype) mod.View {
    const scope = mod.BuildScope.shared();
    const allocator = scope.allocator();
    const views = mod.StackBuilder.toViews(rows);
    const flat = mod.StackBuilder.flattenGroups(views);
    const ids = allocator.alloc(u64, flat.len) catch @panic("oom");
    for (flat, ids, 0..) |row, *id, index| id.* = row.modifiers.id orelse index;
    const named = allocator.create(ListRowIds) catch @panic("oom");
    named.* = .{ .ids = ids };
    // Several rows (`selections`) or one (`selection`); null keys for a list that selects nothing.
    const selection = if (options.selections == null) options.selection else null;
    const selects = options.selections != null or selection != null;
    const list_id: u64 = if (options.selections) |set| @intFromPtr(set) else if (selection) |binding| @intFromPtr(binding.context) else 0;
    const keys: ?*mod.ListKeys(ListRowIds) = if (selects) mod.ListKeys(ListRowIds).kept(.{ .context = named, .count = flat.len, .id_fn = ListRowIds.idAt, .selection = selection, .selections = options.selections, .on_activate = options.on_activate, .activates_by_id = options.outline != null, .reveals_in = list_id }) else null;
    // The row the keys moved to last, scrolled into sight as this frame draws.
    const target_row = if (selects) mod.ScrollTarget.shared().take(list_id) else null;
    const focused = selects and mod.Focus.shared().isFocusedView(list_id, scope.window);
    const tokens = scope.tokens();
    // interleave dividers
    var with_dividers = allocator.alloc(mod.View, if (flat.len == 0) 0 else flat.len * 2 - 1) catch @panic("oom");
    var slot: usize = 0;
    for (flat, 0..) |row, index| {
        var shown = row;
        // Wrapped, so the row's own modifiers stay its own.
        if (keys) |taps| shown = mod.StackBuilder.make(.horizontal, 0, .center, .{row}).onTapGesture(taps.rowTap(index));
        if (target_row == ids[index]) shown.modifiers.scroll_target = true;
        shown = shown.paddingInsets(.{ .top = 6, .leading = 12, .bottom = 6, .trailing = 12 }).frameMaxWidth();
        if (keys) |selecting| if (selecting.isSelected(index)) {
            shown = shown.background(if (focused) tokens.accent else tokens.quaternary_fill);
            if (focused) shown = shown.foregroundStyle(tokens.on_accent);
        };
        with_dividers[slot] = shown;
        slot += 1;
        if (index + 1 < flat.len) {
            with_dividers[slot] = mod.Divider();
            slot += 1;
        }
    }
    const stack = mod.StackBuilder.fromSlice(.vertical, 0, .leading, with_dividers);
    const list = mod.ScrollView(stack);
    const selecting = keys orelse return list;
    const focused_list = list.focusable(true).focusEffectDisabled(true).id(list_id);
    const flat_keys = mod.KeyPressCallback.init(mod.ListKeys(ListRowIds), selecting, mod.ListKeys(ListRowIds).press);
    const outline = options.outline orelse return focused_list.onKeyPress(flat_keys);
    const binding = selection orelse return focused_list.onKeyPress(flat_keys);
    const outline_keys = allocator.create(OutlineListKeys) catch @panic("oom");
    outline_keys.* = .{ .outline = outline, .selection = binding, .flat = selecting.* };
    return focused_list.onKeyPress(mod.KeyPressCallback.init(OutlineListKeys, outline_keys, OutlineListKeys.press));
}

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    // Nothing here does I/O to trace.
    _ = log;
}

test "a selecting list selects a row on a tap, takes the focus, and moves it with the keys" {
    const window = try mod.TestWindow.create(std.testing.allocator);
    defer window.destroy();
    const focus = mod.Focus.shared();
    defer focus.clear();
    var selected = renderer.State(?u64).init(std.testing.allocator, null);
    defer selected.deinit();

    window.begin(renderer.MacosTheme.light);
    const view = List(.{ .selection = selected.binding() }, .{ mod.Text("one").id(11), mod.Text("two").id(22), mod.Text("three") });
    window.end();
    var frame = try window.render(view, 200, 200);
    defer frame.deinit();
    // A press on the second row selects it and gives the list the keys.
    try std.testing.expect(window.press(.{ .x = 50, .y = 40 }));
    try std.testing.expectEqual(@as(?u64, 22), selected.get());
    try std.testing.expect(focus.holdsView(selected.binding().context));
    try std.testing.expect(window.key(.{ .name = .down }));
    // The third row has no `.id`: its position names it.
    try std.testing.expectEqual(@as(?u64, 2), selected.get());
    try std.testing.expect(window.key(.{ .name = .home }));
    try std.testing.expectEqual(@as(?u64, 11), selected.get());
    try std.testing.expect(!window.key(.{ .char = 'x' }));
}

test "a list over several rows extends with ⇧, toggles with ⌘, and selects every row with ⌘A" {
    const window = try mod.TestWindow.create(std.testing.allocator);
    defer window.destroy();
    const focus = mod.Focus.shared();
    defer focus.clear();
    var selections = mod.ListSelection.init(std.testing.allocator);
    defer selections.deinit();

    window.begin(renderer.MacosTheme.light);
    const view = List(.{ .selections = &selections }, .{ mod.Text("one").id(11), mod.Text("two").id(22), mod.Text("three").id(33) });
    window.end();
    var frame = try window.render(view, 200, 200);
    defer frame.deinit();
    try std.testing.expect(window.press(.{ .x = 50, .y = 10 }));
    try std.testing.expect(selections.contains(11) and focus.holdsView(&selections));
    try std.testing.expect(window.key(.{ .name = .down, .shift = true }));
    try std.testing.expect(selections.contains(11) and selections.contains(22));
    try std.testing.expect(window.key(.{ .char = 'a', .command = true }));
    try std.testing.expectEqual(@as(usize, 3), selections.count());
    const pointer = mod.PointerInput.shared();
    defer pointer.setClickModifiers(false, false);
    pointer.setClickModifiers(false, true);
    try std.testing.expect(window.tap(.{ .x = 50, .y = 40 }));
    try std.testing.expect(!selections.contains(22) and selections.count() == 2);
}

/// Hears a list's activation, for the tests.
const Activated = struct {
    const Self = @This();

    /// What `on_activate` was last called with; null before any call.
    with: ?usize = null,

    /// Notes the activation.
    ///
    /// - `self`: the probe.
    /// - `index`: what the list passed.
    fn note(self: *Self, index: usize) void {
        self.with = index;
    }
};

test "a list's ⇧ run from a row since removed starts again from the head, and keeps that start" {
    const window = try mod.TestWindow.create(std.testing.allocator);
    defer window.destroy();
    const focus = mod.Focus.shared();
    defer focus.clear();
    var selections = mod.ListSelection.init(std.testing.allocator);
    defer selections.deinit();
    const all = [_]u64{ 11, 22, 33, 44, 55 };
    var rows: [5]mod.View = undefined;
    window.begin(renderer.MacosTheme.light);
    for (&rows, all) |*row, id| row.* = mod.Text("row").id(id);
    var view = List(.{ .selections = &selections }, @as([]const mod.View, &rows));
    window.end();
    var first = try window.render(view, 200, 300);
    first.deinit();
    // 22, then ⇧↓ to 33: the run is 22 and 33, anchored at 22.
    try std.testing.expect(window.press(.{ .x = 50, .y = 40 }));
    try std.testing.expect(window.key(.{ .name = .down, .shift = true }));
    try std.testing.expect(selections.contains(22) and selections.contains(33));
    // 22 goes; ⇧↓ twice runs from 33, the head, and keeps that start.
    window.begin(renderer.MacosTheme.light);
    const without = [_]u64{ 11, 33, 44, 55 };
    for (rows[0..4], without) |*row, id| row.* = mod.Text("row").id(id);
    view = List(.{ .selections = &selections }, @as([]const mod.View, rows[0..4]));
    window.end();
    var second = try window.render(view, 200, 300);
    second.deinit();
    try std.testing.expect(window.key(.{ .name = .down, .shift = true }));
    try std.testing.expect(window.key(.{ .name = .down, .shift = true }));
    try std.testing.expect(selections.contains(33) and selections.contains(44) and selections.contains(55));
}

test "an outline list's first ↓ picks its first row, and Return activates the node, not its place" {
    const window = try mod.TestWindow.create(std.testing.allocator);
    defer window.destroy();
    const focus = mod.Focus.shared();
    defer focus.clear();
    var outline = mod.OutlineState.init(std.testing.allocator, false);
    defer outline.deinit();
    const nodes = [_]mod.OutlineNode{
        .{ .key = "src", .has_children = true },
        .{ .key = "src/main.zig", .depth = 1 },
        .{ .key = "README", .depth = 0 },
    };
    var selected = renderer.State(?u64).init(std.testing.allocator, null);
    defer selected.deinit();
    var activated: Activated = .{};
    // `src` folded: its rows are node 0 and node 2.
    window.begin(renderer.MacosTheme.light);
    const view = List(.{
        .selection = selected.binding(),
        .outline = .{ .state = &outline, .nodes = &nodes },
        .on_activate = mod.IndexCallback.init(Activated, &activated, Activated.note),
    }, .{ mod.Text("src").id(0), mod.Text("README").id(2) });
    window.end();
    var frame = try window.render(view, 200, 200);
    defer frame.deinit();
    try std.testing.expect(window.press(.{ .x = 50, .y = 40 }));
    try std.testing.expectEqual(@as(?u64, 2), selected.get());
    // Nothing selected, ↓ picks the first row shown.
    selected.set(null);
    try std.testing.expect(window.key(.{ .name = .down }));
    try std.testing.expectEqual(@as(?u64, 0), selected.get());
    // README selected, Return passes its node, 2, not its place, 1.
    selected.set(2);
    try std.testing.expect(window.key(.{ .name = .enter }));
    try std.testing.expectEqual(@as(?usize, 2), activated.with);
}

test "a long list scrolls the row its keys moved to into sight" {
    const window = try mod.TestWindow.create(std.testing.allocator);
    defer window.destroy();
    const focus = mod.Focus.shared();
    defer focus.clear();
    var selected = renderer.State(?u64).init(std.testing.allocator, null);
    defer selected.deinit();
    var rows: [40]mod.View = undefined;
    const Draw = struct {
        const Self = @This();

        /// Forty rows in a list 200 points tall.
        ///
        /// - `test_window`: the window.
        /// - `row_views`: room for the rows.
        /// - `selection`: the list's selection.
        /// - Returns: nothing; propagates allocation failure.
        fn draw(test_window: *mod.TestWindow, row_views: *[40]mod.View, selection: mod.Binding(?u64)) !void {
            test_window.begin(renderer.MacosTheme.light);
            for (row_views, 0..) |*row, index| row.* = mod.Text("row").id(index);
            const list = List(.{ .selection = selection }, @as([]const mod.View, row_views)).frameHeight(200);
            test_window.end();
            var frame = try test_window.render(list, 200, 200);
            frame.deinit();
        }
    };
    try Draw.draw(window, &rows, selected.binding());
    try std.testing.expect(window.press(.{ .x = 50, .y = 10 }));
    try std.testing.expect(window.key(.{ .name = .end }));
    try std.testing.expectEqual(@as(?u64, 39), selected.get());
    // The frame the key asked for scrolls; the one after shows the last row at the bottom.
    try Draw.draw(window, &rows, selected.binding());
    try Draw.draw(window, &rows, selected.binding());
    selected.set(null);
    try std.testing.expect(window.press(.{ .x = 50, .y = 190 }));
    try std.testing.expectEqual(@as(?u64, 39), selected.get());
}
