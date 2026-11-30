//! How wide a drawer's column may be, as `.navigationSplitViewColumnWidth()`
//! and `.inspectorColumnWidth()` take it.

const std = @import("std");
const log = std.log.scoped(.ziggui_column_width);

/// A drawer column's widths, in points (SwiftUI's `min:ideal:max:`
/// arguments): it opens at `ideal` and drags between `min` and `max`.
pub const ColumnWidth = struct {
    const Self = @This();

    /// The narrowest it drags to; null for the drawer's default.
    min: ?f32 = null,
    /// The width it opens at.
    ideal: f32,
    /// The widest it drags to; null for the drawer's default.
    max: ?f32 = null,

    /// The sidebar's widths when its view sets none.
    pub const sidebar: Self = .{ .min = 180, .ideal = 220, .max = 400 };
    /// The inspector's widths when its view sets none.
    pub const inspector: Self = .{ .min = 220, .ideal = 270, .max = 400 };

    /// These widths with what they leave out taken from `defaults`, and
    /// ordered so `min <= ideal <= max`.
    ///
    /// - `self`: the widths the view asked for.
    /// - `defaults`: the drawer's own (`sidebar`, `inspector`).
    /// - Returns: every width set.
    pub fn filled(self: *const Self, defaults: Self) Self {
        const least = @max(0, @min(self.min orelse defaults.min.?, self.ideal));
        const most = @max(least, @max(self.max orelse defaults.max.?, self.ideal));
        return .{ .min = least, .ideal = std.math.clamp(self.ideal, least, most), .max = most };
    }

    /// `width` held between the widths (filled first, `filled`).
    ///
    /// - `self`: the filled widths.
    /// - `width`: the width wanted.
    /// - Returns: the width, at least `min` and at most `max`.
    pub fn clamp(self: *const Self, width: f32) f32 {
        return std.math.clamp(width, self.min.?, self.max.?);
    }
};

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    std.testing.refAllDecls(ColumnWidth);
    // Nothing here does I/O to trace.
    _ = log;
}

test "a column width takes what it leaves out from its drawer's defaults" {
    const asked: ColumnWidth = .{ .ideal = 300 };
    const widths = asked.filled(ColumnWidth.sidebar);
    try std.testing.expectEqual(@as(f32, 180), widths.min.?);
    try std.testing.expectEqual(@as(f32, 300), widths.ideal);
    try std.testing.expectEqual(@as(f32, 400), widths.max.?);
    try std.testing.expectEqual(@as(f32, 400), widths.clamp(900));
    try std.testing.expectEqual(@as(f32, 180), widths.clamp(10));
    // An ideal past the default maximum widens it.
    const wide: ColumnWidth = .{ .ideal = 500 };
    try std.testing.expectEqual(@as(f32, 500), wide.filled(ColumnWidth.sidebar).max.?);
}

test "a column width with negative widths still holds a width" {
    const odd: ColumnWidth = .{ .ideal = -10, .max = -5 };
    const widths = odd.filled(ColumnWidth.sidebar);
    try std.testing.expect(widths.min.? <= widths.max.?);
    try std.testing.expectEqual(@as(f32, 0), widths.clamp(50));
}
