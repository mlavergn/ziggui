//! The system's on-screen keyboard on a platform that has no other (tvOS),
//! shown while a text field holds the focus. There, SDL's text input both
//! raises the keyboard over the whole screen and hands the remote's presses
//! to UIKit (Menu then leaves the app), so it is on only while a field is
//! focused, unlike on the desktop, where the loop keeps it on throughout.

const std = @import("std");
const log = std.log.scoped(.ziggui_screen_keyboard);
const mod = @import("module.zig");
const views = @import("views");
const sdl_c = @import("sdl_c");

/// The on-screen keyboard, following the focused text field. One per
/// process (`shared`).
pub const ScreenKeyboard = struct {
    const Self = @This();

    /// Whether this OS types through an on-screen keyboard only: text input
    /// starts when a field takes the focus, never with the window.
    pub const follows_focus = mod.os_tag == .tvos;

    /// Whether the keyboard is up for a field.
    raised: bool = false,

    /// The focus's field changes (`Focus.fieldChanges`) when `follow` last
    /// looked: equal while the same field holds the focus. No field pointer
    /// is kept, so a field freed meanwhile is never mistaken for a new one.
    seen_changes: u64 = 0,

    /// The process's keyboard.
    var shared_keyboard: Self = .{};

    /// The process's keyboard.
    ///
    /// - Returns: the shared keyboard.
    pub fn shared() *Self {
        return &shared_keyboard;
    }

    /// Raises the keyboard when a field newly takes the focus and lowers it
    /// when none holds it; a no-op where text input stays on (`follows_focus`).
    /// The loop calls it each pass.
    ///
    /// - `self`: the keyboard.
    /// - `window`: the main window.
    pub fn follow(self: *Self, window: *sdl_c.SDL_Window) void {
        if (!follows_focus) return;
        const focus = views.Focus.shared();
        if (focus.fieldChanges() == self.seen_changes) return;
        self.seen_changes = focus.fieldChanges();
        self.raised = focus.focused() != null;
        if (self.raised) {
            if (!sdl_c.SDL_StartTextInput(window)) log.warn("the on-screen keyboard did not show: {s}", .{sdl_c.SDL_GetError()});
        } else {
            _ = sdl_c.SDL_StopTextInput(window);
        }
    }

    /// Notes that the person put the keyboard away (Menu, or Done): the field
    /// it was raised for gives up the focus, so the next `follow` does not
    /// raise it again; the arrows move between views once more.
    ///
    /// - `self`: the keyboard.
    pub fn hidden(self: *Self) void {
        if (!follows_focus or !self.raised) return;
        self.raised = false;
        // Still the field it was raised for: no change since `follow` looked.
        const focus = views.Focus.shared();
        if (focus.fieldChanges() == self.seen_changes) focus.clear();
    }
};

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
}

test "screen keyboard: a hidden keyboard with no field leaves the focus alone" {
    var keyboard = ScreenKeyboard{};
    keyboard.hidden();
    try std.testing.expect(!keyboard.raised);
}
