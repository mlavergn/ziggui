//! Where a list's selection goes for a motion key.

const std = @import("std");
const log = std.log.scoped(.ziggui_row_motion);
const mod = @import("module.zig");

/// Where a key moves a list's selection, as Finder's and SwiftUI's lists
/// move it: ↑ and ↓ a row, Page Up and Page Down a page, Home and End to the
/// ends; with nothing selected ↓ (and Page Down) starts at the top and ↑ (and
/// Page Up) at the bottom. One place for every list ziggui draws (`List`,
/// `VirtualList`, `Sidebar`, `CheckList`), so they move alike.
pub const RowMotion = struct {
    const Self = @This();

    /// The row a key moves the selection to.
    ///
    /// - `key`: the key; one with ⌘, ⌥ or ⌃ moves nothing.
    /// - `current`: the selected row, or null for none.
    /// - `count`: how many rows.
    /// - `page`: how many rows a page is (at least 1).
    /// - Returns: the row, or null for a key that moves nothing (or no rows).
    pub fn target(key: mod.Key, current: ?usize, count: usize, page: usize) ?usize {
        if (count == 0 or key.command or key.alt or key.control) return null;
        const name = key.name orelse return null;
        const last = count - 1;
        const step = @max(page, 1);
        return switch (name) {
            .up => if (current) |at| @min(at, last) -| 1 else last,
            .down => if (current) |at| @min(at + 1, last) else 0,
            .pageUp => if (current) |at| @min(at, last) -| step else last,
            .pageDown => if (current) |at| @min(at + step, last) else 0,
            .home => 0,
            .end => last,
            else => null,
        };
    }

    /// How many rows of `row_height` a viewport `height` tall shows, for Page Up and Page Down.
    ///
    /// - `height`: the viewport's height, in points.
    /// - `row_height`: a row's height, in points.
    /// - Returns: the rows, at least 1.
    pub fn pageOf(height: f32, row_height: f32) usize {
        if (!(row_height > 0) or !(height > row_height)) return 1;
        return @intFromFloat(@floor(height / row_height));
    }
};

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    // Nothing here does I/O to trace.
    _ = log;
}

test "row motion moves a row, a page and to the ends, and starts from an end with nothing selected" {
    const down: mod.Key = .{ .name = .down };
    const up: mod.Key = .{ .name = .up };
    try std.testing.expectEqual(@as(?usize, 0), RowMotion.target(down, null, 5, 2));
    try std.testing.expectEqual(@as(?usize, 4), RowMotion.target(up, null, 5, 2));
    try std.testing.expectEqual(@as(?usize, 3), RowMotion.target(down, 2, 5, 2));
    try std.testing.expectEqual(@as(?usize, 4), RowMotion.target(down, 4, 5, 2));
    try std.testing.expectEqual(@as(?usize, 0), RowMotion.target(up, 0, 5, 2));
    try std.testing.expectEqual(@as(?usize, 4), RowMotion.target(.{ .name = .pageDown }, 3, 5, 2));
    try std.testing.expectEqual(@as(?usize, 1), RowMotion.target(.{ .name = .pageUp }, 3, 5, 2));
    try std.testing.expectEqual(@as(?usize, 0), RowMotion.target(.{ .name = .home }, 3, 5, 2));
    try std.testing.expectEqual(@as(?usize, 4), RowMotion.target(.{ .name = .end }, 0, 5, 2));
    // A selection past the rows (they shrank) steps from the last.
    try std.testing.expectEqual(@as(?usize, 3), RowMotion.target(up, 9, 5, 2));
    try std.testing.expectEqual(@as(?usize, null), RowMotion.target(.{ .name = .down, .command = true }, 0, 5, 2));
    try std.testing.expectEqual(@as(?usize, null), RowMotion.target(.{ .char = 'j' }, 0, 5, 2));
    try std.testing.expectEqual(@as(?usize, null), RowMotion.target(down, null, 0, 2));
    try std.testing.expectEqual(@as(usize, 4), RowMotion.pageOf(100, 24));
    try std.testing.expectEqual(@as(usize, 1), RowMotion.pageOf(10, 24));
}
