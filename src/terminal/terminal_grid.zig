//! Where a `TerminalView`'s cells fall: their size from the font, and how many fit.

const std = @import("std");
const log = std.log.scoped(.ziggui_terminal_grid);
const renderer = @import("renderer");

/// A cell under the pointer: its column, and its row from the view's top
/// (negative above it, past the last row below it, while a drag runs out).
pub const TerminalCellPoint = struct {
    const Self = @This();

    /// The column, clamped to the grid.
    column: u16,
    /// The row from the top visible row.
    row: i32,
};

/// The cell grid a `TerminalView` draws: one cell is the monospaced face's
/// advance wide and its line tall, laid from `origin` inside the view's
/// padding, as many columns and rows as fit (at least one of each).
pub const TerminalGrid = struct {
    const Self = @This();

    /// Space kept clear inside the view's edges, in points.
    pub const padding: f32 = 4;

    /// The first cell's top-left, in points.
    origin: renderer.Point = .{ .x = 0, .y = 0 },
    /// A cell's width: the face's advance at the font size.
    cell_width: f32 = 8,
    /// A cell's height: the face's line height at the font size.
    cell_height: f32 = 16,
    /// The text's baseline below a cell's top.
    ascent: f32 = 12,
    /// The columns that fit.
    columns: u16 = 1,
    /// The rows that fit.
    rows: u16 = 1,

    /// The grid that fits `rect` in `face` at `font_size`.
    ///
    /// - `rect`: the view's frame, in points.
    /// - `face`: the monospaced face cells are measured in.
    /// - `font_size`: the text size, in points.
    /// - Returns: the grid.
    pub fn fit(rect: renderer.Rect, face: *const renderer.TtfFont, font_size: f32) Self {
        const shaper = renderer.TextShaper.init(face);
        const advance = shaper.measureLineWidth("M", font_size);
        const height = @ceil(shaper.lineHeight(font_size));
        return Self.fitCells(rect, if (advance > 0) advance else font_size * 0.6, if (height > 0) height else font_size * 1.2, shaper.ascentPixels(font_size));
    }

    /// The grid of cells `cell_width` by `cell_height` that fits `rect`.
    ///
    /// - `rect`: the view's frame, in points.
    /// - `cell_width`: a cell's width.
    /// - `cell_height`: a cell's height.
    /// - `ascent`: the baseline below a cell's top.
    /// - Returns: the grid.
    pub fn fitCells(rect: renderer.Rect, cell_width: f32, cell_height: f32, ascent: f32) Self {
        const usable_width = @max(rect.width - 2 * padding, 0);
        const usable_height = @max(rect.height - 2 * padding, 0);
        const columns: u16 = @intFromFloat(std.math.clamp(@floor(usable_width / cell_width), 1, std.math.maxInt(u16)));
        const rows: u16 = @intFromFloat(std.math.clamp(@floor(usable_height / cell_height), 1, std.math.maxInt(u16)));
        const self = Self{
            .origin = .{ .x = rect.x + padding, .y = rect.y + padding },
            .cell_width = cell_width,
            .cell_height = cell_height,
            .ascent = ascent,
            .columns = columns,
            .rows = rows,
        };
        return self;
    }

    /// The cell under a point.
    ///
    /// - `self`: the grid.
    /// - `point`: the point, in points.
    /// - Returns: the cell, the column clamped to the grid, the row not.
    pub fn cellAt(self: *const Self, point: renderer.Point) TerminalCellPoint {
        const column = @floor((point.x - self.origin.x) / self.cell_width);
        const row = @floor((point.y - self.origin.y) / self.cell_height);
        return .{
            .column = @intFromFloat(std.math.clamp(column, 0, @as(f32, @floatFromInt(self.columns - 1)))),
            .row = @intFromFloat(std.math.clamp(row, -1_000_000, 1_000_000)),
        };
    }

    /// A cell's frame.
    ///
    /// - `self`: the grid.
    /// - `column`: the column.
    /// - `row`: the row from the top.
    /// - `span`: how many cells wide (2 for a double-width character).
    /// - Returns: the frame, in points.
    pub fn cellRect(self: *const Self, column: u16, row: u16, span: u16) renderer.Rect {
        return .{
            .x = self.origin.x + @as(f32, @floatFromInt(column)) * self.cell_width,
            .y = self.origin.y + @as(f32, @floatFromInt(row)) * self.cell_height,
            .width = @as(f32, @floatFromInt(span)) * self.cell_width,
            .height = self.cell_height,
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

test "a grid fits whole cells inside the padding, at least one of each" {
    const grid = TerminalGrid.fitCells(.{ .x = 10, .y = 20, .width = 808, .height = 408 }, 8, 16, 12);
    try std.testing.expectEqual(@as(u16, 100), grid.columns);
    try std.testing.expectEqual(@as(u16, 25), grid.rows);
    try std.testing.expectEqual(@as(f32, 14), grid.origin.x);
    const tiny = TerminalGrid.fitCells(.{ .x = 0, .y = 0, .width = 2, .height = 2 }, 8, 16, 12);
    try std.testing.expectEqual(@as(u16, 1), tiny.columns);
    try std.testing.expectEqual(@as(u16, 1), tiny.rows);
}

test "a point finds its cell, and a cell its frame" {
    const grid = TerminalGrid.fitCells(.{ .x = 0, .y = 0, .width = 168, .height = 88 }, 8, 16, 12);
    const cell = grid.cellAt(.{ .x = 4 + 8 * 3 + 1, .y = 4 + 16 * 2 + 1 });
    try std.testing.expectEqual(@as(u16, 3), cell.column);
    try std.testing.expectEqual(@as(i32, 2), cell.row);
    // Past the edges: the column clamps, the row runs on.
    const outside = grid.cellAt(.{ .x = 999, .y = -20 });
    try std.testing.expectEqual(grid.columns - 1, outside.column);
    try std.testing.expectEqual(@as(i32, -2), outside.row);
    const rect = grid.cellRect(2, 1, 2);
    try std.testing.expectEqual(@as(f32, 20), rect.x);
    try std.testing.expectEqual(@as(f32, 20), rect.y);
    try std.testing.expectEqual(@as(f32, 16), rect.width);
}

test "a grid measures the bundled monospaced face" {
    var font = renderer.FontFile.default();
    const grid = TerminalGrid.fit(.{ .x = 0, .y = 0, .width = 400, .height = 300 }, &font.face, 13);
    try std.testing.expect(grid.cell_width > 4 and grid.cell_height > 10);
    try std.testing.expect(grid.columns > 10 and grid.rows > 5);
}
