//! How `AppPoller` polls an app: how often, how long, and whether once more.

const std = @import("std");
const log = std.log.scoped(.ziggui_app_poller_options);

/// How `AppPoller` polls an app: how often, how long, and whether once more.
pub const AppPollerOptions = struct {
    const Self = @This();

    /// How many polls, the first included, before `error.Timeout`.
    max_polls: usize = 5000,
    /// The wait between polls.
    interval: std.Io.Duration = std.Io.Duration.fromMilliseconds(1),
    /// Poll once more after the condition holds, for an app whose busy check
    /// clears before its last result is applied.
    final_poll: bool = false,
};

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    // Nothing here does I/O to trace.
    _ = log;
}

test "app poller options: five seconds of millisecond polls, no final poll" {
    const options = AppPollerOptions{};
    try std.testing.expectEqual(@as(usize, 5000), options.max_polls);
    try std.testing.expectEqual(std.Io.Duration.fromMilliseconds(1).nanoseconds, options.interval.nanoseconds);
    try std.testing.expect(!options.final_poll);
}
