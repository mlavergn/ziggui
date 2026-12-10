//! The time grid component: a television guide's grid, a row per channel and
//! its items along a timeline, assembled from a leading column, a time ruler,
//! the rows and a now-line, with the app-owned state that scrolls and steers
//! it.

const std = @import("std");
const log = std.log.scoped(.ziggui_timegrid_module);

/// A television guide's grid: a row per channel, items along a timeline, only what is in view built.
pub const TimeGrid = @import("time_grid.zig").TimeGrid;
/// What a `TimeGrid` draws, through its host's builders.
pub const TimeGridOptions = @import("time_grid_options.zig").TimeGridOptions;
/// A `TimeGrid`'s scroll, timeline, measures and cursor; app-owned.
pub const TimeGridState = @import("time_grid_state.zig").TimeGridState;
/// How large a `TimeGrid` draws (`scaled` for a larger screen).
pub const TimeGridMetrics = @import("time_grid_metrics.zig").TimeGridMetrics;
/// A span of time: an item of a `TimeGrid` row.
pub const TimeGridSpan = @import("time_grid_span.zig").TimeGridSpan;

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    // Nothing here does I/O to trace.
    _ = log;
    _ = @import("time_grid.zig");
    _ = @import("time_grid_options.zig");
    _ = @import("time_grid_state.zig");
    _ = @import("time_grid_metrics.zig");
    _ = @import("time_grid_span.zig");
}
