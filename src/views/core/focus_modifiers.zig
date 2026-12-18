//! The keyboard-focus modifiers one view carries (`.focusable`, `.focused`,
//! `.focusInteractions`, `.focusEffectDisabled`, `.onKeyPress`,
//! `.onMoveCommand`, `.onExitCommand`).

const std = @import("std");
const log = std.log.scoped(.ziggui_focus_modifiers);
const mod = @import("module.zig");
const views = @import("../module.zig");
const renderer = @import("renderer");

/// A view's keyboard-focus modifiers, kept in the build arena behind
/// `Modifiers.focus` so a view without them carries one pointer. A view
/// carrying any of them registers a `FocusRegion` as it paints: a
/// focusable one can take the focus, and its handlers (or one around a
/// focused view inside it) hear the keys.
pub const FocusModifiers = struct {
    const Self = @This();

    /// Whether the view can take the keyboard focus (`.focusable(true)`);
    /// ziggui's lists, tables and controls set it themselves.
    focusable: bool = false,

    /// How it takes the focus (`.focusInteractions`).
    interactions: views.FocusInteractions = .automatic,

    /// Whether the subtree draws no focus ring (`.focusEffectDisabled`), or
    /// null to inherit.
    effect_disabled: ?bool = null,

    /// Whether the view has the focus, kept level with it both ways (`.focused`).
    binding: ?renderer.Binding(bool) = null,

    /// What hears a key first (`.onKeyPress`): without ⌘ (Ctrl elsewhere)
    /// before the app's key handler, with ⌘ after it.
    on_key_press: ?mod.KeyPressCallback = null,

    /// A control's own keys (Space on a button, the arrows on a slider),
    /// which ziggui's controls set: heard after `on_key_press`, so an app's
    /// handler hears a key first and a key it leaves still works the control.
    control_key_press: ?mod.KeyPressCallback = null,

    /// What hears an arrow pressed alone that `on_key_press` left (`.onMoveCommand`).
    on_move_command: ?mod.MoveCommandCallback = null,

    /// What hears Esc that `on_key_press` left (`.onExitCommand`).
    on_exit_command: ?mod.Callback = null,

    /// Whether the view takes part in focus: focusable, bound, or listening for keys.
    ///
    /// - `self`: the modifiers.
    /// - Returns: true when it registers a `FocusRegion`.
    pub fn registers(self: *const Self) bool {
        return self.focusable or self.binding != null or self.on_key_press != null or self.control_key_press != null or self.on_move_command != null or self.on_exit_command != null;
    }
};

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    // Nothing here does I/O to trace.
    _ = log;
}

test "focus modifiers register a region only when they take part in focus" {
    const none: FocusModifiers = .{ .effect_disabled = true };
    try std.testing.expect(!none.registers());
    const focusable: FocusModifiers = .{ .focusable = true };
    try std.testing.expect(focusable.registers());
}
