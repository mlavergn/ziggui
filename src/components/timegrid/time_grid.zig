//! A grid of items laid along a timeline, a row each: a television guide's
//! channels and programmes. Only the rows and the stretch of time in view
//! are built, so days of a thousand channels cost what a screenful does.

// View constructors are PascalCase functions, as in SwiftUI (see CLAUDE.md).
// zlint-disable case-convention

const std = @import("std");
const log = std.log.scoped(.ziggui_time_grid);
const mod = @import("module.zig");
const renderer = @import("renderer");
const views = @import("views");

/// What a tap on an item does: the cursor moves onto it, then the host hears.
/// Kept in the build arena, one per item built.
const TimeGridTap = struct {
    const Self = @This();

    /// The grid's state.
    state: *mod.TimeGridState,
    /// The item's row.
    row: usize,
    /// The moment the cursor lands at: the item's start, or the viewport's
    /// leading edge for an item showing there.
    time: i64,
    /// Called after the cursor moved.
    on_select: ?views.Callback,
    /// Called on a double-click.
    on_activate: ?views.Callback,

    /// Moves the cursor onto the item and tells the host.
    ///
    /// - `self`: the tap.
    fn tap(self: *Self) void {
        self.state.select(self.row, self.time);
        if (self.on_select) |callback| callback.call();
        if (!views.PointerInput.shared().isDoubleClick()) return;
        if (self.on_activate) |callback| callback.call();
    }
};

/// What the now-line paints with, kept in the build arena.
const TimeGridNowLine = struct {
    const Self = @This();

    /// The grid's state, read as it paints (its offset is settled by then).
    state: *const mod.TimeGridState,
    /// The moment marked.
    now: i64,
    /// The line's color.
    color: renderer.Color,

    /// The line's width, in points.
    const line_width: f32 = 2;

    /// Paints the line where `now` lies, when it is in view.
    ///
    /// - `self`: the line.
    /// - `graphics`: what it paints with.
    /// - `rect`: the grid's frame.
    /// - Returns: nothing; propagates allocation failure.
    fn draw(self: *const Self, graphics: *views.GraphicsContext, rect: renderer.Rect) std.mem.Allocator.Error!void {
        const at = rect.x + self.state.x(self.now) - self.state.scroll.offset_x;
        if (at < rect.x or at > rect.x + rect.width) return;
        try graphics.line(.{ .x = at, .y = rect.y }, .{ .x = at, .y = rect.y + rect.height }, line_width, self.color);
    }
};

/// Builds a `TimeGrid`'s parts.
const TimeGridBody = struct {
    const Self = @This();

    /// Points the items are built past the viewport's edges, so a small
    /// scroll never shows a gap before the next frame rebuilds.
    const overscan_points: f32 = 400;

    /// The ruler: a label at each tick in view, kept in step with the
    /// grid's sideways scroll.
    ///
    /// - `T`: the builders' context type.
    /// - `context`: the builders' context.
    /// - `state`: the grid's state.
    /// - `options`: what it draws.
    /// - Returns: the ruler.
    fn ruler(comptime T: type, context: *const T, state: *const mod.TimeGridState, options: mod.TimeGridOptions(T)) views.View {
        const metrics = state.metrics;
        const tick_seconds = @max(1, metrics.tick_minutes) * std.time.s_per_min;
        const view = state.visibleSpan();
        const first = state.start + @divFloor(@max(0, view.start - state.start), tick_seconds) * tick_seconds;
        const count: usize = @intCast(@divFloor(@max(0, view.stop - first), tick_seconds) + 2);
        const tick_width = metrics.points_per_minute * @as(f32, @floatFromInt(@max(1, metrics.tick_minutes)));
        const tokens = views.BuildScope.shared().tokens();
        const cells = views.BuildScope.shared().allocator().alloc(views.View, count) catch @panic("oom");
        for (cells, 0..) |*cell, index| {
            const moment = first + @as(i64, @intCast(index)) * tick_seconds;
            cell.* = views.HStack(.{
                views.Rectangle(tokens.separator).frameWidth(1).frameHeight(metrics.ruler_height * 0.4),
                views.Text(options.tick(context, moment)).font(if (metrics.tick_font_size) |size| .system(size) else .caption).foregroundStyle(tokens.secondary_label).padding(4),
                views.Spacer(),
            }).spacing(0).alignment(.bottom).frameWidth(tick_width).frameHeight(metrics.ruler_height);
        }
        const strip = views.StackBuilder.fromSlice(.horizontal, 0, .top, cells);
        return views.ScrollViewOffset(.horizontal, state.scroll.offset_x - state.x(first), strip).frameHeight(metrics.ruler_height).frameMaxWidth().clipped();
    }

    /// The leading column: a label for each row in view, kept in step with
    /// the grid's scroll down.
    ///
    /// - `T`: the builders' context type.
    /// - `context`: the builders' context.
    /// - `state`: the grid's state.
    /// - `options`: what it draws.
    /// - Returns: the column.
    fn column(comptime T: type, context: *const T, state: *const mod.TimeGridState, options: mod.TimeGridOptions(T)) views.View {
        const metrics = state.metrics;
        const range = state.visibleRows();
        const cells = views.BuildScope.shared().allocator().alloc(views.View, range.end - range.start) catch @panic("oom");
        for (cells, range.start..) |*cell, index| cell.* = options.label(context, index).frameWidth(metrics.column_width).frameHeight(metrics.row_height).clipped();
        const stack = views.StackBuilder.fromSlice(.vertical, 0, .leading, cells);
        const offset = state.scroll.offset - @as(f32, @floatFromInt(range.start)) * metrics.row_height;
        return views.ScrollViewOffset(.vertical, offset, stack).frameWidth(metrics.column_width).frameMaxHeight().clipped();
    }

    /// The grid: the rows in view, each its items in view placed along the
    /// timeline, in a view that scrolls both ways over the whole timeline.
    ///
    /// - `T`: the builders' context type.
    /// - `context`: the builders' context.
    /// - `state`: the grid's state.
    /// - `options`: what it draws.
    /// - Returns: the grid.
    fn grid(comptime T: type, context: *const T, state: *mod.TimeGridState, options: mod.TimeGridOptions(T)) views.View {
        const metrics = state.metrics;
        const range = state.visibleRows();
        const shown = range.end - range.start;
        const children = views.BuildScope.shared().allocator().alloc(views.View, shown + 2) catch @panic("oom");
        const total_width = state.width();
        children[0] = views.Empty().frameWidth(total_width).frameHeight(@as(f32, @floatFromInt(range.start)) * metrics.row_height);
        for (0..shown) |offset| children[offset + 1] = Self.rowView(T, context, state, options, range.start + offset);
        children[shown + 1] = views.Empty().frameWidth(total_width).frameHeight(@as(f32, @floatFromInt(state.rows - range.end)) * metrics.row_height);
        const body = views.StackBuilder.fromSlice(.vertical, 0, .leading, children);
        return views.ScrollViewStateBoth(&state.scroll, body).frameMaxWidth().frameMaxHeight();
    }

    /// One row: its items in view, each framed to its span, gaps left blank.
    ///
    /// - `T`: the builders' context type.
    /// - `context`: the builders' context.
    /// - `state`: the grid's state.
    /// - `options`: what it draws.
    /// - `index`: the row.
    /// - Returns: the row, as wide as the timeline.
    fn rowView(comptime T: type, context: *const T, state: *mod.TimeGridState, options: mod.TimeGridOptions(T), index: usize) views.View {
        const metrics = state.metrics;
        const arena = views.BuildScope.shared().allocator();
        const items = options.items(context, index);
        const view = state.visibleSpan();
        const built = mod.TimeGridSpan{
            .start = state.timeAt(state.scroll.offset_x - overscan_points),
            .stop = state.timeAt(state.scroll.offset_x + (state.x(view.stop) - state.x(view.start)) + overscan_points),
        };
        const on_row = index == state.row;
        const cursor_item = if (on_row) state.selectedItem(items) else null;
        var children: std.ArrayList(views.View) = .empty;
        var reached: f32 = 0;
        // A row with nothing in view shows its empty view across what is
        // visible, though items sit in the overscan just outside it.
        const first_in_view = mod.TimeGridSpan.firstEndingAfter(items, view.start);
        const shows_empty = options.empty != null and !(first_in_view < items.len and items[first_in_view].start < view.stop);
        // From the first item ending after the built span begins to the last
        // starting before it ends: a binary search and the span, not the row.
        const first_built = mod.TimeGridSpan.firstEndingAfter(items, built.start);
        for (items[first_built..], first_built..) |item, position| {
            if (shows_empty or item.start >= built.stop) break;
            if (!item.overlaps(built)) continue;
            const left = @max(reached, state.x(@max(item.start, state.start)));
            const right = state.x(@min(item.stop, state.stop));
            if (right <= left) continue;
            if (left > reached) children.append(arena, views.Empty().frameWidth(left - reached)) catch @panic("oom");
            const tap = arena.create(TimeGridTap) catch @panic("oom");
            const lands = if (item.start < view.start and item.stop > view.start) view.start else item.start;
            tap.* = .{ .state = state, .row = index, .time = lands, .on_select = options.on_select, .on_activate = options.on_activate };
            const selected = cursor_item != null and cursor_item.? == position;
            const block = options.block(context, index, position, selected).frameWidth(right - left).frameHeight(metrics.row_height).clipped();
            children.append(arena, block.onTapGesture(views.Callback.init(TimeGridTap, tap, TimeGridTap.tap))) catch @panic("oom");
            reached = right;
        }
        if (shows_empty) if (options.empty) |empty| {
            const left = @max(0, state.scroll.offset_x);
            const shown_width = state.x(view.stop) - state.x(view.start);
            children.append(arena, views.Empty().frameWidth(left)) catch @panic("oom");
            children.append(arena, empty(context, index, on_row).frameWidth(shown_width).frameHeight(metrics.row_height).clipped()) catch @panic("oom");
            reached = left + shown_width;
        };
        if (reached < state.width()) children.append(arena, views.Empty().frameWidth(state.width() - reached)) catch @panic("oom");
        return views.StackBuilder.fromSlice(.horizontal, 0, .top, children.items).frameWidth(state.width()).frameHeight(metrics.row_height);
    }

    /// The now-line over the grid, or nothing.
    ///
    /// - `state`: the grid's state.
    /// - `now`: the moment to mark, or null.
    /// - Returns: the line, or an empty view.
    fn nowLine(state: *const mod.TimeGridState, now: ?i64) views.View {
        const moment = now orelse return views.Empty();
        const line = views.BuildScope.shared().allocator().create(TimeGridNowLine) catch @panic("oom");
        line.* = .{ .state = state, .now = moment, .color = views.BuildScope.shared().tokens().accent };
        return views.Canvas(TimeGridNowLine, line, TimeGridNowLine.draw).frameMaxWidth().frameMaxHeight();
    }
};

/// A grid of items along a timeline, a row each, as a television guide lays
/// out channels and programmes: a leading column of row labels, a time
/// ruler, and each row's items placed by when they start and framed to how
/// long they last, a line marking now.
///
/// Scrolled by `state` (app-owned; the wheel scrolls the grid both ways, the
/// column and the ruler follow it). Only the rows and the stretch of time in
/// view are built, read from `state` as the last frame measured them. The
/// grid takes no keys: the host moves `state`'s cursor (`moveItem`,
/// `moveRow`, `jumpTo`), then `reveal`s it, and draws the item under it as
/// selected through `options.block`. A tap moves the cursor onto an item.
///
/// - `T`: the builders' context type.
/// - `context`: the builders' context.
/// - `state`: the grid's state.
/// - `options`: what it draws.
/// - Returns: the grid, filling the space it is offered.
pub fn TimeGrid(comptime T: type, context: *const T, state: *mod.TimeGridState, options: mod.TimeGridOptions(T)) views.View {
    const metrics = state.metrics;
    // Before any part is built: the column and the ruler read the offset a
    // changed row height rescales, as the grid does.
    state.scroll.followRowHeight(metrics.row_height);
    const corner = (options.corner orelse views.Empty()).frameWidth(metrics.column_width).frameHeight(metrics.ruler_height).clipped();
    return views.VStack(.{
        views.HStack(.{ corner, TimeGridBody.ruler(T, context, state, options) }).spacing(0),
        views.HStack(.{
            TimeGridBody.column(T, context, state, options),
            views.ZStack(.{ TimeGridBody.grid(T, context, state, options), TimeGridBody.nowLine(state, options.now) }),
        }).spacing(0).alignment(.top),
    }).spacing(0).alignment(.leading).frameMaxWidth().frameMaxHeight();
}

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    // Nothing here does I/O to trace.
    _ = log;
}

/// A grid of the tests below: three rows of hour-long items over six hours,
/// the middle row empty.
const TestGuide = struct {
    const Self = @This();

    /// The items of rows 0 and 2.
    const hours = [_]mod.TimeGridSpan{
        .{ .start = 0, .stop = 3600 },
        .{ .start = 3600, .stop = 7200 },
        .{ .start = 7200, .stop = 10800 },
        .{ .start = 14400, .stop = 21600 },
    };

    /// How many blocks were built.
    built: usize = 0,
    /// The block last built as selected: row, item.
    selected: ?[2]usize = null,
    /// How many taps the host heard.
    selections: usize = 0,

    /// A row's items.
    ///
    /// - `self`: the guide.
    /// - `index`: the row.
    /// - Returns: the items.
    fn items(self: *const Self, index: usize) []const mod.TimeGridSpan {
        _ = self;
        return if (index == 1) &.{} else &hours;
    }

    /// A row's label.
    ///
    /// - `self`: the guide.
    /// - `index`: the row.
    /// - Returns: the label.
    fn label(self: *const Self, index: usize) views.View {
        _ = self;
        return views.Text(views.BuildScope.shared().allocator().print("Channel {d}", .{index}) catch @panic("oom"));
    }

    /// An item's block, counted.
    ///
    /// - `self`: the guide.
    /// - `index`: the row.
    /// - `position`: the item.
    /// - `selected`: whether the cursor is on it.
    /// - Returns: the block.
    fn block(self: *const Self, index: usize, position: usize, selected: bool) views.View {
        const guide: *Self = @constCast(self);
        guide.built += 1;
        if (selected) guide.selected = .{ index, position };
        return views.Text("Programme").padding(4);
    }

    /// A tick's label.
    ///
    /// - `self`: the guide.
    /// - `moment`: the tick.
    /// - Returns: the label.
    fn tick(self: *const Self, moment: i64) []const u8 {
        _ = self;
        return views.BuildScope.shared().allocator().print("{d}h", .{@divFloor(moment, 3600)}) catch @panic("oom");
    }

    /// The host hearing a tap.
    ///
    /// - `self`: the guide.
    fn selectedOne(self: *Self) void {
        self.selections += 1;
    }

    /// The grid over this guide.
    ///
    /// - `self`: the guide.
    /// - `state`: the grid's state.
    /// - Returns: the grid.
    fn view(self: *Self, state: *mod.TimeGridState) views.View {
        return TimeGrid(Self, self, state, .{ .items = Self.items, .label = Self.label, .block = Self.block, .tick = Self.tick, .now = 5400, .on_select = views.Callback.init(Self, self, Self.selectedOne) });
    }

    /// Builds and draws a frame of the test grid, 800 × 300.
    ///
    /// - `self`: the guide.
    /// - `window`: the test window.
    /// - `state`: the grid's state.
    /// - Returns: nothing; propagates allocation failure.
    fn draw(self: *Self, window: *views.TestWindow, state: *mod.TimeGridState) !void {
        window.begin(renderer.MacosTheme.light);
        const grid = self.view(state);
        window.end();
        var frame = try window.render(grid, 800, 300);
        frame.deinit();
    }
};

test "time grid builds the items in view, marks the cursor's and moves it on a tap" {
    const window = try views.TestWindow.create(std.testing.allocator);
    defer window.destroy();
    var guide = TestGuide{};
    var state = mod.TimeGridState{};
    state.setTimeline(0, 6 * 3600);
    state.setRows(3);
    state.select(2, 3700);

    try guide.draw(window, &state);
    try std.testing.expect(state.scroll.viewport_width > 0);
    guide.built = 0;
    try guide.draw(window, &state);
    // 600 points of grid at 5 a minute: two hours, plus the overscan, in two rows.
    try std.testing.expect(guide.built > 0 and guide.built <= 2 * TestGuide.hours.len);
    try std.testing.expectEqual(@as(?[2]usize, .{ 2, 1 }), guide.selected);

    // A tap on row 0's first block (below the ruler, past the column).
    try std.testing.expect(window.tap(.{ .x = 260, .y = 28 + 28 }));
    try std.testing.expectEqual(@as(usize, 1), guide.selections);
    try std.testing.expectEqual(@as(usize, 0), state.row);
    try std.testing.expectEqual(@as(i64, 0), state.time);
}

test "time grid scrolled along the timeline builds the items there" {
    const window = try views.TestWindow.create(std.testing.allocator);
    defer window.destroy();
    var guide = TestGuide{};
    var state = mod.TimeGridState{};
    state.setTimeline(0, 6 * 3600);
    state.setRows(3);
    try guide.draw(window, &state);
    state.jumpTo(5 * 3600);
    guide.built = 0;
    try guide.draw(window, &state);
    try std.testing.expect(state.scroll.offset_x > 0);
    // Only the last items are near the view, in rows 0 and 2.
    try std.testing.expect(guide.built > 0 and guide.built <= 4);
    try std.testing.expect(state.visibleSpan().stop > 5 * 3600);
}

/// A guide whose one row has one short item, and an empty view.
const TestEmptyGuide = struct {
    const Self = @This();

    /// The row's only item: ten minutes from 0.
    const items_of_row = [_]mod.TimeGridSpan{.{ .start = 0, .stop = 600 }};

    /// How many blocks were built.
    built: usize = 0,
    /// How many empty views were built.
    emptied: usize = 0,

    /// The row's items.
    ///
    /// - `self`: the guide.
    /// - `index`: the row.
    /// - Returns: the items.
    fn items(self: *const Self, index: usize) []const mod.TimeGridSpan {
        _ = self;
        _ = index;
        return &items_of_row;
    }

    /// The row's label.
    ///
    /// - `self`: the guide.
    /// - `index`: the row.
    /// - Returns: the label.
    fn label(self: *const Self, index: usize) views.View {
        _ = self;
        _ = index;
        return views.Text("Channel");
    }

    /// An item's block, counted.
    ///
    /// - `self`: the guide.
    /// - `index`: the row.
    /// - `position`: the item.
    /// - `selected`: whether the cursor is on it.
    /// - Returns: the block.
    fn block(self: *const Self, index: usize, position: usize, selected: bool) views.View {
        _ = index;
        _ = position;
        _ = selected;
        @constCast(self).built += 1;
        return views.Text("Programme");
    }

    /// The row's empty view, counted.
    ///
    /// - `self`: the guide.
    /// - `index`: the row.
    /// - `on_row`: whether the cursor is on it.
    /// - Returns: the view.
    fn empty(self: *const Self, index: usize, on_row: bool) views.View {
        _ = index;
        _ = on_row;
        @constCast(self).emptied += 1;
        return views.Text("No information");
    }

    /// A tick's label.
    ///
    /// - `self`: the guide.
    /// - `moment`: the tick.
    /// - Returns: the label.
    fn tick(self: *const Self, moment: i64) []const u8 {
        _ = self;
        _ = moment;
        return "";
    }

    /// Builds and draws a frame of the grid, 800 × 200.
    ///
    /// - `self`: the guide.
    /// - `window`: the test window.
    /// - `state`: the grid's state.
    /// - Returns: nothing; propagates allocation failure.
    fn draw(self: *Self, window: *views.TestWindow, state: *mod.TimeGridState) !void {
        window.begin(renderer.MacosTheme.light);
        const grid = TimeGrid(Self, self, state, .{ .items = Self.items, .label = Self.label, .block = Self.block, .empty = Self.empty, .tick = Self.tick });
        window.end();
        var frame = try window.render(grid, 800, 200);
        frame.deinit();
    }
};

test "time grid shows a row's empty view when its items are near but not in view" {
    const window = try views.TestWindow.create(std.testing.allocator);
    defer window.destroy();
    var guide = TestEmptyGuide{};
    var state = mod.TimeGridState{};
    state.setTimeline(0, 6 * 3600);
    state.setRows(1);
    try guide.draw(window, &state);
    // The item is in view at first.
    try std.testing.expect(guide.built > 0);
    try std.testing.expectEqual(@as(usize, 0), guide.emptied);
    // Five minutes after it ends: in the overscan, out of view.
    state.scroll.offset_x = state.x(900);
    guide.built = 0;
    try guide.draw(window, &state);
    try std.testing.expect(state.visibleSpan().start > 600);
    try std.testing.expect(guide.emptied > 0);
    try std.testing.expectEqual(@as(usize, 0), guide.built);
}
