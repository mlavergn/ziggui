//! Windows 10 theme: the flat "Metro/Fluent-lite" look — solid fills, 1px
//! borders, square corners, and a single bright accent. Light & dark follow the
//! OS appearance.

const std = @import("std");
const log = std.log.scoped(.ziggui_windows10_theme);
const mod = @import("module.zig");
const renderer = @import("../module.zig");

/// The Windows 10 theme family: its painter and its light and dark themes.
pub const Windows10Theme = struct {
    const Self = @This();

    /// Segoe UI scale: clean, slightly larger than the Win2000 shell.
    const typography = mod.Typography{
        .large_title = .{ .size = 24, .weight = .light },
        .title = .{ .size = 20, .weight = .regular },
        .title2 = .{ .size = 16, .weight = .regular },
        .title3 = .{ .size = 14, .weight = .semibold },
        .headline = .{ .size = 13, .weight = .semibold },
        .body = .{ .size = 13, .weight = .regular },
        .callout = .{ .size = 12, .weight = .regular },
        .subheadline = .{ .size = 12, .weight = .regular },
        .footnote = .{ .size = 11, .weight = .regular },
        .caption = .{ .size = 11, .weight = .regular },
        .caption2 = .{ .size = 10, .weight = .regular },
    };

    /// Flat and square, with a comfortable control height.
    const metrics = mod.Metrics{
        .corner_radius = 0,
        .control_corner_radius = 2,
        .control_group_corner_radius = 2,
        .panel_corner_radius = 0,
        .selection_corner_radius = 0,
        .window_corner_radius = 0,
        .control_height = 26,
        .hairline = 1,
    };

    /// The flat chrome painter.
    pub const painter = mod.Painter{
        .title_bar = Self.titleBar,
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

    /// Windows 10 light.
    pub const light = mod.Theme{
        .name = "Windows 10",
        .scheme = .light,
        .typography = Self.typography,
        .metrics = Self.metrics,
        .menu_picker = mod.MenuPickerLook.windows10,
        .painter = Self.painter,
        .colors = .{
            .accent = renderer.Color.fromRgb8(0, 120, 215), // Windows 10 blue
            .label = renderer.Color.fromRgb8(0, 0, 0),
            .secondary_label = renderer.Color.fromRgb8(96, 96, 96),
            .tertiary_label = renderer.Color.fromRgb8(140, 140, 140),
            .on_accent = renderer.Color.white,
            .window_background = renderer.Color.fromRgb8(240, 240, 240),
            .secondary_background = renderer.Color.fromRgb8(230, 230, 230),
            .control_background = renderer.Color.white,
            .separator = renderer.Color.fromRgb8(204, 204, 204),
            .selection = renderer.Color.fromRgb8(0, 120, 215),
            .destructive = renderer.Color.fromRgb8(232, 17, 35),
            .hover = renderer.Color.fromRgb8(229, 241, 251), // Win10 hover wash
            .control_border = renderer.Color.fromRgb8(173, 173, 173),
            .glass = renderer.Color.white.withAlpha(0.8),
            .control_track = renderer.Color.fromRgb8(225, 225, 225),
        },
    };

    /// Windows 10 dark.
    pub const dark = mod.Theme{
        .name = "Windows 10",
        .scheme = .dark,
        .typography = Self.typography,
        .metrics = Self.metrics,
        .menu_picker = mod.MenuPickerLook.windows10,
        .painter = Self.painter,
        .colors = .{
            .accent = renderer.Color.fromRgb8(96, 205, 255), // brighter accent on dark
            .label = renderer.Color.white,
            .secondary_label = renderer.Color.white.withAlpha(0.6),
            .tertiary_label = renderer.Color.white.withAlpha(0.4),
            .on_accent = renderer.Color.fromRgb8(0, 0, 0),
            .window_background = renderer.Color.fromRgb8(32, 32, 32),
            .secondary_background = renderer.Color.fromRgb8(43, 43, 43),
            .control_background = renderer.Color.fromRgb8(51, 51, 51),
            .separator = renderer.Color.fromRgb8(80, 80, 80),
            .selection = renderer.Color.fromRgb8(0, 120, 215),
            .destructive = renderer.Color.fromRgb8(255, 99, 71),
            .hover = renderer.Color.white.withAlpha(0.08),
            .control_border = renderer.Color.fromRgb8(96, 96, 96),
            .glass = renderer.Color.fromRgb8(43, 43, 43).withAlpha(0.85),
            .control_track = renderer.Color.fromRgb8(60, 60, 60),
        },
    };

    // -------------------------------------------------------------------------
    // Painter — flat fills + 1px borders
    // -------------------------------------------------------------------------

    /// `Painter.button`.
    ///
    /// - `surface`: where to draw, with the theme's palette and scheme.
    /// - `rect`: the button's frame.
    /// - `role`: the button's role.
    /// - `state`: its state: hovered, pressed, focused, disabled.
    /// - Returns: the color the label is drawn in; propagates allocation failure.
    fn button(surface: mod.Surface, rect: renderer.Rect, role: mod.ButtonRole, state: mod.ControlState) std.mem.Allocator.Error!renderer.Color {
        const radius = surface.metrics.control_corner_radius;
        if (role == .plain) return surface.palette.accent;
        if (state.disabled) {
            // Disabled, every role draws as the neutral button with a faint
            // border; the label greys over it.
            try surface.fill(rect, radius, surface.palette.control_track);
            try surface.stroke(rect, radius, 1, surface.palette.control_border.multiplyAlpha(0.5));
            return surface.palette.label;
        }
        if (role == .destructive) {
            try surface.fill(rect, radius, surface.palette.destructive);
            return surface.palette.on_accent;
        }
        if (role == .prominent) {
            // The Win10 default action is a flat accent fill.
            var background = surface.palette.accent;
            if (state.pressed) background = background.darken(0.08) else if (state.hovered) background = background.lighten(0.06);
            try surface.fill(rect, radius, background);
            return surface.palette.on_accent;
        }
        // Default Win10 buttons are a neutral fill with a flat border; the accent is
        // reserved for the hover/focus border.
        try surface.fill(rect, radius, surface.palette.control_track);
        const border = if (state.hovered or state.focused) surface.palette.accent else surface.palette.control_border;
        try surface.stroke(rect, radius, 1, border);
        return surface.palette.label;
    }

    /// `Painter.field`.
    ///
    /// - `surface`: where to draw, with the theme's palette and scheme.
    /// - `rect`: the field's frame.
    /// - `radius`: the corner radius, in points.
    /// - `state`: its state: hovered, pressed, focused, disabled.
    /// - Returns: nothing; propagates allocation failure.
    fn field(surface: mod.Surface, rect: renderer.Rect, radius: f32, state: mod.ControlState) std.mem.Allocator.Error!void {
        // Disabled, the box takes the control grey and a faint border, never the focus.
        if (state.disabled) {
            try surface.fill(rect, radius, surface.palette.control_track);
            try surface.stroke(rect, radius, 1, surface.palette.separator.multiplyAlpha(0.5));
            return;
        }
        try surface.fill(rect, radius, surface.palette.control_background);
        const color = if (state.focused) surface.palette.accent else surface.palette.separator;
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
        const radius = surface.metrics.control_corner_radius;
        try surface.fill(rect, radius, surface.palette.control_track);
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
            // Disabled, the block loses the accent for a faint grey, its label greyed.
            const grey = surface.palette.disabledLabel();
            try surface.fill(segment.insetBy(1, 1), surface.metrics.control_corner_radius, grey.multiplyAlpha(0.35));
            return grey;
        }
        // The selected segment is a solid accent block with accent-contrast text.
        try surface.fill(segment.insetBy(1, 1), surface.metrics.control_corner_radius, surface.palette.accent);
        return surface.palette.on_accent;
    }

    /// `Painter.switch_track`.
    ///
    /// - `surface`: where to draw, with the theme's palette and scheme.
    /// - `rect`: the track's frame.
    /// - `on`: whether the switch is on.
    /// - `state`: its state: hovered, pressed, focused, disabled.
    /// - Returns: nothing; propagates allocation failure.
    fn switchTrack(surface: mod.Surface, rect: renderer.Rect, on: bool, state: mod.ControlState) std.mem.Allocator.Error!void {
        const radius = rect.height / 2;
        // Disabled, grey stands in for the accent (on) and for the outline (off).
        const grey = surface.palette.disabledLabel();
        if (on) {
            try surface.fill(rect, radius, if (state.disabled) grey else surface.palette.accent);
        } else {
            try surface.fill(rect, radius, surface.palette.control_track);
            try surface.stroke(rect, radius, 1, if (state.disabled) grey else surface.palette.label);
        }
    }

    /// `Painter.switch_knob`.
    ///
    /// - `surface`: where to draw, with the theme's palette and scheme.
    /// - `knob`: the square bounding the knob.
    /// - `on`: whether the switch is on.
    /// - `state`: its state: hovered, pressed, focused, disabled.
    /// - Returns: nothing; propagates allocation failure.
    fn switchKnob(surface: mod.Surface, knob: renderer.Rect, on: bool, state: mod.ControlState) std.mem.Allocator.Error!void {
        // A flat circular thumb: bright on the accent track, neutral on the off
        // track (grey there while disabled).
        const off_color = if (state.disabled) surface.palette.disabledLabel() else surface.palette.label;
        const color = if (on) surface.palette.on_accent else off_color;
        try surface.fillCircle(.{ .x = knob.midX(), .y = knob.midY() }, knob.width / 2, color);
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
        try surface.fill(track, track_radius, surface.palette.control_track);
        const filled = renderer.Rect{ .x = track.x, .y = track.y, .width = track.width * fraction, .height = track.height };
        // A solid accent fill and thumb; disabled, both a solid grey.
        const grey = surface.palette.disabledLabel();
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
        try surface.fill(rect, radius, surface.palette.control_track);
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
        _ = radius; // always square
        try surface.fill(rect, 0, surface.palette.control_background);
        try surface.stroke(rect, 0, 1, surface.palette.control_border);
    }

    /// Windows 11's caption with the accent off: white in light, #202020 in dark,
    /// over a hairline.
    ///
    /// - `surface`: where to draw, with the theme's palette and scheme.
    /// - `rect`: the title bar's frame.
    /// - Returns: nothing; propagates allocation failure.
    fn titleBar(surface: mod.Surface, rect: renderer.Rect) std.mem.Allocator.Error!void {
        try surface.fill(rect, 0, if (surface.scheme == .dark) renderer.Color.fromRgb8(32, 32, 32) else renderer.Color.white);
        try surface.bottomHairline(rect);
    }
};

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    // Nothing here does I/O to trace.
    _ = log;
}

test "windows10: flat with a bright accent" {
    try std.testing.expect(Windows10Theme.light.colors.accent.b > Windows10Theme.light.colors.accent.r);
    try std.testing.expectEqual(@as(f32, 2), Windows10Theme.light.metrics.control_corner_radius);
}

test "windows10: light and dark backgrounds differ" {
    try std.testing.expect(Windows10Theme.light.colors.window_background.isDark() != Windows10Theme.dark.colors.window_background.isDark());
}
