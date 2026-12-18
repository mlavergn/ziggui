//! macOS theme (light & dark) in its two looks (`MacosLook`): macOS 26's
//! "Liquid Glass" — translucent surfaces, vertical gradient sheens, and bright
//! edge rims — and macOS 27's flat controls (`FlatPainter`). The painters draw
//! the chrome; palette values approximate macOS's dynamic system colors and the
//! SF Pro type scale. No Apple assets are used — only color/size tokens.

const std = @import("std");
const log = std.log.scoped(.ziggui_macos_theme);
const mod = @import("module.zig");
const renderer = @import("../module.zig");

/// macOS 27's flat chrome (`MacosLook.flat`): buttons and pop-up buttons
/// are translucent fills with no shadow or rim, fields are filled without a
/// border, a segmented control's selection is a grey pill rather than the
/// accent, toolbar groups are flat capsules, and settings sections are
/// rounded cards a step above the window. Every value was sampled from
/// Inferise Code (SwiftUI, macOS 27) at 2x; switches, sliders, steppers and
/// progress bars are drawn as Liquid Glass draws them.
const FlatPainter = struct {
    const Self = @This();

    /// A control's flat fill: white on dark, black on light, at the alpha
    /// macOS 27 draws buttons and pop-up buttons with.
    ///
    /// - `surface`: where it draws, for the scheme.
    /// - `alpha`: the fill's alpha.
    /// - Returns: the color.
    fn wash(surface: mod.Surface, alpha: f32) renderer.Color {
        return if (surface.scheme == .light) renderer.Color.black.withAlpha(alpha * 0.7) else renderer.Color.white.withAlpha(alpha);
    }

    /// `Painter.button`: a flat rounded fill, no shadow or rim; prominent and
    /// destructive buttons in their tint.
    ///
    /// - `surface`: where to draw, with the theme's palette and scheme.
    /// - `rect`: the button's frame.
    /// - `role`: the button's role.
    /// - `state`: its state: hovered, pressed, focused, disabled.
    /// - Returns: the color the label is drawn in; propagates allocation failure.
    fn button(surface: mod.Surface, rect: renderer.Rect, role: mod.ButtonRole, state: mod.ControlState) std.mem.Allocator.Error!renderer.Color {
        const radius = @min(surface.metrics.control_corner_radius, rect.height / 2);
        switch (role) {
            .plain => return surface.palette.secondary_label,
            .normal => {
                const alpha: f32 = if (state.disabled) 0.05 else if (state.pressed) 0.16 else if (state.hovered) 0.13 else 0.10;
                try surface.fill(rect, radius, Self.wash(surface, alpha));
                return if (state.disabled) surface.palette.tertiary_label else surface.palette.label;
            },
            .prominent, .destructive => {
                var tint = if (role == .prominent) surface.palette.accent else surface.palette.destructive;
                if (state.pressed) tint = tint.darken(0.08) else if (state.hovered) tint = tint.lighten(0.06);
                try surface.fill(rect, radius, if (state.disabled) tint.withAlpha(0.4) else tint);
                return surface.palette.on_accent;
            },
        }
    }

    /// `Painter.field`: a filled field with no border; focused, the accent ring;
    /// disabled, a fainter fill and no ring.
    ///
    /// - `surface`: where to draw, with the theme's palette and scheme.
    /// - `rect`: the field's frame.
    /// - `radius`: the corner radius, in points.
    /// - `state`: its state: hovered, pressed, focused, disabled.
    /// - Returns: nothing; propagates allocation failure.
    fn field(surface: mod.Surface, rect: renderer.Rect, radius: f32, state: mod.ControlState) std.mem.Allocator.Error!void {
        const dim = state.disabledOpacity(0.5);
        try surface.fill(rect, radius, surface.palette.control_background.multiplyAlpha(dim));
        if (state.focused and !state.disabled) {
            // The focus color, as the Liquid Glass field's (`selection`, the accent's own once an app picks one).
            try surface.stroke(rect.insetBy(-1.5, -1.5), radius + 1.5, 3, surface.palette.selection.withAlpha(0.35));
        }
    }

    /// `Painter.segmented_track`: a flat capsule, the same while disabled (the
    /// pill and the labels show it).
    ///
    /// - `surface`: where to draw, with the theme's palette and scheme.
    /// - `rect`: the whole control's frame.
    /// - `state`: its state: hovered, pressed, focused, disabled.
    /// - Returns: nothing; propagates allocation failure.
    fn segmentedTrack(surface: mod.Surface, rect: renderer.Rect, state: mod.ControlState) std.mem.Allocator.Error!void {
        _ = state;
        try surface.fill(rect, rect.height / 2, surface.palette.control_track);
    }

    /// `Painter.segmented_selection`: a grey pill inside the track, its label
    /// in the ordinary label color (macOS 27 keeps the accent off it);
    /// disabled, the pill faded and unlifted, its label the disabled grey.
    ///
    /// - `surface`: where to draw, with the theme's palette and scheme.
    /// - `segment`: the selected segment's frame.
    /// - `state`: its state: hovered, pressed, focused, disabled.
    /// - Returns: the color the selected segment's label is drawn in; propagates allocation failure.
    fn segmentedSelection(surface: mod.Surface, segment: renderer.Rect, state: mod.ControlState) std.mem.Allocator.Error!renderer.Color {
        const pill = segment.insetBy(2, 2);
        const lit = surface.scheme == .light;
        if (state.disabled) {
            // Light: a half-white pill, no shadow; dark: the enabled pill's white at 40%.
            const pill_color = if (lit) renderer.Color.white.withAlpha(0.5) else renderer.Color.white.withAlpha(0.27 * 0.4);
            try surface.fill(pill, pill.height / 2, pill_color);
            return surface.palette.disabledLabel();
        }
        if (lit) {
            // Light: a white pill, lifted by a faint shadow.
            try surface.fill(pill.offsetBy(0, 0.5), pill.height / 2, renderer.Color.black.withAlpha(0.10));
            try surface.fill(pill, pill.height / 2, renderer.Color.white);
        } else {
            try surface.fill(pill, pill.height / 2, renderer.Color.white.withAlpha(0.27));
        }
        return surface.palette.label;
    }

    /// `Painter.panel`: sheets and alerts as opaque cards with a faint rim;
    /// popovers and menus as near-opaque material.
    ///
    /// - `surface`: where to draw, with the theme's palette and scheme.
    /// - `rect`: the panel's frame.
    /// - `radius`: the corner radius, in points.
    /// - `kind`: a modal (sheet, alert), or a popover or menu.
    /// - Returns: nothing; propagates allocation failure.
    fn panel(surface: mod.Surface, rect: renderer.Rect, radius: f32, kind: mod.PanelKind) std.mem.Allocator.Error!void {
        // A soft ambient shadow grounds the floating panel.
        var ring: f32 = 1;
        while (ring <= 4) : (ring += 1) {
            try surface.stroke(rect.insetBy(-ring, -ring), radius + ring, 2, renderer.Color.black.withAlpha(0.06 - ring * 0.012));
        }
        const lit = surface.scheme == .light;
        const rim = if (lit) renderer.Color.black.withAlpha(0.10) else renderer.Color.white.withAlpha(0.12);
        switch (kind) {
            .modal => try surface.fill(rect, radius, if (lit) renderer.Color.white else renderer.Color.fromRgb8(38, 38, 38)),
            .popover => try surface.fill(rect, radius, surface.palette.glass),
        }
        try surface.stroke(rect, radius, surface.metrics.hairline, rim);
    }

    /// The `.glassEffect()` surface (toolbar groups): a flat capsule a step
    /// above the window, no shadow or rim.
    ///
    /// - `surface`: where to draw, with the theme's palette and scheme.
    /// - `rect`: the surface's frame.
    /// - `radius`: the corner radius, in points.
    /// - Returns: nothing; propagates allocation failure.
    fn flatSurface(surface: mod.Surface, rect: renderer.Rect, radius: f32) std.mem.Allocator.Error!void {
        try surface.fill(rect, radius, Self.wash(surface, 0.075));
    }
};

/// The macOS theme family: its two looks (`MacosLook`), Liquid Glass
/// (`light`, `dark`, the default) and flat (`flat_light`, `flat_dark`), and
/// their painters.
pub const MacosTheme = struct {
    const Self = @This();

    /// macOS type scale (point sizes / weights roughly matching the system).
    const typography = mod.Typography{
        .large_title = .{ .size = 26, .weight = .bold },
        .title = .{ .size = 22, .weight = .regular },
        .title2 = .{ .size = 17, .weight = .regular },
        .title3 = .{ .size = 15, .weight = .regular },
        .headline = .{ .size = 13, .weight = .semibold },
        .body = .{ .size = 13, .weight = .regular },
        .callout = .{ .size = 12, .weight = .regular },
        .subheadline = .{ .size = 11, .weight = .regular },
        .footnote = .{ .size = 10, .weight = .regular },
        .caption = .{ .size = 10, .weight = .regular },
        .caption2 = .{ .size = 10, .weight = .regular },
    };

    /// Layout metrics matching the native macOS 26 control sizes (sampled).
    const metrics = mod.Metrics{
        // Buttons/segmented controls are 24pt tall on macOS 26.
        .control_height = 24,
        // Form buttons are *moderately* rounded (~5pt at 24pt height) — only
        // toolbar pills are capsules.
        .control_corner_radius = 5.5,
        // Sheets/alerts round at ~20pt; sidebar selection at 6pt.
        .panel_corner_radius = 20,
        .selection_corner_radius = 6,
    };

    // -------------------------------------------------------------------------
    // Painter — the Liquid Glass look
    // -------------------------------------------------------------------------
    //
    // Every value here was sampled from real macOS 26 (Tahoe) screenshots of the
    // same controls rendered by SwiftUI (`tools/parity/RefGallery.swift`), so the
    // painter reproduces what the OS actually draws rather than an interpretation:
    // flat fills (no gradients), a soft drop shadow that floats each capsule, a
    // one-pixel specular line under the top edge of tinted controls, and the dual
    // blues — `accent` (#007AFF) for prominent buttons vs `selection` (#3478F6,
    // AppKit's controlAccentColor) for switches/segmented chips/slider fills.
    // Raised glass still begins with a `backdropBlur` so controls genuinely frost
    // scrolled content beneath them (over a flat background the blur is a no-op).

    /// Backdrop frost strength for raised glass controls.
    const control_sigma: f32 = 4;
    /// Frost for popover/menu material panels.
    const popover_sigma: f32 = 18;
    /// A switch knob's width over its height (macOS 26 and later: 22 by 13 points).
    const knob_aspect: f32 = 22.0 / 13.0;

    /// The Liquid Glass chrome painter.
    pub const painter = mod.Painter{
        .button = Self.button,
        .field = Self.field,
        .glass_surface = Self.glassSurface,
        .segmented_track = Self.segmentedTrack,
        .segmented_selection = Self.segmentedSelection,
        .switch_track = Self.switchTrack,
        .switch_knob = Self.switchKnob,
        .slider = Self.slider,
        .stepper_box = Self.stepperBox,
        .progress = Self.progress,
        .panel = Self.panel,
    };

    // Palette values sampled from native macOS 26 captures (see the painter notes).

    /// macOS light.
    pub const light = mod.Theme{
        .name = "macOS",
        .scheme = .light,
        .typography = Self.typography,
        .painter = Self.painter,
        .metrics = Self.metrics,
        .menu_picker = mod.MenuPickerLook.macos,
        .colors = .{
            .accent = renderer.Color.fromRgb8(1, 121, 254), // systemBlue (glassProminent fill)
            .label = renderer.Color.black.withAlpha(0.85), // labelColor
            .secondary_label = renderer.Color.fromRgb8(122, 122, 122),
            .tertiary_label = renderer.Color.black.withAlpha(0.26),
            .on_accent = renderer.Color.white,
            // Grouped content: a white window with slightly darker rows/cards.
            .window_background = renderer.Color.white,
            .secondary_background = renderer.Color.fromRgb8(247, 247, 247),
            .control_background = renderer.Color.white,
            .separator = renderer.Color.black.withAlpha(0.08),
            // controlAccentColor — switches, segmented chips, slider/progress fills.
            .selection = renderer.Color.fromRgb8(52, 120, 246),
            .destructive = renderer.Color.fromRgb8(255, 61, 65), // sampled glassProminent red
            // Liquid Glass
            .hover = renderer.Color.black.withAlpha(0.05),
            .control_border = renderer.Color.black.withAlpha(0.08),
            .glass = renderer.Color.fromRgb8(248, 250, 251).withAlpha(0.90),
            .control_track = renderer.Color.black.withAlpha(0.075),
            .scrim = renderer.Color.black.withAlpha(0.20),
            .quaternary_fill = renderer.Color.black.withAlpha(0.12),
            .sidebar_background = renderer.Color.fromRgb8(250, 250, 250),
        },
    };

    /// macOS dark.
    pub const dark = mod.Theme{
        .name = "macOS",
        .scheme = .dark,
        .typography = Self.typography,
        .painter = Self.painter,
        .metrics = Self.metrics,
        .menu_picker = mod.MenuPickerLook.macos,
        .colors = .{
            .accent = renderer.Color.fromRgb8(0, 121, 255),
            .label = renderer.Color.white.withAlpha(0.85),
            .secondary_label = renderer.Color.fromRgb8(156, 156, 156),
            .tertiary_label = renderer.Color.white.withAlpha(0.25),
            .on_accent = renderer.Color.white,
            .window_background = renderer.Color.fromRgb8(27, 27, 27),
            .secondary_background = renderer.Color.fromRgb8(34, 34, 34),
            .control_background = renderer.Color.fromRgb8(44, 44, 44),
            .separator = renderer.Color.white.withAlpha(0.12),
            .selection = renderer.Color.fromRgb8(57, 124, 247),
            .destructive = renderer.Color.fromRgb8(255, 69, 58),
            // Liquid Glass
            .hover = renderer.Color.white.withAlpha(0.08),
            .control_border = renderer.Color.white.withAlpha(0.14),
            .glass = renderer.Color.fromRgb8(44, 44, 44).withAlpha(0.88),
            .control_track = renderer.Color.white.withAlpha(0.065),
            .scrim = renderer.Color.black.withAlpha(0.30),
            .quaternary_fill = renderer.Color.white.withAlpha(0.17),
            .sidebar_background = renderer.Color.fromRgb8(26, 27, 27),
        },
    };

    /// Layout metrics of the flat look, sampled from macOS 27: 24pt buttons
    /// and fields rounded at 6pt, 10pt cards, 8pt sheet-row selection.
    const flat_metrics = mod.Metrics{
        .control_height = 24,
        .control_corner_radius = 6,
        .corner_radius = 10,
        .panel_corner_radius = 16,
        .selection_corner_radius = 8,
        // A button with a symbol is a rounded rectangle like any other.
        .pill_icon_buttons = false,
        // And so is a control group, as TextEdit's format bar draws its groups.
        .control_group_corner_radius = 6,
        // At TextEdit's height, its cells square and flush.
        .control_group_height = 22,
        // But a toolbar's round button is a circle.
        .round_icon_buttons = true,
    };

    /// The flat painter: macOS 27's flat controls, with Liquid Glass's
    /// switch, slider, stepper and progress bar.
    pub const flat_painter = mod.Painter{
        .button = FlatPainter.button,
        .field = FlatPainter.field,
        .glass_surface = FlatPainter.flatSurface,
        .segmented_track = FlatPainter.segmentedTrack,
        .segmented_selection = FlatPainter.segmentedSelection,
        .switch_track = Self.switchTrack,
        .switch_knob = Self.switchKnob,
        .slider = Self.slider,
        .stepper_box = Self.stepperBox,
        .progress = Self.progress,
        .panel = FlatPainter.panel,
    };

    /// macOS light, flat (`MacosLook.flat`), as macOS 27 draws: macOS's white window and near-white sidebar, the
    /// fills as black at the alphas dark mode uses white at.
    pub const flat_light = mod.Theme{
        .name = "macOS",
        .scheme = .light,
        .typography = Self.typography,
        .painter = Self.flat_painter,
        .metrics = Self.flat_metrics,
        .menu_picker = mod.MenuPickerLook.macos_flat,
        .toolbar_tab = mod.ToolbarTabLook.macos_flat,
        .colors = .{
            .accent = renderer.Color.fromRgb8(0, 122, 255),
            .label = renderer.Color.black.withAlpha(0.85),
            .secondary_label = renderer.Color.black.withAlpha(0.50),
            .tertiary_label = renderer.Color.black.withAlpha(0.26),
            .on_accent = renderer.Color.white,
            .window_background = renderer.Color.white,
            // A settings section's card.
            .secondary_background = renderer.Color.fromRgb8(245, 245, 245),
            .control_background = renderer.Color.black.withAlpha(0.05),
            .separator = renderer.Color.black.withAlpha(0.10),
            .selection = renderer.Color.fromRgb8(0, 122, 255),
            .destructive = renderer.Color.fromRgb8(255, 59, 48),
            .hover = renderer.Color.black.withAlpha(0.05),
            // The composer's and a focused field's outline.
            .control_border = renderer.Color.black.withAlpha(0.12),
            .glass = renderer.Color.fromRgb8(246, 246, 246).withAlpha(0.96),
            .control_track = renderer.Color.black.withAlpha(0.06),
            .scrim = renderer.Color.black.withAlpha(0.20),
            .quaternary_fill = renderer.Color.black.withAlpha(0.08),
            .sidebar_background = renderer.Color.fromRgb8(246, 246, 246),
        },
    };

    /// macOS dark, flat (`MacosLook.flat`), as macOS 27 draws, as sampled: a #1E1E1E window, a #262626 sidebar and
    /// inspector, #252525 cards, and fills and hairlines in white.
    pub const flat_dark = mod.Theme{
        .name = "macOS",
        .scheme = .dark,
        .typography = Self.typography,
        .painter = Self.flat_painter,
        .metrics = Self.flat_metrics,
        .menu_picker = mod.MenuPickerLook.macos_flat,
        .toolbar_tab = mod.ToolbarTabLook.macos_flat,
        .colors = .{
            .accent = renderer.Color.fromRgb8(0, 122, 255),
            .label = renderer.Color.white.withAlpha(0.85),
            .secondary_label = renderer.Color.white.withAlpha(0.55),
            .tertiary_label = renderer.Color.white.withAlpha(0.25),
            .on_accent = renderer.Color.white,
            .window_background = renderer.Color.fromRgb8(30, 30, 30),
            .secondary_background = renderer.Color.fromRgb8(37, 37, 37),
            .control_background = renderer.Color.white.withAlpha(0.07),
            .separator = renderer.Color.white.withAlpha(0.10),
            .selection = renderer.Color.fromRgb8(0, 122, 255),
            .destructive = renderer.Color.fromRgb8(255, 69, 58),
            .hover = renderer.Color.white.withAlpha(0.06),
            .control_border = renderer.Color.white.withAlpha(0.13),
            .glass = renderer.Color.fromRgb8(40, 40, 40).withAlpha(0.96),
            .control_track = renderer.Color.white.withAlpha(0.065),
            .scrim = renderer.Color.black.withAlpha(0.30),
            .quaternary_fill = renderer.Color.white.withAlpha(0.08),
            .sidebar_background = renderer.Color.fromRgb8(38, 38, 38),
        },
    };

    /// The macOS theme in a look and scheme: `automatic` as the Mac it runs
    /// on draws (`MacosSystemLook`).
    ///
    /// - `look`: the look.
    /// - `scheme`: light or dark.
    /// - Returns: the theme.
    pub fn theme(look: mod.MacosLook, scheme: mod.ColorScheme) mod.Theme {
        return switch (look.resolved()) {
            .flat => if (scheme == .dark) Self.flat_dark else Self.flat_light,
            .automatic, .liquidGlass => if (scheme == .dark) Self.dark else Self.light,
        };
    }

    /// The soft drop shadow that floats a glass capsule off the surface: two
    /// offset translucent fills peeking out below the shape (drawn first, mostly
    /// covered by the fill itself). Matches the ~2pt ambient shadow under native
    /// controls.
    ///
    /// - `surface`: where to draw, with the theme's palette and scheme.
    /// - `rect`: the capsule's frame.
    /// - `radius`: the corner radius, in points.
    /// - `strength`: how dark the shadow is, 1 for a control's.
    /// - Returns: nothing; propagates allocation failure.
    fn dropShadow(surface: mod.Surface, rect: renderer.Rect, radius: f32, strength: f32) std.mem.Allocator.Error!void {
        try surface.fill(rect.offsetBy(0, 2).insetBy(-1, -1), radius + 1, renderer.Color.black.withAlpha(0.05 * strength));
        try surface.fill(rect.offsetBy(0, 1), radius, renderer.Color.black.withAlpha(0.10 * strength));
    }

    /// Neutral ("clear") Liquid Glass — the macOS 26 default control surface.
    /// Light mode: a near-white capsule with a white rim, a faint occlusion line
    /// under the top edge, and a soft shadow. Dark mode: a darker-than-backdrop
    /// fill with a brighter top rim.
    ///
    /// - `surface`: where to draw, with the theme's palette and scheme.
    /// - `rect`: the capsule's frame.
    /// - `radius`: the corner radius, in points.
    /// - `state`: its state: hovered, pressed, focused, disabled.
    /// - `dim`: the opacity it is drawn at, lower while disabled.
    /// - Returns: nothing; propagates allocation failure.
    fn clearGlass(surface: mod.Surface, rect: renderer.Rect, radius: f32, state: mod.ControlState, dim: f32) std.mem.Allocator.Error!void {
        const lit = surface.scheme == .light;
        if (state.disabled) {
            // Native disabled glass is an outline ghost: no fill, no shadow, just
            // a hairline ring with dimmed text.
            const ring = if (lit) renderer.Color.black.withAlpha(0.25) else renderer.Color.white.withAlpha(0.27);
            try surface.stroke(rect, radius, 1, ring);
            return;
        }
        try Self.dropShadow(surface, rect, radius, if (lit) 1.0 else 1.6);
        try surface.backdropBlur(rect, radius, Self.control_sigma, renderer.Color.transparent);
        const inset = @min(radius, rect.width / 2);
        if (lit) {
            try surface.fill(rect, radius, renderer.Color.white.withAlpha(0.93 * dim));
            // white rim, brightest along the sides/bottom of the capsule
            try surface.stroke(rect, radius, 1, renderer.Color.white.withAlpha(0.90 * dim));
            // faint occlusion line under the top edge
            try surface.lineSegment(
                .{ .x = rect.x + inset, .y = rect.y + 1 },
                .{ .x = rect.maxX() - inset, .y = rect.y + 1 },
                1,
                renderer.Color.black.withAlpha(0.04 * dim),
            );
        } else {
            // Dark glass *lifts* off its backdrop — a translucent white wash (a
            // toolbar pill over a near-black window reads lighter, never darker).
            try surface.fill(rect, radius, renderer.Color.white.withAlpha(0.09 * dim));
            try surface.stroke(rect, radius, 1, renderer.Color.white.withAlpha(0.07 * dim));
            // brighter refractive line along the top edge
            try surface.lineSegment(
                .{ .x = rect.x + inset, .y = rect.y + 1 },
                .{ .x = rect.maxX() - inset, .y = rect.y + 1 },
                1,
                renderer.Color.white.withAlpha(0.14 * dim),
            );
        }
        if (state.pressed) {
            try surface.fill(rect, radius, renderer.Color.black.withAlpha(0.08));
        } else if (state.hovered) {
            try surface.fill(rect, radius, surface.palette.hover);
        }
    }

    /// Tinted Liquid Glass (prominent / destructive): a flat tint capsule with a
    /// bright 1px specular under the top edge and a soft shadow — exactly how
    /// native `.glassProminent` renders at rest.
    ///
    /// - `surface`: where to draw, with the theme's palette and scheme.
    /// - `rect`: the capsule's frame.
    /// - `radius`: the corner radius, in points.
    /// - `tint`: the capsule's tint.
    /// - `state`: its state: hovered, pressed, focused, disabled.
    /// - `dim`: the opacity it is drawn at, lower while disabled.
    /// - Returns: nothing; propagates allocation failure.
    fn tintedGlass(surface: mod.Surface, rect: renderer.Rect, radius: f32, tint: renderer.Color, state: mod.ControlState, dim: f32) std.mem.Allocator.Error!void {
        var background = tint;
        if (state.pressed) background = background.darken(0.08) else if (state.hovered) background = background.lighten(0.06);
        if (!state.disabled) try Self.dropShadow(surface, rect, radius, 1);
        try surface.backdropBlur(rect, radius, Self.control_sigma, renderer.Color.transparent);
        try surface.fill(rect, radius, background.withAlpha(0.97).multiplyAlpha(dim));
        const inset = @min(radius, rect.width / 2);
        try surface.lineSegment(
            .{ .x = rect.x + inset, .y = rect.y + 0.75 },
            .{ .x = rect.maxX() - inset, .y = rect.y + 0.75 },
            1.5,
            renderer.Color.white.withAlpha(0.32 * dim),
        );
    }

    /// `Painter.button`.
    ///
    /// - `surface`: where to draw, with the theme's palette and scheme.
    /// - `rect`: the button's frame.
    /// - `role`: the button's role.
    /// - `state`: its state: hovered, pressed, focused, disabled.
    /// - Returns: the color the label is drawn in; propagates allocation failure.
    fn button(surface: mod.Surface, rect: renderer.Rect, role: mod.ButtonRole, state: mod.ControlState) std.mem.Allocator.Error!renderer.Color {
        const dim = state.disabledOpacity(0.4);
        // In-content macOS 26 buttons are gently rounded rects (~5pt), not
        // capsules — capsules are the *toolbar pill* style (see `glassSurface`).
        const radius = @min(surface.metrics.control_corner_radius, rect.height / 2);
        switch (role) {
            // Native borderless buttons render with the secondary label color.
            .plain => return surface.palette.secondary_label,
            // The everyday button is *neutral* glass with an ordinary label; only
            // prominent (default-action) and destructive buttons carry a tint.
            .normal => {
                try Self.clearGlass(surface, rect, radius, state, dim);
                return if (state.disabled) surface.palette.tertiary_label else surface.palette.label;
            },
            .prominent => {
                try Self.tintedGlass(surface, rect, radius, surface.palette.accent, state, dim);
                return surface.palette.on_accent;
            },
            .destructive => {
                try Self.tintedGlass(surface, rect, radius, surface.palette.destructive, state, dim);
                return surface.palette.on_accent;
            },
        }
    }

    /// `Painter.field`.
    ///
    /// - `surface`: where to draw, with the theme's palette and scheme.
    /// - `rect`: the field's frame.
    /// - `radius`: the corner radius, in points.
    /// - `state`: its state: hovered, pressed, focused, disabled.
    /// - Returns: nothing; propagates allocation failure.
    fn field(surface: mod.Surface, rect: renderer.Rect, radius: f32, state: mod.ControlState) std.mem.Allocator.Error!void {
        // Disabled, the well fades and takes no focus glow.
        const dim = state.disabledOpacity(0.5);
        try surface.fill(rect, radius, surface.palette.control_background.multiplyAlpha(dim));
        if (state.focused and !state.disabled) {
            // The macOS focus glow: a soft accent halo outside the ring itself.
            try surface.stroke(rect.insetBy(-1.5, -1.5), radius + 1.5, 3, surface.palette.selection.withAlpha(0.25));
            try surface.stroke(rect, radius, 2, surface.palette.selection);
        } else {
            try surface.stroke(rect, radius, surface.metrics.hairline, surface.palette.separator.multiplyAlpha(dim));
        }
    }

    /// `Painter.segmented_track`.
    ///
    /// - `surface`: where to draw, with the theme's palette and scheme.
    /// - `rect`: the whole control's frame.
    /// - `state`: its state: hovered, pressed, focused, disabled.
    /// - Returns: nothing; propagates allocation failure.
    fn segmentedTrack(surface: mod.Surface, rect: renderer.Rect, state: mod.ControlState) std.mem.Allocator.Error!void {
        // The trough stays as it is while disabled: the chip and labels show it.
        _ = state;
        // A flat translucent trough, moderately rounded (native is ~7pt at a 24pt
        // height — not a capsule), with no border.
        try surface.fill(rect, 7, surface.palette.control_track);
    }

    /// `Painter.segmented_selection`.
    ///
    /// - `surface`: where to draw, with the theme's palette and scheme.
    /// - `segment`: the selected segment's frame.
    /// - `state`: its state: hovered, pressed, focused, disabled.
    /// - Returns: the color the selected segment's label is drawn in; propagates allocation failure.
    fn segmentedSelection(surface: mod.Surface, segment: renderer.Rect, state: mod.ControlState) std.mem.Allocator.Error!renderer.Color {
        if (state.disabled) {
            // Disabled, the chip loses the accent for a faint grey, its label greyed.
            const grey = surface.palette.disabledLabel();
            try surface.fill(segment, 5.5, grey.multiplyAlpha(0.35));
            return grey;
        }
        // The selected chip fills the full track height (no inset) as a flat
        // control-accent rounded rect with a faint top specular.
        try surface.fill(segment, 5.5, surface.palette.selection);
        const inset: f32 = 6;
        try surface.lineSegment(
            .{ .x = segment.x + inset, .y = segment.y + 1 },
            .{ .x = segment.maxX() - inset, .y = segment.y + 1 },
            1,
            renderer.Color.white.withAlpha(0.25),
        );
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
        // Disabled, the whole track fades, the accent with it.
        const dim = state.disabledOpacity(0.5);
        if (on) {
            try surface.fill(rect, radius, surface.palette.selection.multiplyAlpha(dim));
        } else {
            const lit = surface.scheme == .light;
            const fill_color = if (lit) renderer.Color.black.withAlpha(0.11) else renderer.Color.white.withAlpha(0.09);
            try surface.fill(rect, radius, fill_color.multiplyAlpha(dim));
            try surface.stroke(rect, radius, surface.metrics.hairline, renderer.Color.black.withAlpha(if (lit) 0.04 else 0.15).multiplyAlpha(dim));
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
        // macOS 26 and later draw the knob as a capsule (sampled: 22 by 13
        // points in a 36 by 16 track), not a disc: it keeps the square's end
        // at the track's edge and stretches toward the track's middle.
        const stretch = knob_aspect * knob.height - knob.width;
        const capsule = renderer.Rect{ .x = if (on) knob.x - stretch else knob.x, .y = knob.y, .width = knob.width + stretch, .height = knob.height };
        const radius = capsule.height / 2;
        // a soft shadow grounds the floating knob against the track, fainter while disabled
        const shadow_alpha: f32 = if (state.disabled) 0.10 else 0.20;
        try surface.fill(.{ .x = capsule.x, .y = capsule.y + 0.75, .width = capsule.width, .height = capsule.height }, radius, renderer.Color.black.withAlpha(shadow_alpha));
        // opaque white in light and dark alike (sampled from macOS 27)
        try surface.fill(capsule, radius, renderer.Color.white);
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
        const lit = surface.scheme == .light;
        const track_radius = track.height / 2;
        const trough = if (lit) renderer.Color.black.withAlpha(0.10) else renderer.Color.white.withAlpha(0.09);
        try surface.fill(track, track_radius, trough);
        const filled = renderer.Rect{ .x = track.x, .y = track.y, .width = track.width * fraction, .height = track.height };
        const fill_color = if (state.disabled) surface.palette.disabledLabel() else surface.palette.selection;
        try surface.fill(filled, track_radius, fill_color);
        const radius = knob.width / 2;
        const shadow_alpha: f32 = if (state.disabled) 0.10 else 0.20;
        try surface.fillCircle(.{ .x = knob.midX(), .y = knob.midY() + 0.75 }, radius, renderer.Color.black.withAlpha(shadow_alpha));
        const knob_color = if (lit) renderer.Color.white else renderer.Color.white.withAlpha(0.92);
        try surface.fillCircle(.{ .x = knob.midX(), .y = knob.midY() }, radius, knob_color);
    }

    /// `Painter.stepper_box`.
    ///
    /// - `surface`: where to draw, with the theme's palette and scheme.
    /// - `rect`: the box's frame.
    /// - `state`: its state: hovered, pressed, focused, disabled.
    /// - Returns: nothing; propagates allocation failure.
    fn stepperBox(surface: mod.Surface, rect: renderer.Rect, state: mod.ControlState) std.mem.Allocator.Error!void {
        // Native steppers are a flat grey chevron column — same fill as the
        // segmented trough, no border; disabled, a fainter one.
        const dim = state.disabledOpacity(0.5);
        try surface.fill(rect, 7, surface.palette.control_track.multiplyAlpha(dim));
    }

    /// `Painter.progress`.
    ///
    /// - `surface`: where to draw, with the theme's palette and scheme.
    /// - `rect`: the bar's frame.
    /// - `fraction`: how much is filled, 0 to 1.
    /// - Returns: nothing; propagates allocation failure.
    fn progress(surface: mod.Surface, rect: renderer.Rect, fraction: f32) std.mem.Allocator.Error!void {
        const radius = rect.height / 2;
        const lit = surface.scheme == .light;
        const trough = if (lit) renderer.Color.black.withAlpha(0.10) else renderer.Color.white.withAlpha(0.09);
        try surface.fill(rect, radius, trough);
        const filled = renderer.Rect{ .x = rect.x, .y = rect.y, .width = rect.width * std.math.clamp(fraction, 0, 1), .height = rect.height };
        try surface.fill(filled, radius, surface.palette.selection);
    }

    /// `Painter.panel`.
    ///
    /// - `surface`: where to draw, with the theme's palette and scheme.
    /// - `rect`: the panel's frame.
    /// - `radius`: the corner radius, in points.
    /// - `kind`: a modal (sheet, alert), or a popover or menu.
    /// - Returns: nothing; propagates allocation failure.
    fn panel(surface: mod.Surface, rect: renderer.Rect, radius: f32, kind: mod.PanelKind) std.mem.Allocator.Error!void {
        // A wide ambient shadow halo grounds the floating panel.
        var ring: f32 = 1;
        while (ring <= 5) : (ring += 1) {
            try surface.stroke(rect.insetBy(-ring, -ring), radius + ring, 2, renderer.Color.black.withAlpha(0.06 - ring * 0.009));
        }
        const lit = surface.scheme == .light;
        switch (kind) {
            // Native sheets/alerts are *opaque* elevated panels: white in light
            // mode, near-black (#161616) with a faint rim in dark mode.
            .modal => {
                const background = if (lit) renderer.Color.white else renderer.Color.fromRgb8(22, 22, 22);
                try surface.fill(rect, radius, background);
                if (!lit) try surface.stroke(rect, radius, 1, renderer.Color.white.withAlpha(0.13));
            },
            // Popovers/menus are frosted material.
            .popover => {
                try surface.backdropBlur(rect, radius, Self.popover_sigma, surface.palette.glass);
                const rim = if (lit) renderer.Color.black.withAlpha(0.08) else renderer.Color.white.withAlpha(0.13);
                try surface.stroke(rect, radius, surface.metrics.hairline, rim);
            },
        }
    }

    /// The `.glassEffect()` surface: the same neutral clear glass as a button at
    /// rest (frost + sheen + rim + soft shadow).
    ///
    /// - `surface`: where to draw, with the theme's palette and scheme.
    /// - `rect`: the surface's frame.
    /// - `radius`: the corner radius, in points.
    /// - Returns: nothing; propagates allocation failure.
    fn glassSurface(surface: mod.Surface, rect: renderer.Rect, radius: f32) std.mem.Allocator.Error!void {
        try Self.clearGlass(surface, rect, radius, .{}, 1);
    }
};

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    // Nothing here does I/O to trace.
    _ = log;
}

test "macos: light and dark differ in background and label" {
    try std.testing.expect(!MacosTheme.light.colors.window_background.approxEql(MacosTheme.dark.colors.window_background, 0.01));
    // light label is dark-on-light; dark label is light-on-dark
    try std.testing.expect(MacosTheme.light.colors.label.isDark());
    try std.testing.expect(!MacosTheme.dark.colors.label.isDark());
}

test "macos: body font is 13pt regular" {
    try std.testing.expectEqual(@as(f32, 13), MacosTheme.light.typography.body.size);
    try std.testing.expectEqual(mod.FontWeight.regular, MacosTheme.light.typography.body.weight);
}

test "macos: accent is a recognizable blue" {
    const accent = MacosTheme.light.colors.accent;
    try std.testing.expect(accent.b > accent.r and accent.b > accent.g); // blue dominant
}

test "macos: default is light" {
    try std.testing.expectEqual(mod.ColorScheme.light, mod.Theme.default.scheme);
}

test "macos: liquid glass buttons frost their backdrop" {
    var display_list = renderer.DisplayList.init(std.testing.allocator);
    defer display_list.deinit();
    const surface = mod.Surface{ .display_list = &display_list, .palette = &MacosTheme.light.colors, .metrics = &MacosTheme.light.metrics, .scheme = .light };
    const rect = renderer.Rect{ .x = 0, .y = 0, .width = 80, .height = 28 };
    const label_color = try MacosTheme.painter.button(surface, rect, .normal, .{});
    // Neutral glass keeps the ordinary label color…
    try std.testing.expect(label_color.approxEql(MacosTheme.light.colors.label, 0.001));
    // …and draws a backdrop frost (after the drop shadow).
    var saw_blur = false;
    for (display_list.commands.items) |command| {
        if (command == .blurRect) saw_blur = true;
    }
    try std.testing.expect(saw_blur);
}

test "macos: prominent and destructive buttons are tinted glass" {
    var display_list = renderer.DisplayList.init(std.testing.allocator);
    defer display_list.deinit();
    const surface = mod.Surface{ .display_list = &display_list, .palette = &MacosTheme.light.colors, .metrics = &MacosTheme.light.metrics, .scheme = .light };
    const rect = renderer.Rect{ .x = 0, .y = 0, .width = 80, .height = 28 };
    try std.testing.expect((try MacosTheme.painter.button(surface, rect, .prominent, .{})).approxEql(MacosTheme.light.colors.on_accent, 0.001));
    try std.testing.expect((try MacosTheme.painter.button(surface, rect, .destructive, .{})).approxEql(MacosTheme.light.colors.on_accent, 0.001));
}

test "macos: popover windows are deep-frosted glass; modals are opaque" {
    var display_list = renderer.DisplayList.init(std.testing.allocator);
    defer display_list.deinit();
    const surface = mod.Surface{ .display_list = &display_list, .palette = &MacosTheme.dark.colors, .metrics = &MacosTheme.dark.metrics, .scheme = .dark };
    try MacosTheme.painter.panel(surface, .{ .x = 10, .y = 10, .width = 200, .height = 120 }, 16, .popover);
    var saw_blur = false;
    for (display_list.commands.items) |command| {
        if (command == .blurRect) {
            saw_blur = true;
            try std.testing.expect(command.blurRect.sigma > MacosTheme.control_sigma);
        }
    }
    try std.testing.expect(saw_blur);
    // A modal sheet/alert is an opaque elevated panel — no backdrop sampling.
    display_list.clearCommands();
    try MacosTheme.painter.panel(surface, .{ .x = 10, .y = 10, .width = 200, .height = 120 }, 16, .modal);
    for (display_list.commands.items) |command| try std.testing.expect(command != .blurRect);
}

test "macos flat: the dark window and sidebar are the sampled greys" {
    try std.testing.expect(MacosTheme.flat_dark.colors.window_background.approxEql(renderer.Color.fromRgb8(30, 30, 30), 0.001));
    try std.testing.expect(MacosTheme.flat_dark.colors.sidebar_background.?.approxEql(renderer.Color.fromRgb8(38, 38, 38), 0.001));
    try std.testing.expect(MacosTheme.flat_light.colors.label.isDark());
    try std.testing.expect(!MacosTheme.flat_dark.colors.label.isDark());
}

test "macos flat: buttons are flat, with no shadow or frost" {
    var display_list = renderer.DisplayList.init(std.testing.allocator);
    defer display_list.deinit();
    const surface = mod.Surface{ .display_list = &display_list, .palette = &MacosTheme.flat_dark.colors, .metrics = &MacosTheme.flat_dark.metrics, .scheme = .dark };
    const rect = renderer.Rect{ .x = 0, .y = 0, .width = 80, .height = 24 };
    const label = try MacosTheme.flat_painter.button(surface, rect, .normal, .{});
    try std.testing.expect(label.approxEql(MacosTheme.flat_dark.colors.label, 0.001));
    // One fill: no drop shadow, no backdrop blur.
    try std.testing.expectEqual(@as(usize, 1), display_list.commands.items.len);
    for (display_list.commands.items) |command| try std.testing.expect(command != .blurRect);
    try std.testing.expect((try MacosTheme.flat_painter.button(surface, rect, .prominent, .{})).approxEql(MacosTheme.flat_dark.colors.on_accent, 0.001));
}

test "macos flat: a segmented selection keeps the label color, not the accent's" {
    var display_list = renderer.DisplayList.init(std.testing.allocator);
    defer display_list.deinit();
    for ([_]mod.Theme{ MacosTheme.flat_light, MacosTheme.flat_dark }) |theme| {
        const surface = mod.Surface{ .display_list = &display_list, .palette = &theme.colors, .metrics = &theme.metrics, .scheme = theme.scheme };
        const color = try MacosTheme.flat_painter.segmented_selection(surface, .{ .x = 0, .y = 0, .width = 40, .height = 20 }, .{});
        try std.testing.expect(color.approxEql(theme.colors.label, 0.001));
    }
}

test "macos: a look picks its theme, automatic as the system draws" {
    const system = mod.MacosSystemLook.shared();
    const saved = system.look;
    defer system.look = saved;
    try std.testing.expect(MacosTheme.theme(.flat, .dark).colors.window_background.approxEql(MacosTheme.flat_dark.colors.window_background, 0.001));
    try std.testing.expect(MacosTheme.theme(.liquidGlass, .light).colors.window_background.approxEql(MacosTheme.light.colors.window_background, 0.001));
    system.set(.flat);
    try std.testing.expectEqual(mod.MenuPickerChrome.bare, MacosTheme.theme(.automatic, .light).menu_picker.chrome);
    system.set(.liquidGlass);
    try std.testing.expect(MacosTheme.theme(.automatic, .light).menu_picker.chrome != .bare);
}
