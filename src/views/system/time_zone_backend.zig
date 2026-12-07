//! The platform's time zone and clock style, as function pointers: the SDL
//! runtime installs its own as its loop starts, so `TimeZone` stays free of
//! platform code and reads as UTC on a 24-hour clock headless and in tests.

const std = @import("std");
const log = std.log.scoped(.ziggui_time_zone_backend);

/// One platform's time zone. Every pointer runs on the UI thread.
pub const TimeZoneBackend = struct {
    const Self = @This();

    /// How far the local clock is from UTC at a moment (daylight saving included).
    ///
    /// - `at`: the moment, in Unix seconds.
    /// - Returns: the offset, in seconds east of UTC.
    seconds_from_gmt: *const fn (at: i64) i32,
    /// Whether the user's locale shows times on a 24-hour clock.
    ///
    /// - Returns: true for 24-hour, false for 12-hour with am and pm.
    uses_24_hour_clock: *const fn () bool,
};

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    // Nothing here does I/O to trace.
    _ = log;
}
