//! When a `TimelineView` redraws: SwiftUI's `TimelineSchedule`s.

const std = @import("std");
const log = std.log.scoped(.ziggui_timeline_schedule);

/// A periodic schedule's entries: every `by_ms`, counted from `from_ms`
/// (SwiftUI's `.periodic(from:by:)`).
pub const TimelinePeriod = struct {
    const Self = @This();

    /// The first entry, on the frame clock; entries before it are none.
    from_ms: u64 = 0,
    /// The time between entries, in milliseconds; at least 1.
    by_ms: u64,
};

/// An animation schedule's entries: every frame the display shows, no
/// closer than `minimum_interval_ms` (SwiftUI's
/// `.animation(minimumInterval:paused:)`).
pub const TimelineAnimation = struct {
    const Self = @This();

    /// The least time between entries, in milliseconds; 0 for every frame.
    minimum_interval_ms: u64 = 0,
    /// Whether it stands still: the content is drawn, and no frame is asked for.
    paused: bool = false,
};

/// When a `TimelineView` redraws, after SwiftUI's `TimelineSchedule`: the
/// view asks the frame clock for the frame of the schedule's next entry, and
/// hands its content the entry the frame falls in.
pub const TimelineSchedule = union(enum) {
    const Self = @This();

    /// Every `by_ms` from `from_ms` (`.periodic(from:by:)`).
    periodic: TimelinePeriod,
    /// At the start of every minute of the wall clock, as a clock showing
    /// hours and minutes turns (`.everyMinute`, SwiftUI's).
    everyMinute,
    /// Every display frame, under the frame-rate cap (`.animation`).
    animation: TimelineAnimation,
    /// At the given times on the frame clock, in order (`.explicit`).
    explicit: []const u64,

    /// The entry the frame at `now_ms` falls in: the latest entry at or before
    /// it, as SwiftUI's `context.date`; `now_ms` itself for an animation, or
    /// before a schedule's first entry.
    ///
    /// - `self`: the schedule.
    /// - `now_ms`: the frame's time.
    /// - `wall_offset_ms`: the wall clock less the frame clock, in
    ///   milliseconds (`FrameClock.wallClockOffset`; 0 headless), which
    ///   `.everyMinute` turns on.
    /// - Returns: the entry's time.
    pub fn entry(self: *const Self, now_ms: u64, wall_offset_ms: i64) u64 {
        return switch (self.*) {
            .periodic => |period| if (now_ms < period.from_ms) now_ms else now_ms - (now_ms - period.from_ms) % @max(period.by_ms, 1),
            .everyMinute => blk: {
                // The minute turns on the wall clock; the entry is its frame-clock time.
                const wall_ms = @as(i64, @intCast(now_ms)) + wall_offset_ms;
                const minute_ms = wall_ms - @mod(wall_ms, std.time.ms_per_min);
                break :blk @intCast(@max(minute_ms - wall_offset_ms, 0));
            },
            .animation => now_ms,
            .explicit => |times| blk: {
                var latest: ?u64 = null;
                for (times) |time| if (time <= now_ms) {
                    latest = time;
                };
                break :blk latest orelse now_ms;
            },
        };
    }

    /// The next entry after the frame at `now_ms`: when the view asks for its
    /// next frame.
    ///
    /// - `self`: the schedule.
    /// - `now_ms`: the frame's time.
    /// - `frame_interval_ms`: the display's interval under the cap (`FrameClock.frameInterval`).
    /// - `wall_offset_ms`: the wall clock less the frame clock (`entry`'s).
    /// - Returns: the time; null when no entry follows (a paused animation, explicit times all past).
    pub fn next(self: *const Self, now_ms: u64, frame_interval_ms: u64, wall_offset_ms: i64) ?u64 {
        return switch (self.*) {
            .periodic => |period| if (now_ms < period.from_ms) period.from_ms else self.entry(now_ms, wall_offset_ms) + @max(period.by_ms, 1),
            .everyMinute => next: {
                // The next turn of the wall clock's minute, on the frame clock:
                // computed whole, as the entry is clamped at 0 while the frame
                // clock is younger than the minute already gone (just after launch).
                const wall_ms = @as(i64, @intCast(now_ms)) + wall_offset_ms;
                const turn_ms = wall_ms - @mod(wall_ms, std.time.ms_per_min) + std.time.ms_per_min;
                break :next @intCast(@max(turn_ms - wall_offset_ms, 0));
            },
            .animation => |animation| if (animation.paused) null else now_ms + @max(frame_interval_ms, animation.minimum_interval_ms, 1),
            .explicit => |times| for (times) |time| {
                if (time > now_ms) break time;
            } else null,
        };
    }
};

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    // Values only: nothing here does I/O to trace.
    _ = log;
}

test "timeline schedule: a periodic one's entries count from its start" {
    const schedule: TimelineSchedule = .{ .periodic = .{ .from_ms = 1000, .by_ms = 250 } };
    try std.testing.expectEqual(@as(u64, 500), schedule.entry(500, 0));
    try std.testing.expectEqual(@as(?u64, 1000), schedule.next(500, 16, 0));
    try std.testing.expectEqual(@as(u64, 1250), schedule.entry(1300, 0));
    try std.testing.expectEqual(@as(?u64, 1500), schedule.next(1300, 16, 0));
    // On an entry, the next is a whole period on.
    try std.testing.expectEqual(@as(?u64, 1750), schedule.next(1500, 16, 0));
}

test "timeline schedule: every minute, animation and explicit times" {
    const minute: TimelineSchedule = .everyMinute;
    try std.testing.expectEqual(@as(u64, 60_000), minute.entry(61_500, 0));
    try std.testing.expectEqual(@as(?u64, 120_000), minute.next(61_500, 16, 0));
    // The wall clock's minute, not the frame clock's: with the wall 25 s
    // ahead, frame time 61 500 is wall time 86 500, in the minute that
    // began at wall 60 000, frame 35 000, and the next turns at frame 95 000.
    try std.testing.expectEqual(@as(u64, 35_000), minute.entry(61_500, 25_000));
    try std.testing.expectEqual(@as(?u64, 95_000), minute.next(61_500, 16, 25_000));
    // Just after launch, the frame clock younger than the minute gone: at
    // 12:00:30 wall time (43 230 000) the frame clock reads 1 000, and the
    // next turn, 12:01:00, is frame 31 000, not a minute after a clamped entry.
    try std.testing.expectEqual(@as(?u64, 31_000), minute.next(1_000, 16, 43_230_000 - 1_000));

    const frames: TimelineSchedule = .{ .animation = .{} };
    try std.testing.expectEqual(@as(u64, 700), frames.entry(700, 0));
    try std.testing.expectEqual(@as(?u64, 716), frames.next(700, 16, 0));
    const slow: TimelineSchedule = .{ .animation = .{ .minimum_interval_ms = 100 } };
    try std.testing.expectEqual(@as(?u64, 800), slow.next(700, 16, 0));
    const paused: TimelineSchedule = .{ .animation = .{ .paused = true } };
    try std.testing.expectEqual(@as(?u64, null), paused.next(700, 16, 0));

    const times = [_]u64{ 100, 400, 900 };
    const explicit: TimelineSchedule = .{ .explicit = &times };
    try std.testing.expectEqual(@as(u64, 50), explicit.entry(50, 0));
    try std.testing.expectEqual(@as(u64, 400), explicit.entry(500, 0));
    try std.testing.expectEqual(@as(?u64, 900), explicit.next(500, 16, 0));
    try std.testing.expectEqual(@as(?u64, null), explicit.next(900, 16, 0));
}
