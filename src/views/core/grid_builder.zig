//! Builds `Grid` views from tuples or slices of rows.

const std = @import("std");
const log = std.log.scoped(.ziggui_grid_builder);
const mod = @import("module.zig");
const renderer = @import("renderer");

/// A grid's labelled arguments, SwiftUI's `Grid(alignment:horizontalSpacing:verticalSpacing:)`.
pub const GridOptions = struct {
    const Self = @This();

    /// Where each cell sits in its cell: across by its column's alignment
    /// when it has one (`.gridColumnAlignment`), else this one's, and down by
    /// this one's; and where a spanning row sits across the grid.
    alignment: renderer.Alignment = .center,
    /// The gap between neighbouring columns.
    horizontal_spacing: f32 = GridBuilder.default_spacing,
    /// The gap between neighbouring rows.
    vertical_spacing: f32 = GridBuilder.default_spacing,
};

/// Builds `Grid` views (SwiftUI's `Grid`): rows top to bottom, the cells of
/// each `GridRow` in columns shared down the grid, any other child a row of
/// its own across every column (a `Divider`). See `GridLayout` for how it
/// sizes its columns and rows.
pub const GridBuilder = struct {
    const Self = @This();

    /// The gap between columns and between rows when none is given: SwiftUI's
    /// default between two texts across. (Down, SwiftUI's default spacing
    /// follows the views' text metrics; here it is the same 8.)
    pub const default_spacing: f32 = 8;

    /// A grid of `children` (a tuple literal or a slice of views).
    ///
    /// - `options`: its alignment and gaps.
    /// - `children`: its rows: `GridRow`s, and any view as a row of its own.
    /// - Returns: the grid.
    pub fn make(options: GridOptions, children: anytype) mod.View {
        return Self.fromSlice(options, mod.StackBuilder.toViews(children));
    }

    /// A grid over an already-allocated slice of rows (kept, not copied).
    ///
    /// - `options`: its alignment and gaps.
    /// - `rows`: its rows, in the build arena: `GridRow`s (`GridRowBuilder.fromSlice`),
    ///   and any view as a row of its own; a `ForEach` among them is spliced in.
    /// - Returns: the grid.
    pub fn fromSlice(options: GridOptions, rows: []const mod.View) mod.View {
        return .{ .kind = .{ .stack = .{
            .direction = .grid,
            .spacing = options.vertical_spacing,
            .column_spacing = options.horizontal_spacing,
            .alignment = options.alignment,
            .children = mod.StackBuilder.flattenGroups(rows),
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

test "a grid keeps its rows, gaps and alignment, splicing a ForEach in" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    mod.BuildScope.shared().begin(arena.allocator());
    defer mod.BuildScope.shared().end();
    const rows = [_]mod.View{ .{ .kind = .divider }, .{ .kind = .{ .group = &.{ .{ .kind = .divider }, .{ .kind = .divider } } } } };
    const grid = GridBuilder.fromSlice(.{ .alignment = .leading, .horizontal_spacing = 16, .vertical_spacing = 6 }, &rows);
    try std.testing.expectEqual(renderer.Direction.grid, grid.kind.stack.direction);
    try std.testing.expectEqual(@as(usize, 3), grid.kind.stack.children.len);
    try std.testing.expectEqual(@as(f32, 6), grid.kind.stack.spacing);
    try std.testing.expectEqual(@as(f32, 16), grid.kind.stack.column_spacing);
    try std.testing.expectEqual(renderer.HorizontalAlignment.leading, grid.kind.stack.alignment.horizontal);
    const plain = GridBuilder.make(.{}, .{mod.View{ .kind = .divider }});
    try std.testing.expectEqual(GridBuilder.default_spacing, plain.kind.stack.column_spacing);
    try std.testing.expectEqual(renderer.HorizontalAlignment.center, plain.kind.stack.alignment.horizontal);
}
