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
    /// How opaque a `checked` block's outline and chip are.
    pub const checked_alpha: f32 = 0.4;

    /// Its first row.
    first_row: usize,
    /// Its last row (at least `first_row`).
    last_row: usize,
    /// The outline's and the chip's color.
    color: renderer.Color,
    /// The chip's text; empty for no chip.
    label: []const u8 = "",
    /// Drawn faded, the chip marked ✓: dealt with.
    checked: bool = false,
    /// Drawn with a wider outline: the block being looked at.
    emphasized: bool = false,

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
    /// continued row.
    ///
    /// - `allocator`: allocator for the result.
    /// - `blocks`: the blocks over the unwrapped lines, in row order.
    /// - `wrapped`: the lines, wrapped.
    /// - Returns: the blocks over the wrapped rows; propagates allocation failure.
    pub fn wrap(allocator: std.mem.Allocator, blocks: []const Self, wrapped: []const mod.DiffLine) std.mem.Allocator.Error![]Self {
        const result = try allocator.dupe(Self, blocks);
        errdefer allocator.free(result);
        // The row each line starts on.
        var starts: std.ArrayList(usize) = .empty;
        defer starts.deinit(allocator);
        for (wrapped, 0..) |line, row| {
            if (!line.continued) try starts.append(allocator, row);
        }
        const lines = starts.items;
        for (result) |*block| {
            if (block.first_row < lines.len) block.first_row = lines[block.first_row];
            block.last_row = if (block.last_row + 1 < lines.len) lines[block.last_row + 1] - 1 else wrapped.len -| 1;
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
