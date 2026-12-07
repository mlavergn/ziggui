//! The device's time zone and clock style, through the installed
//! `TimeZoneBackend`. With no backend (headless, in tests) the zone is UTC
//! and the clock 24-hour, so screenshots and tests read the same everywhere.

const std = @import("std");
const log = std.log.scoped(.ziggui_time_zone);
const mod = @import("module.zig");

/// The device's time zone, after Foundation's `TimeZone.current`: how far
/// its clock is from UTC at a moment, a moment's local calendar and clock
/// (`components`), and whether times read on a 24-hour clock. Stateless but
/// for the installed backend.
pub const TimeZone = struct {
    const Self = @This();

    /// The backend every call goes to, installed by the SDL runtime as its
    /// loop starts; null headless and in tests, unless a test installs one.
    var installed_backend: ?*const mod.TimeZoneBackend = null;

    /// Installs the backend every call goes to; the SDL runtime calls this as
    /// its loop starts and ends.
    ///
    /// - `backend`: the platform's time zone; null for none (UTC).
    pub fn setBackend(backend: ?*const mod.TimeZoneBackend) void {
        installed_backend = backend;
    }

    /// How far the local clock is from UTC at a moment, daylight saving included.
    ///
    /// - `at`: the moment, in Unix seconds.
    /// - Returns: the offset in seconds east of UTC; 0 without a backend.
    pub fn secondsFromGmt(at: i64) i32 {
        const backend = installed_backend orelse return 0;
        return backend.seconds_from_gmt(at);
    }

    /// Whether times read on a 24-hour clock in the user's locale.
    ///
    /// - Returns: true for 24-hour (and without a backend), false for am and pm.
    pub fn uses24HourClock() bool {
        const backend = installed_backend orelse return true;
        return backend.uses_24_hour_clock();
    }

    /// A moment as the local calendar and clock show it.
    ///
    /// - `at`: the moment, in Unix seconds.
    /// - Returns: its local parts.
    pub fn components(at: i64) mod.DateComponents {
        return mod.DateComponents.init(at + Self.secondsFromGmt(at));
    }

    /// A moment as a clock shows it, in the user's style: "9pm" and "9:30pm"
    /// on a 12-hour clock, "21:00" and "21:30" on a 24-hour one.
    ///
    /// - `allocator`: owns the words.
    /// - `at`: the moment, in Unix seconds.
    /// - Returns: the words; propagates allocation failure.
    pub fn shortTime(allocator: std.mem.Allocator, at: i64) std.mem.Allocator.Error![]u8 {
        const parts = Self.components(at);
        return Self.formatClock(allocator, parts.hour, parts.minute, Self.uses24HourClock());
    }

    /// An hour and minute as a clock writes them, the way `shortTime` does
    /// for a moment: "21:30" on a 24-hour clock, "9:30pm" (and "9pm" on the
    /// hour, "12am" at midnight) on a 12-hour one. For a time of day that is
    /// not a moment of the device's zone (a fixed schedule's labels).
    ///
    /// - `allocator`: owns the words.
    /// - `hour`: 0 to 23.
    /// - `minute`: 0 to 59.
    /// - `twenty_four_hour`: whether to write it on a 24-hour clock.
    /// - Returns: the words; propagates allocation failure.
    pub fn formatClock(allocator: std.mem.Allocator, hour: u8, minute: u8, twenty_four_hour: bool) std.mem.Allocator.Error![]u8 {
        if (twenty_four_hour) return allocator.print("{d:0>2}:{d:0>2}", .{ hour, minute });
        const shown = if (hour % 12 == 0) 12 else hour % 12;
        const suffix = if (hour < 12) "am" else "pm";
        if (minute == 0) return allocator.print("{d}{s}", .{ shown, suffix });
        return allocator.print("{d}:{d:0>2}{s}", .{ shown, minute, suffix });
    }

    /// The moment a local day starts: its midnight, or, where a clock change
    /// skips midnight (daylight saving starting at 00:00, as in Chile,
    /// Paraguay and Cuba), the first moment that is on that day, as
    /// Foundation's `startOfDay` gives it.
    ///
    /// - `day_number`: the local day, in days since 1970-01-01 (`DateComponents.day_number`).
    /// - Returns: its first moment, in Unix seconds.
    pub fn startOfDay(day_number: i64) i64 {
        const local_midnight = day_number * std.time.s_per_day;
        // Midnight by the offset around it: a first guess, then the offset at
        // that guess. Across a change at midnight they differ, and only one
        // of them lands on the day itself; the earliest that does is its start.
        const guess = local_midnight - Self.secondsFromGmt(local_midnight);
        const refined = local_midnight - Self.secondsFromGmt(guess);
        var start: ?i64 = null;
        for ([_]i64{ refined, guess }) |candidate| {
            if (Self.components(candidate).day_number != day_number) continue;
            if (start == null or candidate < start.?) start = candidate;
        }
        return start orelse refined;
    }
};

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    // Nothing here does I/O to trace.
    _ = log;
}

/// A zone five hours west of UTC on a 12-hour clock, for the tests below.
const TestZone = struct {
    const Self = @This();

    /// The backend.
    const backend: mod.TimeZoneBackend = .{ .seconds_from_gmt = Self.offset, .uses_24_hour_clock = Self.twelveHour };

    /// Five hours west.
    ///
    /// - `at`: the moment.
    /// - Returns: the offset.
    fn offset(at: i64) i32 {
        _ = at;
        return -5 * std.time.s_per_hour;
    }

    /// A 12-hour clock.
    ///
    /// - Returns: false.
    fn twelveHour() bool {
        return false;
    }
};

/// A zone that moves from four to three hours west at a local midnight, as
/// Chile's daylight saving starts: 00:00 there becomes 01:00.
const MidnightChangeZone = struct {
    const Self = @This();

    /// The local day the clocks change on.
    const day: i64 = 20_000;
    /// The change, in UTC: that day's midnight four hours west.
    const change: i64 = day * std.time.s_per_day + 4 * std.time.s_per_hour;

    /// The backend.
    const backend: mod.TimeZoneBackend = .{ .seconds_from_gmt = Self.offset, .uses_24_hour_clock = Self.twentyFourHour };

    /// Four hours west before the change, three after.
    ///
    /// - `at`: the moment.
    /// - Returns: the offset.
    fn offset(at: i64) i32 {
        return if (at < change) -4 * std.time.s_per_hour else -3 * std.time.s_per_hour;
    }

    /// A 24-hour clock.
    ///
    /// - Returns: true.
    fn twentyFourHour() bool {
        return true;
    }
};

test "time zone starts a day whose midnight a clock change skips at its first moment" {
    TimeZone.setBackend(&MidnightChangeZone.backend);
    defer TimeZone.setBackend(null);
    const start = TimeZone.startOfDay(MidnightChangeZone.day);
    // 00:00 never comes: the day starts at the change, 01:00 local.
    try std.testing.expectEqual(MidnightChangeZone.change, start);
    const parts = TimeZone.components(start);
    try std.testing.expectEqual(MidnightChangeZone.day, parts.day_number);
    try std.testing.expectEqual(@as(u8, 1), parts.hour);
    // The days either side start at their midnights.
    try std.testing.expectEqual(@as(u8, 0), TimeZone.components(TimeZone.startOfDay(MidnightChangeZone.day - 1)).hour);
    try std.testing.expectEqual(@as(u8, 0), TimeZone.components(TimeZone.startOfDay(MidnightChangeZone.day + 1)).hour);
}

test "time zone reads as UTC on a 24-hour clock without a backend" {
    TimeZone.setBackend(null);
    try std.testing.expectEqual(@as(i32, 0), TimeZone.secondsFromGmt(1796593500));
    try std.testing.expect(TimeZone.uses24HourClock());
    try std.testing.expectEqual(@as(u8, 21), TimeZone.components(1796593500).hour);
    const words = try TimeZone.shortTime(std.testing.allocator, 1796593500);
    defer std.testing.allocator.free(words);
    try std.testing.expectEqualStrings("21:45", words);
}

test "time zone shifts a moment's parts and its days by the installed zone" {
    TimeZone.setBackend(&TestZone.backend);
    defer TimeZone.setBackend(null);
    const parts = TimeZone.components(1796593500);
    try std.testing.expectEqual(@as(u8, 16), parts.hour);
    try std.testing.expect(!TimeZone.uses24HourClock());
    const words = try TimeZone.shortTime(std.testing.allocator, 1796593500);
    defer std.testing.allocator.free(words);
    try std.testing.expectEqualStrings("4:45pm", words);
    const hour = try TimeZone.shortTime(std.testing.allocator, 1796593500 + 15 * 60);
    defer std.testing.allocator.free(hour);
    try std.testing.expectEqualStrings("5pm", hour);
    // That local day began at 05:00 UTC.
    try std.testing.expectEqual(@as(i64, parts.day_number * std.time.s_per_day + 5 * std.time.s_per_hour), TimeZone.startOfDay(parts.day_number));
}
