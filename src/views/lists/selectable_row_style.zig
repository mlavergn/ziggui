//! The colors and measures a `SelectableRow`'s caller draws its content in.

const std = @import("std");
const log = std.log.scoped(.ziggui_selectable_row_style);
const views = @import("../module.zig");
const renderer = @import("renderer");

/// The colors that go with a `SelectableRow`'s fill, so every caller colors
/// a row's text the same way, and the measures rows draw at now: the theme's
/// row heights and symbol size (`Metrics.row_height`, `compact_row_height`,
/// `row_icon_size`) grown with the interface size the app published
/// (`BuildScope.setFonts`, `FontSettings.uiScale`), as macOS's lists follow
/// its text size, so a list's pitch, its keys and its scrolling agree.
pub const SelectableRowStyle = struct {
    const Self = @This();

    /// The text color for a row's content: `on_accent` on a selected row of
    /// the focused list (its accent fill), else `label`.
    ///
    /// - `selected`: whether the row is selected.
    /// - `focused`: whether its list has the keyboard focus.
    /// - Returns: the text color.
    pub fn selectionText(selected: bool, focused: bool) renderer.Color {
        const tokens = views.BuildScope.shared().tokens();
        return if (selected and focused) tokens.on_accent else tokens.label;
    }

    /// The color for a row's secondary content (an icon, a trailing value):
    /// `on_accent` on a selected row of the focused list, else `secondary_label`.
    ///
    /// - `selected`: whether the row is selected.
    /// - `focused`: whether its list has the keyboard focus.
    /// - Returns: the color.
    pub fn secondaryText(selected: bool, focused: bool) renderer.Color {
        const tokens = views.BuildScope.shared().tokens();
        return if (selected and focused) tokens.on_accent else tokens.secondary_label;
    }

    /// A row measure given at the default interface size, grown with the one
    /// the app published, to a whole point: the pitch of a list whose rows
    /// the app draws itself (a log's, a table of its own), so they grow as
    /// ziggui's rows do.
    ///
    /// - `points`: the measure at the default size.
    /// - Returns: it scaled, to a whole point.
    pub fn scaled(points: f32) f32 {
        return @round(points * views.BuildScope.shared().fonts().uiScale());
    }

    /// A `SelectableRow`'s height now: the theme's `row_height` grown with
    /// the interface size, to a whole point. What a list of them passes as
    /// its row pitch (`VirtualList`, `ReorderableRow`).
    ///
    /// - Returns: the height, in points.
    pub fn height() f32 {
        return Self.scaled(views.BuildScope.shared().theme().metrics.row_height);
    }

    /// A `SelectableCompactRow`'s height now: the theme's `compact_row_height`
    /// grown with the interface size, to a whole point.
    ///
    /// - Returns: the height, in points.
    pub fn compactHeight() f32 {
        return Self.scaled(views.BuildScope.shared().theme().metrics.compact_row_height);
    }

    /// A row's leading symbol's size now: the theme's `row_icon_size` grown
    /// with the interface size, to a whole point.
    ///
    /// - Returns: the size, in points.
    pub fn iconSize() f32 {
        return Self.scaled(views.BuildScope.shared().theme().metrics.row_icon_size);
    }
};

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    // Nothing here does I/O to trace.
    _ = log;
}

test "selected text reads on the accent only while the list is focused" {
    views.BuildScope.shared().setTheme(renderer.MacosTheme.light);
    const tokens = views.BuildScope.shared().tokens();
    try std.testing.expectEqual(tokens.on_accent, SelectableRowStyle.selectionText(true, true));
    try std.testing.expectEqual(tokens.label, SelectableRowStyle.selectionText(true, false));
    try std.testing.expectEqual(tokens.label, SelectableRowStyle.selectionText(false, true));
}

test "row measures are the theme's at the default size and grow with the interface size" {
    const scope = views.BuildScope.shared();
    scope.setTheme(renderer.MacosTheme.light);
    defer scope.setFonts(.{});
    scope.setFonts(.{});
    try std.testing.expectEqual(@as(f32, 28), SelectableRowStyle.height());
    try std.testing.expectEqual(@as(f32, 22), SelectableRowStyle.compactHeight());
    try std.testing.expectEqual(@as(f32, 14), SelectableRowStyle.iconSize());
    scope.setFonts(.{ .ui_size = 19.5 });
    try std.testing.expectEqual(@as(f32, 42), SelectableRowStyle.height());
    try std.testing.expectEqual(@as(f32, 33), SelectableRowStyle.compactHeight());
    try std.testing.expectEqual(@as(f32, 21), SelectableRowStyle.iconSize());
}
