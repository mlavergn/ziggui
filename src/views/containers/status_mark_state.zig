//! Where the thing a `StatusMark` stands for is: idle, busy, waiting, starting or stopped.

const std = @import("std");
const log = std.log.scoped(.ziggui_status_mark_state);

/// Where the thing a `StatusMark` stands for is.
pub const StatusMarkState = enum {
    const Self = @This();

    /// Up and waiting for work.
    idle,

    /// Working.
    busy,

    /// Blocked on a person (a question, a permission).
    waiting,

    /// Not up yet.
    starting,

    /// Ended, or never started.
    stopped,
};

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    // Nothing here does I/O to trace.
    _ = log;
}
