//! What a tap region does when tapped.

const std = @import("std");
const log = std.log.scoped(.ziggui_hit_action);
const mod = @import("module.zig");
const views = @import("../module.zig");
const renderer = @import("renderer");

/// A slider's track: a tap or drag at x sets its value.
pub const SliderTrack = struct {
    const Self = @This();

    /// The value the slider sets.
    binding: renderer.Binding(f32),

    /// The value at the track's leading end.
    min: f32,

    /// The value at its trailing end.
    max: f32,

    /// The track.
    track: renderer.Rect,

    /// The step its values land on (`SliderData.step`); 0 for any.
    step: f32 = 0,

    /// Told when a press starts and ends changing it (`SliderData.editing`), or null.
    editing: ?renderer.Binding(bool) = null,

    /// Maps an x-coordinate within the track to a value, on a step if it has one.
    ///
    /// - `self`: the track.
    /// - `x`: the pointer's x.
    /// - Returns: the value there, clamped to the track.
    pub fn valueForX(self: *const Self, x: f32) f32 {
        if (self.track.width <= 0) return self.min;
        const fraction = std.math.clamp((x - self.track.x) / self.track.width, 0, 1);
        const value = self.min + (self.max - self.min) * fraction;
        if (!(self.step > 0) or !std.math.isFinite(self.step)) return value;
        // The nearest whole step from `min`, within the range (one not a whole number of steps ends short of `max`).
        const span = self.max - self.min;
        const most = @floor(@abs(span) / self.step + 1e-4);
        const steps = std.math.clamp(@round(@abs(value - self.min) / self.step), 0, most);
        return self.min + std.math.sign(span) * steps * self.step;
    }
};

/// One of a stepper's halves: adds `delta`, clamped.
pub const StepAction = struct {
    const Self = @This();

    /// The value the stepper steps.
    binding: renderer.Binding(i64),

    /// What a tap adds.
    delta: i64,

    /// The least value.
    min: i64,

    /// The greatest value.
    max: i64,
};

/// A picker segment: a tap selects its value.
pub const SelectValue = struct {
    const Self = @This();

    /// The selection.
    binding: renderer.Binding(i64),

    /// The value a tap selects.
    value: i64,
};

/// What a hit region does when tapped. Controls bind directly to state so the
/// per-frame view value need not be captured by a closure.
pub const HitAction = union(enum) {
    const Self = @This();

    /// Call a callback.
    callback: views.Callback,
    /// Flip a switch.
    toggle: renderer.Binding(bool),
    /// Set a slider's value from a tap/drag x within its track rect.
    slider: SliderTrack,
    /// Add `delta` to a clamped integer stepper.
    step: StepAction,
    /// Focus a text field (the app is responsible for unfocusing others).
    focus: *views.TextFieldState,
    /// Focus a `TextEditor` and place the caret at the clicked point. Carries the
    /// font metrics and the text-area origin/scroll so the byte index can be
    /// resolved when performed (with only the tap point, no `Context`).
    /// The same payload also drives mouse drag-selection (see `PointerInput.drag`).
    textClick: mod.TextClick,
    /// Select a specific value (e.g. a picker segment).
    select: SelectValue,
    /// An overlay's tap-to-dismiss region: flips the overlay's binding, as
    /// `toggle` does. Its own variant so the app can tell it from content
    /// (a custom title bar still drags under it; see `WindowHitTest`).
    dismiss: renderer.Binding(bool),
    /// Arm a drag-area handler (see `View.onDrag`).
    drag: views.DragCallback,
    /// A right-click handler; never fires on a primary click (`PointerInput.tap` skips it).
    secondary: views.Callback,
    /// Press-drag text selection in a selectable rich-text view.
    textSelect: *const mod.SelectHit,
};

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    // Nothing here does I/O to trace.
    _ = log;
}

test "a stepped slider's track lands on whole steps and stays in its range" {
    const pixels = renderer.Rect{ .x = 0, .y = 0, .width = 100, .height = 4 };
    var track = SliderTrack{ .binding = undefined, .min = 0, .max = 10, .track = pixels, .step = 2.5 };
    try std.testing.expectEqual(@as(f32, 2.5), track.valueForX(30));
    try std.testing.expectEqual(@as(f32, 10), track.valueForX(100));
    // A range of 0 to 9 by 4: the trailing end is the last whole step, 8.
    track.max = 9;
    track.step = 4;
    try std.testing.expectEqual(@as(f32, 8), track.valueForX(100));
    track.step = 0;
    try std.testing.expectApproxEqAbs(@as(f32, 4.5), track.valueForX(50), 1e-5);
}
