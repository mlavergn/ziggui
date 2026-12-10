//! A span of time: one item of a `TimeGrid` row, or the part of its
//! timeline in view.

const std = @import("std");
const log = std.log.scoped(.ziggui_time_grid_span);
const mod = @import("module.zig");

/// A span of time, in seconds on the caller's clock (Unix seconds for a
/// programme guide): `[start, stop)`.
pub const TimeGridSpan = struct {
    const Self = @This();

    /// When it starts.
    start: i64,
    /// When it stops; a span that stops at or before its start is empty.
    stop: i64,

    /// Whether `time` falls in the span.
    ///
    /// - `self`: the span.
    /// - `time`: the moment.
    /// - Returns: true when `start <= time < stop`.
    pub fn contains(self: *const Self, time: i64) bool {
        return self.start <= time and time < self.stop;
    }

    /// Whether the span and `other` share any moment.
    ///
    /// - `self`: the span.
    /// - `other`: the other span.
    /// - Returns: true when they overlap.
    pub fn overlaps(self: *const Self, other: Self) bool {
        return self.start < other.stop and other.start < self.stop;
    }

    /// The first of a row's items that ends after `time`, by binary search:
    /// the items are in time order and do not overlap, so their ends are in
    /// order too. Every item before it ends at or before `time`.
    ///
    /// - `items`: a row's items, in time order, not overlapping.
    /// - `time`: the moment.
    /// - Returns: the item's index; `items.len` when none ends after it.
    pub fn firstEndingAfter(items: []const Self, time: i64) usize {
        var low: usize = 0;
        var high: usize = items.len;
        while (low < high) {
            const middle = low + (high - low) / 2;
            if (items[middle].stop <= time) low = middle + 1 else high = middle;
        }
        return low;
    }
};

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    // Nothing here does I/O to trace.
    _ = log;
    _ = mod;
}

test "time grid span contains its start, not its stop, and overlaps what shares a moment" {
    const span = TimeGridSpan{ .start = 10, .stop = 20 };
    try std.testing.expect(span.contains(10));
    try std.testing.expect(!span.contains(20));
    try std.testing.expect(span.overlaps(.{ .start = 19, .stop = 30 }));
    try std.testing.expect(!span.overlaps(.{ .start = 20, .stop = 30 }));
}

test "time grid span finds the first item ending after a moment" {
    const items = [_]TimeGridSpan{ .{ .start = 0, .stop = 10 }, .{ .start = 10, .stop = 20 }, .{ .start = 30, .stop = 40 } };
    try std.testing.expectEqual(@as(usize, 0), TimeGridSpan.firstEndingAfter(&items, -5));
    try std.testing.expectEqual(@as(usize, 1), TimeGridSpan.firstEndingAfter(&items, 10));
    try std.testing.expectEqual(@as(usize, 2), TimeGridSpan.firstEndingAfter(&items, 25));
    try std.testing.expectEqual(@as(usize, 3), TimeGridSpan.firstEndingAfter(&items, 40));
    try std.testing.expectEqual(@as(usize, 0), TimeGridSpan.firstEndingAfter(&.{}, 5));
}
