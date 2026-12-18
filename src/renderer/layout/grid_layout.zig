//! A grid's layout: rows top to bottom whose cells share columns, after
//! SwiftUI's `Grid`.

const std = @import("std");
const log = std.log.scoped(.ziggui_grid_layout);
const mod = @import("module.zig");
const renderer = @import("../module.zig");

/// Measures and arranges a grid (a stack running `.grid`) as SwiftUI's `Grid`
/// lays one out. Its `gridRow` children are rows whose cells sit in shared
/// columns; any other child, a `GridRow` wrapped in a padding or frame
/// included, is a row of its own across every column (a `Divider`). Offered a
/// width, the columns share it as an `HStack`'s children do, each column one
/// item from its widest cell's minimum to its widest cell's largest width: a
/// column of natural sizes takes its widest cell's (leftover width is left
/// empty), a column holding a filler (a field with `.frameMaxWidth()`, a
/// `Spacer`, a `Divider` cell) shares what the others leave, and offered too
/// little, a column of wrapping text narrows and its text wraps while a rigid
/// column keeps its width. A column keeps its whole share, so the grid laid
/// out in the width it measured gets the same columns. Offered no width, each
/// column is its widest cell's ideal. A spanning row wider than the columns
/// (a `Divider` offered the width) widens them all equally, so the grid fills
/// it, as SwiftUI's does unless the divider takes `.gridCellUnsizedAxes`. A
/// row is as tall as its tallest cell, rows `spacing` apart and columns
/// `column_spacing`; each cell sits in its cell by its column's alignment
/// (`column_alignments`, else the grid's) across and the grid's down. A row
/// with fewer cells than the grid has columns leaves the rest empty.
pub const GridLayout = struct {
    const Self = @This();

    /// The engine the cells are measured and arranged by.
    engine: *mod.LayoutEngine,
    /// The grid.
    grid: mod.StackNode,

    /// A grid's layout.
    ///
    /// - `engine`: the engine the cells are measured and arranged by.
    /// - `grid`: the grid, a stack running `.grid`.
    /// - Returns: the layout.
    pub fn init(engine: *mod.LayoutEngine, grid: mod.StackNode) Self {
        const self = Self{ .engine = engine, .grid = grid };
        return self;
    }

    /// How many columns the grid has: the most cells any of its rows holds.
    ///
    /// - `grid`: the grid.
    /// - Returns: the count.
    pub fn columnCount(grid: mod.StackNode) usize {
        var count: usize = 0;
        for (grid.children) |row| {
            if (Self.isRow(row)) count = @max(count, row.stack.children.len);
        }
        return count;
    }

    /// The narrowest the grid can be laid out: its columns' widest minimums
    /// and the gaps between them, or its widest spanning row's minimum when
    /// that is wider.
    ///
    /// - `engine`: the engine the cells are measured by.
    /// - `grid`: the grid.
    /// - Returns: the width.
    pub fn minWidth(engine: *const mod.LayoutEngine, grid: mod.StackNode) f32 {
        const count = Self.columnCount(grid);
        var minimums_scratch: mod.Scratch(f32) = .{};
        defer minimums_scratch.deinit();
        const minimums = minimums_scratch.get(count);
        @memset(minimums, 0);
        var spanning: f32 = 0;
        for (grid.children) |row| {
            if (!Self.isRow(row)) {
                spanning = @max(spanning, engine.minWidth(row));
                continue;
            }
            for (row.stack.children, 0..) |cell, column| {
                const minimum = if (cell == .spacer) cell.spacer.min_length else engine.minWidth(cell);
                minimums[column] = @max(minimums[column], minimum);
            }
        }
        var total = Self.columnGaps(grid, count);
        for (minimums) |width| total += width;
        return @max(total, spanning);
    }

    /// The grid's size for a proposal: its columns and gaps across, its rows
    /// and gaps down. Only the width offered shapes it.
    ///
    /// - `self`: the layout.
    /// - `proposal`: the size offered.
    /// - Returns: the size.
    pub fn measure(self: *const Self, proposal: mod.Proposal) renderer.Size {
        var widths_scratch: mod.Scratch(f32) = .{};
        defer widths_scratch.deinit();
        const widths = widths_scratch.get(Self.columnCount(self.grid));
        const width = self.columnWidths(proposal.width, widths);
        var height: f32 = 0;
        for (self.grid.children, 0..) |row, index| {
            if (index > 0) height += self.grid.spacing;
            height += self.rowHeight(row, widths, width);
        }
        return .{ .width = width, .height = height };
    }

    /// Places the grid's rows and their cells in `rect`. Each row's result
    /// spans the grid's columns; a grid row's children are its cells'.
    ///
    /// - `self`: the layout.
    /// - `allocator`: allocator for the result's children.
    /// - `rect`: the rect the grid gets.
    /// - Returns: the placements; propagates allocation failure.
    pub fn arrange(self: *const Self, allocator: std.mem.Allocator, rect: renderer.Rect) std.mem.Allocator.Error!mod.LayoutResult {
        var widths_scratch: mod.Scratch(f32) = .{};
        defer widths_scratch.deinit();
        const widths = widths_scratch.get(Self.columnCount(self.grid));
        const width = self.columnWidths(rect.width, widths);
        const left = rect.x + @max(0, rect.width - width) * self.grid.alignment.horizontal.fraction();
        const results = try allocator.alloc(mod.LayoutResult, self.grid.children.len);
        errdefer allocator.free(results);
        var top = rect.y;
        for (self.grid.children, results) |row, *result| {
            const height = self.rowHeight(row, widths, width);
            if (Self.isRow(row)) {
                const cells = try allocator.alloc(mod.LayoutResult, row.stack.children.len);
                errdefer allocator.free(cells);
                var x = left;
                for (row.stack.children, cells, 0..) |cell, *placed, column| {
                    const size = mod.LayoutEngine.within(self.engine.measure(cell, .{ .width = widths[column] }), .{ .width = widths[column], .height = height });
                    const origin = renderer.Point{
                        .x = x + (widths[column] - size.width) * self.columnAlignment(column).fraction(),
                        .y = top + (height - size.height) * self.grid.alignment.vertical.fraction(),
                    };
                    placed.* = try self.engine.arrange(allocator, cell, renderer.Rect.fromOriginSize(origin, size));
                    x += widths[column] + self.grid.column_spacing;
                }
                result.* = .{ .frame = .{ .x = left, .y = top, .width = width, .height = height }, .children = cells };
            } else {
                const size = mod.LayoutEngine.within(self.engine.measure(row, .{ .width = width }), .{ .width = width, .height = height });
                const origin = renderer.Point{ .x = left + (width - size.width) * self.grid.alignment.horizontal.fraction(), .y = top };
                result.* = try self.engine.arrange(allocator, row, renderer.Rect.fromOriginSize(origin, size));
            }
            top += height + self.grid.spacing;
        }
        return .{ .frame = rect, .children = results };
    }

    /// Each column's width for the width offered, and the grid's width.
    /// Offered a width, the columns share it as an `HStack`'s children do
    /// (`SpaceDistributor`), each column bounded by its widest cell's minimum
    /// and largest width, so natural sizes are met first and a column holding
    /// a filler takes the rest; each keeps its whole share, so asking again at
    /// the width this returns gives the same columns. Offered nothing, each
    /// column is its widest cell's ideal. A spanning row wider than the
    /// columns, measured at the width offered, widens every column by an
    /// equal part.
    ///
    /// - `self`: the layout.
    /// - `offered`: the width offered, or null for the columns' ideals.
    /// - `widths`: receives each column's width (`columnCount` long).
    /// - Returns: the grid's width.
    pub fn columnWidths(self: *const Self, offered: ?f32, widths: []f32) f32 {
        const count = widths.len;
        var spanning: f32 = 0;
        for (self.grid.children) |row| {
            if (!Self.isRow(row)) spanning = @max(spanning, self.engine.measure(row, .{ .width = offered }).width);
        }
        if (offered) |room| {
            var items_scratch: mod.Scratch(mod.FlexItem) = .{};
            defer items_scratch.deinit();
            const items = items_scratch.get(count);
            @memset(items, .{ .min = 0, .max = 0 });
            for (self.grid.children) |row| {
                if (!Self.isRow(row)) continue;
                for (row.stack.children, 0..) |cell, column| {
                    items[column].max = @max(items[column].max, self.cellWidth(cell, mod.LayoutEngine.unbounded));
                    items[column].min = @max(items[column].min, self.cellWidth(cell, 0));
                }
            }
            for (items) |*item| item.min = @min(item.min, item.max);
            const distributor = mod.SpaceDistributor{ .available = room, .spacing = self.grid.column_spacing };
            distributor.distribute(items, widths);
        } else {
            @memset(widths, 0);
            for (self.grid.children) |row| {
                if (!Self.isRow(row)) continue;
                for (row.stack.children, 0..) |cell, column| widths[column] = @max(widths[column], self.cellWidth(cell, null));
            }
        }
        if (count == 0) return spanning;
        var total = Self.columnGaps(self.grid, count);
        for (widths) |width| total += width;
        if (spanning > total) {
            const part = (spanning - total) / @as(f32, @floatFromInt(count));
            for (widths) |*width| width.* += part;
            total = spanning;
        }
        return total;
    }

    /// A row's height: a grid row's tallest cell at its columns' widths, or
    /// a spanning row's height at the grid's width.
    ///
    /// - `self`: the layout.
    /// - `row`: the row.
    /// - `widths`: the columns' widths.
    /// - `width`: the grid's width.
    /// - Returns: the height.
    fn rowHeight(self: *const Self, row: mod.Node, widths: []const f32, width: f32) f32 {
        if (!Self.isRow(row)) return self.engine.measure(row, .{ .width = width }).height;
        var height: f32 = 0;
        for (row.stack.children, 0..) |cell, column| height = @max(height, self.engine.measure(cell, .{ .width = widths[column] }).height);
        return height;
    }

    /// A cell's width at a width offered, a `Spacer` taking it as it does in
    /// an `HStack` (at least its minimum length), so it widens its column.
    ///
    /// - `self`: the layout.
    /// - `cell`: the cell.
    /// - `offered`: the width offered, or null for its ideal.
    /// - Returns: the width.
    fn cellWidth(self: *const Self, cell: mod.Node, offered: ?f32) f32 {
        if (cell == .spacer) return if (offered) |width| @max(width, cell.spacer.min_length) else cell.spacer.min_length;
        return self.engine.measure(cell, .{ .width = offered }).width;
    }

    /// Where a column's cells sit across their cells.
    ///
    /// - `self`: the layout.
    /// - `column`: the column.
    /// - Returns: its alignment, else the grid's.
    fn columnAlignment(self: *const Self, column: usize) renderer.HorizontalAlignment {
        if (column < self.grid.column_alignments.len) if (self.grid.column_alignments[column]) |alignment| return alignment;
        return self.grid.alignment.horizontal;
    }

    /// Whether a grid's child is a row of cells, rather than a row of its own.
    ///
    /// - `node`: the child.
    /// - Returns: true for a stack running `.gridRow`.
    fn isRow(node: mod.Node) bool {
        return node == .stack and node.stack.direction == .gridRow;
    }

    /// The gaps between a grid's columns, together.
    ///
    /// - `grid`: the grid.
    /// - `count`: how many columns it has.
    /// - Returns: `column_spacing` once between each two neighbouring columns.
    fn columnGaps(grid: mod.StackNode, count: usize) f32 {
        if (count < 2) return 0;
        return grid.column_spacing * @as(f32, @floatFromInt(count - 1));
    }
};

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    // Nothing here does I/O to trace.
    _ = log;
}

/// Nodes the tests build.
const TestGrid = struct {
    const Self = @This();

    /// A leaf of one fixed size, as a one-word text.
    ///
    /// - `width`: its width.
    /// - `height`: its height.
    /// - Returns: the node.
    fn leaf(width: f32, height: f32) mod.Node {
        return .{ .leaf = mod.SizingHints.fixedSize(.{ .width = width, .height = height }) };
    }

    /// A horizontal hairline, as a `Divider` lowers.
    ///
    /// - Returns: the node.
    fn divider() mod.Node {
        return .{ .leaf = .{ .min = .{ .width = 0, .height = 1 }, .ideal = .{ .width = 10, .height = 1 }, .max = .{ .width = std.math.inf(f32), .height = 1 } } };
    }

    /// A row of cells.
    ///
    /// - `cells`: the cells.
    /// - Returns: the row.
    fn row(cells: []const mod.Node) mod.Node {
        return .{ .stack = .{ .direction = .gridRow, .spacing = 8, .children = cells } };
    }
};

/// Text that wraps as a paragraph does: offered less than its natural width
/// (never less than its longest word), it takes as many lines of `line` as
/// that width needs, each the natural width shared evenly between them, so it
/// reports a width it uses, narrower than the one offered.
const WrappingCell = struct {
    const Self = @This();

    /// Its one-line width.
    natural: f32,
    /// One line's height.
    line: f32,
    /// Its longest word's width: the narrowest it gets.
    word: f32 = 0,

    /// Its size at a proposal: offered less than its natural width, it wraps
    /// onto more lines.
    ///
    /// - `context`: the `WrappingCell`.
    /// - `proposal`: the size offered.
    /// - Returns: its size.
    fn measure(context: *const anyopaque, proposal: mod.Proposal) renderer.Size {
        const self: *const Self = @ptrCast(@alignCast(context));
        const offered = @max(proposal.width orelse self.natural, self.word);
        if (offered <= 0) return .{ .width = 0, .height = self.line };
        const lines = @ceil(self.natural / @min(offered, self.natural));
        return .{ .width = @max(self.natural / lines, self.word), .height = self.line * lines };
    }

    /// The cell as a layout node.
    ///
    /// - `self`: the cell.
    /// - Returns: a measured node over it.
    fn node(self: *const Self) mod.Node {
        return .{ .measured = .{ .context = self, .measure_fn = Self.measure } };
    }
};

test "a grid's columns are as wide as their widest cell, its rows as tall as their tallest" {
    // Code's table numbers: 3 columns whose ideals are 121, 39 and 47, 16 apart.
    const first = [_]mod.Node{ TestGrid.leaf(37, 16), TestGrid.leaf(27, 16), TestGrid.leaf(38, 16) };
    const second = [_]mod.Node{ TestGrid.leaf(33, 16), TestGrid.leaf(7, 16), TestGrid.leaf(32, 16) };
    const third = [_]mod.Node{ TestGrid.leaf(121, 16), TestGrid.leaf(39, 32), TestGrid.leaf(47, 16) };
    const rows = [_]mod.Node{ TestGrid.row(&first), TestGrid.row(&second), TestGrid.row(&third) };
    const alignments = [_]?renderer.HorizontalAlignment{ null, .trailing, .center };
    const grid = mod.StackNode{ .direction = .grid, .spacing = 6, .column_spacing = 16, .alignment = .leading, .children = &rows, .column_alignments = &alignments };
    const engine = mod.LayoutEngine.shared();
    try std.testing.expectEqual(renderer.Size{ .width = 121 + 39 + 47 + 32, .height = 16 + 6 + 16 + 6 + 32 }, engine.measure(.{ .stack = grid }, .{ .width = 544 }));
    var result = try engine.arrange(std.testing.allocator, .{ .stack = grid }, .{ .x = 0, .y = 0, .width = 239, .height = 76 });
    defer result.deinit(std.testing.allocator);
    // Leading, trailing at the column's edge (x 137 + 39 = 176) and centred (215.5).
    try std.testing.expectEqual(renderer.Rect{ .x = 0, .y = 0, .width = 37, .height = 16 }, result.children[0].children[0].frame);
    try std.testing.expectEqual(@as(f32, 176), result.children[1].children[1].frame.maxX());
    try std.testing.expectEqual(@as(f32, 215.5), result.children[1].children[2].frame.x + result.children[1].children[2].frame.width / 2);
    // The short cell sits centred down its taller row.
    try std.testing.expectEqual(@as(f32, 44 + 8), result.children[2].children[0].frame.y);
    // Each row spans the grid.
    try std.testing.expectEqual(renderer.Rect{ .x = 0, .y = 22, .width = 239, .height = 16 }, result.children[1].frame);
}

test "a divider spans the grid and widens its columns equally to the width offered" {
    const header = [_]mod.Node{ TestGrid.leaf(37, 16), TestGrid.leaf(27, 16), TestGrid.leaf(38, 16) };
    const body = [_]mod.Node{ TestGrid.leaf(121, 16), TestGrid.leaf(39, 16), TestGrid.leaf(47, 16) };
    const rows = [_]mod.Node{ TestGrid.row(&header), TestGrid.divider(), TestGrid.row(&body) };
    const alignments = [_]?renderer.HorizontalAlignment{ null, .trailing, .center };
    const grid = mod.StackNode{ .direction = .grid, .spacing = 6, .column_spacing = 16, .alignment = .leading, .children = &rows, .column_alignments = &alignments };
    const engine = mod.LayoutEngine.shared();
    // SwiftUI: offered 544, the columns are 222.7, 140.7 and 148.7.
    try std.testing.expectEqual(renderer.Size{ .width = 544, .height = 16 + 6 + 1 + 6 + 16 }, engine.measure(.{ .stack = grid }, .{ .width = 544 }));
    var result = try engine.arrange(std.testing.allocator, .{ .stack = grid }, .{ .x = 0, .y = 0, .width = 544, .height = 45 });
    defer result.deinit(std.testing.allocator);
    try std.testing.expectEqual(renderer.Rect{ .x = 0, .y = 22, .width = 544, .height = 1 }, result.children[1].frame);
    try std.testing.expectApproxEqAbs(@as(f32, 379), result.children[2].children[1].frame.maxX(), 0.5);
    try std.testing.expectApproxEqAbs(@as(f32, 469.5), result.children[2].children[2].frame.x + result.children[2].children[2].frame.width / 2, 0.5);
    try std.testing.expectEqual(@as(f32, 29), result.children[2].frame.y);
    // Offered nothing, the divider takes the columns' width.
    try std.testing.expectEqual(@as(f32, 121 + 39 + 47 + 32), engine.measure(.{ .stack = grid }, .{}).width);
    // Without the divider the leftover width is left empty.
    const bare = [_]mod.Node{ TestGrid.row(&header), TestGrid.row(&body) };
    var bare_grid = grid;
    bare_grid.children = &bare;
    try std.testing.expectEqual(@as(f32, 239), engine.measure(.{ .stack = bare_grid }, .{ .width = 544 }).width);
}

test "offered too little width, a column of wrapping text narrows and wraps while rigid ones keep theirs" {
    const long = WrappingCell{ .natural = 400, .line = 16 };
    const first = [_]mod.Node{ TestGrid.leaf(37, 16), TestGrid.leaf(27, 16), TestGrid.leaf(38, 16) };
    const second = [_]mod.Node{ long.node(), TestGrid.leaf(39, 16), TestGrid.leaf(47, 16) };
    const rows = [_]mod.Node{ TestGrid.row(&first), TestGrid.row(&second) };
    const grid = mod.StackNode{ .direction = .grid, .spacing = 6, .column_spacing = 16, .alignment = .leading, .children = &rows };
    const engine = mod.LayoutEngine.shared();
    var widths: [3]f32 = undefined;
    const layout = GridLayout.init(engine, grid);
    try std.testing.expectEqual(@as(f32, 400), layout.columnWidths(400, &widths));
    try std.testing.expectEqual([3]f32{ 400 - 32 - 39 - 47, 39, 47 }, widths);
    // The wrapped cell takes two lines; its row is that tall, the others centred in it.
    var result = try engine.arrange(std.testing.allocator, .{ .stack = grid }, .{ .x = 0, .y = 0, .width = 400, .height = 54 });
    defer result.deinit(std.testing.allocator);
    try std.testing.expectEqual(@as(f32, 32), result.children[1].frame.height);
    try std.testing.expectEqual(@as(f32, 22 + 8), result.children[1].children[1].frame.y);
    // Its minimum is each column's widest minimum (the wrapping cell's is
    // none, its rigid neighbour's 37) and the gaps.
    try std.testing.expectEqual(@as(f32, 37 + 39 + 47 + 32), engine.minWidth(.{ .stack = grid }));
}

test "a row shorter than the grid leaves its last columns empty; a grid row alone lays out as a row" {
    const full = [_]mod.Node{ TestGrid.leaf(20, 10), TestGrid.leaf(30, 10) };
    const short = [_]mod.Node{TestGrid.leaf(40, 10)};
    const rows = [_]mod.Node{ TestGrid.row(&full), TestGrid.row(&short) };
    const grid = mod.StackNode{ .direction = .grid, .spacing = 8, .column_spacing = 8, .alignment = .center, .children = &rows };
    const engine = mod.LayoutEngine.shared();
    try std.testing.expectEqual(renderer.Size{ .width = 40 + 8 + 30, .height = 28 }, engine.measure(.{ .stack = grid }, .{}));
    var result = try engine.arrange(std.testing.allocator, .{ .stack = grid }, .{ .x = 0, .y = 0, .width = 78, .height = 28 });
    defer result.deinit(std.testing.allocator);
    try std.testing.expectEqual(@as(usize, 1), result.children[1].children.len);
    // Centred in its 40-wide column.
    try std.testing.expectEqual(@as(f32, 10), result.children[0].children[0].frame.x);
    try std.testing.expectEqual(@as(f32, 48), result.children[0].children[1].frame.x);
    // Outside a grid, a grid row is a row.
    try std.testing.expectEqual(renderer.Size{ .width = 58, .height = 10 }, engine.measure(TestGrid.row(&full), .{}));
}

test "laid out in the width it measured, a grid gets the columns and rows it measured" {
    // Two wrapping cells: words 45 and 70 wide, one line 360 and 280 wide;
    // a row below them.
    const first = WrappingCell{ .natural = 360, .line = 16, .word = 45 };
    const second = WrappingCell{ .natural = 280, .line = 16, .word = 70 };
    const cells = [_]mod.Node{ first.node(), second.node() };
    const rows = [_]mod.Node{ TestGrid.row(&cells), TestGrid.leaf(10, 16) };
    const grid = mod.StackNode{ .direction = .grid, .spacing = 0, .column_spacing = 0, .alignment = .leading, .children = &rows };
    const engine = mod.LayoutEngine.shared();
    const layout = GridLayout.init(engine, grid);
    // Each column keeps its share of 400 (its text uses 180 and 140 of it, on
    // two lines), so the grid is 400 wide.
    const measured = engine.measure(.{ .stack = grid }, .{ .width = 400 });
    try std.testing.expectEqual(renderer.Size{ .width = 400, .height = 32 + 16 }, measured);
    var widths: [2]f32 = undefined;
    try std.testing.expectEqual(measured.width, layout.columnWidths(400, &widths));
    var again: [2]f32 = undefined;
    try std.testing.expectEqual(measured.width, layout.columnWidths(measured.width, &again));
    try std.testing.expectEqual([2]f32{ 200, 200 }, again);
    try std.testing.expectEqual(widths, again);
    // Arranged in that width, the row is as tall as measured and the next
    // row sits below it, not over it.
    var result = try engine.arrange(std.testing.allocator, .{ .stack = grid }, renderer.Rect.fromOriginSize(.{}, measured));
    defer result.deinit(std.testing.allocator);
    try std.testing.expectEqual(@as(f32, 32), result.children[0].frame.height);
    try std.testing.expectEqual(@as(f32, 32), result.children[0].children[0].frame.height);
    try std.testing.expectEqual(@as(f32, 200), result.children[0].children[1].frame.x);
    try std.testing.expectEqual(@as(f32, 32), result.children[1].frame.y);
    // Squeezed below both words, each column keeps its word and the grid
    // overflows, the same again at the width it reported.
    const squeezed = engine.measure(.{ .stack = grid }, .{ .width = 100 });
    try std.testing.expectEqual(@as(f32, 45 + 70), squeezed.width);
    try std.testing.expectEqual(squeezed.width, layout.columnWidths(squeezed.width, &again));
    try std.testing.expectEqual([2]f32{ 45, 70 }, again);
}

test "a column holding a filler takes the width the others leave, as in an HStack" {
    // A label beside a field that grows: minimum 80, ideal 180, no maximum.
    const field: mod.Node = .{ .leaf = .{ .min = .{ .width = 80, .height = 22 }, .ideal = .{ .width = 180, .height = 22 }, .max = .{ .width = std.math.inf(f32), .height = 22 } } };
    const cells = [_]mod.Node{ TestGrid.leaf(40, 16), field };
    const rows = [_]mod.Node{TestGrid.row(&cells)};
    const grid = mod.StackNode{ .direction = .grid, .spacing = 6, .column_spacing = 8, .alignment = .leading, .children = &rows };
    const engine = mod.LayoutEngine.shared();
    const layout = GridLayout.init(engine, grid);
    const stack = mod.StackNode{ .direction = .horizontal, .spacing = 8, .alignment = .center, .children = &cells };
    try std.testing.expectEqual(engine.measure(.{ .stack = stack }, .{ .width = 600 }), engine.measure(.{ .stack = grid }, .{ .width = 600 }));
    var widths: [2]f32 = undefined;
    try std.testing.expectEqual(@as(f32, 600), layout.columnWidths(600, &widths));
    try std.testing.expectEqual([2]f32{ 40, 552 }, widths);
    var result = try engine.arrange(std.testing.allocator, .{ .stack = grid }, .{ .x = 0, .y = 0, .width = 600, .height = 22 });
    defer result.deinit(std.testing.allocator);
    try std.testing.expectEqual(renderer.Rect{ .x = 48, .y = 0, .width = 552, .height = 22 }, result.children[0].children[1].frame);
    // Offered nothing, the field's column is its ideal.
    try std.testing.expectEqual(renderer.Size{ .width = 40 + 8 + 180, .height = 22 }, engine.measure(.{ .stack = grid }, .{}));
    // A `Divider` cell and a `Spacer` cell widen their columns too, between
    // two rigid ones; a spanning divider offered nothing widens none.
    const divided = [_]mod.Node{ TestGrid.leaf(40, 16), TestGrid.divider(), TestGrid.leaf(30, 16) };
    const spaced = [_]mod.Node{ TestGrid.leaf(40, 16), .{ .spacer = .{ .min_length = 4 } }, TestGrid.leaf(30, 16) };
    const both = [_]mod.Node{ TestGrid.row(&divided), TestGrid.divider(), TestGrid.row(&spaced) };
    var wide = grid;
    wide.children = &both;
    var three: [3]f32 = undefined;
    try std.testing.expectEqual(@as(f32, 200), GridLayout.init(engine, wide).columnWidths(200, &three));
    try std.testing.expectEqual([3]f32{ 40, 200 - 16 - 40 - 30, 30 }, three);
    try std.testing.expectEqual(@as(f32, 40 + 8 + 10 + 8 + 30), engine.measure(.{ .stack = wide }, .{}).width);
    try std.testing.expectEqual(@as(f32, 40 + 8 + 4 + 8 + 30), engine.minWidth(.{ .stack = wide }));
}
