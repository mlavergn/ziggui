//! The platform's power assertions, as function pointers: the SDL runtime
//! installs its own as its loop starts, so `PowerAssertions` stays free of
//! platform code and holds nothing headless and in tests.

const std = @import("std");
const log = std.log.scoped(.ziggui_power_assertion_backend);
const mod = @import("module.zig");

/// One platform's power assertions. Every pointer runs on the UI thread.
pub const PowerAssertionBackend = struct {
    const Self = @This();

    /// Keeps away what the settings do not allow and lets go of the rest:
    /// an assertion the platform refuses is logged and not held.
    ///
    /// - `settings`: what to allow, as `PowerSettings.effective` gives it.
    apply: *const fn (settings: mod.PowerSettings) void,
};

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    // Nothing here does I/O to trace.
    _ = log;
}
