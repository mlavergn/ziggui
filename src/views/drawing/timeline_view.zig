//! A view that redraws on a schedule: SwiftUI's `TimelineView`.

// View constructors are PascalCase functions, as in SwiftUI.
// zlint-disable case-convention

const std = @import("std");
const log = std.log.scoped(.ziggui_timeline_view);
const mod = @import("module.zig");
const views = @import("../module.zig");
const renderer = @import("renderer");

/// A view whose content redraws on `schedule`, after SwiftUI's
/// `TimelineView`: as it builds, it asks the frame clock for the frame of
/// the schedule's next entry, and builds `content` with the entry this frame
/// falls in. It redraws only while drawn: a view no longer built asks for
/// nothing. For a display that changes with no event (a progress count read
/// from a worker, elapsed seconds, a clock); the content reads its time from
/// the context, never from `FrameClock`.
///
/// - `schedule`: when it redraws.
/// - `T`: the content's context type.
/// - `context`: what `content` gets back; `content` runs at once, as the view builds.
/// - `content`: builds the content for an entry.
/// - Returns: the content.
pub fn TimelineView(schedule: mod.TimelineSchedule, comptime T: type, context: *T, comptime content: fn (*T, mod.TimelineContext) views.View) views.View {
    const clock = views.FrameClock.shared();
    const now_ms = clock.time();
    const wall_offset_ms = clock.wallClockOffset();
    if (schedule.next(now_ms, clock.frameInterval(), wall_offset_ms)) |next_ms| clock.requestFrameAt(next_ms);
    return content(context, .{ .time_ms = schedule.entry(now_ms, wall_offset_ms) });
}

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    // Nothing here does I/O to trace.
    _ = log;
}

/// What a test's timeline content saw.
const Seen = struct {
    const Self = @This();

    /// The entry the content was built for.
    time_ms: u64 = 0,
    /// How many times it was built.
    builds: usize = 0,

    /// Records the entry, and draws nothing.
    ///
    /// - `self`: the record.
    /// - `timeline`: the entry.
    /// - Returns: an empty view.
    fn content(self: *Self, timeline: mod.TimelineContext) views.View {
        self.time_ms = timeline.time_ms;
        self.builds += 1;
        return views.Empty();
    }
};

test "timeline view: builds its content for the entry the frame falls in, and asks for the next" {
    const window = try views.TestWindow.create(std.testing.allocator);
    defer window.destroy();
    const clock = views.FrameClock.shared();
    _ = clock.frameDueIn(std.math.maxInt(u64));
    clock.setTime(1300);
    defer clock.setTime(0);
    var seen: Seen = .{};
    window.begin(renderer.MacosTheme.light);
    _ = TimelineView(.{ .periodic = .{ .by_ms = 250 } }, Seen, &seen, Seen.content);
    window.end();
    try std.testing.expectEqual(@as(u64, 1250), seen.time_ms);
    try std.testing.expectEqual(@as(usize, 1), seen.builds);
    try std.testing.expectEqual(@as(?u64, 200), clock.frameDueIn(1300));
}

test "timeline view: a paused animation draws and asks for nothing" {
    const window = try views.TestWindow.create(std.testing.allocator);
    defer window.destroy();
    const clock = views.FrameClock.shared();
    _ = clock.frameDueIn(std.math.maxInt(u64));
    clock.setTime(700);
    defer clock.setTime(0);
    var seen: Seen = .{};
    window.begin(renderer.MacosTheme.light);
    _ = TimelineView(.{ .animation = .{ .paused = true } }, Seen, &seen, Seen.content);
    window.end();
    try std.testing.expectEqual(@as(u64, 700), seen.time_ms);
    try std.testing.expectEqual(@as(?u64, null), clock.frameDueIn(700));
}
