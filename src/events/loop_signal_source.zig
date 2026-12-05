//! Who asked the event loop to run: one bit each in `LoopSignal`'s word.

const std = @import("std");
const log = std.log.scoped(.ziggui_loop_signal_source);

/// Who asked the event loop to run (`LoopSignal.post`), so the loop and
/// `ZIGGUI_FRAME_LOG` can say why it woke. Apps post `.app`.
pub const LoopSignalSource = enum(u5) {
    const Self = @This();

    /// The app: work it started finished (`FrameClock.wake`, `App.wake`).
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
    /// A window opened or closed at run time, or another launch asking this
    /// one to come forward.
    window,

    /// The source's bit in `LoopSignal`'s word.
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
    std.testing.refAllDecls(LoopSignalSource);
    // Nothing here does I/O to trace.
    _ = log;
}

test "loop signal sources: each has a bit of its own" {
    var seen: u32 = 0;
    for (std.enums.values(LoopSignalSource)) |source| {
        try std.testing.expectEqual(@as(u32, 0), seen & source.bit());
        seen |= source.bit();
    }
}
