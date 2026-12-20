//! A list that builds only the rows in view, scrolling down (`VirtualList`)
//! or both ways (`VirtualListBoth`, for rows wider than the pane): thousands
//! of rows cost what a screenful does.

// View constructors are PascalCase functions, as in SwiftUI.
// zlint-disable case-convention

const std = @import("std");
const log = std.log.scoped(.ziggui_virtual_list);
const mod = @import("module.zig");
const views = @import("../module.zig");
const renderer = @import("renderer");

/// The stack a `VirtualList` scrolls: the rows in view between two spacers.
const ListBody = struct {
    const Self = @This();

    /// Whether the warning about a `ListSection` row's dropped rows was
    /// logged: once a process, since the rows are built every frame.
    var warned_section_rows = std.atomic.Value(bool).init(false);

    /// The rows in view, a spacer for those above and one for those below,
    /// and, when `sizer` names a row, that row again at zero height (clipped,
    /// so it draws nothing, and with no overlays at any depth, so a popover
    /// or menu open on that row, or on a view in it, is presented once) to
    /// set the stack's width.
    ///
    /// - `T`: the row builder's context type.
    /// - `context`: the row builder's context.
    /// - `count`: how many rows.
    /// - `row_height`: each row's height, in points.
    /// - `scroll`: the list's scroll position.
    /// - `rowFn`: makes row `i`.
    /// - `sizer`: the row that sets the width, if any.
    /// - `taps`: the list's keys when it selects (it taps its rows itself), else null.
    /// - Returns: the stack.
    fn build(
        comptime T: type,
        context: *const T,
        count: usize,
        row_height: f32,
        scroll: *views.ScrollState,
        comptime rowFn: fn (*const T, usize) views.View,
        sizer: ?usize,
        taps: ?*mod.ListKeys(T),
    ) views.View {
        scroll.followRowHeight(row_height);
        const range = mod.RowRange.visible(count, row_height, scroll);
        const shown = range.end - range.start;
        const extra: usize = if (sizer != null) 1 else 0;
        const children = views.BuildScope.shared().allocator().alloc(views.View, shown + 2 + extra) catch @panic("oom");
        if (sizer) |at| {
            // A measure, not a row: an overlay on it, or on a view inside it,
            // would be presented a second time.
            children[0] = Self.withoutOverlays(Self.sectionHeader(rowFn(context, at))).frameHeight(0).clipped();
        }
        children[extra] = views.Empty().frameHeight(@as(f32, @floatFromInt(range.start)) * row_height);
        for (0..shown) |offset| {
            const index = range.start + offset;
            var row = Self.sectionHeader(rowFn(context, index));
            // Wrapped, so the row's own modifiers stay its own; a tap on a view in it (a button) is still the view's.
            if (taps) |keys| if (keys.isSelectable(index)) {
                row = views.StackBuilder.make(.horizontal, 0, .center, .{row}).onTapGesture(keys.rowTap(index));
            };
            children[extra + offset + 1] = row.frameHeight(row_height).frameMaxWidth();
        }
        children[extra + shown + 1] = views.Empty().frameHeight(@as(f32, @floatFromInt(count - range.end)) * row_height);
        return views.StackBuilder.fromSlice(.vertical, 0, .leading, children).frameMaxWidth();
    }

    /// A row as the list lays it out: a `ListSection` is a section's header
    /// row, its header drawn as `List` draws one; any rows of its own are
    /// dropped, warned of once in Debug builds.
    ///
    /// - `row`: the row the builder made.
    /// - Returns: the row, or the section's header.
    fn sectionHeader(row: views.View) views.View {
        if (row.kind != .group) return row;
        const members = row.kind.group;
        if (members.len == 0 or !members[0].modifiers.list_section_header) return row;
        // A row is one row tall: the section's own rows have no room in it.
        if (views.is_debug and members.len > 1 and !warned_section_rows.swap(true, .monotonic))
            log.warn("a VirtualList row built as a ListSection draws its header alone; build its rows as rows of their own", .{});
        return members[0];
    }

    /// A selecting list's keys, kept in the build arena, when `options`
    /// selects one row or several.
    ///
    /// - `T`: the row builder's context type.
    /// - `context`: the row builder's context.
    /// - `count`: how many rows.
    /// - `row_height`: each row's height, in points.
    /// - `scroll`: the list's scroll position.
    /// - `options`: how it selects.
    /// - Returns: the keys, or null for a list that selects nothing.
    fn keysOf(comptime T: type, context: *const T, count: usize, row_height: f32, scroll: *views.ScrollState, options: mod.VirtualListOptions(T)) ?*mod.ListKeys(T) {
        if (options.selection == null and options.selections == null) return null;
        return mod.ListKeys(T).kept(.{
            .context = context,
            .count = count,
            .id_fn = options.id_fn,
            .selectable_fn = options.selectable_fn,
            .selection = if (options.selections == null) options.selection else null,
            .selections = options.selections,
            .on_activate = options.on_activate,
            .scroll = scroll,
            .row_height = row_height,
            .head_hint = &scroll.selected_row_hint,
            .anchor_hint = &scroll.anchor_row_hint,
        });
    }

    /// A list made to select when it has keys: focusable, its identity its
    /// scroll state's address (`Focus.holdsView`), drawing no ring (its rows
    /// show the focus), its keys moving the selection.
    ///
    /// - `T`: the row builder's context type.
    /// - `scroll`: the list's scroll position.
    /// - `keys`: its keys, or null for a list that selects nothing.
    /// - `list`: the list.
    /// - Returns: the list, selecting or as it was.
    fn selecting(comptime T: type, scroll: *views.ScrollState, keys: ?*mod.ListKeys(T), list: views.View) views.View {
        const selecting_keys = keys orelse return list;
        return list.focusable(true).focusEffectDisabled(true).id(@intFromPtr(scroll)).onKeyPress(views.KeyPressCallback.init(mod.ListKeys(T), selecting_keys, mod.ListKeys(T).press));
    }

    /// A copy of `view` with no overlays (`.sheet`, `.alert`, `.popover`) on
    /// it or on any view inside it (stacks, groups, scroll views); the rest
    /// as it was. Copied, never changed in place: a child may be shared.
    ///
    /// - `view`: the view.
    /// - Returns: the copy, its new children in the build arena.
    fn withoutOverlays(view: views.View) views.View {
        const arena = views.BuildScope.shared().allocator();
        var bare = view;
        bare.modifiers.overlay = &.{};
        switch (bare.kind) {
            .stack => |stack| {
                const children = arena.alloc(views.View, stack.children.len) catch @panic("oom");
                for (stack.children, children) |child, *copy| copy.* = Self.withoutOverlays(child);
                bare.kind.stack.children = children;
            },
            .group => |members| {
                const copies = arena.alloc(views.View, members.len) catch @panic("oom");
                for (members, copies) |member, *copy| copy.* = Self.withoutOverlays(member);
                bare.kind.group = copies;
            },
            .scroll => |scroll| {
                const content = arena.create(views.View) catch @panic("oom");
                content.* = Self.withoutOverlays(scroll.content.*);
                bare.kind.scroll.content = content;
            },
            .scrollState => |scroll| {
                const content = arena.create(views.View) catch @panic("oom");
                content.* = Self.withoutOverlays(scroll.content.*);
                bare.kind.scrollState.content = content;
            },
            else => {},
        }
        return bare;
    }
};

/// A vertical list of `count` equal rows that builds only the rows in view:
/// thousands of rows cost what a screenful does.
///
/// Scrolled by `scroll` (app-owned; the wheel drives it, `views.ScrollState.reveal`
/// follows a keyboard cursor). The rows in view are read from `scroll` as the
/// last frame left it, so the first frame builds a screen's worth from the top.
/// Rows that change height keep the same rows in view (`ScrollState.followRowHeight`).
/// With `options.selection` the list takes the keyboard focus on a press or
/// Tab and its keys move the selection (`VirtualListOptions`), passing over
/// the rows `options.selectable_fn` refuses. A row built as
/// `ListSection(header, .{})` is a section's header row.
///
/// - `T`: the row builder's context type.
/// - `context`: the row builder's context.
/// - `count`: how many rows.
/// - `row_height`: each row's height, in points.
/// - `scroll`: the list's scroll position.
/// - `rowFn`: makes row `i`; it is framed to `row_height` and the list's width.
/// - `options`: how it selects; `.{}` for a list that selects nothing.
/// - Returns: the list.
pub fn VirtualList(
    comptime T: type,
    context: *const T,
    count: usize,
    row_height: f32,
    scroll: *views.ScrollState,
    comptime rowFn: fn (*const T, usize) views.View,
    options: mod.VirtualListOptions(T),
) views.View {
    const keys = ListBody.keysOf(T, context, count, row_height, scroll, options);
    const body = ListBody.build(T, context, count, row_height, scroll, rowFn, null, keys);
    return ListBody.selecting(T, scroll, keys, views.ScrollViewState(scroll, body).frameMaxWidth().frameMaxHeight());
}

/// A `VirtualList` that also scrolls sideways (ziggui's `ScrollViewStateBoth`):
/// rows are laid out as wide as row `widest`, so a row wider than the pane
/// runs on instead of being cut, and the pane scrolls across to it.
///
/// Only the rows in view are built, so the caller names the widest row (by
/// its text's length, say); it is built once more at zero height to set the
/// width, so the sideways extent stays put as the list scrolls down. Rows
/// that fill their width (`.frameMaxWidth()`) fill the wider of the pane and
/// that row.
///
/// - `T`: the row builder's context type.
/// - `context`: the row builder's context.
/// - `count`: how many rows.
/// - `row_height`: each row's height, in points.
/// - `scroll`: the list's scroll position, both ways.
/// - `rowFn`: makes row `i`; it is framed to `row_height` and the list's width.
/// - `widest`: the row that sets the width; null leaves it to the rows in view.
/// - `options`: how it selects; `.{}` for a list that selects nothing.
/// - Returns: the list.
pub fn VirtualListBoth(
    comptime T: type,
    context: *const T,
    count: usize,
    row_height: f32,
    scroll: *views.ScrollState,
    comptime rowFn: fn (*const T, usize) views.View,
    widest: ?usize,
    options: mod.VirtualListOptions(T),
) views.View {
    const sizer = if (widest) |at| (if (at < count) at else null) else null;
    const keys = ListBody.keysOf(T, context, count, row_height, scroll, options);
    const body = ListBody.build(T, context, count, row_height, scroll, rowFn, sizer, keys);
    return ListBody.selecting(T, scroll, keys, views.ScrollViewStateBoth(scroll, body).frameMaxWidth().frameMaxHeight());
}

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    // Nothing here does I/O to trace.
    _ = log;
}

/// The rows of the tests below.
const TestRows = struct {
    const Self = @This();

    /// How many rows were built.
    built: usize = 0,

    /// Row `index`: its number.
    ///
    /// - `self`: the rows.
    /// - `index`: the row.
    /// - Returns: the row.
    fn row(self: *const Self, index: usize) views.View {
        @constCast(self).built += 1;
        return views.Text(views.BuildScope.shared().allocator().print("Row {d}", .{index}) catch @panic("oom"));
    }
};

test "a virtual list of thousands of rows builds only a screenful" {
    const window = try views.TestWindow.create(std.testing.allocator);
    defer window.destroy();
    var scroll: views.ScrollState = .{};
    var rows: TestRows = .{};
    window.begin(renderer.MacosTheme.light);
    const list = VirtualList(TestRows, &rows, 10_000, 20, &scroll, TestRows.row, .{});
    window.end();
    var frame = try window.render(list, 200, 120);
    defer frame.deinit();
    try std.testing.expect(rows.built > 0 and rows.built < 100);
}

test "the widest row, built again to set the width, presents no popover of its own" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    views.BuildScope.shared().begin(arena.allocator());
    defer views.BuildScope.shared().end();
    const Rows = struct {
        const Self = @This();

        /// Whether row 0's popover is open.
        open: bool = true,

        /// Row `index`, with a popover open on row 0.
        ///
        /// - `self`: the rows.
        /// - `index`: the row.
        /// - Returns: the row.
        fn row(self: *const Self, index: usize) views.View {
            const text = views.Text("row");
            if (index != 0) return text;
            const presented: renderer.Binding(bool) = .{ .context = @constCast(self), .get_fn = Self.get, .set_fn = Self.set };
            return text.popover(presented, views.Text("menu"));
        }

        /// The popover binding's reader.
        ///
        /// - `context`: the rows.
        /// - Returns: whether the popover is open.
        fn get(context: *anyopaque) bool {
            const self: *Self = @ptrCast(@alignCast(context));
            return self.open;
        }

        /// The popover binding's writer.
        ///
        /// - `context`: the rows.
        /// - `value`: whether the popover is open.
        fn set(context: *anyopaque, value: bool) void {
            const self: *Self = @ptrCast(@alignCast(context));
            self.open = value;
        }
    };
    const rows: Rows = .{};
    var scroll: views.ScrollState = .{ .viewport_height = 100 };
    const body = ListBody.build(Rows, &rows, 3, 20, &scroll, Rows.row, 0, null);
    const children = body.kind.stack.children;
    // The measure first, bare; row 0 in view keeps its popover.
    try std.testing.expectEqual(@as(usize, 0), children[0].modifiers.overlay.len);
    try std.testing.expectEqual(@as(usize, 1), children[2].modifiers.overlay.len);
}

test "the widest row, built again to set the width, presents no popover from inside it either" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    views.BuildScope.shared().begin(arena.allocator());
    defer views.BuildScope.shared().end();
    var open = renderer.State(bool).init(std.testing.allocator, true);
    defer open.deinit();
    const nested = views.HStack(.{ views.Text("row"), views.Text("more").popover(open.binding(), views.Text("menu")) });
    const bare = ListBody.withoutOverlays(nested);
    try std.testing.expectEqual(@as(usize, 0), bare.kind.stack.children[1].modifiers.overlay.len);
    // The row it was copied from keeps its popover.
    try std.testing.expectEqual(@as(usize, 1), nested.kind.stack.children[1].modifiers.overlay.len);
}

test "a virtual list over several rows taps its rows itself: a tap selects, ⇧ extends, the keys move" {
    const window = try views.TestWindow.create(std.testing.allocator);
    defer window.destroy();
    const focus = views.Focus.shared();
    defer focus.clear();
    var scroll: views.ScrollState = .{};
    var rows: TestRows = .{};
    var selections = mod.ListSelection.init(std.testing.allocator);
    defer selections.deinit();
    window.begin(renderer.MacosTheme.light);
    const list = VirtualList(TestRows, &rows, 100, 20, &scroll, TestRows.row, .{ .selections = &selections });
    window.end();
    var frame = try window.render(list, 200, 200);
    defer frame.deinit();
    // The second row's tap: the list's own, a press first giving it the keys.
    try std.testing.expect(window.press(.{ .x = 50, .y = 30 }));
    try std.testing.expect(selections.contains(1) and focus.holdsView(&scroll));
    const pointer = views.PointerInput.shared();
    defer pointer.setClickModifiers(false, false);
    pointer.setClickModifiers(true, false);
    try std.testing.expect(window.tap(.{ .x = 50, .y = 70 }));
    try std.testing.expectEqual(@as(usize, 3), selections.count());
    pointer.setClickModifiers(false, false);
    try std.testing.expect(window.key(.{ .name = .down, .shift = true }));
    try std.testing.expect(selections.contains(4) and selections.count() == 4);
}

/// A long list's rows, counting how often their IDs are asked.
const CountedRows = struct {
    const Self = @This();

    /// How many times `id` ran.
    asked: *usize,

    /// Row `index`'s ID.
    ///
    /// - `self`: the rows.
    /// - `index`: the row.
    /// - Returns: its ID.
    fn id(self: *const Self, index: usize) u64 {
        self.asked.* += 1;
        return index * 10;
    }

    /// Row `index`.
    ///
    /// - `self`: the rows.
    /// - `index`: the row.
    /// - Returns: the row.
    fn row(self: *const Self, index: usize) views.View {
        _ = self;
        _ = index;
        return views.Text("row");
    }
};

test "a long selecting virtual list's keys do not ask every row its ID" {
    const window = try views.TestWindow.create(std.testing.allocator);
    defer window.destroy();
    const focus = views.Focus.shared();
    defer focus.clear();
    var asked: usize = 0;
    const rows: CountedRows = .{ .asked = &asked };
    var scroll: views.ScrollState = .{};
    var selected = renderer.State(?u64).init(std.testing.allocator, null);
    defer selected.deinit();
    window.begin(renderer.MacosTheme.light);
    const list = VirtualList(CountedRows, &rows, 1_000_000, 20, &scroll, CountedRows.row, .{ .selection = selected.binding(), .id_fn = CountedRows.id });
    window.end();
    var frame = try window.render(list, 200, 200);
    defer frame.deinit();
    try std.testing.expect(window.press(.{ .x = 50, .y = 10 }));
    // The app picks a row half a million down; the first key finds it once.
    selected.set(500_000 * 10);
    try std.testing.expect(window.key(.{ .name = .down }));
    try std.testing.expectEqual(@as(?u64, 500_001 * 10), selected.get());
    // The keys after look where it was last found: a few lookups, not half a million.
    asked = 0;
    try std.testing.expect(window.key(.{ .name = .down }));
    try std.testing.expect(window.key(.{ .name = .up }));
    try std.testing.expectEqual(@as(?u64, 500_001 * 10), selected.get());
    try std.testing.expect(asked < 20);
}

test "a virtual list draws a ListSection row as a header and taps and steps over the rows selectable_fn refuses" {
    const window = try views.TestWindow.create(std.testing.allocator);
    defer window.destroy();
    const focus = views.Focus.shared();
    defer focus.clear();
    const Rows = struct {
        const Self = @This();

        /// Row `index`: a header at 0, a control's row at 2, else a row.
        ///
        /// - `self`: the rows.
        /// - `index`: the row.
        /// - Returns: the row.
        fn row(self: *const Self, index: usize) views.View {
            _ = self;
            return switch (index) {
                0 => views.ListSection(views.Text("Header"), .{}),
                2 => views.Text("a control"),
                else => views.Text("row"),
            };
        }

        /// Whether row `index` can be selected: not the header nor the control's row.
        ///
        /// - `self`: the rows.
        /// - `index`: the row.
        /// - Returns: false for those two.
        fn selectable(self: *const Self, index: usize) bool {
            _ = self;
            return index != 0 and index != 2;
        }
    };
    const rows: Rows = .{};
    var scroll: views.ScrollState = .{};
    var selected = renderer.State(?u64).init(std.testing.allocator, null);
    defer selected.deinit();
    window.begin(renderer.MacosTheme.light);
    const list = VirtualList(Rows, &rows, 4, 20, &scroll, Rows.row, .{ .selection = selected.binding(), .selectable_fn = Rows.selectable });
    // The header row is the section's header, unwrapped from its group.
    const body = list.kind.scrollState.content.kind.stack.children;
    try std.testing.expect(body[1].kind != .group and body[1].modifiers.list_section_header);
    window.end();
    var frame = try window.render(list, 200, 200);
    defer frame.deinit();
    // Taps only on rows 1 and 3.
    try std.testing.expectEqual(@as(usize, 2), window.hits.items.len);
    try std.testing.expect(window.press(.{ .x = 50, .y = window.hits.items[0].rect.midY() }));
    try std.testing.expectEqual(@as(?u64, 1), selected.get());
    try std.testing.expect(window.key(.{ .name = .down }));
    try std.testing.expectEqual(@as(?u64, 3), selected.get());
    try std.testing.expect(window.key(.{ .name = .home }));
    try std.testing.expectEqual(@as(?u64, 1), selected.get());
}
