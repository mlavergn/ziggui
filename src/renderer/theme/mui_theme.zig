//! Material UI theme (Google Material Design): flat, ink-on-paper surfaces with
//! a bold primary color, 4px rounded corners, "contained" filled buttons, thin
//! tracks with circular thumbs, and outlined inputs. Light & dark follow the OS
//! appearance (Material's baseline `#1976d2` primary on light, `#90caf9` on
//! dark). The renderer has no box-shadow primitive, so elevation is suggested
//! with subtle tints/borders rather than drop shadows.

const std = @import("std");
const log = std.log.scoped(.ziggui_mui_theme);
const mod = @import("module.zig");
const renderer = @import("../module.zig");

/// The Material theme family: its painter and its light and dark themes.
pub const MuiTheme = struct {
    const Self = @This();

    /// Roboto-ish scale: Material's type ramp, scaled for a desktop UI.
    const typography = mod.Typography{
        .large_title = .{ .size = 28, .weight = .medium },
        .title = .{ .size = 24, .weight = .regular },
        .title2 = .{ .size = 20, .weight = .medium },
        .title3 = .{ .size = 18, .weight = .regular },
        .headline = .{ .size = 16, .weight = .medium },
        .body = .{ .size = 14, .weight = .regular },
        .callout = .{ .size = 14, .weight = .regular },
        .subheadline = .{ .size = 13, .weight = .regular },
        .footnote = .{ .size = 12, .weight = .regular },
        .caption = .{ .size = 12, .weight = .regular },
        .caption2 = .{ .size = 11, .weight = .regular },
    };

    /// Material rounds by 4px and uses a 36px-tall control (the spec button height).
    const metrics = mod.Metrics{
        .corner_radius = 8,
        .control_corner_radius = 4,
        .control_group_corner_radius = 4,
        .panel_corner_radius = 4,
        .selection_corner_radius = 4,
        .window_corner_radius = 0,
        .control_height = 36,
        .hairline = 1,
        .flat_icon_buttons = true,
    };

    /// The Material chrome painter.
    pub const painter = mod.Painter{
        .title_bar = Self.titleBar,
        .title_bar_foreground = Self.titleBarForeground,
        .button = Self.button,
        .field = Self.field,
        .segmented_track = Self.segmentedTrack,
        .segmented_selection = Self.segmentedSelection,
        .switch_track = Self.switchTrack,
        .switch_knob = Self.switchKnob,
        .slider = Self.slider,
        .stepper_box = Self.stepperBox,
        .progress = Self.progress,
        .panel = Self.panel,
    };

    /// Material light.
    pub const light = mod.Theme{
        .name = "Material",
        .scheme = .light,
        .typography = Self.typography,
        .metrics = Self.metrics,
        .menu_picker = mod.MenuPickerLook.material,
        .painter = Self.painter,
        .colors = .{
            .accent = renderer.Color.fromRgb8(25, 118, 210), // Material primary (#1976d2)
            .label = renderer.Color.black.withAlpha(0.87), // text primary
            .secondary_label = renderer.Color.black.withAlpha(0.60),
            .tertiary_label = renderer.Color.black.withAlpha(0.38),
            .on_accent = renderer.Color.white,
            .window_background = renderer.Color.fromRgb8(250, 250, 250), // grey 50
            .secondary_background = renderer.Color.white,
            .control_background = renderer.Color.white,
            .separator = renderer.Color.black.withAlpha(0.12), // divider
            .selection = renderer.Color.fromRgb8(25, 118, 210),
            .destructive = renderer.Color.fromRgb8(211, 47, 47), // error (#d32f2f)
            .hover = renderer.Color.black.withAlpha(0.04),
            .control_border = renderer.Color.black.withAlpha(0.23), // outlined input border
            .glass = renderer.Color.white.withAlpha(0.7),
            .control_track = renderer.Color.black.withAlpha(0.38), // switch-off track (spec)
        },
    };

    /// Material dark.
    pub const dark = mod.Theme{
        .name = "Material",
        .scheme = .dark,
        .typography = Self.typography,
        .metrics = Self.metrics,
        .menu_picker = mod.MenuPickerLook.material,
        .painter = Self.painter,
        .colors = .{
            .accent = renderer.Color.fromRgb8(144, 202, 249), // dark primary (#90caf9)
            .label = renderer.Color.white,
            .secondary_label = renderer.Color.white.withAlpha(0.70),
            .tertiary_label = renderer.Color.white.withAlpha(0.50),
            .on_accent = renderer.Color.black.withAlpha(0.87), // dark text on the light-blue primary
            .window_background = renderer.Color.fromRgb8(18, 18, 18), // Material dark background
            .secondary_background = renderer.Color.fromRgb8(30, 30, 30),
            .control_background = renderer.Color.fromRgb8(30, 30, 30), // surface (#1e1e1e)
            .separator = renderer.Color.white.withAlpha(0.12),
            .selection = renderer.Color.fromRgb8(144, 202, 249),
            .destructive = renderer.Color.fromRgb8(244, 67, 54), // error (#f44336)
            .hover = renderer.Color.white.withAlpha(0.08),
            .control_border = renderer.Color.white.withAlpha(0.23),
            .glass = renderer.Color.fromRgb8(30, 30, 30).withAlpha(0.8),
            .control_track = renderer.Color.white.withAlpha(0.3), // switch-off track (spec)
        },
    };

    // -------------------------------------------------------------------------
    // Painter — flat fills, a strong primary, circular thumbs
    // -------------------------------------------------------------------------

    /// `Painter.button`.
    ///
    /// - `surface`: where to draw, with the theme's palette and scheme.
    /// - `rect`: the button's frame.
    /// - `role`: the button's role.
    /// - `state`: its state: hovered, pressed, focused, disabled.
    /// - Returns: the color the label is drawn in; propagates allocation failure.
    fn button(surface: mod.Surface, rect: renderer.Rect, role: mod.ButtonRole, state: mod.ControlState) std.mem.Allocator.Error!renderer.Color {
        // A "text button": label-only, no container.
        if (role == .plain) return surface.palette.accent;
        const radius = surface.metrics.control_corner_radius;
        if (state.disabled) {
            // Material disables to neutral grey (action.disabledBackground), not a
            // faded primary.
            try surface.fill(rect, radius, surface.palette.label.withAlpha(0.12));
            return surface.palette.label.withAlpha(0.38);
        }
        const base = if (role == .destructive) surface.palette.destructive else surface.palette.accent;
        // Material darkens the container on hover (an action-state overlay).
        const fill_color = if (state.hovered) base.darken(0.08) else base;
        try surface.fill(rect, radius, fill_color);
        return surface.palette.on_accent;
    }

    /// `Painter.field`.
    ///
    /// - `surface`: where to draw, with the theme's palette and scheme.
    /// - `rect`: the field's frame.
    /// - `radius`: the corner radius, in points.
    /// - `state`: its state: hovered, pressed, focused, disabled.
    /// - Returns: nothing; propagates allocation failure.
    fn field(surface: mod.Surface, rect: renderer.Rect, radius: f32, state: mod.ControlState) std.mem.Allocator.Error!void {
        // The Material "outlined" text field: a thin box that thickens and tints to
        // the primary color on focus; disabled, its outline fades and takes no focus.
        try surface.fill(rect, radius, surface.palette.control_background);
        if (state.disabled) {
            try surface.stroke(rect, radius, 1, surface.palette.control_border.multiplyAlpha(0.5));
            return;
        }
        const color = if (state.focused) surface.palette.accent else surface.palette.control_border;
        const width: f32 = if (state.focused) 2 else 1;
        try surface.stroke(rect, radius, width, color);
    }

    /// `Painter.segmented_track`.
    ///
    /// - `surface`: where to draw, with the theme's palette and scheme.
    /// - `rect`: the whole control's frame.
    /// - `state`: its state: hovered, pressed, focused, disabled.
    /// - Returns: nothing; propagates allocation failure.
    fn segmentedTrack(surface: mod.Surface, rect: renderer.Rect, state: mod.ControlState) std.mem.Allocator.Error!void {
        // A toggle-button group: an outlined container, its outline fainter while disabled.
        const radius = surface.metrics.control_corner_radius;
        try surface.fill(rect, radius, surface.palette.control_background);
        try surface.stroke(rect, radius, 1, surface.palette.control_border.multiplyAlpha(state.disabledOpacity(0.5)));
    }

    /// `Painter.segmented_selection`.
    ///
    /// - `surface`: where to draw, with the theme's palette and scheme.
    /// - `segment`: the selected segment's frame.
    /// - `state`: its state: hovered, pressed, focused, disabled.
    /// - Returns: the color the selected segment's label is drawn in; propagates allocation failure.
    fn segmentedSelection(surface: mod.Surface, segment: renderer.Rect, state: mod.ControlState) std.mem.Allocator.Error!renderer.Color {
        if (state.disabled) {
            // A disabled selected toggle button: the neutral selected wash
            // (action.selected) and disabled text, no primary.
            try surface.fill(segment.insetBy(1, 1), surface.metrics.control_corner_radius, surface.palette.label.withAlpha(0.08));
            return surface.palette.disabledLabel();
        }
        // The selected toggle button is a primary-tinted cell with primary text
        // (MUI's ToggleButton selected state).
        try surface.fill(segment.insetBy(1, 1), surface.metrics.control_corner_radius, surface.palette.accent.withAlpha(0.12));
        return surface.palette.accent;
    }

    /// `Painter.switch_track`.
    ///
    /// - `surface`: where to draw, with the theme's palette and scheme.
    /// - `rect`: the track's frame.
    /// - `on`: whether the switch is on.
    /// - `state`: its state: hovered, pressed, focused, disabled.
    /// - Returns: nothing; propagates allocation failure.
    fn switchTrack(surface: mod.Surface, rect: renderer.Rect, on: bool, state: mod.ControlState) std.mem.Allocator.Error!void {
        // The Material switch is a thin track the thumb overhangs — not a full-
        // height iOS pill. On tints to a translucent primary; off is a grey wash.
        // Disabled, the track drops to 12% opacity, as MUI's does.
        const track_height: f32 = 14;
        const track = renderer.Rect{ .x = rect.x + 2, .y = rect.midY() - track_height / 2, .width = rect.width - 4, .height = track_height };
        const color = if (state.disabled)
            (if (on) surface.palette.accent.withAlpha(0.12) else surface.palette.control_track.multiplyAlpha(0.32))
        else if (on) surface.palette.accent.withAlpha(0.5) else surface.palette.control_track;
        try surface.fill(track, track_height / 2, color);
    }

    /// `Painter.switch_knob`.
    ///
    /// - `surface`: where to draw, with the theme's palette and scheme.
    /// - `knob`: the square bounding the knob.
    /// - `on`: whether the switch is on.
    /// - `state`: its state: hovered, pressed, focused, disabled.
    /// - Returns: nothing; propagates allocation failure.
    fn switchKnob(surface: mod.Surface, knob: renderer.Rect, on: bool, state: mod.ControlState) std.mem.Allocator.Error!void {
        // The thumb is wider than the track. On: solid primary. Off: a pale disc
        // with a hairline border standing in for the spec's elevation shadow.
        // Disabled, MUI's thumbs: the primary lightened (darkened in dark), the
        // off disc grey 100 (grey 600 in dark).
        const radius = knob.width / 2;
        const in_dark = surface.scheme == .dark;
        const on_thumb = if (!state.disabled) surface.palette.accent else if (in_dark) surface.palette.accent.darken(0.55) else surface.palette.accent.lighten(0.62);
        const off_thumb = if (state.disabled)
            (if (in_dark) renderer.Color.fromRgb8(117, 117, 117) else renderer.Color.fromRgb8(245, 245, 245))
        else if (in_dark) renderer.Color.fromRgb8(189, 189, 189) else renderer.Color.white;
        const color = if (on) on_thumb else off_thumb;
        try surface.fillCircle(.{ .x = knob.midX(), .y = knob.midY() }, radius, color);
        if (!on) try surface.stroke(knob, radius, 1, surface.palette.control_border);
    }

    /// `Painter.slider`.
    ///
    /// - `surface`: where to draw, with the theme's palette and scheme.
    /// - `track`: the unfilled track's frame.
    /// - `fraction`: how much is filled, 0 to 1.
    /// - `knob`: the square bounding the knob.
    /// - `state`: its state: hovered, pressed, focused, disabled.
    /// - Returns: nothing; propagates allocation failure.
    fn slider(surface: mod.Surface, track: renderer.Rect, fraction: f32, knob: renderer.Rect, state: mod.ControlState) std.mem.Allocator.Error!void {
        const track_radius = track.height / 2;
        // An unfilled rail in a faded primary, a solid primary fill, a primary
        // thumb; disabled, Material greys all three, the thumb opaque.
        const grey = surface.palette.disabledLabel();
        const rail = if (state.disabled) grey.multiplyAlpha(0.38) else surface.palette.accent.withAlpha(0.38);
        try surface.fill(track, track_radius, rail);
        const filled = renderer.Rect{ .x = track.x, .y = track.y, .width = track.width * fraction, .height = track.height };
        try surface.fill(filled, track_radius, if (state.disabled) grey else surface.palette.accent);
        const thumb = if (state.disabled) grey.over(surface.palette.window_background) else surface.palette.accent;
        try surface.fillCircle(.{ .x = knob.midX(), .y = knob.midY() }, knob.width / 2, thumb);
    }

    /// `Painter.stepper_box`.
    ///
    /// - `surface`: where to draw, with the theme's palette and scheme.
    /// - `rect`: the box's frame.
    /// - `state`: its state: hovered, pressed, focused, disabled.
    /// - Returns: nothing; propagates allocation failure.
    fn stepperBox(surface: mod.Surface, rect: renderer.Rect, state: mod.ControlState) std.mem.Allocator.Error!void {
        const radius = surface.metrics.control_corner_radius;
        try surface.fill(rect, radius, surface.palette.control_background);
        try surface.stroke(rect, radius, 1, surface.palette.control_border.multiplyAlpha(state.disabledOpacity(0.5)));
    }

    /// `Painter.progress`.
    ///
    /// - `surface`: where to draw, with the theme's palette and scheme.
    /// - `rect`: the bar's frame.
    /// - `fraction`: how much is filled, 0 to 1.
    /// - Returns: nothing; propagates allocation failure.
    fn progress(surface: mod.Surface, rect: renderer.Rect, fraction: f32) std.mem.Allocator.Error!void {
        const radius = rect.height / 2;
        try surface.fill(rect, radius, surface.palette.accent.withAlpha(0.3));
        const filled = renderer.Rect{ .x = rect.x, .y = rect.y, .width = rect.width * std.math.clamp(fraction, 0, 1), .height = rect.height };
        try surface.fill(filled, radius, surface.palette.accent);
    }

    /// `Painter.panel`.
    ///
    /// - `surface`: where to draw, with the theme's palette and scheme.
    /// - `rect`: the panel's frame.
    /// - `radius`: the corner radius, in points.
    /// - `kind`: a modal (sheet, alert), or a popover or menu.
    /// - Returns: nothing; propagates allocation failure.
    fn panel(surface: mod.Surface, rect: renderer.Rect, radius: f32, kind: mod.PanelKind) std.mem.Allocator.Error!void {
        _ = kind; // one panel style fits all in this family
        // A raised surface (card/menu/dialog). No shadow primitive, so a thin border
        // grounds it against the background.
        try surface.fill(rect, radius, surface.palette.control_background);
        try surface.stroke(rect, radius, 1, surface.palette.separator);
    }

    /// A Material top app bar: the accent (primary) color.
    ///
    /// - `surface`: where to draw, with the theme's palette and scheme.
    /// - `rect`: the title bar's frame.
    /// - Returns: nothing; propagates allocation failure.
    fn titleBar(surface: mod.Surface, rect: renderer.Rect) std.mem.Allocator.Error!void {
        try surface.fill(rect, 0, surface.palette.accent);
    }

    /// Content on the app bar takes the on-accent color.
    ///
    /// - `palette`: the theme's colors.
    /// - Returns: the color.
    fn titleBarForeground(palette: *const mod.Palette) renderer.Color {
        return palette.on_accent;
    }
};

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    // Nothing here does I/O to trace.
    _ = log;
}

test "mui: material blue primary and 4px controls" {
    try std.testing.expect(MuiTheme.light.colors.accent.b > MuiTheme.light.colors.accent.r);
    try std.testing.expectEqual(@as(f32, 4), MuiTheme.light.metrics.control_corner_radius);
}

test "mui: light and dark backgrounds differ" {
    try std.testing.expect(MuiTheme.light.colors.window_background.isDark() != MuiTheme.dark.colors.window_background.isDark());
}

test "mui: dark mode uses dark text on the light primary" {
    try std.testing.expect(MuiTheme.dark.colors.on_accent.isDark());
}
