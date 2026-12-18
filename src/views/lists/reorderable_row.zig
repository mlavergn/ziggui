//! A list row the user drags up or down to reorder its list.

// View constructors are PascalCase functions, as in SwiftUI.
// zlint-disable case-convention

const std = @import("std");
const log = std.log.scoped(.ziggui_reorderable_row);
const mod = @import("module.zig");
const views = @import("../module.zig");
const renderer = @import("renderer");

/// The thickness, in points, of the line marking the drop gap.
const drop_line_height: f32 = 2;

/// Row `index` of a reorderable list of `count` rows: `content` (a
/// `SelectableRow`, say), draggable up and down. `content` keeps its own
/// modifiers: a press taps it as before (`onTapGesture`, `onSecondaryTap`) and, held
/// and moved, drags the row. The dragged row draws under the drag veil
/// (`BuildTokens.drag_veil`, as a `.draggable` view does), and a
/// line in `accent_mark` across the row marks the gap it would drop into (on
/// row `dropIndex`'s top edge, or the last row's bottom edge for `count`).
/// The app applies the finished move from `ReorderState.takeMove`.
///
/// - `content`: the row's view.
/// - `state`: the list's reorder state, owned by the app.
/// - `index`: the row's index in the list.
/// - `count`: how many rows the list has.
/// - `row_height`: the distance from one row's top to the next's (the row's
///   height plus the list's spacing).
/// - Returns: the row.
pub fn ReorderableRow(content: views.View, state: *mod.ReorderState, index: usize, count: usize, row_height: f32) views.View {
    state.setList(count, row_height);
    const gap = state.dropIndex();
    const edge: ?renderer.Alignment = if (gap == index)
        .topLeading
    else if (gap == count and index + 1 == count)
        .bottomLeading
    else
        null;
    const row = if (edge) |alignment| views.StackBuilder.make(.depth, 0, alignment, .{
        content,
        views.Rectangle(views.BuildScope.shared().tokens().accent_mark).frameHeight(drop_line_height).frameMaxWidth(),
    }) else views.StackBuilder.make(.depth, 0, .leading, .{content});
    const veiled = if (state.isDragging(index)) row.overlayFill(views.BuildScope.shared().tokens().drag_veil) else row;
    return veiled.onDrag(state.dragCallback(index));
}

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    // Nothing here does I/O to trace.
    _ = log;
}

/// The rows of the tests: three `SelectableRow`s that count their taps.
const TestList = struct {
    const Self = @This();

    /// The list's reorder state.
    state: mod.ReorderState = mod.ReorderState.init(),

    /// The row last tapped.
    selection: renderer.State(i64),

    /// Right-clicks on any row.
    secondary: u32 = 0,

    /// Counts a right-click.
    ///
    /// - `self`: the list.
    fn rightClicked(self: *Self) void {
        self.secondary += 1;
    }

    /// The list's rows, 28pt tall and stacked without spacing.
    ///
    /// - `self`: the list.
    /// - Returns: the list.
    fn body(self: *Self) views.View {
        const rows = views.BuildScope.shared().allocator().alloc(views.View, 3) catch @panic("oom");
        for (rows, 0..) |*row, index| {
            const tapped = views.Callback.select(self.selection.binding(), @intCast(index));
            const content = mod.SelectableRow(views.Text("row"), false, true, tapped).onSecondaryTap(views.Callback.init(Self, self, Self.rightClicked));
            row.* = ReorderableRow(content, &self.state, index, rows.len, 28);
        }
        return views.StackBuilder.fromSlice(.vertical, 0, .leading, rows).frameMaxWidth();
    }
};

test "a reorderable row taps through to its content, and a drag reorders" {
    const window = try views.TestWindow.create(std.testing.allocator);
    defer window.destroy();
    var list = TestList{ .selection = renderer.State(i64).init(std.testing.allocator, -1) };
    defer list.selection.deinit();
    const input = views.PointerInput.shared();
    defer input.endDrag();

    window.begin(renderer.MacosTheme.light);
    var view = list.body();
    window.end();
    var frame = try window.render(view, 200, 84);
    frame.deinit();

    // A press without movement taps the row and makes no move.
    try std.testing.expect(window.tap(.{ .x = 50, .y = 42 }));
    try std.testing.expectEqual(@as(i64, 1), list.selection.get());
    input.endDrag();
    try std.testing.expectEqual(@as(?mod.ReorderMove, null), list.state.takeMove());
    // The content's right-click still reaches it.
    try std.testing.expect(input.secondaryTap(window.hits.items, .{ .x = 50, .y = 42 }));
    try std.testing.expectEqual(@as(u32, 1), list.secondary);

    // Press row 0 and drag it down past row 1: the row dims, the line marks gap 2.
    try std.testing.expect(window.tap(.{ .x = 50, .y = 14 }));
    try std.testing.expectEqual(@as(i64, 0), list.selection.get());
    input.drag(window.hits.items, .{ .x = 50, .y = 30 });
    try std.testing.expect(list.state.isDragging(0));
    try std.testing.expectEqual(@as(?usize, 2), list.state.dropIndex());
    window.begin(renderer.MacosTheme.light);
    view = list.body();
    window.end();
    try std.testing.expectEqual(views.BuildScope.shared().tokens().drag_veil, view.kind.stack.children[0].modifiers.overlay_fill.?);
    frame = try window.render(view, 200, 84);
    defer frame.deinit();
    // The accent line sits on row 2's top edge.
    const line = frame.at(150, 57);
    try std.testing.expect(line.b > line.r + 0.3);
    input.endDrag();
    try std.testing.expectEqual(mod.ReorderMove{ .from = 0, .to = 1 }, list.state.takeMove().?);
    try std.testing.expectEqual(@as(?mod.ReorderMove, null), list.state.takeMove());
}
