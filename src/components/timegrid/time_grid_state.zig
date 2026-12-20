//! What a `TimeGrid` keeps between frames: its scroll, its timeline and its
//! cursor, moved by the host's keys or a remote.

const std = @import("std");
const log = std.log.scoped(.ziggui_time_grid_state);
const mod = @import("module.zig");
const views = @import("views");

/// A `TimeGrid`'s state, app-owned at a stable address: where it is scrolled
/// (`scroll`: `offset` down the rows, `offset_x` along the timeline), the
/// timeline it spans, its measures, and its cursor: a row and a moment in it,
/// the item the cursor is on being the one that moment falls in.
///
/// The cursor moves as a television guide's does: ←→ to the previous or next
/// item in the row, ↑↓ to the neighbouring row at the same moment (so the
/// item under it there), the moment kept in view. The grid takes no keys
/// itself; the host maps its keys or remote buttons onto these calls and
/// then `reveal`s the cursor. A host whose past cannot be chosen (a guide's
/// ended programmes) sets `earliest` to now through `setEarliest`, and every
/// move, tap and jump then keeps the cursor at or after it.
pub const TimeGridState = struct {
    const Self = @This();

    /// The fraction of the viewport's width a `jumpTo` moment lands at.
    const jump_lead: f32 = 0.15;
    /// The most of the viewport's width `reveal` shows of the cursor's item
    /// after its moment.
    const reveal_share: f32 = 1.0 / 3.0;
    /// The viewport's width before the painter measured one.
    const default_viewport_width: f32 = 1200;

    /// Where the grid is scrolled: `offset` down the rows, `offset_x` along the timeline.
    scroll: views.ScrollState = .{},
    /// The measures it is drawn at.
    metrics: mod.TimeGridMetrics = .{},
    /// The timeline's start, in seconds.
    start: i64 = 0,
    /// The timeline's end, in seconds.
    stop: i64 = 0,
    /// How many rows the grid has.
    rows: usize = 0,
    /// The cursor's row.
    row: usize = 0,
    /// The cursor's moment, in seconds.
    time: i64 = 0,
    /// The earliest moment the cursor may take, in seconds, or null for the
    /// timeline's start (`setEarliest`).
    earliest: ?i64 = null,

    /// Sets the timeline, keeping the cursor's moment inside it.
    ///
    /// - `self`: the state.
    /// - `start`: its start, in seconds.
    /// - `stop`: its end; at or before `start` makes it empty.
    pub fn setTimeline(self: *Self, start: i64, stop: i64) void {
        self.start = start;
        self.stop = @max(start, stop);
        self.time = self.clampTime(self.time);
    }

    /// Sets the earliest moment the cursor may take (a guide's now, as time
    /// passes), moving a cursor that fell behind up to it.
    ///
    /// - `self`: the state.
    /// - `moment`: the moment, in seconds, or null for the timeline's start.
    pub fn setEarliest(self: *Self, moment: ?i64) void {
        self.earliest = moment;
        self.time = self.clampTime(self.time);
    }

    /// Sets how many rows the grid has, keeping the cursor on one.
    ///
    /// - `self`: the state.
    /// - `count`: the rows.
    pub fn setRows(self: *Self, count: usize) void {
        self.rows = count;
        if (self.row >= count) self.row = count -| 1;
    }

    /// Sets the measures (a television scaling them to its screen), keeping
    /// the moment at the viewport's leading edge where it was; the rows keep
    /// their place through the scroll's own `followRowHeight`.
    ///
    /// - `self`: the state.
    /// - `metrics`: the measures.
    pub fn setMetrics(self: *Self, metrics: mod.TimeGridMetrics) void {
        if (std.meta.eql(metrics, self.metrics)) return;
        const leading = self.timeAt(self.scroll.offset_x);
        self.metrics = metrics;
        self.scroll.offset_x = @max(0, self.x(leading));
    }

    /// Puts the cursor on a row at a moment (a tap on an item).
    ///
    /// - `self`: the state.
    /// - `row`: the row; past the last one, the last.
    /// - `time`: the moment, kept inside the timeline.
    pub fn select(self: *Self, row: usize, time: i64) void {
        self.row = @min(row, self.rows -| 1);
        self.time = self.clampTime(time);
    }

    /// Where a moment lies along the timeline.
    ///
    /// - `self`: the state.
    /// - `time`: the moment, in seconds.
    /// - Returns: its distance from the timeline's start, in points.
    pub fn x(self: *const Self, time: i64) f32 {
        const seconds: f32 = @floatFromInt(time - self.start);
        return seconds / 60 * self.metrics.points_per_minute;
    }

    /// The moment at a distance along the timeline.
    ///
    /// - `self`: the state.
    /// - `position`: the distance from the timeline's start, in points.
    /// - Returns: the moment, in seconds.
    pub fn timeAt(self: *const Self, position: f32) i64 {
        if (self.metrics.points_per_minute <= 0) return self.start;
        return self.start + @as(i64, @intFromFloat(@round(position / self.metrics.points_per_minute * 60)));
    }

    /// The timeline's whole width.
    ///
    /// - `self`: the state.
    /// - Returns: its width, in points.
    pub fn width(self: *const Self) f32 {
        return self.x(self.stop);
    }

    /// The part of the timeline in view (as the last frame measured it).
    ///
    /// - `self`: the state.
    /// - Returns: the span from the viewport's leading edge to its trailing one.
    pub fn visibleSpan(self: *const Self) mod.TimeGridSpan {
        return .{ .start = self.timeAt(self.scroll.offset_x), .stop = self.timeAt(self.scroll.offset_x + self.viewportWidth()) };
    }

    /// The rows in view (as the last frame measured them), with a margin.
    ///
    /// - `self`: the state.
    /// - Returns: the rows to build.
    pub fn visibleRows(self: *const Self) views.RowRange {
        return views.RowRange.visible(self.rows, self.metrics.row_height, &self.scroll);
    }

    /// The item of a row the cursor's moment falls in.
    ///
    /// - `self`: the state.
    /// - `items`: the cursor's row's items, in time order.
    /// - Returns: the item's index, or null in a gap or an empty row.
    pub fn selectedItem(self: *const Self, items: []const mod.TimeGridSpan) ?usize {
        return Self.itemAt(items, self.time);
    }

    /// The item a moment falls in.
    ///
    /// - `items`: a row's items, in time order.
    /// - `time`: the moment.
    /// - Returns: the item's index, or null in a gap.
    pub fn itemAt(items: []const mod.TimeGridSpan, time: i64) ?usize {
        const index = mod.TimeGridSpan.firstEndingAfter(items, time);
        if (index < items.len and items[index].contains(time)) return index;
        return null;
    }

    /// Moves the cursor to a neighbouring row, at the same moment.
    ///
    /// - `self`: the state.
    /// - `delta`: rows to move, negative for up.
    /// - Returns: whether it moved (false at the first or last row).
    pub fn moveRow(self: *Self, delta: isize) bool {
        if (self.rows == 0) return false;
        const last: isize = @intCast(self.rows - 1);
        const target = std.math.clamp(@as(isize, @intCast(self.row)) + delta, 0, last);
        const moved = target != @as(isize, @intCast(self.row));
        self.row = @intCast(target);
        return moved;
    }

    /// Moves the cursor a page of rows: one fewer than are in view (at least
    /// one), so the row it leaves stays in sight, as a list's Page Down does.
    ///
    /// - `self`: the state.
    /// - `down`: down, else up.
    /// - Returns: whether it moved.
    pub fn movePage(self: *Self, down: bool) bool {
        const viewport = if (self.scroll.viewport_height > 0) self.scroll.viewport_height else self.metrics.row_height * 8;
        const page: isize = @max(1, @as(isize, @intFromFloat(@floor(viewport / @max(1, self.metrics.row_height)))) - 1);
        return self.moveRow(if (down) page else -page);
    }

    /// Moves the cursor to the next or previous item of its row: the moment
    /// becomes that item's start, or the viewport's leading edge for an item
    /// already showing there, so ↑↓ then stay in view. In a gap or an empty
    /// row it steps `step_minutes`.
    ///
    /// - `self`: the state.
    /// - `items`: the cursor's row's items, in time order.
    /// - `forward`: to the next, else the previous.
    /// - Returns: whether it moved (false at the timeline's edge).
    pub fn moveItem(self: *Self, items: []const mod.TimeGridSpan, forward: bool) bool {
        const before = self.time;
        const current = self.selectedItem(items);
        const target: ?mod.TimeGridSpan = if (forward) Self.nextItem(items, current, self.time) else Self.previousItem(items, current, self.time);
        if (target) |item| {
            const view_start = self.visibleSpan().start;
            const lands = if (!forward and item.start < view_start and item.stop > view_start) view_start else item.start;
            self.time = self.clampTime(lands);
        } else {
            const step = self.metrics.step_minutes * std.time.s_per_min;
            self.time = self.clampTime(if (forward) self.time + step else self.time - step);
        }
        return self.time != before;
    }

    /// Puts the cursor's moment at `time` and scrolls it to the viewport's
    /// leading part (now, or a day's first hour).
    ///
    /// - `self`: the state.
    /// - `time`: the moment, kept inside the timeline.
    pub fn jumpTo(self: *Self, time: i64) void {
        self.time = self.clampTime(time);
        self.setOffsetX(self.x(self.time) - self.viewportWidth() * jump_lead);
    }

    /// Scrolls the cursor into view: its row, and its moment with as much of
    /// its item after it as fits (a third of the viewport at most).
    ///
    /// - `self`: the state.
    /// - `items`: the cursor's row's items, in time order.
    pub fn reveal(self: *Self, items: []const mod.TimeGridSpan) void {
        if (self.rows > 0) self.scroll.reveal(self.row, self.metrics.row_height);
        const viewport = self.viewportWidth();
        const at = self.x(self.time);
        const until = if (self.selectedItem(items)) |index| self.x(@min(items[index].stop, self.stop)) else at + self.metrics.points_per_minute * @as(f32, @floatFromInt(self.metrics.step_minutes));
        const wanted = @min(until - at, viewport * reveal_share);
        if (at < self.scroll.offset_x) {
            self.setOffsetX(at);
        } else if (at + wanted > self.scroll.offset_x + viewport) {
            self.setOffsetX(at + wanted - viewport);
        }
    }

    /// The viewport's width, or a guess before the painter measured it.
    ///
    /// - `self`: the state.
    /// - Returns: the width, in points.
    fn viewportWidth(self: *const Self) f32 {
        return if (self.scroll.viewport_width > 0) self.scroll.viewport_width else default_viewport_width;
    }

    /// Scrolls along the timeline, kept inside it.
    ///
    /// - `self`: the state.
    /// - `offset`: how far, in points.
    fn setOffsetX(self: *Self, offset: f32) void {
        const furthest = @max(0, self.width() - self.viewportWidth());
        self.scroll.offset_x = std.math.clamp(offset, 0, furthest);
    }

    /// A moment kept inside the timeline (before its end) and at or after
    /// `earliest`.
    ///
    /// - `self`: the state.
    /// - `time`: the moment.
    /// - Returns: the moment, clamped.
    fn clampTime(self: *const Self, time: i64) i64 {
        if (self.stop <= self.start) return self.start;
        const last = self.stop - 1;
        const first = @min(last, @max(self.start, self.earliest orelse self.start));
        return std.math.clamp(time, first, last);
    }

    /// The item after the cursor.
    ///
    /// - `items`: the row's items, in time order.
    /// - `current`: the item the cursor is on, or null.
    /// - `time`: the cursor's moment.
    /// - Returns: the item, or null when none follows.
    fn nextItem(items: []const mod.TimeGridSpan, current: ?usize, time: i64) ?mod.TimeGridSpan {
        if (current) |index| return if (index + 1 < items.len) items[index + 1] else null;
        for (items) |item| if (item.start > time) return item;
        return null;
    }

    /// The item before the cursor.
    ///
    /// - `items`: the row's items, in time order.
    /// - `current`: the item the cursor is on, or null.
    /// - `time`: the cursor's moment.
    /// - Returns: the item, or null when none comes before.
    fn previousItem(items: []const mod.TimeGridSpan, current: ?usize, time: i64) ?mod.TimeGridSpan {
        if (current) |index| return if (index > 0) items[index - 1] else null;
        var found: ?mod.TimeGridSpan = null;
        for (items) |item| {
            if (item.stop > time) break;
            found = item;
        }
        return found;
    }
};

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    // Nothing here does I/O to trace.
    _ = log;
}

/// The states the tests start from.
const TestStates = struct {
    const Self = @This();

    /// A state over six hours from 0, 5 points a minute, 1,200 points in view.
    ///
    /// - Returns: the state.
    fn sixHours() TimeGridState {
        var state = TimeGridState{};
        state.setTimeline(0, 6 * 3600);
        state.setRows(3);
        state.scroll.viewport_width = 1200;
        state.scroll.viewport_height = 56 * 2;
        return state;
    }
};

test "time grid state maps moments to points and back" {
    const state = TestStates.sixHours();
    try std.testing.expectEqual(@as(f32, 300), state.x(3600));
    try std.testing.expectEqual(@as(i64, 3600), state.timeAt(300));
    try std.testing.expectEqual(@as(f32, 1800), state.width());
    try std.testing.expectEqual(@as(i64, 4 * 3600), state.visibleSpan().stop);
}

test "time grid state steps along a row's items and across its gaps" {
    var state = TestStates.sixHours();
    const items = [_]mod.TimeGridSpan{ .{ .start = 0, .stop = 1800 }, .{ .start = 1800, .stop = 2400 }, .{ .start = 3600, .stop = 7200 } };
    state.select(0, 100);
    try std.testing.expectEqual(@as(?usize, 0), state.selectedItem(&items));
    try std.testing.expect(state.moveItem(&items, true));
    try std.testing.expectEqual(@as(?usize, 1), state.selectedItem(&items));
    // The next item is past a gap.
    try std.testing.expect(state.moveItem(&items, true));
    try std.testing.expectEqual(@as(i64, 3600), state.time);
    // None after: a step, still on the last item.
    try std.testing.expect(state.moveItem(&items, true));
    try std.testing.expectEqual(@as(i64, 3600 + 1800), state.time);
    try std.testing.expectEqual(@as(?usize, 2), state.selectedItem(&items));
    // Back goes item by item.
    try std.testing.expect(state.moveItem(&items, false));
    try std.testing.expectEqual(@as(?usize, 1), state.selectedItem(&items));
    try std.testing.expect(state.moveItem(&items, false));
    try std.testing.expectEqual(@as(i64, 0), state.time);
    // In a gap, back goes to the item before it.
    state.select(0, 3000);
    try std.testing.expectEqual(@as(?usize, null), state.selectedItem(&items));
    try std.testing.expect(state.moveItem(&items, false));
    try std.testing.expectEqual(@as(i64, 1800), state.time);
}

test "time grid state lands back on an item showing at the viewport's edge, not its far start" {
    var state = TestStates.sixHours();
    const items = [_]mod.TimeGridSpan{ .{ .start = 0, .stop = 4 * 3600 }, .{ .start = 4 * 3600, .stop = 5 * 3600 } };
    state.scroll.offset_x = state.x(3600);
    state.select(0, 4 * 3600);
    try std.testing.expect(state.moveItem(&items, false));
    try std.testing.expectEqual(@as(i64, 3600), state.time);
}

test "time grid state moves rows at the same moment, stopping at the edges" {
    var state = TestStates.sixHours();
    state.select(0, 500);
    try std.testing.expect(!state.moveRow(-1));
    try std.testing.expect(state.moveRow(5));
    try std.testing.expectEqual(@as(usize, 2), state.row);
    try std.testing.expectEqual(@as(i64, 500), state.time);
    try std.testing.expect(state.movePage(false));
    try std.testing.expectEqual(@as(usize, 1), state.row);
}

test "time grid state keeps the leading moment when its measures change" {
    var state = TestStates.sixHours();
    state.jumpTo(2 * 3600);
    const leading = state.visibleSpan().start;
    state.setMetrics(state.metrics.scaled(1.5));
    try std.testing.expectEqual(@as(f32, 7.5), state.metrics.points_per_minute);
    try std.testing.expectEqual(leading, state.visibleSpan().start);
}

test "time grid state keeps the cursor inside its timeline and rows" {
    var state = TestStates.sixHours();
    state.select(9, -50);
    try std.testing.expectEqual(@as(usize, 2), state.row);
    try std.testing.expectEqual(@as(i64, 0), state.time);
    state.setTimeline(3600, 7200);
    try std.testing.expectEqual(@as(i64, 3600), state.time);
    state.setRows(1);
    try std.testing.expectEqual(@as(usize, 0), state.row);
    state.setRows(0);
    try std.testing.expect(!state.moveRow(1));
}

test "time grid state jumps a moment to the viewport's leading part and reveals the cursor" {
    var state = TestStates.sixHours();
    state.jumpTo(2 * 3600);
    try std.testing.expectEqual(@as(f32, 600 - 1200 * 0.15), state.scroll.offset_x);
    // Near the end the scroll stops at the timeline's.
    state.jumpTo(6 * 3600);
    try std.testing.expectEqual(@as(f32, 600), state.scroll.offset_x);
    // A cursor left of the view brings it back; one inside leaves it.
    const items = [_]mod.TimeGridSpan{.{ .start = 0, .stop = 600 }};
    state.select(0, 0);
    state.reveal(&items);
    try std.testing.expectEqual(@as(f32, 0), state.scroll.offset_x);
    state.select(2, 1000);
    state.reveal(&items);
    try std.testing.expectEqual(@as(f32, 0), state.scroll.offset_x);
    try std.testing.expect(state.scroll.offset > 0);
}

test "time grid state keeps the cursor at or after its earliest moment" {
    var state = TestStates.sixHours();
    const items = [_]mod.TimeGridSpan{ .{ .start = 0, .stop = 1800 }, .{ .start = 1800, .stop = 3600 }, .{ .start = 3600, .stop = 7200 } };
    state.select(0, 2000);
    // Now is 2000: the item before (ended) cannot be chosen, so back goes nowhere.
    state.setEarliest(2000);
    try std.testing.expect(!state.moveItem(&items, false));
    try std.testing.expectEqual(@as(?usize, 1), state.selectedItem(&items));
    // Forward, then back again: onto the item on now, at now.
    try std.testing.expect(state.moveItem(&items, true));
    try std.testing.expect(state.moveItem(&items, false));
    try std.testing.expectEqual(@as(i64, 2000), state.time);
    // A tap and a jump into the past land on now.
    state.select(0, 100);
    try std.testing.expectEqual(@as(i64, 2000), state.time);
    state.jumpTo(0);
    try std.testing.expectEqual(@as(i64, 2000), state.time);
    // Time passing moves a cursor left behind; an earliest past the timeline's end keeps it on the end.
    state.setEarliest(2500);
    try std.testing.expectEqual(@as(i64, 2500), state.time);
    state.setEarliest(9 * 3600);
    try std.testing.expectEqual(@as(i64, 6 * 3600 - 1), state.time);
    // Null lifts the rule.
    state.setEarliest(null);
    state.select(0, 100);
    try std.testing.expectEqual(@as(i64, 100), state.time);
}
