//! The direction a layout stack runs in.

const std = @import("std");
const log = std.log.scoped(.ziggui_direction);
const renderer = @import("../module.zig");

/// The direction a stack lays its children out in.
pub const Direction = enum {
    const Self = @This();

    /// Side by side (HStack).
    horizontal,
    /// Top to bottom (VStack).
    vertical,
    /// Overlaid (ZStack).
    depth,
    /// Side by side, wrapping into rows as wide as offered (FlowStack).
    flow,
    /// Rows top to bottom whose cells share columns (Grid): the cells of
    /// each `gridRow` child line up in columns as wide as their widest cell,
    /// and any other child is a row of its own across every column.
    grid,
    /// A grid's row (GridRow): its children are cells in the grid's columns;
    /// outside a grid, side by side as `horizontal`.
    gridRow,

    /// The axis a stack running this way lays its children along.
    ///
    /// - `self`: the direction.
    /// - Returns: across for `horizontal` and `gridRow`, down for `vertical`
    ///   and `grid`; null for `depth` and `flow`, which run along neither.
    pub fn mainAxis(self: *const Self) ?renderer.Axis {
        return switch (self.*) {
            .horizontal, .gridRow => .horizontal,
            .vertical, .grid => .vertical,
            .depth, .flow => null,
        };
    }
};

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    // Nothing here does I/O to trace.
    _ = log;
}

test "a grid runs down and its rows across; a depth or flow stack along neither" {
    try std.testing.expectEqual(@as(?renderer.Axis, .vertical), Direction.grid.mainAxis());
    try std.testing.expectEqual(@as(?renderer.Axis, .horizontal), Direction.gridRow.mainAxis());
    try std.testing.expectEqual(@as(?renderer.Axis, .horizontal), Direction.horizontal.mainAxis());
    try std.testing.expectEqual(@as(?renderer.Axis, null), Direction.flow.mainAxis());
}
