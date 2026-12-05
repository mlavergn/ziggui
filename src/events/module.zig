//! Events barrel: how anything, on any thread, asks the event loop to run.
//!
//! Pure Zig over `std` alone, below every other module: `views`, `sdl`,
//! the terminal and apps post through it, and the SDL runtime's loop takes
//! what was posted. The loop itself, and what wakes it, stay in `sdl`.

const std = @import("std");
const log = std.log.scoped(.ziggui_events_module);

/// Who asked the event loop to run: one bit each in `LoopSignal`'s word.
pub const LoopSignalSource = @import("loop_signal_source.zig").LoopSignalSource;
/// The sources `LoopSignal.take` hands the loop: who signalled since it last looked.
pub const LoopSignalSources = @import("loop_signal_sources.zig").LoopSignalSources;
/// The event loop's signal: `post` from any thread, `take` on the main thread.
pub const LoopSignal = @import("loop_signal.zig").LoopSignal;

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    _ = @import("loop_signal_source.zig");
    _ = @import("loop_signal_sources.zig");
    _ = @import("loop_signal.zig");
    // Nothing here does I/O to trace.
    _ = log;
}
