//! Presentations: a yes-or-no question's panel, the popover that opens while
//! the pointer rests on a view, and the hover hint a view's `.help` shows.

const std = @import("std");
const log = std.log.scoped(.ziggui_presentations_module);
const mod = @import("../module.zig");

/// A question an app asks before something it cannot undo.
pub const Confirm = @import("confirm.zig").Confirm;
/// A yes-or-no question's panel, the refusal first.
pub const ConfirmAlert = @import("confirm_alert.zig").ConfirmAlert;
/// A view's details in a popover once the pointer rests on it.
pub const HoverPopover = @import("hover_popover.zig").HoverPopover;
/// Which row of a list the pointer rests on, and since when (a `HoverPopover`'s delay).
pub const HoverState = @import("hover_state.zig").HoverState;
/// The hover hint a view's `.help(text)` shows (`HelpTip.shared()`).
pub const HelpTip = @import("help_tip.zig").HelpTip;

// -----------------------------------------------------------------------------
// From the views module

/// The build arena (from the views module).
pub const BuildScope = mod.BuildScope;
/// A push button with a role (from the views module).
pub const ButtonRoled = mod.ButtonRoled;
/// A type-erased tap handler (from the views module).
pub const Callback = mod.Callback;
/// Text made safe to draw: each invalid UTF-8 byte becomes U+FFFD (from the views module).
pub const DisplayText = mod.DisplayText;
/// Nothing, taking no room (from the views module).
pub const Empty = mod.Empty;
/// The app's millisecond clock and scrollbar fade timing (`FrameClock.shared()`) (from the views module).
pub const FrameClock = mod.FrameClock;
/// Children side by side (from the views module).
pub const HStack = mod.HStack;
/// Flexible space in a stack (from the views module).
pub const Spacer = mod.Spacer;
/// A headless window for the unit tests (from the views module).
pub const TestWindow = mod.TestWindow;
/// One line of text (from the views module).
pub const Text = mod.Text;
/// A node of the view tree (from the views module).
pub const View = mod.View;
/// Children stacked vertically (from the views module).
pub const VStack = mod.VStack;
/// Text that wraps to the width it is given (from the views module).
pub const WrappedText = mod.WrappedText;
/// What a frame is painted with (from the views module).
pub const Context = mod.Context;
/// A headless frame for the view engine's unit tests (from the views module).
pub const TestEnvironment = mod.TestEnvironment;
/// Measures and renders view trees, drawing their overlays (`render`, `renderScaled`, `measure`) (from the views module).
pub const ViewRenderer = mod.ViewRenderer;

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    // Nothing here does I/O to trace.
    _ = log;
    _ = @import("confirm.zig");
    _ = @import("confirm_alert.zig");
    _ = @import("hover_popover.zig");
    _ = @import("hover_state.zig");
    _ = @import("help_tip.zig");
}
