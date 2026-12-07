//! Who asked the event loop to run: one bit each in `RunLoop`'s word.

const std = @import("std");
const log = std.log.scoped(.ziggui_run_loop_source);

/// Who asked the event loop to run (`RunLoop.wake`), so the loop and
/// `ZIGGUI_FRAME_LOG` can say why it woke. Apps post `.app`.
pub const RunLoopSource = enum(u5) {
    const Self = @This();

    /// The app: work it started finished (`RunLoop.main.wake(.app)`).
    app,
    /// A media player: loaded, failed, started, paused or ended.
    player,
    /// The sound settings: an output or input device came or went, or the
    /// default output changed (Core Audio's listener on macOS), so a list of
    /// outputs is read again. Not playback, which is `.player`'s.
    sound,
    /// A notification: clicked, or the permission to show them changed.
    notification,
    /// Touch ID (`AuthenticationContext`): the prompt answered.
    authentication,
    /// The tray or status item: an entry chosen, the icon clicked, Quit.
    tray,
    /// A web page: a download's progress, a request for a new window.
    web,
    /// A window opened or closed at run time, another launch asking this
    /// one to come forward, documents macOS handed the app to open, or a
    /// quit signal (`SignalPipe`).
    window,
    /// The system's accessibility settings: Reduce Motion turned on or off
    /// (`App.accessibilityReduceMotion`).
    accessibility,

    /// The source's bit in `RunLoop`'s word.
    ///
    /// - `self`: the source.
    /// - Returns: the bit.
    pub fn bit(self: *const Self) u32 {
        return @as(u32, 1) << @backingInt(self.*);
    }
};

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    std.testing.refAllDecls(RunLoopSource);
    // Nothing here does I/O to trace.
    _ = log;
}

test "run loop sources: each has a bit of its own" {
    var seen: u32 = 0;
    for (std.enums.values(RunLoopSource)) |source| {
        try std.testing.expectEqual(@as(u32, 0), seen & source.bit());
        seen |= source.bit();
    }
}
