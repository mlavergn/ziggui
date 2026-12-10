//! The measures a `TimeGrid` is drawn at.

const std = @import("std");
const log = std.log.scoped(.ziggui_time_grid_metrics);
const mod = @import("module.zig");

/// How large a `TimeGrid` draws: its rows, its leading column, its ruler and
/// how many points a minute takes. A host scales them for a larger screen (a
/// television) by `scaled`.
pub const TimeGridMetrics = struct {
    const Self = @This();

    /// Each row's height, in points.
    row_height: f32 = 56,
    /// The leading column's width, in points.
    column_width: f32 = 200,
    /// The time ruler's height, in points.
    ruler_height: f32 = 28,
    /// Points a minute takes across.
    points_per_minute: f32 = 5,
    /// Minutes between the ruler's ticks.
    tick_minutes: i64 = 30,
    /// Minutes a cursor steps across a row with nothing in it.
    step_minutes: i64 = 30,
    /// The ruler's labels' size, in points; null for the caption font.
    tick_font_size: ?f32 = null,

    /// The same measures scaled by `factor` (the minutes kept).
    ///
    /// - `self`: the measures.
    /// - `factor`: the scale.
    /// - Returns: the scaled measures.
    pub fn scaled(self: Self, factor: f32) Self {
        var copy = self;
        copy.row_height *= factor;
        copy.column_width *= factor;
        copy.ruler_height *= factor;
        copy.points_per_minute *= factor;
        if (copy.tick_font_size) |size| copy.tick_font_size = size * factor;
        return copy;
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

test "time grid metrics scale their points and keep their minutes" {
    const doubled = (TimeGridMetrics{}).scaled(2);
    try std.testing.expectEqual(@as(f32, 112), doubled.row_height);
    try std.testing.expectEqual(@as(f32, 10), doubled.points_per_minute);
    try std.testing.expectEqual(@as(i64, 30), doubled.tick_minutes);
}
