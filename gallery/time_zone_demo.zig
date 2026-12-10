//! The Lists section's TimeZone card, what the guide beside it labels its
//! times with: one fixed moment read in the device's zone and
//! clock style.

const std = @import("std");
const log = std.log.scoped(.ziggui_gallery_time_zone_demo);
const gallery = @import("module.zig");
const ziggui = @import("ziggui");

/// The TimeZone card: a fixed moment (so a screenshot reads the same every
/// run) in the device's zone: its offset from UTC, its parts, its time on the
/// device's clock and on both, and its day's first moment. Headless the zone
/// is UTC on a 24-hour clock, everywhere.
pub const TimeZoneDemo = struct {
    const Self = @This();

    /// The card's names, searched and recorded.
    const names = "ziggui.TimeZone · TimeZone.secondsFromGmt · .components · .shortTime · .formatClock · .startOfDay · .uses24HourClock · ziggui.DateComponents";
    /// The moment shown: 2026-12-06 21:45 UTC, a Sunday.
    const moment: i64 = 1_796_593_500;
    /// The days of the week, Sunday first, as `DateComponents.weekday` counts them.
    const weekdays = [_][]const u8{ "Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday" };

    /// The card.
    ///
    /// - `self`: the demo.
    /// - `theme`: the theme drawn in.
    /// - Returns: the card.
    pub fn card(self: *const Self, theme: ziggui.Theme) ziggui.View {
        _ = self;
        const allocator = ziggui.BuildScope.shared().allocator();
        const parts = ziggui.TimeZone.components(moment);
        const offset_minutes = @divTrunc(ziggui.TimeZone.secondsFromGmt(moment), std.time.s_per_min);
        const start = ziggui.TimeZone.components(ziggui.TimeZone.startOfDay(parts.day_number));
        const rows = [_][2][]const u8{
            .{ "Offset from UTC", allocator.print("{s}{d}:{d:0>2}", .{ if (offset_minutes < 0) "-" else "+", @abs(offset_minutes) / 60, @abs(offset_minutes) % 60 }) catch @panic("oom") },
            .{ "Date", allocator.print("{s} {d}-{d:0>2}-{d:0>2}", .{ weekdays[parts.weekday % 7], parts.year, parts.month, parts.day }) catch @panic("oom") },
            .{ "Time (this device's clock)", ziggui.TimeZone.shortTime(allocator, moment) catch @panic("oom") },
            .{ "12-hour, 24-hour", allocator.print("{s}, {s}", .{
                ziggui.TimeZone.formatClock(allocator, parts.hour, parts.minute, false) catch @panic("oom"),
                ziggui.TimeZone.formatClock(allocator, parts.hour, parts.minute, true) catch @panic("oom"),
            }) catch @panic("oom") },
            .{ "Clock style", if (ziggui.TimeZone.uses24HourClock()) "24-hour" else "12-hour" },
            .{ "The day began at", ziggui.TimeZone.formatClock(allocator, start.hour, start.minute, true) catch @panic("oom") },
        };
        // In the build arena: the stack keeps the slice until the frame renders.
        const lines = allocator.alloc(ziggui.View, rows.len) catch @panic("oom");
        for (rows, lines) |row, *line| line.* = ziggui.HStack(.{
            ziggui.Text(row[0]).foregroundStyle(theme.colors.secondary_label).frameWidth(200).frameAlign(.leading),
            ziggui.Text(row[1]).monospaced(),
        }).spacing(12);
        return gallery.Card.view(theme, "TimeZone: 2026-12-06 21:45 UTC, read in this device's zone and clock", names, ziggui.StackBuilder.fromSlice(.vertical, 6, .leading, lines));
    }
};

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    // Nothing here does I/O to trace.
    _ = log;
}

test "time zone demo: the moment shown is the Sunday it says, read in UTC headless" {
    ziggui.TimeZone.setBackend(null);
    const parts = ziggui.TimeZone.components(TimeZoneDemo.moment);
    try std.testing.expectEqual(@as(u8, 0), parts.weekday);
    try std.testing.expectEqual(@as(u8, 21), parts.hour);
    try std.testing.expectEqual(@as(u8, 45), parts.minute);
}
