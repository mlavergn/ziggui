//! What an app asks of the running loop and its clock: the frame's time, a
//! frame at a time, a wake from any thread, whether it runs. `ziggui.App` in the core build,
//! and forwarded by the SDL `App`, so app code reads `ziggui.App.timestamp()` in
//! both builds and never reaches `FrameClock` or `RunLoop` itself.

const std = @import("std");
const log = std.log.scoped(.ziggui_app_runtime);
const events = @import("events");
const views = @import("views");

/// What an app asks of the running loop and its clock, as static calls:
/// `timestamp`, `setWindowsNeedUpdate`, `setFrameRateLimit`, `postEvent`, `waker`, `isRunning`,
/// `accessibilityReduceMotion`, `reduceMotionPublisher`, and for tests `setTimestamp`, `frameDueIn`, `nextEvent` and
/// `setAccessibilityReduceMotion`. The core build exports it as `ziggui.App`; the SDL `App` forwards
/// each call, so the same app code compiles in both.
pub const AppRuntime = struct {
    const Self = @This();

    /// Whether the person asked the system to reduce motion, as last read
    /// (`accessibilityReduceMotion`), and each change of it
    /// (`reduceMotionPublisher`).
    var reduce_motion = events.CurrentValueSubject(bool).init(false);

    /// The frame's time in milliseconds, as the pass began (0 headless until
    /// a test sets it): what an app stamps and compares against. After
    /// `NSEvent.timestamp`, as NSApp's `currentEvent` gives it.
    ///
    /// - Returns: the time.
    pub fn timestamp() u64 {
        return views.FrameClock.shared().time();
    }

    /// Sets the frame's time, and the timers' clock with it: a test moving
    /// time on (the loop sets it itself as each pass begins).
    ///
    /// - `milliseconds`: the time.
    pub fn setTimestamp(milliseconds: u64) void {
        views.FrameClock.shared().setTime(milliseconds);
    }

    /// Asks for a frame at a time, however far ahead: the loop sleeps no
    /// longer. A display that changes with time alone is a `TimelineView`,
    /// and work due later a `Task.main` with `.after_ms`. NSApplication's
    /// `setWindowsNeedUpdate`, with a time.
    ///
    /// - `milliseconds`: when, on the frame's clock (`timestamp`).
    pub fn setWindowsNeedUpdate(milliseconds: u64) void {
        views.FrameClock.shared().requestFrameAt(milliseconds);
    }

    /// How long until the frame asked for (`setWindowsNeedUpdate`), clearing one
    /// that is due: for a test that checks a frame was asked for, or none
    /// (`frameDueIn(maxInt)` clears any).
    ///
    /// - `now_ms`: the time now, on the frame's clock.
    /// - Returns: the wait in milliseconds (0 when due), or null for none.
    pub fn frameDueIn(now_ms: u64) ?u64 {
        return views.FrameClock.shared().frameDueIn(now_ms);
    }

    /// Caps how many frames a second the loop draws, however often it is
    /// woken; 0 for no cap.
    ///
    /// - `frames_per_second`: the cap.
    pub fn setFrameRateLimit(frames_per_second: u32) void {
        views.FrameClock.shared().setFrameRateLimit(frames_per_second);
    }

    /// The cap `setFrameRateLimit` set; 0 for none.
    ///
    /// - Returns: frames a second.
    pub fn frameRateLimit() u32 {
        return views.FrameClock.shared().frame_rate_limit;
    }

    /// Wakes the loop from any thread: something the app keeps changed and
    /// the next pass should read it. Headless it is only recorded.
    /// NSApplication's `postEvent`, its way to wake its loop from another
    /// thread.
    pub fn postEvent() void {
        events.RunLoop.main.wake();
    }

    /// A library's change hook that wakes the loop, for state a library
    /// keeps on its own threads: any struct with a `context` (`?*anyopaque`)
    /// and a `function` taking it.
    ///
    /// - `Hook`: the library's hook type.
    /// - Returns: the hook, its function waking the loop.
    pub fn waker(comptime Hook: type) Hook {
        return events.RunLoop.waker(Hook);
    }

    /// Takes the loop's wakes since the last take, leaving none: for a test
    /// that checks something woke it, or that nothing did (after
    /// NSApplication's `nextEvent`).
    ///
    /// - Returns: whether anything woke it.
    pub fn nextEvent() bool {
        return events.RunLoop.main.take();
    }

    /// Whether the person asked the system to reduce motion (SwiftUI's
    /// `accessibilityReduceMotion`): an app shortens or drops an animation
    /// that moves things (a slide, a zoom, a spin) while it is true. Cheap
    /// enough to read every frame, from any thread: the SDL runtime reads the
    /// system's setting as the loop starts and keeps it current as it
    /// changes, waking the loop so views build again; the core build answers
    /// false unless a test sets it (`setAccessibilityReduceMotion`).
    ///
    /// - Returns: true while motion should be reduced.
    pub fn accessibilityReduceMotion() bool {
        return reduce_motion.value();
    }

    /// The system's Reduce Motion setting, then each change of it, sent on
    /// the thread that read the change (`.onReceive` brings it to the UI
    /// thread).
    ///
    /// - Returns: the stream; `error.RuntimeClosed` with no runtime
    ///   (`ziggui.Rx`); `error.OutOfMemory`.
    pub fn reduceMotionPublisher() error{ RuntimeClosed, OutOfMemory }!events.CurrentValueSubject(bool).Publisher {
        return reduce_motion.publisher();
    }

    /// Sets what `accessibilityReduceMotion` answers: the SDL runtime as the
    /// system's setting is read or changes, or a test. A change is sent
    /// (`reduceMotionPublisher`) and wakes the loop (`.accessibility`), so
    /// the next pass builds with it.
    ///
    /// - `reduce`: true when motion should be reduced.
    pub fn setAccessibilityReduceMotion(reduce: bool) void {
        if (reduce_motion.value() == reduce) return;
        reduce_motion.send(reduce);
        events.RunLoop.main.wake();
    }

    /// Whether the loop runs (AppKit's `isRunning`): never in the core
    /// build, which has no loop; the SDL `App` answers from its own.
    ///
    /// - Returns: false.
    pub fn isRunning() bool {
        return false;
    }
};

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    // Nothing here does I/O to trace.
    _ = log;
}

test "app runtime: a wake is taken, and the clock is the frame's" {
    _ = AppRuntime.nextEvent();
    AppRuntime.postEvent();
    try std.testing.expect(AppRuntime.nextEvent());
    try std.testing.expect(!AppRuntime.nextEvent());
    AppRuntime.setTimestamp(250);
    defer AppRuntime.setTimestamp(0);
    try std.testing.expectEqual(@as(u64, 250), AppRuntime.timestamp());
    try std.testing.expectEqual(@as(u64, 250), views.FrameClock.shared().time());
    // The core build runs no loop.
    try std.testing.expect(!AppRuntime.isRunning());
}

test "app runtime: reduce motion is off until set, and a change wakes the loop" {
    try std.testing.expect(!AppRuntime.accessibilityReduceMotion());
    _ = AppRuntime.nextEvent();
    AppRuntime.setAccessibilityReduceMotion(true);
    defer AppRuntime.setAccessibilityReduceMotion(false);
    try std.testing.expect(AppRuntime.accessibilityReduceMotion());
    try std.testing.expect(AppRuntime.nextEvent());
    // Set again to what it is, nothing wakes.
    AppRuntime.setAccessibilityReduceMotion(true);
    try std.testing.expect(!AppRuntime.nextEvent());
}
