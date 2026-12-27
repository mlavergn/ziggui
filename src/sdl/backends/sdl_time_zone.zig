//! SDL3's local time and locale clock style, as the `TimeZoneBackend` the
//! event loop installs for `TimeZone` as it starts.

const std = @import("std");
const log = std.log.scoped(.ziggui_sdl_time_zone);
const sdl = @import("../module.zig");
const views = @import("views");
const sdl_c = @import("sdl_c");

/// SDL's time zone as a `TimeZoneBackend`.
pub const SdlTimeZone = struct {
    const Self = @This();

    /// Apple's systems: the clock style is Foundation's.
    const reads_foundation = sdl.os_tag == .macos or sdl.os_tag == .tvos;
    /// How long a clock style read from Foundation (macOS, tvOS) is kept before it
    /// is read again, so a change in System Settings shows within a second
    /// while a guide labelling many times a frame asks Foundation once.
    const clock_style_keep_ms: u64 = 1000;

    /// The clock style last read from Foundation (macOS, tvOS): true for 24-hour.
    var clock_style_24_hour: bool = true;
    /// When it was read (`SDL_GetTicks`); null before the first read.
    var clock_style_read_ms: ?u64 = null;

    /// The backend the event loop installs.
    pub const backend: views.TimeZoneBackend = .{
        .seconds_from_gmt = Self.secondsFromGmt,
        .uses_24_hour_clock = Self.uses24HourClock,
    };

    /// Installs SDL's time zone as the one `TimeZone` goes to.
    pub fn install() void {
        views.TimeZone.setBackend(&backend);
    }

    /// Uninstalls it; the loop calls this as it ends.
    pub fn uninstall() void {
        views.TimeZone.setBackend(null);
    }

    /// The local clock's offset from UTC at a moment, through SDL's local
    /// conversion (the platform's zone rules, daylight saving included).
    ///
    /// - `at`: the moment, in Unix seconds.
    /// - Returns: the offset in seconds east of UTC; 0 when SDL cannot say.
    fn secondsFromGmt(at: i64) i32 {
        var date_time: sdl_c.SDL_DateTime = undefined;
        const ticks = std.math.mul(i64, at, std.time.ns_per_s) catch {
            log.warn("local time not read: {d} is past SDL's clock", .{at});
            return 0;
        };
        if (!sdl_c.SDL_TimeToDateTime(ticks, &date_time, true)) {
            log.warn("local time not read: {s}", .{sdl_c.SDL_GetError()});
            return 0;
        }
        return date_time.utc_offset;
    }

    /// Whether the user reads times on a 24-hour clock: on macOS and tvOS the clock
    /// Foundation formats with (Settings' 24-hour time, which the POSIX
    /// locale SDL reads never carries), elsewhere SDL's locale preferences
    /// (the user's locale on Windows; `LC_TIME`, which the runtime sets from
    /// the environment, on Linux).
    ///
    /// - Returns: true for 24-hour (and when it cannot be read), false for am and pm.
    fn uses24HourClock() bool {
        if (comptime reads_foundation) return Self.foundationUses24HourClock();
        var time_format: sdl_c.SDL_TimeFormat = sdl_c.SDL_TIME_FORMAT_24HR;
        if (!sdl_c.SDL_GetDateTimeLocalePreferences(null, &time_format)) {
            log.warn("clock style not read: {s}", .{sdl_c.SDL_GetError()});
            return true;
        }
        return time_format == sdl_c.SDL_TIME_FORMAT_24HR;
    }

    /// Whether Foundation formats times on a 24-hour clock for the user
    /// (macOS, tvOS): the hour format its "j" template gives has no am/pm field
    /// ("a"). Kept for `clock_style_keep_ms`.
    ///
    /// - Returns: true for 24-hour, and when Foundation cannot say.
    fn foundationUses24HourClock() bool {
        const now = sdl_c.SDL_GetTicks();
        if (Self.clock_style_read_ms) |read_ms| if (now -| read_ms < clock_style_keep_ms) return Self.clock_style_24_hour;
        const pool = sdl.macos.ObjectiveC.pushPool();
        defer sdl.macos.ObjectiveC.popPool(pool);
        const locale = sdl.macos.ObjectiveC.send(sdl.macos.Id, sdl.macos.ObjectiveC.class("NSLocale"), "currentLocale", .{});
        const format = sdl.macos.ObjectiveC.send(sdl.macos.Id, sdl.macos.ObjectiveC.class("NSDateFormatter"), "dateFormatFromTemplate:options:locale:", .{ sdl.macos.ObjectiveC.string("j"), @as(usize, 0), locale });
        Self.clock_style_24_hour = format == null or std.mem.findScalar(u8, sdl.macos.ObjectiveC.utf8(format), 'a') == null;
        Self.clock_style_read_ms = now;
        return Self.clock_style_24_hour;
    }
};

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
}

test "sdl time zone answers an offset within a day of UTC" {
    SdlTimeZone.install();
    defer SdlTimeZone.uninstall();
    const offset = views.TimeZone.secondsFromGmt(1796593500);
    try std.testing.expect(offset > -std.time.s_per_day and offset < std.time.s_per_day);
    _ = views.TimeZone.uses24HourClock();
}

test "sdl time zone: the clock style is read once and kept a while" {
    const first = SdlTimeZone.uses24HourClock();
    // Asked again at once: the same answer, from what was kept on Apple's systems.
    try std.testing.expectEqual(first, SdlTimeZone.uses24HourClock());
    if (comptime SdlTimeZone.reads_foundation) try std.testing.expect(SdlTimeZone.clock_style_read_ms != null);
}
