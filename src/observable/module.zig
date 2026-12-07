//! Observable barrel: a value the UI reads that any thread may set, a change
//! waking the event loop.
//!
//! Over `std` and `events` alone, a sibling of `task`: `src/module.zig`
//! re-exports it as `ziggui.Observable`.

const std = @import("std");
const log = std.log.scoped(.ziggui_observable_module);

/// A value the UI reads that any thread may set, the latest one kept, a change waking the loop.
pub const Observable = @import("observable.zig").Observable;

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    _ = @import("observable.zig");
    // Nothing here does I/O to trace.
    _ = log;
}
