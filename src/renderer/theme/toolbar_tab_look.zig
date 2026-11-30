//! How a theme family draws a settings window's toolbar of tabs (SwiftUI's
//! `Settings { TabView }` on macOS): the selected tab's tint, the tabs'
//! padding and spacing, and the band's insets.

const std = @import("std");
const log = std.log.scoped(.ziggui_toolbar_tab_look);

/// How a settings toolbar's tabs look in a theme family.
pub const ToolbarTabLook = struct {
    const Self = @This();

    /// The flat macOS look (`MacosLook.flat`), as macOS 27 draws: the tabs closer together; while the window is key the band
    /// is the window's own color, unruled, and the selected tab in the
    /// accent; inactive, the bar color, ruled, and every tab dimmed (sampled).
    pub const macos_flat: Self = .{
        .follows_key = true,
        .padding_x = 6,
        .padding_top = 6,
        .padding_bottom = 5.5,
        .spacing = 1.5,
        .icon_label_gap = 1.5,
        .corner_radius = 10,
        .min_width = 48,
        .band_top = 7.5,
        .title_gap = 8,
        .band_bottom = 7.5,
        .page_top = 20.5,
    };

    /// The selected tab's symbol and title in the accent; else the label color.
    tinted: bool = true,
    /// The band follows the window's key state, as the flat macOS look
    /// (macOS 27) draws a toolbar: key, the window's own color with no hairline below; inactive,
    /// the bar color and its hairline, the selected tab in the secondary label
    /// color on a fainter highlight, the other tabs' titles in the tertiary.
    follows_key: bool = false,
    /// A tab's inset either side of its title.
    padding_x: f32 = 9,
    /// A tab's inset above its symbol.
    padding_top: f32 = 5,
    /// A tab's inset below its title.
    padding_bottom: f32 = 4,
    /// Between two tabs.
    spacing: f32 = 2,
    /// Between a tab's symbol and its title.
    icon_label_gap: f32 = 3,
    /// The selected tab's highlight's corner radius.
    corner_radius: f32 = 7,
    /// A tab's least width, however short its title.
    min_width: f32 = 64,
    /// Above the window's title.
    band_top: f32 = 10,
    /// Between the title and the tabs.
    title_gap: f32 = 8,
    /// Below the tabs, above the hairline.
    band_bottom: f32 = 8,
    /// Between the hairline and the selected tab's page.
    page_top: f32 = 16,
};

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    // Nothing here does I/O to trace.
    _ = log;
}

test "the flat macOS look's tabs follow the window's key state and sit tighter than the default" {
    const default: ToolbarTabLook = .{};
    try std.testing.expect(!default.follows_key and ToolbarTabLook.macos_flat.follows_key);
    try std.testing.expect(ToolbarTabLook.macos_flat.padding_x < default.padding_x);
}
