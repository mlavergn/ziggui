//! Semantic color roles, resolved for a single `ColorScheme`.

const std = @import("std");
const log = std.log.scoped(.ziggui_palette);
const mod = @import("module.zig");
const renderer = @import("../module.zig");

/// Semantic color roles, resolved for a single `ColorScheme`. The first block
/// follows macOS's dynamic system colors; the bevel block at the end is only
/// meaningful for chiseled (Windows-9x/2000) painters and is defaulted so flat
/// themes can ignore it.
pub const Palette = struct {
    const Self = @This();

    /// The accent / tint color (macOS "System Blue" by default).
    accent: renderer.Color,
    /// Primary text/content color (labelColor).
    label: renderer.Color,
    /// Secondary text (secondaryLabelColor).
    secondary_label: renderer.Color,
    /// Tertiary text (tertiaryLabelColor).
    tertiary_label: renderer.Color,
    /// Color for content drawn on top of the accent (e.g. button text).
    on_accent: renderer.Color,
    /// Window / scene background.
    window_background: renderer.Color,
    /// Background for grouped content areas.
    secondary_background: renderer.Color,
    /// Fill for controls (text fields, etc.).
    control_background: renderer.Color,
    /// Hairline separators / dividers.
    separator: renderer.Color,
    /// Selection highlight.
    selection: renderer.Color,
    /// Destructive / error (System Red).
    destructive: renderer.Color,

    // --- Translucent "liquid glass" roles (macOS) -------------------------
    /// A subtle fill painted behind a control/row while the cursor hovers it.
    hover: renderer.Color,
    /// The bright hairline edge along the top/sides of a glass control.
    control_border: renderer.Color,
    /// A translucent tint laid over blurred content for glass panels.
    glass: renderer.Color,
    /// Fill for an unselected segmented/glass control track.
    control_track: renderer.Color,
    /// The dimming wash drawn across the window beneath a modal overlay.
    scrim: renderer.Color = renderer.Color.black.withAlpha(0.2),
    /// Neutral selected-row fill (macOS sidebar selection is grey, not accent).
    quaternary_fill: renderer.Color = renderer.Color.black.withAlpha(0.10),
    /// Sidebar pane background, when it differs from `secondary_background`
    /// (macOS sidebars are #FAFAFA light / #1A1B1B dark). Null = fall back to
    /// `secondary_background`.
    sidebar_background: ?renderer.Color = null,
    /// A field's and an editor's placeholder, when the theme sets one; null
    /// for the text each usually takes (a field's `tertiary_label`, an
    /// editor's `secondary_label`). High contrast sets it to the theme's
    /// `secondary_label` grey for both (`AppearanceSettings.withHighContrast`),
    /// so it stays grey while all other text is ink.
    placeholder: ?renderer.Color = null,
    /// A disabled control's title or glyph, when it differs from
    /// `tertiary_label` (a borderless, bar or toolbar button's; a context
    /// menu's or menu bar's disabled entry): high contrast keeps it grey while
    /// all other text is ink, so disabled never reads as enabled. Null = `tertiary_label`.
    disabled_label: ?renderer.Color = null,

    // --- Chiseled bevel roles (Windows 2000 / 9x) -------------------------
    // The 3D edge colors of the classic raised/sunken look. Defaulted so flat
    // and glass themes need not spell them out.
    /// The face color of a raised control (the button body).
    control_face: renderer.Color = renderer.Color.fromRgb8(212, 208, 200),
    /// Brightest bevel edge (outer top-left of a raised control).
    control_highlight: renderer.Color = renderer.Color.white,
    /// Light bevel edge (inner top-left).
    control_light: renderer.Color = renderer.Color.fromRgb8(223, 223, 223),
    /// Shadow bevel edge (inner bottom-right).
    control_shadow: renderer.Color = renderer.Color.fromRgb8(128, 128, 128),
    /// Darkest bevel edge (outer bottom-right).
    control_dark_shadow: renderer.Color = renderer.Color.fromRgb8(64, 64, 64),
    /// Label color on a raised/grey control (vs. `on_accent` for tinted ones).
    on_control: renderer.Color = renderer.Color.black,

    /// The grey a disabled control draws its title, glyph or accented part in:
    /// `disabled_label`, else `tertiary_label` (never `tertiary_label` alone
    /// where `disabled_label` is set: high contrast makes it ink).
    ///
    /// - `self`: the palette.
    /// - Returns: the color.
    pub fn disabledLabel(self: *const Self) renderer.Color {
        return self.disabled_label orelse self.tertiary_label;
    }
};

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    // Nothing here does I/O to trace.
    _ = log;
}

test "Palette: bevel tokens default for non-chiseled themes" {
    // macOS doesn't set bevel tokens, so they fall back to the struct defaults.
    try std.testing.expect(mod.MacosTheme.light.colors.control_highlight.approxEql(renderer.Color.white, 0.001));
}
