//! Events barrel: the main run loop, which anything on any thread wakes.
//!
//! Pure Zig over `std` alone, below every other module: `views`, `task`,
//! `observable`, `sdl` and apps wake it, and the SDL runtime's loop takes
//! what woke it. The loop's driver, and what wakes it from its wait, stay in
//! `sdl`.

const std = @import("std");
const log = std.log.scoped(.ziggui_events_module);

/// Who woke the run loop: one bit each in `RunLoop`'s word (Core Foundation's run-loop sources).
pub const RunLoopSource = @import("run_loop_source.zig").RunLoopSource;
/// The sources `RunLoop.take` hands the loop: who woke it since it last looked.
pub const RunLoopSources = @import("run_loop_sources.zig").RunLoopSources;
/// A short lock that spins, for state held only to copy or swap (`TaskQueue`, `Observable`).
pub const SpinLock = @import("spin_lock.zig").SpinLock;
/// The main run loop (`RunLoop.main`): `wake(source)` from any thread, `take` on the UI thread.
pub const RunLoop = @import("run_loop.zig").RunLoop;

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    _ = @import("run_loop_source.zig");
    _ = @import("run_loop_sources.zig");
    _ = @import("run_loop.zig");
    _ = @import("spin_lock.zig");
    // Nothing here does I/O to trace.
    _ = log;
}
