//! How a `Player` trades buffering for latency on a live stream.

const std = @import("std");
const log = std.log.scoped(.ziggui_player_live_options);

/// How a `Player` plays a live stream, where latency matters more than
/// riding out a slow network (`Player.setLiveOptions`): a camera's feed, a
/// loopback HLS relay. Its defaults (`.{}`) are tuned for latency, unlike
/// the platform's own (AVFoundation waits to minimize stalling), which
/// `setLiveOptions(null)` puts back. A platform without these knobs plays
/// as it would.
pub const PlayerLiveOptions = struct {
    const Self = @This();

    /// Wait to buffer enough to play through before playing
    /// (`AVPlayer.automaticallyWaitsToMinimizeStalling`); false plays as soon
    /// as it can, stalling rather than falling further behind.
    waits_to_minimize_stalling: bool = false,
    /// How far ahead to buffer, in seconds
    /// (`AVPlayerItem.preferredForwardBufferDuration`); 0 leaves it to the platform.
    forward_buffer_seconds: f64 = 1,

    /// The forward buffer as a platform takes it: 0 (the platform's own) for
    /// one not a finite number above 0.
    ///
    /// - `self`: the options.
    /// - Returns: the seconds.
    pub fn forwardBufferSeconds(self: *const Self) f64 {
        return if (self.forward_buffer_seconds > 0 and std.math.isFinite(self.forward_buffer_seconds)) self.forward_buffer_seconds else 0;
    }
};

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    // Nothing here does I/O to trace.
    _ = log;
}

test "live options' forward buffer is kept finite and above 0" {
    try std.testing.expectEqual(@as(f64, 1), (PlayerLiveOptions{}).forwardBufferSeconds());
    try std.testing.expectEqual(@as(f64, 0), (PlayerLiveOptions{ .forward_buffer_seconds = -2 }).forwardBufferSeconds());
    try std.testing.expectEqual(@as(f64, 0), (PlayerLiveOptions{ .forward_buffer_seconds = std.math.nan(f64) }).forwardBufferSeconds());
    try std.testing.expectEqual(@as(f64, 0), (PlayerLiveOptions{ .forward_buffer_seconds = std.math.inf(f64) }).forwardBufferSeconds());
}
