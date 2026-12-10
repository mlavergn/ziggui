//! A diff row's measures in the monospaced face and size the app chose: its
//! text's family, size and cell, the gutter's numbers, and the row's height.

const std = @import("std");
const log = std.log.scoped(.ziggui_diff_metrics);
const mod = @import("module.zig");
const renderer = @import("renderer");
const views = @import("views");

/// The measures of a `DiffView` row in one monospaced face and size.
/// `DiffLayout`'s constants are these in the bundled mono at
/// `DiffLayout.font_size`; a diff draws, wraps and hit-tests at `current`,
/// the fonts the app published (`BuildScope.setFonts`).
pub const DiffMetrics = struct {
    const Self = @This();

    /// The monospaced family the diff's text draws in.
    family: []const u8,

    /// The diff text's size, in points.
    font_size: f32,

    /// The gutter's line numbers' size, in points.
    number_size: f32,

    /// One cell of the monospaced face, in points.
    cell_width: f32,

    /// One row's height, in points.
    row_height: f32,

    /// One digit's share of a line-number cell, in points.
    digit_width: f32,

    /// The measures in the bundled mono at `DiffLayout.font_size`, as a diff
    /// drew before fonts were a setting.
    pub const default = Self.forFace(renderer.FontRegistry.bundled_mono, mod.DiffLayout.font_size, renderer.FontRegistry.bundled_mono_cell_ems);

    /// The measures in a face at a size: the row's height and the gutter
    /// scaled from the default's by the size, the cells also by the face's
    /// cell against the bundled mono's.
    ///
    /// - `family`: the monospaced family, borrowed for as long as the measures are.
    /// - `size`: the monospaced size, in points.
    /// - `cell_ems`: the face's cell, in ems (`FontRegistry.cellEms`).
    /// - Returns: the measures; the row's height a whole number of points.
    pub fn forFace(family: []const u8, size: f32, cell_ems: f32) Self {
        const scale = size / mod.DiffLayout.font_size;
        const widening = cell_ems / renderer.FontRegistry.bundled_mono_cell_ems;
        return .{
            .family = family,
            .font_size = size,
            .number_size = size - 1,
            .cell_width = cell_ems * size,
            .row_height = @round(mod.diff_row_height * scale),
            .digit_width = 7.5 * scale * widening,
        };
    }

    /// The measures in the monospaced face and size the app published.
    ///
    /// - Returns: the measures in `BuildScope.fonts()`' monospaced family and
    ///   size, its cell as `setFonts` measured it.
    pub fn current() Self {
        const scope = views.BuildScope.shared();
        const fonts = scope.fonts();
        return Self.forFace(fonts.mono_family, fonts.size(.monospaced), scope.monospacedCellEms());
    }
};

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    // Nothing here does I/O to trace.
    _ = log;
}

test "diff metrics at the default size are the layout's constants, and grow with the size and the face's cell" {
    try std.testing.expectEqualStrings(renderer.FontRegistry.bundled_mono, DiffMetrics.default.family);
    try std.testing.expectEqual(mod.DiffLayout.font_size, DiffMetrics.default.font_size);
    try std.testing.expectEqual(mod.DiffLayout.number_size, DiffMetrics.default.number_size);
    try std.testing.expectEqual(mod.DiffLayout.cell_width, DiffMetrics.default.cell_width);
    try std.testing.expectEqual(mod.diff_row_height, DiffMetrics.default.row_height);
    try std.testing.expectEqual(@as(f32, 7.5), DiffMetrics.default.digit_width);
    try std.testing.expectEqualDeep(DiffMetrics.default, DiffMetrics.current());
    const larger = DiffMetrics.forFace(renderer.FontRegistry.bundled_mono, 16, renderer.FontRegistry.bundled_mono_cell_ems);
    try std.testing.expectEqual(@as(f32, 24), larger.row_height);
    try std.testing.expectApproxEqAbs(@as(f32, 9.6), larger.cell_width, 0.0001);
    try std.testing.expectEqual(@as(f32, 10), larger.digit_width);
    // A narrower face's cells and digits narrow with it; its rows do not.
    const narrow = DiffMetrics.forFace("Narrow", 12, 0.5);
    try std.testing.expectEqual(@as(f32, 6), narrow.cell_width);
    try std.testing.expectEqual(mod.diff_row_height, narrow.row_height);
    try std.testing.expectApproxEqAbs(@as(f32, 6.25), narrow.digit_width, 0.0001);

    const scope = views.BuildScope.shared();
    defer scope.setFonts(.{});
    scope.setFonts(.{ .mono_size = 16 });
    try std.testing.expectEqualDeep(larger, DiffMetrics.current());
}
