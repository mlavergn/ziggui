//! Spacing, sizing, and radius metrics.

const std = @import("std");
const log = std.log.scoped(.ziggui_metrics);

/// A theme's spacing, sizing, and radius metrics.
pub const Metrics = struct {
    const Self = @This();

    /// Default spacing between elements in a stack.
    spacing: f32 = 8,
    /// Tight spacing.
    spacing_small: f32 = 4,
    /// Loose spacing.
    spacing_large: f32 = 16,
    /// Default content padding.
    padding: f32 = 8,
    /// Corner radius for cards / grouped containers.
    corner_radius: f32 = 12,
    /// Corner radius for push buttons and controls.
    control_corner_radius: f32 = 7,
    /// Corner radius of a `ControlGroup`'s pill; null draws it as a capsule
    /// (Liquid Glass's toolbar groups), else a rounded rectangle (TextEdit's
    /// format bar on macOS 27, and the other families).
    control_group_corner_radius: ?f32 = null,
    /// A `ControlGroup`'s height, its pill included: Liquid Glass's toolbar
    /// groups are 36 points (28-point items inside a 4-point inset);
    /// macOS 27's flat look draws TextEdit's format bar at 22.
    control_group_height: f32 = 36,
    /// Corner radius for large panels (sidebars, sheets, popovers).
    panel_corner_radius: f32 = 16,
    /// Standard control (button/field) height.
    control_height: f32 = 28,
    /// A list row's height at the default interface size (`SelectableRow`, a
    /// file browser's rows), which grows with the interface size, as macOS's
    /// lists and sidebars follow its text size (`SelectableRowStyle.height`).
    row_height: f32 = 28,
    /// A dense list's row height at the default interface size (`SelectableCompactRow`,
    /// a file tree), growing likewise (`SelectableRowStyle.compactHeight`).
    compact_row_height: f32 = 22,
    /// A list row's leading symbol at the default interface size, growing likewise
    /// (`SelectableRowStyle.iconSize`).
    row_icon_size: f32 = 14,
    /// Rounded selection-highlight radius for sidebar / list rows.
    selection_corner_radius: f32 = 8,
    /// Window corner radius.
    window_corner_radius: f32 = 10,
    /// Hairline thickness for separators/borders at 1x.
    hairline: f32 = 1,
    /// A normal button with a symbol beside its title is a toolbar pill
    /// (macOS 26's glass capsule, `Painter.glass_surface`); else it is drawn
    /// as any button (macOS 27's rounded rectangle).
    pill_icon_buttons: bool = true,
    /// A round icon button (a toolbar's, `DrawerToggle`) is flat, as
    /// Material's `IconButton`: the glyph alone, a circle under the pointer;
    /// else it is the family's button.
    flat_icon_buttons: bool = false,
    /// A round icon button is the family's button drawn as a circle (its
    /// corner radius half its side), as macOS 27's toolbar draws its
    /// buttons; else it keeps the family's corner radius.
    round_icon_buttons: bool = false,
    /// The chiseled look (Windows 2000): a view's own `.cornerRadius(r)` squares
    /// off and its `.border(...)` becomes a sunken bevel, so an app's cards,
    /// wells and pills match the painter's controls.
    chiseled: bool = false,

    /// A view's requested corner radius, squared off in a chiseled theme.
    ///
    /// - `self`: the metrics.
    /// - `requested`: the radius the view asks for.
    /// - Returns: the radius to draw.
    pub fn radius(self: *const Self, requested: f32) f32 {
        return if (self.chiseled) 0 else requested;
    }
};

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    // Nothing here does I/O to trace.
    _ = log;
}

test "Metrics: sensible defaults" {
    const metrics = Metrics{};
    try std.testing.expectEqual(@as(f32, 8), metrics.spacing);
    try std.testing.expectEqual(@as(f32, 7), metrics.control_corner_radius);
    // Liquid Glass rounds panels more than controls.
    try std.testing.expect(metrics.panel_corner_radius > metrics.corner_radius);
}
