//! A run of a diff's rows a `SelectableDiffViewWithBlocks` outlines.

const std = @import("std");
const log = std.log.scoped(.ziggui_diff_block);
const mod = @import("module.zig");
const renderer = @import("renderer");

/// A run of a diff's rows outlined in one color, with a label chip on its
/// first row (a code review's "Moved · Low"): what the app wants a reader to
/// look at as one piece. Knows nothing of what the label means.
pub const DiffBlock = struct {
    const Self = @This();

    /// The outline's width, in points.
    pub const outline_width: f32 = 1.5;
    /// The outline's width while the block is `emphasized`, in points.
    pub const emphasized_width: f32 = 3;
    /// How opaque a `checked` block's chip is, and its outline while `emphasized`.
    pub const checked_alpha: f32 = 0.4;
    /// The space on each side of the chip's text, in points.
    pub const chip_padding: f32 = 5;
    /// The chip's corner radius, in points.
    pub const chip_corner_radius: f32 = 3;
    /// How opaque the chip's ground is, over the block's color.
    pub const chip_fill_alpha: f32 = 0.14;
    /// The space between the chip and the outline's inner edge, and between
    /// the chip and the row's end, in points.
    pub const chip_inset: f32 = 1;

    /// Its first row.
    first_row: usize,
    /// Its last row (at least `first_row`).
    last_row: usize,
    /// The outline's and the chip's color.
    color: renderer.Color,
    /// The chip's text; empty for no chip.
    label: []const u8 = "",
    /// Dealt with: only the chip is drawn, faded and marked ✓, with no outline
    /// unless the block is `emphasized` too.
    checked: bool = false,
    /// Drawn with a wider outline: the block being looked at.
    emphasized: bool = false,

    /// Whether the block has an outline: every one but those dealt with, and
    /// of these the one being looked at.
    ///
    /// - `self`: the block.
    /// - Returns: true when it has.
    pub fn outlines(self: *const Self) bool {
        return !self.checked or self.emphasized;
    }

    /// The block holding `row`, from blocks in row order that do not overlap.
    ///
    /// - `blocks`: the blocks, by `first_row`.
    /// - `row`: the row.
    /// - Returns: the block's index; null when no block holds it.
    pub fn at(blocks: []const Self, row: usize) ?usize {
        const after = std.sort.partitionPoint(Self, blocks, row, Self.startsBy);
        if (after == 0) return null;
        return if (blocks[after - 1].last_row >= row) after - 1 else null;
    }

    /// The same blocks over `lines` wrapped (`DiffLine.wrap`): each block's
    /// rows run from its first line's first row to its last line's last
    /// continued row. A block starting past the last line (blocks kept from
    /// a longer diff) holds no row, as it holds none unwrapped, and stays at
    /// its index, after the others.
    ///
    /// - `allocator`: allocator for the result.
    /// - `blocks`: the blocks over the unwrapped lines, in row order.
    /// - `wrapped`: the lines, wrapped.
    /// - Returns: the blocks over the wrapped rows; propagates allocation failure.
    pub fn wrap(allocator: std.mem.Allocator, blocks: []const Self, wrapped: []const mod.DiffLine) std.mem.Allocator.Error![]Self {
        const result = try allocator.dupe(Self, blocks);
        errdefer allocator.free(result);
        // The row each line starts on.
        var line_starts: std.ArrayList(usize) = .empty;
        defer line_starts.deinit(allocator);
        for (wrapped, 0..) |line, row| {
            if (!line.continued) try line_starts.append(allocator, row);
        }
        for (result) |*block| {
            // Past every row and after its last, so `at` finds it for none and the blocks stay in order.
            block.first_row = if (block.first_row < line_starts.items.len) line_starts.items[block.first_row] else wrapped.len;
            block.last_row = if (block.last_row + 1 < line_starts.items.len) line_starts.items[block.last_row + 1] - 1 else wrapped.len -| 1;
        }
        return result;
    }

    /// Whether `block` starts at or before `row`, for a binary search.
    ///
    /// - `row`: the row looked up.
    /// - `block`: a block.
    /// - Returns: true when it does.
    fn startsBy(row: usize, block: Self) bool {
        return block.first_row <= row;
    }
};

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    // Nothing here does I/O to trace.
    _ = log;
}

test "a row's block is found by a binary search, gaps between blocks holding none" {
    const blocks = [_]DiffBlock{
        .{ .first_row = 2, .last_row = 4, .color = renderer.Color.black },
        .{ .first_row = 7, .last_row = 7, .color = renderer.Color.black },
    };
    try std.testing.expectEqual(@as(?usize, null), DiffBlock.at(&blocks, 1));
    try std.testing.expectEqual(@as(?usize, 0), DiffBlock.at(&blocks, 2));
    try std.testing.expectEqual(@as(?usize, 0), DiffBlock.at(&blocks, 4));
    try std.testing.expectEqual(@as(?usize, null), DiffBlock.at(&blocks, 5));
    try std.testing.expectEqual(@as(?usize, 1), DiffBlock.at(&blocks, 7));
    try std.testing.expectEqual(@as(?usize, null), DiffBlock.at(&blocks, 8));
    try std.testing.expectEqual(@as(?usize, null), DiffBlock.at(&.{}, 0));
}

test "wrapped, a block runs from its first line's row to its last line's last continued row" {
    const wrapped = [_]mod.DiffLine{
        .{ .kind = .hunkHeader, .text = "@@" },
        .{ .kind = .removed, .text = "long", .old = 1 },
        .{ .kind = .removed, .text = "line", .continued = true },
        .{ .kind = .added, .text = "x", .new = 1 },
        .{ .kind = .added, .text = "long", .new = 2 },
        .{ .kind = .added, .text = "er", .continued = true },
        .{ .kind = .context, .text = "c", .old = 2, .new = 3 },
    };
    const blocks = [_]DiffBlock{.{ .first_row = 1, .last_row = 3, .color = renderer.Color.black }};
    const moved = try DiffBlock.wrap(std.testing.allocator, &blocks, &wrapped);
    defer std.testing.allocator.free(moved);
    try std.testing.expectEqual(@as(usize, 1), moved[0].first_row);
    try std.testing.expectEqual(@as(usize, 5), moved[0].last_row);
}

test "wrapped, a block past the diff's end holds no row, and the blocks stay in row order" {
    // Line 0 wraps to rows 0..3, line 1 to rows 4..5, line 2 is row 6.
    const wrapped = [_]mod.DiffLine{
        .{ .kind = .added, .text = "a", .new = 1 },
        .{ .kind = .added, .text = "b", .continued = true },
        .{ .kind = .added, .text = "c", .continued = true },
        .{ .kind = .added, .text = "d", .continued = true },
        .{ .kind = .added, .text = "e", .new = 2 },
        .{ .kind = .added, .text = "f", .continued = true },
        .{ .kind = .added, .text = "g", .new = 3 },
    };
    // The second block names line 3, which the diff no longer has.
    const blocks = [_]DiffBlock{
        .{ .first_row = 2, .last_row = 2, .color = renderer.Color.black },
        .{ .first_row = 3, .last_row = 3, .color = renderer.Color.black },
    };
    const moved = try DiffBlock.wrap(std.testing.allocator, &blocks, &wrapped);
    defer std.testing.allocator.free(moved);
    try std.testing.expectEqual(@as(usize, 6), moved[0].first_row);
    try std.testing.expect(moved[1].first_row >= wrapped.len and moved[1].first_row > moved[1].last_row);
    for (0..wrapped.len) |row| {
        try std.testing.expectEqual(@as(?usize, if (row == 6) 0 else null), DiffBlock.at(moved, row));
    }
}

test "a block dealt with has no outline, unless it is the one looked at" {
    const block: DiffBlock = .{ .first_row = 0, .last_row = 0, .color = renderer.Color.black };
    var checked = block;
    checked.checked = true;
    try std.testing.expect(block.outlines() and !checked.outlines());
    checked.emphasized = true;
    try std.testing.expect(checked.outlines());
}
