//! What a Settings pane's font row (`SettingsFontRow`) shows and binds.

const std = @import("std");
const log = std.log.scoped(.ziggui_settings_font_row_options);
const views = @import("views");
const renderer = @import("renderer");

/// A font row's label, its family's pop-up and size's stepper with their
/// bindings and hints, and the face its preview line draws in.
pub const SettingsFontRowOptions = struct {
    const Self = @This();

    /// The row's label, its colon included ("Interface:").
    label: []const u8,

    /// The family's index among `names`, as the pop-up binds it.
    family: renderer.Binding(i64),

    /// The families the pop-up offers, in the build arena.
    names: []const []const u8,

    /// The family pop-up's hint.
    family_help: []const u8,

    /// The size in whole points, as the stepper binds it.
    size: renderer.Binding(i64),

    /// The smallest size the stepper offers, in points.
    min_size: f32,

    /// The largest size the stepper offers, in points.
    max_size: f32,

    /// The size stepper's hint.
    size_help: []const u8,

    /// The face the preview draws in: the family chosen at the size chosen.
    face: views.CustomFont,

    /// Whether the preview draws as monospaced text (`.monospaced()`).
    monospaced: bool = false,
};

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    // Nothing here does I/O to trace.
    _ = log;
}
