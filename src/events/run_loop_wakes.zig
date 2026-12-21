//! What woke the main run loop since its last take (`RunLoop.takeWakes`).

const std = @import("std");
const log = std.log.scoped(.ziggui_run_loop_wakes);

/// What woke the main run loop since its last take: a change the window
/// shows (`RunLoop.wake`), so the pass draws, and work for the UI thread
/// (`RunLoop.wakeForWork`), so the pass drains and draws only when the drain
/// ran something.
pub const RunLoopWakes = struct {
    const Self = @This();

    /// Something the window shows changed.
    changed: bool = false,
    /// Work waits for the UI thread.
    work: bool = false,
};

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    // Nothing here does I/O to trace.
    _ = log;
}
