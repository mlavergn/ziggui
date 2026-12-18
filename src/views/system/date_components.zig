//! A moment broken into the calendar's and the clock's parts.

const std = @import("std");
const log = std.log.scoped(.ziggui_date_components);
const mod = @import("module.zig");

/// A moment as a calendar and a clock show it, after Foundation's
/// `DateComponents`: what `TimeZone.components` answers, in local time.
pub const DateComponents = struct {
    const Self = @This();

    /// The year.
    year: u16,
    /// The month, 1 to 12.
    month: u8,
    /// The day of the month, 1 to 31.
    day: u8,
    /// The day of the week, 0 for Sunday to 6 for Saturday.
    weekday: u8,
    /// The hour, 0 to 23.
    hour: u8,
    /// The minute, 0 to 59.
    minute: u8,
    /// The day itself, in days since 1970-01-01: the same for every moment
    /// of one local day, so two moments compare by day.
    day_number: i64,

    /// The weekdays' short names, Sunday first.
    pub const weekday_names = [_][]const u8{ "Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat" };

    /// Breaks a moment of the local clock into its parts.
    ///
    /// - `local`: the moment in local seconds (Unix seconds plus the zone's offset).
    /// - Returns: its parts; a moment before 1970 reads as 1970-01-01.
    pub fn init(local: i64) Self {
        const seconds: u64 = @intCast(@max(0, local));
        const epoch = std.time.epoch.EpochSeconds{ .secs = seconds };
        const day = epoch.getEpochDay();
        const year_day = day.calculateYearDay();
        const month_day = year_day.calculateMonthDay();
        const day_seconds = epoch.getDaySeconds();
        const self = Self{
            .year = year_day.year,
            .month = month_day.month.numeric(),
            .day = month_day.day_index + 1,
            .weekday = @intCast((day.day + 4) % 7),
            .hour = day_seconds.getHoursIntoDay(),
            .minute = day_seconds.getMinutesIntoHour(),
            .day_number = @intCast(day.day),
        };
        return self;
    }

    /// The weekday's short name ("Sat").
    ///
    /// - `self`: the parts.
    /// - Returns: the name, static.
    pub fn weekdayName(self: *const Self) []const u8 {
        return weekday_names[self.weekday];
    }
};

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    // Nothing here does I/O to trace.
    _ = log;
    _ = mod;
}

test "date components break a moment into its calendar and clock" {
    // 2026-12-06 21:45 UTC, a Sunday.
    const parts = DateComponents.init(1796593500);
    try std.testing.expectEqual(@as(u16, 2026), parts.year);
    try std.testing.expectEqual(@as(u8, 12), parts.month);
    try std.testing.expectEqual(@as(u8, 6), parts.day);
    try std.testing.expectEqualStrings("Sun", parts.weekdayName());
    try std.testing.expectEqual(@as(u8, 21), parts.hour);
    try std.testing.expectEqual(@as(u8, 45), parts.minute);
    try std.testing.expectEqual(DateComponents.init(1796593500 - 21 * 3600).day_number, parts.day_number);
    try std.testing.expectEqual(@as(u8, 4), DateComponents.init(0).weekday);
}
