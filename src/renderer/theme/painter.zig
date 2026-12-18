//! A theme's drawing strategy: the vtable of chrome-drawing functions.

const std = @import("std");
const log = std.log.scoped(.ziggui_painter);
const mod = @import("module.zig");
const renderer = @import("../module.zig");

/// A vtable of chrome-drawing functions — the heart of a theme's identity. Each
/// draws only decoration (fills, borders, bevels, gradients); the view layer
/// draws labels, lays things out, and registers hit regions around them.
/// Every control's function takes its `ControlState` and draws it disabled as
/// its family does, as SwiftUI's `.disabled` does natively: no part of it in
/// the full accent, a label color it returns greyed.
pub const Painter = struct {
    const Self = @This();

    /// Draw a push-button's background/border in `rect`, then return the color
    /// its label should be drawn in (so a theme controls both at once; the view
    /// layer fades a disabled button's label further).
    ///
    /// - `surface`: where it draws.
    /// - `rect`: the button's frame.
    /// - `role`: plain, prominent, destructive and so on.
    /// - `state`: hover, press, focus, disabled.
    /// - Returns: the label's color; propagates allocation failure.
    button: *const fn (surface: mod.Surface, rect: renderer.Rect, role: mod.ButtonRole, state: mod.ControlState) std.mem.Allocator.Error!renderer.Color,
    /// Draw a text-input surface (background + border) with the given corner
    /// `radius`; `state.focused` selects the focused appearance, `state.disabled`
    /// an inert well (the view layer fades the text in it).
    ///
    /// - `surface`: where it draws.
    /// - `rect`: the field's frame.
    /// - `radius`: the corner radius.
    /// - `state`: hover, focus, disabled.
    /// - Returns: nothing; propagates allocation failure.
    field: *const fn (surface: mod.Surface, rect: renderer.Rect, radius: f32, state: mod.ControlState) std.mem.Allocator.Error!void,
    /// Draw the recessed track behind a whole segmented control.
    ///
    /// - `surface`: where it draws.
    /// - `rect`: the whole control's frame.
    /// - `state`: hover, press, focus, disabled.
    /// - Returns: nothing; propagates allocation failure.
    segmented_track: *const fn (surface: mod.Surface, rect: renderer.Rect, state: mod.ControlState) std.mem.Allocator.Error!void,
    /// Draw the highlight chip behind the selected segment (`segment`), then
    /// return the color its label should be drawn in (an accent-filled chip
    /// needs `on_accent` text; a pale chip keeps `label`). Disabled, the chip
    /// loses the accent and its label greys, as the unselected labels do.
    ///
    /// - `surface`: where it draws.
    /// - `segment`: the selected segment's frame.
    /// - `state`: hover, press, focus, disabled.
    /// - Returns: the selected label's color; propagates allocation failure.
    segmented_selection: *const fn (surface: mod.Surface, segment: renderer.Rect, state: mod.ControlState) std.mem.Allocator.Error!renderer.Color,
    /// Draw an on/off switch track. The sliding knob is drawn separately by
    /// `switch_knob` (the view layer owns the knob *geometry* and calls both in
    /// sequence).
    ///
    /// - `surface`: where it draws.
    /// - `rect`: the track's frame.
    /// - `on`: whether the switch is on.
    /// - `state`: hover, press, focus, disabled.
    /// - Returns: nothing; propagates allocation failure.
    switch_track: *const fn (surface: mod.Surface, rect: renderer.Rect, on: bool, state: mod.ControlState) std.mem.Allocator.Error!void,
    /// Draw the toggle's sliding thumb within `knob` (a square bounding the
    /// circular knob); `on` lets a theme tint it differently per state.
    ///
    /// - `surface`: where it draws.
    /// - `knob`: the square bounding the knob.
    /// - `on`: whether the switch is on.
    /// - `state`: hover, press, focus, disabled.
    /// - Returns: nothing; propagates allocation failure.
    switch_knob: *const fn (surface: mod.Surface, knob: renderer.Rect, on: bool, state: mod.ControlState) std.mem.Allocator.Error!void,
    /// Draw a slider: the unfilled `track`, the filled portion (`track` scaled by
    /// `fraction` in 0..1), and the handle within `knob`. Disabled, it draws
    /// none of itself in the accent: what is accented draws in
    /// `Palette.disabled_label` (else `tertiary_label`, which high contrast makes ink).
    ///
    /// - `surface`: where it draws.
    /// - `track`: the track's frame.
    /// - `fraction`: how far along the value is, 0 to 1.
    /// - `knob`: the knob's frame.
    /// - `state`: hover, press, focus, disabled.
    /// - Returns: nothing; propagates allocation failure.
    slider: *const fn (surface: mod.Surface, track: renderer.Rect, fraction: f32, knob: renderer.Rect, state: mod.ControlState) std.mem.Allocator.Error!void,
    /// Draw the +/- control box chrome (fill + border/bevel); the divider and
    /// glyph lines are drawn by the view layer, faded while disabled.
    ///
    /// - `surface`: where it draws.
    /// - `rect`: the stepper's frame.
    /// - `state`: hover, press, focus, disabled.
    /// - Returns: nothing; propagates allocation failure.
    stepper_box: *const fn (surface: mod.Surface, rect: renderer.Rect, state: mod.ControlState) std.mem.Allocator.Error!void,
    /// Draw a determinate progress bar: the track, then the filled portion
    /// (`rect` scaled by `fraction` in 0..1).
    ///
    /// - `surface`: where it draws.
    /// - `rect`: the bar's frame.
    /// - `fraction`: how much is done, 0 to 1.
    /// - Returns: nothing; propagates allocation failure.
    progress: *const fn (surface: mod.Surface, rect: renderer.Rect, fraction: f32) std.mem.Allocator.Error!void,
    /// Draw the frame (background + border/bevel) for a floating panel with the
    /// given corner `radius`: `kind` distinguishes modals (sheets/alerts) from
    /// popovers/menus so a theme can render them as different materials.
    ///
    /// - `surface`: where it draws.
    /// - `rect`: the panel's frame.
    /// - `radius`: the corner radius.
    /// - `kind`: a modal (sheet, alert) or a popover (popover, menu).
    /// - Returns: nothing; propagates allocation failure.
    panel: *const fn (surface: mod.Surface, rect: renderer.Rect, radius: f32, kind: mod.PanelKind) std.mem.Allocator.Error!void,
    /// Draw a freestanding glass surface behind arbitrary content (the
    /// `.glassEffect()` modifier — toolbar pills, floating bars, inset
    /// sidebars). Optional: themes without a glass identity fall back to a
    /// translucent `control_track` fill with a `control_border` ring.
    ///
    /// - `surface`: where it draws.
    /// - `rect`: the surface's frame.
    /// - `radius`: the corner radius.
    /// - Returns: nothing; propagates allocation failure.
    glass_surface: ?*const fn (surface: mod.Surface, rect: renderer.Rect, radius: f32) std.mem.Allocator.Error!void = null,
    /// Draw the background of an app-drawn title bar across `rect` (a window
    /// with `Config.custom_titlebar`, off macOS). Optional: unset, the window
    /// background with a hairline along the bottom. See `Theme.drawTitleBar`.
    ///
    /// - `surface`: where it draws.
    /// - `rect`: the bar's frame.
    /// - Returns: nothing; propagates allocation failure.
    title_bar: ?*const fn (surface: mod.Surface, rect: renderer.Rect) std.mem.Allocator.Error!void = null,
    /// The color text and glyphs take on that title bar. Optional: unset,
    /// `label`. Pure, so composed views read it at build time
    /// (`Theme.titleBarForeground`).
    ///
    /// - `palette`: the theme's palette.
    /// - Returns: the title's color.
    title_bar_foreground: ?*const fn (palette: *const mod.Palette) renderer.Color = null,
};

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    // Nothing here does I/O to trace.
    _ = log;
}
