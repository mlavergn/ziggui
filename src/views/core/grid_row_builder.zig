//! Builds `GridRow` views from slices of cells.

const std = @import("std");
const log = std.log.scoped(.ziggui_grid_row_builder);
const mod = @import("module.zig");
const renderer = @import("renderer");

/// Builds `GridRow` views (SwiftUI's `GridRow`): a `Grid`'s row, its cells
/// in the grid's columns, the first cell in the first column. Outside a grid
/// it lays its cells out side by side, as an `HStack`.
pub const GridRowBuilder = struct {
    const Self = @This();

    /// A row over an already-allocated slice of cells (kept, not copied).
    ///
    /// - `cells`: its cells, in the build arena; a `ForEach` among them is spliced in.
    /// - Returns: the row.
    pub fn fromSlice(cells: []const mod.View) mod.View {
        return .{ .kind = .{ .stack = .{
            .direction = .gridRow,
            .spacing = mod.GridBuilder.default_spacing,
            .alignment = .center,
            .children = mod.StackBuilder.flattenGroups(cells),
            .scroll_key = mod.BuildScope.shared().stackScrollKey(),
        } } };
    }
};

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    // Nothing here does I/O to trace.
    _ = log;
}

test "a grid row keeps its cells" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    mod.BuildScope.shared().begin(arena.allocator());
    defer mod.BuildScope.shared().end();
    const cells = [_]mod.View{ .{ .kind = .divider }, .{ .kind = .empty } };
    const row = GridRowBuilder.fromSlice(&cells);
    try std.testing.expectEqual(renderer.Direction.gridRow, row.kind.stack.direction);
    try std.testing.expectEqual(@as(usize, 2), row.kind.stack.children.len);
}
