//! What a `TimeGrid` draws, through its host's builders.

const std = @import("std");
const log = std.log.scoped(.ziggui_time_grid_options);
const mod = @import("module.zig");
const views = @import("views");

/// What a `TimeGrid` draws: its rows' items and the views for them, each
/// built by the host over `T` (only the rows and items in view are asked
/// for), the ruler's labels, the moment the now-line marks, and what a tap
/// on an item calls.
///
/// - `T`: the builders' context type.
/// - Returns: the options type.
pub fn TimeGridOptions(comptime T: type) type {
    return struct {
        const Self = @This();

        /// A row's items, in time order, not overlapping.
        items: *const fn (*const T, usize) []const mod.TimeGridSpan,
        /// A row's leading cell (a channel's name), framed to the column.
        label: *const fn (*const T, usize) views.View,
        /// An item's view: row, the item's index in it, whether the cursor
        /// is on it; framed to the item's span and the row's height.
        block: *const fn (*const T, usize, usize, bool) views.View,
        /// A row with no items in view, drawn across the viewport (whether
        /// the cursor is on the row); null leaves it blank.
        empty: ?*const fn (*const T, usize, bool) views.View = null,
        /// The ruler's label for a tick's moment (the host's clock: "9pm").
        tick: *const fn (*const T, i64) []const u8,
        /// The ruler's leading cell, above the column; null leaves it blank.
        corner: ?views.View = null,
        /// The moment the now-line marks; null draws none.
        now: ?i64 = null,
        /// Called after a tap moved the cursor onto an item.
        on_select: ?views.Callback = null,
        /// Called on an item's double-click (after `on_select`).
        on_activate: ?views.Callback = null,
    };
}

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    // Nothing here does I/O to trace.
    _ = log;
    _ = mod;
}
