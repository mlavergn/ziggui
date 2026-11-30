//! A list that builds only the rows in view, scrolling down (`VirtualList`)
//! or both ways (`VirtualListBoth`, for rows wider than the pane): thousands
//! of rows cost what a screenful does.

// View constructors are PascalCase functions, as in SwiftUI (see CLAUDE.md).
// zlint-disable case-convention

const std = @import("std");
const log = std.log.scoped(.ziggui_virtual_list);
const mod = @import("module.zig");
const renderer = @import("renderer");

/// The stack a `VirtualList` scrolls: the rows in view between two spacers.
const ListBody = struct {
    const Self = @This();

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
    /// - Returns: the stack.
    fn build(
        comptime T: type,
        context: *const T,
        count: usize,
        row_height: f32,
        scroll: *mod.ScrollState,
        comptime rowFn: fn (*const T, usize) mod.View,
        sizer: ?usize,
    ) mod.View {
        const range = mod.RowRange.visible(count, row_height, scroll);
        const shown = range.end - range.start;
        const extra: usize = if (sizer != null) 1 else 0;
        const children = mod.BuildScope.shared().allocator().alloc(mod.View, shown + 2 + extra) catch @panic("oom");
        if (sizer) |at| {
            // A measure, not a row: an overlay on it, or on a view inside it,
            // would be presented a second time.
            children[0] = Self.withoutOverlays(rowFn(context, at)).frameHeight(0).clipped();
        }
        children[extra] = mod.Empty().frameHeight(@as(f32, @floatFromInt(range.start)) * row_height);
        for (0..shown) |offset| {
            children[extra + offset + 1] = rowFn(context, range.start + offset).frameHeight(row_height).frameMaxWidth();
        }
        children[extra + shown + 1] = mod.Empty().frameHeight(@as(f32, @floatFromInt(count - range.end)) * row_height);
        return mod.StackBuilder.fromSlice(.vertical, 0, .leading, children).frameMaxWidth();
    }

    /// A copy of `view` with no overlays (`.sheet`, `.alert`, `.popover`) on
    /// it or on any view inside it (stacks, groups, scroll views); the rest
    /// as it was. Copied, never changed in place: a child may be shared.
    ///
    /// - `view`: the view.
    /// - Returns: the copy, its new children in the build arena.
    fn withoutOverlays(view: mod.View) mod.View {
        const arena = mod.BuildScope.shared().allocator();
        var bare = view;
        bare.modifiers.overlay = &.{};
        switch (bare.kind) {
            .stack => |stack| {
                const children = arena.alloc(mod.View, stack.children.len) catch @panic("oom");
                for (stack.children, children) |child, *copy| copy.* = Self.withoutOverlays(child);
                bare.kind.stack.children = children;
            },
            .group => |members| {
                const copies = arena.alloc(mod.View, members.len) catch @panic("oom");
                for (members, copies) |member, *copy| copy.* = Self.withoutOverlays(member);
                bare.kind.group = copies;
            },
            .scroll => |scroll| {
                const content = arena.create(mod.View) catch @panic("oom");
                content.* = Self.withoutOverlays(scroll.content.*);
                bare.kind.scroll.content = content;
            },
            .scrollState => |scroll| {
                const content = arena.create(mod.View) catch @panic("oom");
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
/// Scrolled by `scroll` (app-owned; the wheel drives it, `mod.ScrollState.reveal`
/// follows a keyboard cursor). The rows in view are read from `scroll` as the
/// last frame left it, so the first frame builds a screen's worth from the top.
///
/// - `T`: the row builder's context type.
/// - `context`: the row builder's context.
/// - `count`: how many rows.
/// - `row_height`: each row's height, in points.
/// - `scroll`: the list's scroll position.
/// - `rowFn`: makes row `i`; it is framed to `row_height` and the list's width.
/// - Returns: the list.
pub fn VirtualList(
    comptime T: type,
    context: *const T,
    count: usize,
    row_height: f32,
    scroll: *mod.ScrollState,
    comptime rowFn: fn (*const T, usize) mod.View,
) mod.View {
    const body = ListBody.build(T, context, count, row_height, scroll, rowFn, null);
    return mod.ScrollViewState(scroll, body).frameMaxWidth().frameMaxHeight();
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
/// - Returns: the list.
pub fn VirtualListBoth(
    comptime T: type,
    context: *const T,
    count: usize,
    row_height: f32,
    scroll: *mod.ScrollState,
    comptime rowFn: fn (*const T, usize) mod.View,
    widest: ?usize,
) mod.View {
    const sizer = if (widest) |at| (if (at < count) at else null) else null;
    const body = ListBody.build(T, context, count, row_height, scroll, rowFn, sizer);
    return mod.ScrollViewStateBoth(scroll, body).frameMaxWidth().frameMaxHeight();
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
    fn row(self: *const Self, index: usize) mod.View {
        @constCast(self).built += 1;
        return mod.Text(mod.BuildScope.shared().allocator().print("Row {d}", .{index}) catch @panic("oom"));
    }
};

test "a virtual list of thousands of rows builds only a screenful" {
    const window = try mod.TestWindow.create(std.testing.allocator);
    defer window.destroy();
    var scroll: mod.ScrollState = .{};
    var rows: TestRows = .{};
    window.begin(renderer.MacosTheme.light);
    const list = VirtualList(TestRows, &rows, 10_000, 20, &scroll, TestRows.row);
    window.end();
    var frame = try window.render(list, 200, 120);
    defer frame.deinit();
    try std.testing.expect(rows.built > 0 and rows.built < 100);
}

test "the widest row, built again to set the width, presents no popover of its own" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    mod.BuildScope.shared().begin(arena.allocator());
    defer mod.BuildScope.shared().end();
    const Rows = struct {
        const Self = @This();

        /// Whether row 0's popover is open.
        open: bool = true,

        /// Row `index`, with a popover open on row 0.
        ///
        /// - `self`: the rows.
        /// - `index`: the row.
        /// - Returns: the row.
        fn row(self: *const Self, index: usize) mod.View {
            const text = mod.Text("row");
            if (index != 0) return text;
            const presented: renderer.Binding(bool) = .{ .context = @constCast(self), .get_fn = Self.get, .set_fn = Self.set };
            return text.popover(presented, mod.Text("menu"));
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
    var scroll: mod.ScrollState = .{ .viewport_height = 100 };
    const body = ListBody.build(Rows, &rows, 3, 20, &scroll, Rows.row, 0);
    const children = body.kind.stack.children;
    // The measure first, bare; row 0 in view keeps its popover.
    try std.testing.expectEqual(@as(usize, 0), children[0].modifiers.overlay.len);
    try std.testing.expectEqual(@as(usize, 1), children[2].modifiers.overlay.len);
}

test "the widest row, built again to set the width, presents no popover from inside it either" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    mod.BuildScope.shared().begin(arena.allocator());
    defer mod.BuildScope.shared().end();
    var open = renderer.State(bool).init(std.testing.allocator, true);
    defer open.deinit();
    const nested = mod.HStack(.{ mod.Text("row"), mod.Text("more").popover(open.binding(), mod.Text("menu")) });
    const bare = ListBody.withoutOverlays(nested);
    try std.testing.expectEqual(@as(usize, 0), bare.kind.stack.children[1].modifiers.overlay.len);
    // The row it was copied from keeps its popover.
    try std.testing.expectEqual(@as(usize, 1), nested.kind.stack.children[1].modifiers.overlay.len);
}
