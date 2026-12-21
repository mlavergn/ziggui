//! The app's millisecond clock, for views that time something (scrollbar
//! fades, hover delays).

const std = @import("std");
const log = std.log.scoped(.ziggui_frame_clock);
const task = @import("task");

/// The millisecond clock the app sets once per frame, and how long the overlay
/// scrollbars stay up after a scroll: they appear on scroll, hold for
/// `scrollbar_hold_ms`, then fade over `scrollbar_fade_ms` and disappear.
pub const FrameClock = struct {
    const Self = @This();

    /// How long a scrollbar holds before fading.
    pub const scrollbar_hold_ms: u64 = 1600;

    /// How long it takes to fade.
    pub const scrollbar_fade_ms: u64 = 400;

    /// The whole time a scrollbar shows after a scroll.
    pub const scrollbar_visible_ms: u64 = scrollbar_hold_ms + scrollbar_fade_ms;

    /// The current frame's time in milliseconds on SDL's monotonic clock (ticks
    /// since SDL started, not the wall clock: `wall_offset_ms` converts),
    /// set as it begins (`beginFrame`) or by `setTime`. 0 in headless/tests,
    /// which keeps scrollbars hidden there.
    time_ms: u64 = 0,

    /// Time (ms) until which at least one scrollbar is still visible or fading.
    scrollbar_until_ms: u64 = 0,

    /// The earliest time (ms) a view asked for a frame at (a hover hint's delay), or 0 for none.
    frame_at_ms: u64 = 0,

    /// The display's refresh interval (ms): what a view animating every
    /// frame asks to wait (`frameInterval`). The SDL runtime sets it from the
    /// window's display (8 at 120 Hz); 16 headless and in tests.
    frame_interval_ms: u64 = 16,

    /// The most frames a second the app asks for (`setFrameRateLimit`), 0 for
    /// as many as the display shows.
    frame_rate_limit: u32 = 0,

    /// The wall clock (milliseconds since 1970) less the frame clock, as the
    /// runtime last read them (`setWallClockOffset`); 0 headless and in
    /// tests, so a minute there is the frame clock's.
    wall_offset_ms: i64 = 0,

    /// The process's clock.
    var shared_clock: Self = .{};

    /// The process's frame clock.
    ///
    /// - Returns: the shared clock.
    pub fn shared() *Self {
        return &shared_clock;
    }

    /// Sets the clock, leaving frame requests be: each window's draw sets it
    /// (the loop began the frame once, `beginFrame`), and tests set it.
    ///
    /// - `self`: the clock.
    /// - `milliseconds`: the frame's time.
    pub fn setTime(self: *Self, milliseconds: u64) void {
        self.time_ms = milliseconds;
        // Timers queued for the UI thread are due by the same clock.
        task.Task.setTime(milliseconds);
    }

    /// Starts a frame at `milliseconds`: sets the clock, and clears a frame
    /// request this frame satisfies, one due by then or within half a
    /// display refresh (a wait wakes a millisecond early; a press or a move
    /// may bring the frame sooner). A request met early moves the frame's
    /// time up to it, so the views that asked draw the moment they asked for
    /// (a `TimelineView`'s next entry, a `Spinner`'s next turn) rather than
    /// the one before and a second frame a moment later; the clock never
    /// goes back. Its views ask again as they're built; left standing, a
    /// request already met would bring a second frame at once, doubling an
    /// animating view's pace.
    ///
    /// - `self`: the clock.
    /// - `milliseconds`: the frame's time.
    /// - Returns: whether it met a frame a view asked for.
    pub fn beginFrame(self: *Self, milliseconds: u64) bool {
        var frame_ms = @max(milliseconds, self.time_ms);
        var met = false;
        if (self.frame_at_ms != 0 and self.frame_at_ms <= milliseconds + self.frame_interval_ms / 2) {
            frame_ms = @max(frame_ms, self.frame_at_ms);
            self.frame_at_ms = 0;
            met = true;
        }
        self.time_ms = frame_ms;
        // Timers queued for the UI thread are due by the same clock.
        task.Task.setTime(frame_ms);
        return met;
    }

    /// Sets the display's refresh interval, for views animating every frame.
    ///
    /// - `self`: the clock.
    /// - `milliseconds`: the interval, at least 1.
    pub fn setFrameInterval(self: *Self, milliseconds: u64) void {
        self.frame_interval_ms = @max(milliseconds, 1);
    }

    /// The display's refresh interval: how long a view animating every frame
    /// (an animating `SceneView`) waits for its next.
    ///
    /// - `self`: the clock.
    /// - Returns: the interval, in milliseconds.
    pub fn frameInterval(self: *const Self) u64 {
        if (self.frame_rate_limit == 0) return self.frame_interval_ms;
        return @max(self.frame_interval_ms, 1000 / @as(u64, self.frame_rate_limit));
    }

    /// The soonest the next frame may start under the frame-rate cap
    /// (`setFrameRateLimit`): a frame an event brings (a move, a key) waits
    /// for it too, the event handled at once.
    ///
    /// - `self`: the clock.
    /// - Returns: the time, on the clock `beginFrame` sets, or null with no cap.
    pub fn earliestFrame(self: *const Self) ?u64 {
        if (self.frame_rate_limit == 0) return null;
        return self.time_ms + 1000 / @as(u64, self.frame_rate_limit);
    }

    /// Caps how many frames a second a view animating every frame asks for,
    /// below the display's refresh (to save power and heat), and how soon an
    /// event's frame follows the last (`earliestFrame`).
    ///
    /// - `self`: the clock.
    /// - `frames_per_second`: the most a second; 0 for as many as the display shows.
    pub fn setFrameRateLimit(self: *Self, frames_per_second: u32) void {
        self.frame_rate_limit = frames_per_second;
    }

    /// Records how far the wall clock is from the frame clock: the runtime
    /// reads both each pass, for what turns on wall-clock time
    /// (`TimelineSchedule.everyMinute`).
    ///
    /// - `self`: the clock.
    /// - `offset_ms`: the wall clock less the frame clock, in milliseconds.
    pub fn setWallClockOffset(self: *Self, offset_ms: i64) void {
        self.wall_offset_ms = offset_ms;
    }

    /// The wall clock less the frame clock, in milliseconds (`setWallClockOffset`).
    ///
    /// - `self`: the clock.
    /// - Returns: the offset; 0 headless.
    pub fn wallClockOffset(self: *const Self) i64 {
        return self.wall_offset_ms;
    }

    /// The millisecond clock as the frame began (`beginFrame`, `setTime`), for views
    /// that time something themselves (a hover delay), as the scrollbars time
    /// their fade.
    ///
    /// - `self`: the clock.
    /// - Returns: the clock; 0 headless and in tests until one sets it.
    pub fn time(self: *const Self) u64 {
        return self.time_ms;
    }

    /// Asks the loop for a frame at `milliseconds`, though no event comes: a
    /// hover hint shows once the pointer has rested, and a resting pointer
    /// sends nothing. The earliest request wins; `frameDueIn` reads it.
    ///
    /// - `self`: the clock.
    /// - `milliseconds`: when, on the clock `beginFrame` and `setTime` set.
    pub fn requestFrameAt(self: *Self, milliseconds: u64) void {
        if (self.frame_at_ms == 0 or milliseconds < self.frame_at_ms) self.frame_at_ms = milliseconds;
    }

    /// How long the loop may wait before the frame a view asked for, clearing a request that is due.
    ///
    /// - `self`: the clock.
    /// - `now_ms`: the app's clock now.
    /// - Returns: the wait in ms (0 when it is due now), or null when none was asked for.
    pub fn frameDueIn(self: *Self, now_ms: u64) ?u64 {
        const due = self.frameWaitAt(now_ms) orelse return null;
        if (due == 0) self.frame_at_ms = 0;
        return due;
    }

    /// How long until the frame asked for, leaving the request standing: what
    /// the loop's wait reads, so the pass that follows still meets it
    /// (`beginFrame`) and draws.
    ///
    /// - `self`: the clock.
    /// - `now_ms`: the time now, on the frame's clock.
    /// - Returns: the wait in milliseconds (0 when due), or null for none.
    pub fn frameWaitAt(self: *const Self, now_ms: u64) ?u64 {
        if (self.frame_at_ms == 0) return null;
        if (now_ms >= self.frame_at_ms) return 0;
        return self.frame_at_ms - now_ms;
    }

    /// Keeps the loop awake until a just-scrolled scrollbar has faded.
    ///
    /// - `self`: the clock.
    pub fn keepScrollbarsVisible(self: *Self) void {
        self.scrollbar_until_ms = self.time_ms + scrollbar_visible_ms;
    }

    /// True while a recently-scrolled viewport's overlay scrollbar is still on
    /// screen (or fading). The app's loop wakes at ~60fps while this holds so the
    /// bar fades out instead of freezing on screen.
    ///
    /// - `self`: the clock.
    /// - `now_ms`: the app's clock now.
    /// - Returns: whether a scrollbar still shows.
    pub fn scrollbarsAnimating(self: *const Self, now_ms: u64) bool {
        return now_ms < self.scrollbar_until_ms;
    }
};

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    // Nothing here does I/O to trace.
    _ = log;
}

test "frame clock: a requested frame is due at its time, the earliest first, then cleared" {
    var clock: FrameClock = .{};
    try std.testing.expect(clock.frameDueIn(100) == null);
    clock.requestFrameAt(700);
    clock.requestFrameAt(900);
    try std.testing.expectEqual(@as(?u64, 600), clock.frameDueIn(100));
    try std.testing.expectEqual(@as(?u64, 0), clock.frameDueIn(700));
    try std.testing.expect(clock.frameDueIn(800) == null);
}

test "view: frameTime reads back what setFrameTime set" {
    const clock = FrameClock.shared();
    const saved = clock.time();
    defer clock.setTime(saved);
    clock.setTime(1234);
    try std.testing.expectEqual(@as(u64, 1234), clock.time());
}

test "view: frame clock's interval follows what the display sets, never below a millisecond" {
    var clock = FrameClock{};
    try std.testing.expectEqual(@as(u64, 16), clock.frameInterval());
    clock.setFrameInterval(8);
    try std.testing.expectEqual(@as(u64, 8), clock.frameInterval());
    clock.setFrameInterval(0);
    try std.testing.expectEqual(@as(u64, 1), clock.frameInterval());
    // A cap only ever lengthens the wait.
    clock.setFrameInterval(8);
    clock.setFrameRateLimit(30);
    try std.testing.expectEqual(@as(u64, 33), clock.frameInterval());
    clock.setFrameRateLimit(240);
    try std.testing.expectEqual(@as(u64, 8), clock.frameInterval());
}

test "view: a frame clears the request it satisfies, so an animating view keeps its pace" {
    var clock = FrameClock{};
    clock.setFrameInterval(8);
    clock.setFrameRateLimit(30);
    _ = clock.beginFrame(1000);
    clock.requestFrameAt(clock.time() + clock.frameInterval());
    try std.testing.expectEqual(@as(?u64, 1033), clock.earliestFrame());
    // The wait woke a millisecond early: this frame meets the request, and no second frame follows at once.
    _ = clock.beginFrame(1032);
    try std.testing.expectEqual(@as(?u64, null), clock.frameDueIn(1033));
    // A request further off than half a refresh stands.
    clock.requestFrameAt(1500);
    _ = clock.beginFrame(1100);
    try std.testing.expectEqual(@as(?u64, 400), clock.frameDueIn(1100));
    clock.setFrameRateLimit(0);
    try std.testing.expectEqual(@as(?u64, null), clock.earliestFrame());
}

test "frame clock: a frame asked for after the pass begins is kept; one asked from the last pass's time is taken as met" {
    var clock: FrameClock = .{};
    _ = clock.beginFrame(1000);
    // A pass begins at 1016: asked after `beginFrame`, from this pass's time, the next frame stands.
    _ = clock.beginFrame(1016);
    clock.requestFrameAt(clock.time() + 16);
    try std.testing.expectEqual(@as(?u64, 16), clock.frameDueIn(1016));
    // Asked before `beginFrame`, from the last pass's time (1016 + 16), it is met by the pass at 1032 and cleared.
    clock.requestFrameAt(clock.time() + 16);
    _ = clock.beginFrame(1032);
    try std.testing.expectEqual(@as(?u64, null), clock.frameDueIn(1032));
}

test "frame clock: a request met early moves the frame's time up to it, and the clock never goes back" {
    var clock = FrameClock{};
    defer task.Task.setTime(0);
    clock.setFrameInterval(16);
    _ = clock.beginFrame(1000);
    clock.requestFrameAt(1016);
    // Woken 6 ms early: the frame is the one asked for, so its views draw 1016's moment.
    _ = clock.beginFrame(1010);
    try std.testing.expectEqual(@as(u64, 1016), clock.time());
    try std.testing.expectEqual(@as(?u64, null), clock.frameDueIn(1016));
    // A press a moment later: the clock stays put rather than going back.
    _ = clock.beginFrame(1012);
    try std.testing.expectEqual(@as(u64, 1016), clock.time());
    _ = clock.beginFrame(1030);
    try std.testing.expectEqual(@as(u64, 1030), clock.time());
}
