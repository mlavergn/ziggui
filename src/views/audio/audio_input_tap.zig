//! Where a microphone's samples go as the audio thread hears them.

const std = @import("std");
const log = std.log.scoped(.ziggui_audio_input_tap);

/// What an `AudioInput` hands its samples to as they arrive, after
/// AVAudioNode's tap: called on the platform's audio thread, never the UI
/// thread, in order, one block at a time, until the feed stops. It must be
/// quick and thread-safe: no allocation that can block for long, no UI
/// state, no `App.postEvent` (the poster takes SDL's queue lock); copy the
/// samples into a buffer of its own or a socket's and return.
pub const AudioInputTap = struct {
    const Self = @This();

    /// What `function` is called with: the app's state, at a stable address
    /// while the feed runs.
    context: *anyopaque,
    /// Takes one block of samples.
    ///
    /// - `context`: `context`.
    /// - `samples`: mono 16-bit samples at the feed's rate, borrowed for the call.
    function: *const fn (context: *anyopaque, samples: []const i16) void,

    /// Hands the tap one block of samples.
    ///
    /// - `self`: the tap.
    /// - `samples`: what the microphone heard.
    pub fn call(self: *const Self, samples: []const i16) void {
        self.function(self.context, samples);
    }

    /// Whether two taps call the same function with the same context.
    ///
    /// - `self`: one tap.
    /// - `other`: the other.
    /// - Returns: true when they are the same tap.
    pub fn sameAs(self: *const Self, other: Self) bool {
        return self.context == other.context and self.function == other.function;
    }
};

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    // Nothing here does I/O to trace.
    _ = log;
}

test "a tap hands its function the samples, with its context" {
    const Counter = struct {
        const Self = @This();

        /// Samples seen.
        seen: usize = 0,

        /// Counts a block.
        ///
        /// - `context`: the counter.
        /// - `samples`: the block.
        fn heard(context: *anyopaque, samples: []const i16) void {
            const counter: *Self = @ptrCast(@alignCast(context));
            counter.seen += samples.len;
        }
    };
    var counter = Counter{};
    const tap = AudioInputTap{ .context = &counter, .function = Counter.heard };
    tap.call(&.{ 1, 2, 3 });
    try std.testing.expectEqual(@as(usize, 3), counter.seen);
    try std.testing.expect(tap.sameAs(.{ .context = &counter, .function = Counter.heard }));
}
