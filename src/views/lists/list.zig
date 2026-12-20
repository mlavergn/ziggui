//! `List`: a SwiftUI-style scrolling vertical container with hairline dividers
//! between rows, or a window's source list, and `ListSection`, its sections.

// View constructors are PascalCase functions, as in SwiftUI.
// zlint-disable case-convention

const std = @import("std");
const log = std.log.scoped(.ziggui_list);
const mod = @import("module.zig");
const views = @import("../module.zig");
const renderer = @import("renderer");

/// A selecting outline `List`'s keys, in the build arena: `OutlineState.handleKey`
/// over the selected node's index, and Return activating the row.
const OutlineListKeys = struct {
    const Self = @This();

    /// The outline.
    outline: mod.ListOutline,
    /// The selected node's index, app-owned.
    selection: renderer.Binding(?u64),
    /// The flat list's keys, for Return.
    flat: mod.ListKeys(ListRowIds),

    /// Moves or folds for an outline key; Return as a flat list's.
    ///
    /// - `self`: the keys.
    /// - `key`: the key.
    /// - Returns: handled when the key was the list's.
    fn press(self: *Self, key: views.Key) views.KeyPressResult {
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
            if (self.flat.reveals_in) |list| views.ScrollTarget.shared().request(list, self.flat.idAt(row));
            return .handled;
        };
        var index: usize = @intCast(@min(selected, self.outline.nodes.len - 1));
        const taken = self.outline.state.handleKey(self.outline.nodes, &index, key) catch |err| {
            log.warn("outline not folded: {s}", .{@errorName(err)});
            return .handled;
        };
        if (!taken) return .ignored;
        self.selection.set(index);
        if (self.flat.reveals_in) |list| views.ScrollTarget.shared().request(list, index);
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

/// What a `List` makes of each of its entries.
const ListEntry = struct {
    const Self = @This();

    /// Whether the list's selection counts `entry`: not a `ListSection`'s
    /// header, nor a row `.selectionDisabled()` keeps out.
    ///
    /// - `entry`: a flattened entry of the list.
    /// - Returns: true for a row the list selects.
    fn selectable(entry: views.View) bool {
        return !entry.modifiers.list_section_header and !entry.modifiers.selection_disabled;
    }
};

/// A `List`'s measures in each `ListStyle`.
const ListMetrics = struct {
    const Self = @This();

    /// A plain row's padding.
    const plain_row: renderer.EdgeInsets = .{ .top = 6, .leading = 12, .bottom = 6, .trailing = 12 };
    /// A sidebar's inset from its pane's edges.
    const sidebar_inset: f32 = 10;
    /// A sidebar row's padding inside its rounded fill.
    const sidebar_row: renderer.EdgeInsets = .{ .top = 4, .leading = 8, .bottom = 4, .trailing = 8 };
    /// The room between two sidebar rows.
    const sidebar_spacing: f32 = 2;
    /// A sidebar row's corner radius.
    const sidebar_radius: f32 = 6;
    /// The room above a section's header that follows another section.
    const section_gap: f32 = 10;
};

/// A SwiftUI-style List: a scrolling vertical container with hairlines
/// between its rows (`ListStyle.plain`), or a window's source list
/// (`options.style = .sidebar`: inset, rounded rows, no hairlines).
///
/// With `options.selection` (one row) or `options.selections` (several,
/// SwiftUI's `List(selection:)` over a `Set`) a tap selects a row, drawn
/// filled (the accent while the list has the keyboard focus, a grey
/// otherwise), and the list takes the focus on a press or Tab: the arrows,
/// Page Up and Down, Home and End move the selection, Return (and a double
/// click) calls `options.on_activate`. Over several rows ⇧ with a tap or a
/// motion key extends the run, ⌘-tap toggles a row, ⌘A selects every row.
/// A row is named by its `.id(…)`, else by its position among the rows
/// (headers not counted).
/// Rows and headers sit at the list's leading edge.
/// With `options.outline` the rows are an outline's shown nodes, each
/// `.id(node index)`, and → and ← fold it. A `ListSection` among the rows
/// heads its own: its header is drawn as a heading, never selected, the keys
/// passing over it, as they pass a row marked `.selectionDisabled()`.
///
/// - `options`: how it selects and draws; `.{}` for a plain list that selects nothing.
/// - `rows`: a tuple literal or a slice of views and `ListSection`s.
/// - Returns: the list.
pub fn List(options: mod.ListOptions, rows: anytype) views.View {
    const scope = views.BuildScope.shared();
    const allocator = scope.allocator();
    const row_views = views.StackBuilder.toViews(rows);
    const flat = views.StackBuilder.flattenGroups(row_views);
    // The rows a selection counts: neither the sections' headers nor the
    // rows `.selectionDisabled()` keeps out.
    var row_count: usize = 0;
    for (flat) |row| {
        if (ListEntry.selectable(row)) row_count += 1;
    }
    const ids = allocator.alloc(u64, row_count) catch @panic("oom");
    var named_rows: usize = 0;
    for (flat) |row| {
        if (!ListEntry.selectable(row)) continue;
        ids[named_rows] = row.modifiers.id orelse named_rows;
        named_rows += 1;
    }
    const named = allocator.create(ListRowIds) catch @panic("oom");
    named.* = .{ .ids = ids };
    // Several rows (`selections`) or one (`selection`); null keys for a list that selects nothing.
    const selection = if (options.selections == null) options.selection else null;
    const selects = options.selections != null or selection != null;
    // Its focus identity: its scroll state's address when the app owns one, else its selection's.
    const list_id: u64 = if (options.scroll) |scroll| @intFromPtr(scroll) else if (options.selections) |set| @intFromPtr(set) else if (selection) |binding| @intFromPtr(binding.context) else 0;
    const keys: ?*mod.ListKeys(ListRowIds) = if (selects) mod.ListKeys(ListRowIds).kept(.{ .context = named, .count = row_count, .id_fn = ListRowIds.idAt, .selection = selection, .selections = options.selections, .on_activate = options.on_activate, .activates_by_id = options.outline != null, .reveals_in = list_id }) else null;
    // The row the keys moved to last, scrolled into sight as this frame draws.
    const target_row = if (selects) views.ScrollTarget.shared().take(list_id) else null;
    const focused = selects and views.Focus.shared().isFocusedView(list_id, scope.window);
    const tokens = scope.tokens();
    const sidebar = options.style == .sidebar;
    // Each entry, and a hairline after each plain row followed by another row.
    var shown_views: std.ArrayList(views.View) = .empty;
    shown_views.ensureTotalCapacity(allocator, flat.len * 2) catch @panic("oom");
    var row_index: usize = 0;
    for (flat, 0..) |entry, position| {
        if (entry.modifiers.list_section_header) {
            const inset: renderer.EdgeInsets = if (sidebar) ListMetrics.sidebar_row else ListMetrics.plain_row;
            const gap: f32 = if (position == 0) 0 else ListMetrics.section_gap;
            shown_views.appendAssumeCapacity(entry.paddingInsets(.{ .top = inset.top + gap, .leading = inset.leading, .bottom = inset.bottom, .trailing = inset.trailing }).frameMaxWidth().frameAlign(.leading));
            continue;
        }
        // A row the selection passes over gets no tap, target or selection
        // of the list's.
        const counted = ListEntry.selectable(entry);
        const index = row_index;
        if (counted) row_index += 1;
        // Wrapped, so the list's padding, frame and fill never replace the
        // row's own (one `Modifiers` bundle per view).
        var shown = views.StackBuilder.make(.horizontal, 0, .center, .{entry});
        if (counted) if (keys) |taps| {
            shown = shown.onTapGesture(taps.rowTap(index));
        };
        if (counted and target_row == ids[index]) shown.modifiers.scroll_target = true;
        const is_selected = counted and if (keys) |selecting| selecting.isSelected(index) else false;
        if (sidebar) {
            // At least a selectable row tall, taller for a row of two lines.
            shown = shown.paddingInsets(ListMetrics.sidebar_row).frameMaxWidth().frameAlign(.leading).frameMinHeight(views.SelectableRowStyle.height()).cornerRadius(ListMetrics.sidebar_radius);
            // Lit under the pointer only where a tap selects.
            if (counted and keys != null and !is_selected) shown = shown.hoverFill(tokens.hover);
        } else {
            shown = shown.paddingInsets(ListMetrics.plain_row).frameMaxWidth().frameAlign(.leading);
        }
        if (is_selected) {
            shown = shown.background(if (focused) tokens.accent else tokens.quaternary_fill);
            if (focused) shown = shown.foregroundStyle(tokens.on_accent);
        }
        shown_views.appendAssumeCapacity(shown);
        const next_is_row = position + 1 < flat.len and !flat[position + 1].modifiers.list_section_header;
        if (!sidebar and next_is_row) shown_views.appendAssumeCapacity(views.Divider());
    }
    const spacing: f32 = if (sidebar) ListMetrics.sidebar_spacing else 0;
    var stack = views.StackBuilder.fromSlice(.vertical, spacing, .leading, shown_views.items);
    if (sidebar) stack = stack.paddingInsets(.{ .top = ListMetrics.sidebar_inset, .leading = ListMetrics.sidebar_inset, .bottom = ListMetrics.sidebar_inset, .trailing = ListMetrics.sidebar_inset });
    const list = if (options.scroll) |scroll| views.ScrollViewState(scroll, stack) else views.ScrollView(stack);
    const selecting = keys orelse return list;
    const focused_list = list.focusable(true).focusEffectDisabled(true).id(list_id);
    const flat_keys = views.KeyPressCallback.init(mod.ListKeys(ListRowIds), selecting, mod.ListKeys(ListRowIds).press);
    const outline = options.outline orelse return focused_list.onKeyPress(flat_keys);
    const binding = selection orelse return focused_list.onKeyPress(flat_keys);
    const outline_keys = allocator.create(OutlineListKeys) catch @panic("oom");
    outline_keys.* = .{ .outline = outline, .selection = binding, .flat = selecting.* };
    return focused_list.onKeyPress(views.KeyPressCallback.init(OutlineListKeys, outline_keys, OutlineListKeys.press));
}

/// A section of a `List`'s rows, as SwiftUI's `Section(header:)`: `header`
/// as its heading (a title, or a stack with an accessory such as a button
/// beside it), in the subheadline style and the secondary label color, over
/// `rows`. The list never selects the header, and its keys pass over it.
/// Outside a `List` the section is its header and rows, spliced into the
/// enclosing stack as a `ForEach` is; a `VirtualList` row built as
/// `ListSection(header, .{})` is a section's header row.
///
/// - `header`: the heading.
/// - `rows`: the section's rows, a tuple literal or a slice of views.
/// - Returns: the section, a group of its header and rows.
pub fn ListSection(header: views.View, rows: anytype) views.View {
    const scope = views.BuildScope.shared();
    const row_views = views.StackBuilder.flattenGroups(views.StackBuilder.toViews(rows));
    const members = scope.allocator().alloc(views.View, row_views.len + 1) catch @panic("oom");
    // Wrapped, so the header's own modifiers stay its own.
    var heading = views.StackBuilder.make(.horizontal, 0, .center, .{header})
        .font(.subheadline)
        .fontWeight(.semibold)
        .foregroundStyle(scope.tokens().secondary_label);
    heading.modifiers.list_section_header = true;
    members[0] = heading;
    @memcpy(members[1..], row_views);
    return .{ .kind = .{ .group = members } };
}

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    // Nothing here does I/O to trace.
    _ = log;
}

test "a selecting list selects a row on a tap, takes the focus, and moves it with the keys" {
    const window = try views.TestWindow.create(std.testing.allocator);
    defer window.destroy();
    const focus = views.Focus.shared();
    defer focus.clear();
    var selected = renderer.State(?u64).init(std.testing.allocator, null);
    defer selected.deinit();

    window.begin(renderer.MacosTheme.light);
    const view = List(.{ .selection = selected.binding() }, .{ views.Text("one").id(11), views.Text("two").id(22), views.Text("three") });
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
    const window = try views.TestWindow.create(std.testing.allocator);
    defer window.destroy();
    const focus = views.Focus.shared();
    defer focus.clear();
    var selections = mod.ListSelection.init(std.testing.allocator);
    defer selections.deinit();

    window.begin(renderer.MacosTheme.light);
    const view = List(.{ .selections = &selections }, .{ views.Text("one").id(11), views.Text("two").id(22), views.Text("three").id(33) });
    window.end();
    var frame = try window.render(view, 200, 200);
    defer frame.deinit();
    try std.testing.expect(window.press(.{ .x = 50, .y = 10 }));
    try std.testing.expect(selections.contains(11) and focus.holdsView(&selections));
    try std.testing.expect(window.key(.{ .name = .down, .shift = true }));
    try std.testing.expect(selections.contains(11) and selections.contains(22));
    try std.testing.expect(window.key(.{ .char = 'a', .command = true }));
    try std.testing.expectEqual(@as(usize, 3), selections.count());
    const pointer = views.PointerInput.shared();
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
    const window = try views.TestWindow.create(std.testing.allocator);
    defer window.destroy();
    const focus = views.Focus.shared();
    defer focus.clear();
    var selections = mod.ListSelection.init(std.testing.allocator);
    defer selections.deinit();
    const all = [_]u64{ 11, 22, 33, 44, 55 };
    var rows: [5]views.View = undefined;
    window.begin(renderer.MacosTheme.light);
    for (&rows, all) |*row, id| row.* = views.Text("row").id(id);
    var view = List(.{ .selections = &selections }, @as([]const views.View, &rows));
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
    for (rows[0..4], without) |*row, id| row.* = views.Text("row").id(id);
    view = List(.{ .selections = &selections }, @as([]const views.View, rows[0..4]));
    window.end();
    var second = try window.render(view, 200, 300);
    second.deinit();
    try std.testing.expect(window.key(.{ .name = .down, .shift = true }));
    try std.testing.expect(window.key(.{ .name = .down, .shift = true }));
    try std.testing.expect(selections.contains(33) and selections.contains(44) and selections.contains(55));
}

test "an outline list's first ↓ picks its first row, and Return activates the node, not its place" {
    const window = try views.TestWindow.create(std.testing.allocator);
    defer window.destroy();
    const focus = views.Focus.shared();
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
        .on_activate = views.IndexCallback.init(Activated, &activated, Activated.note),
    }, .{ views.Text("src").id(0), views.Text("README").id(2) });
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
    const window = try views.TestWindow.create(std.testing.allocator);
    defer window.destroy();
    const focus = views.Focus.shared();
    defer focus.clear();
    var selected = renderer.State(?u64).init(std.testing.allocator, null);
    defer selected.deinit();
    var rows: [40]views.View = undefined;
    const Draw = struct {
        const Self = @This();

        /// Forty rows in a list 200 points tall.
        ///
        /// - `test_window`: the window.
        /// - `row_views`: room for the rows.
        /// - `selection`: the list's selection.
        /// - Returns: nothing; propagates allocation failure.
        fn draw(test_window: *views.TestWindow, row_views: *[40]views.View, selection: renderer.Binding(?u64)) !void {
            test_window.begin(renderer.MacosTheme.light);
            for (row_views, 0..) |*row, index| row.* = views.Text("row").id(index);
            const list = List(.{ .selection = selection }, @as([]const views.View, row_views)).frameHeight(200);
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

test "a list's section headers and selection-disabled rows are never selected, and its keys pass over them" {
    const window = try views.TestWindow.create(std.testing.allocator);
    defer window.destroy();
    const focus = views.Focus.shared();
    defer focus.clear();
    var selected = renderer.State(?u64).init(std.testing.allocator, null);
    defer selected.deinit();

    window.begin(renderer.MacosTheme.light);
    const view = List(.{ .selection = selected.binding(), .style = .sidebar }, .{
        ListSection(views.Text("Boards"), .{ views.Text("one").id(11), views.Text("a control").selectionDisabled() }),
        ListSection(views.Text("Actions"), .{ views.Text("two").id(22), views.Text("three") }),
    });
    window.end();
    var frame = try window.render(view, 200, 300);
    defer frame.deinit();
    // One tap region per selectable row, in order: none for a header or the row kept out.
    try std.testing.expectEqual(@as(usize, 3), window.hits.items.len);
    const one = window.hits.items[0].rect;
    const two = window.hits.items[1].rect;
    // The "Boards" header sits above "one": a tap on it hits nothing.
    try std.testing.expect(!window.tap(.{ .x = one.midX(), .y = one.y - 4 }));
    try std.testing.expectEqual(@as(?u64, null), selected.get());
    try std.testing.expect(window.press(.{ .x = one.midX(), .y = one.midY() }));
    try std.testing.expectEqual(@as(?u64, 11), selected.get());
    // The row kept out of the selection sits just under "one": a tap on it hits nothing.
    try std.testing.expect(one.maxY() + 4 < two.y);
    try std.testing.expect(!window.tap(.{ .x = one.midX(), .y = one.maxY() + 4 }));
    try std.testing.expectEqual(@as(?u64, 11), selected.get());
    // ↓ passes over that row and the "Actions" header to "two"; the third row is named by
    // its place among the rows, the headers not counted.
    try std.testing.expect(window.key(.{ .name = .down }));
    try std.testing.expectEqual(@as(?u64, 22), selected.get());
    try std.testing.expect(window.key(.{ .name = .end }));
    try std.testing.expectEqual(@as(?u64, 2), selected.get());
}

test "a row keeps its own padding in a list that selects nothing, as in one that selects" {
    var environment = views.TestEnvironment.init();
    environment.setup();
    defer environment.deinit();
    var selected = renderer.State(?u64).init(std.testing.allocator, null);
    defer selected.deinit();
    const context = environment.context();
    const Row = struct {
        const Self = @This();

        /// The height of a list's first row.
        ///
        /// - `row_context`: the context to measure in.
        /// - `list`: the list.
        /// - Returns: the row's height; propagates a measuring failure.
        fn height(row_context: *const views.Context, list: views.View) !f32 {
            const row = list.kind.scrollState.content.kind.stack.children[0];
            return (try views.ViewRenderer.measure(row_context, row, .unspecified)).height;
        }
    };
    const bare = try Row.height(&context, List(.{}, .{views.Text("a")}));
    const padded = try Row.height(&context, List(.{}, .{views.Text("a").padding(20)}));
    const selecting = try Row.height(&context, List(.{ .selection = selected.binding() }, .{views.Text("a").padding(20)}));
    try std.testing.expectApproxEqAbs(bare + 40, padded, 0.5);
    try std.testing.expectApproxEqAbs(selecting, padded, 0.5);
}

test "a sidebar list lights a row under the pointer only when a tap selects it" {
    var environment = views.TestEnvironment.init();
    environment.setup();
    defer environment.deinit();
    var selected = renderer.State(?u64).init(std.testing.allocator, null);
    defer selected.deinit();
    const still = List(.{ .style = .sidebar }, .{ views.Text("one"), views.Text("two") });
    for (still.kind.scrollState.content.kind.stack.children) |row| try std.testing.expect(row.modifiers.hover_fill == null);
    const selecting = List(.{ .selection = selected.binding(), .style = .sidebar }, .{ views.Text("one"), views.Text("two") });
    for (selecting.kind.scrollState.content.kind.stack.children) |row| try std.testing.expect(row.modifiers.hover_fill != null);
}

test "a sidebar list's rows are at least a selectable row tall, and grow for two lines" {
    const window = try views.TestWindow.create(std.testing.allocator);
    defer window.destroy();
    var selected = renderer.State(?u64).init(std.testing.allocator, 0);
    defer selected.deinit();

    window.begin(renderer.MacosTheme.light);
    const two_lines = views.VStack(.{ views.Text("1588998252"), views.Text("ADB · ready").font(.subheadline) }).spacing(2).alignment(.leading);
    const view = List(.{ .selection = selected.binding(), .style = .sidebar }, .{ views.Text("one"), two_lines });
    const row_height = views.SelectableRowStyle.height();
    window.end();
    var frame = try window.render(view, 200, 300);
    defer frame.deinit();
    // One tap region per row, in order.
    try std.testing.expect(window.hits.items.len >= 2);
    const first = window.hits.items[0].rect;
    const second = window.hits.items[1].rect;
    try std.testing.expectEqual(row_height, first.height);
    try std.testing.expect(second.height > row_height);
    // No hairline between them: the second starts the row spacing below the first.
    try std.testing.expectApproxEqAbs(first.maxY() + ListMetrics.sidebar_spacing, second.y, 0.5);
}

test "a list scrolled by an app-owned state is focused by that state's address, apart from another over one selection" {
    const window = try views.TestWindow.create(std.testing.allocator);
    defer window.destroy();
    const focus = views.Focus.shared();
    defer focus.clear();
    var selected = renderer.State(?u64).init(std.testing.allocator, null);
    defer selected.deinit();
    var first_scroll: views.ScrollState = .{};
    var second_scroll: views.ScrollState = .{};

    window.begin(renderer.MacosTheme.light);
    const view = views.HStack(.{
        List(.{ .selection = selected.binding(), .scroll = &first_scroll }, .{ views.Text("one"), views.Text("two") }).frameWidth(100),
        List(.{ .selection = selected.binding(), .scroll = &second_scroll }, .{ views.Text("one"), views.Text("two") }).frameWidth(100),
    }).spacing(0);
    window.end();
    var frame = try window.render(view, 200, 200);
    defer frame.deinit();
    try std.testing.expect(window.press(.{ .x = 150, .y = 10 }));
    try std.testing.expectEqual(@as(?u64, 0), selected.get());
    try std.testing.expect(focus.holdsView(&second_scroll) and !focus.holdsView(&first_scroll));
    // The app brings a row into sight under that identity.
    views.ScrollTarget.shared().request(@intFromPtr(&second_scroll), 1);
    try std.testing.expectEqual(@as(?u64, 1), views.ScrollTarget.shared().take(@intFromPtr(&second_scroll)));
}
