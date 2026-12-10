//! The Lists section's time grid card: a television guide's evening, twelve
//! channels of programmes along a timeline, a tap moving the cursor.

const std = @import("std");
const log = std.log.scoped(.ziggui_gallery_guide_demo);
const gallery = @import("module.zig");
const ziggui = @import("ziggui");

/// The card's guide: its rows' programmes and the grid's state.
pub const GuideDemo = struct {
    const Self = @This();

    /// Channels.
    const rows: usize = 12;
    /// Programmes a channel may hold.
    const slots: usize = 16;
    /// The timeline's length, in seconds: twelve hours from 6 pm.
    const span_seconds: i64 = 12 * std.time.s_per_hour;
    /// The hour the timeline starts at, on the card's clock.
    const first_hour: i64 = 18;
    /// The moment the now-line marks: 8:40 pm, fixed so screenshots stay the same.
    const now: i64 = 2 * std.time.s_per_hour + 40 * std.time.s_per_min;
    /// The channel shown with nothing on it.
    const empty_row: usize = 4;
    /// The programmes' titles, picked in turn.
    const titles = [_][]const u8{ "Evening News", "Quiz Night", "The Long Film", "Weather", "Documentary", "Live Football", "Late Show", "Cooking Hour", "Drama", "Repeats" };
    /// Each channel's programmes, made at compile time.
    const schedule = Self.makeSchedule();

    /// The card's names: the time grid component's every public name.
    pub const names = "ziggui.TimeGrid · ziggui.TimeGridState · ziggui.TimeGridOptions · ziggui.TimeGridMetrics · ziggui.TimeGridSpan";

    /// The grid's state.
    state: ziggui.TimeGridState = .{},
    /// The programme last tapped, as the card says: row, item.
    tapped: ?[2]usize = null,

    /// The card: the guide, and the programme last tapped.
    ///
    /// - `self`: the demo.
    /// - `active_theme`: the theme this frame draws with.
    /// - Returns: the card.
    pub fn card(self: *Self, active_theme: ziggui.Theme) ziggui.View {
        if (self.state.rows == 0) {
            self.state.setTimeline(0, span_seconds);
            self.state.setRows(rows);
            self.state.select(0, now);
        }
        const allocator = ziggui.BuildScope.shared().allocator();
        const status = if (self.tapped) |at| allocator.print("Channel {d}: {s}", .{ at[0] + 1, Self.title(at[0], at[1]) }) catch @panic("oom") else "Tap a programme";
        const grid = ziggui.TimeGrid(Self, self, &self.state, .{
            .items = Self.items,
            .label = Self.label,
            .block = Self.block,
            .empty = Self.emptyRow,
            .tick = Self.tick,
            .corner = ziggui.Text("Tonight").font(.caption).fontWeight(.semibold).padding(8).frameMaxWidth().frameAlign(.leading),
            .now = now,
            .on_select = ziggui.Callback.init(Self, self, Self.noteTap),
        });
        return gallery.Card.view(active_theme, "A time grid: channels down, programmes along the timeline, only what is in view built; a tap moves the cursor", names, ziggui.VStack(.{
            grid.frameHeight(260).background(active_theme.colors.secondary_background).cornerRadius(6),
            ziggui.Text(status).font(.caption).foregroundStyle(active_theme.colors.secondary_label),
        }).spacing(6).alignment(.leading).frameMaxWidth());
    }

    /// A channel's programmes.
    ///
    /// - `self`: the demo.
    /// - `row`: the channel.
    /// - Returns: its programmes, in time order.
    fn items(self: *const Self, row: usize) []const ziggui.TimeGridSpan {
        _ = self;
        if (row == empty_row) return &.{};
        return &schedule[row];
    }

    /// A channel's label.
    ///
    /// - `self`: the demo.
    /// - `row`: the channel.
    /// - Returns: the label.
    fn label(self: *const Self, row: usize) ziggui.View {
        _ = self;
        const name = ziggui.BuildScope.shared().allocator().print("Channel {d}", .{row + 1}) catch @panic("oom");
        return ziggui.Text(name).fontWeight(.semibold).padding(8).frameMaxWidth().frameAlign(.leading);
    }

    /// A programme: its title and start, filled with the accent under the cursor.
    ///
    /// - `self`: the demo.
    /// - `row`: the channel.
    /// - `position`: the programme.
    /// - `selected`: whether the cursor is on it.
    /// - Returns: the block.
    fn block(self: *const Self, row: usize, position: usize, selected: bool) ziggui.View {
        _ = self;
        const tokens = ziggui.BuildScope.shared().tokens();
        const span = schedule[row][position];
        const past = span.stop <= now;
        const color = if (selected) tokens.on_accent else if (past) tokens.secondary_label else tokens.label;
        const content = ziggui.VStack(.{
            ziggui.Text(Self.title(row, position)).font(.callout).foregroundStyle(color).truncated(),
            ziggui.Text(Self.clock(span.start)).font(.caption).foregroundStyle(if (selected) tokens.on_accent else tokens.secondary_label),
        }).spacing(2).alignment(.leading).padding(6).frameMaxWidth().frameMaxHeight().frameAlign(.topLeading);
        const fill = if (selected) tokens.accent else tokens.quaternary_fill;
        return ziggui.HStack(.{content.background(fill).cornerRadius(4)}).padding(2);
    }

    /// A channel with nothing on.
    ///
    /// - `self`: the demo.
    /// - `row`: the channel.
    /// - `selected`: whether the cursor is on the channel.
    /// - Returns: the filler.
    fn emptyRow(self: *const Self, row: usize, selected: bool) ziggui.View {
        _ = self;
        _ = row;
        const tokens = ziggui.BuildScope.shared().tokens();
        return ziggui.Text("No information").font(.caption).foregroundStyle(tokens.secondary_label).padding(8).frameMaxWidth().frameMaxHeight().frameAlign(.leading).background(if (selected) tokens.quaternary_fill else tokens.system.quinary_fill);
    }

    /// The ruler's label for a tick.
    ///
    /// - `self`: the demo.
    /// - `moment`: the tick.
    /// - Returns: the label.
    fn tick(self: *const Self, moment: i64) []const u8 {
        _ = self;
        return Self.clock(moment);
    }

    /// The host hearing a tap: the programme under the cursor.
    ///
    /// - `self`: the demo.
    fn noteTap(self: *Self) void {
        const item = self.state.selectedItem(Self.items(self, self.state.row)) orelse return;
        self.tapped = .{ self.state.row, item };
    }

    /// A moment on the card's clock: "8:30pm".
    ///
    /// - `moment`: seconds from the timeline's start.
    /// - Returns: the words.
    fn clock(moment: i64) []const u8 {
        const minutes = @divFloor(moment, std.time.s_per_min);
        const hour: u8 = @intCast(@mod(first_hour + @divFloor(minutes, 60), 24));
        const minute: u8 = @intCast(@mod(minutes, 60));
        // A fixed schedule's labels: always on a 12-hour clock, whatever the device's.
        return ziggui.TimeZone.formatClock(ziggui.BuildScope.shared().allocator(), hour, minute, false) catch @panic("oom");
    }

    /// A programme's title.
    ///
    /// - `row`: the channel.
    /// - `position`: the programme.
    /// - Returns: the title.
    fn title(row: usize, position: usize) []const u8 {
        return titles[(row * 3 + position) % titles.len];
    }

    /// Every channel's programmes: lengths from 15 minutes to two hours,
    /// a different run per channel, back to back from the timeline's start.
    ///
    /// - Returns: the schedule.
    fn makeSchedule() [rows][slots]ziggui.TimeGridSpan {
        @setEvalBranchQuota(10_000);
        const lengths = [_]i64{ 30, 60, 90, 15, 45, 120, 30, 60, 45, 90 };
        var table: [rows][slots]ziggui.TimeGridSpan = undefined;
        for (0..rows) |row| {
            var at: i64 = 0;
            for (0..slots) |slot| {
                const minutes = lengths[(row * 7 + slot * 3) % lengths.len];
                const stop = @min(span_seconds, at + minutes * std.time.s_per_min);
                table[row][slot] = .{ .start = at, .stop = stop };
                at = stop;
            }
        }
        return table;
    }
};

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    // Nothing here does I/O to trace.
    _ = log;
}

test "guide demo's schedule runs back to back and fills its slots inside the timeline" {
    for (GuideDemo.schedule) |row| {
        var at: i64 = 0;
        for (row) |span| {
            try std.testing.expectEqual(at, span.start);
            try std.testing.expect(span.stop <= GuideDemo.span_seconds);
            at = span.stop;
        }
    }
}
