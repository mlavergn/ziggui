//! Presentations: a yes-or-no question's panel, the popover that opens while
//! the pointer rests on a view, and the hover hint a view's `.help` shows.

const std = @import("std");
const log = std.log.scoped(.ziggui_presentations_module);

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
pub const BuildScope = @import("../module.zig").BuildScope;
/// A push button with a role (from the views module).
pub const ButtonRoled = @import("../module.zig").ButtonRoled;
/// A type-erased tap handler (from the views module).
pub const Callback = @import("../module.zig").Callback;
/// Text made safe to draw: each invalid UTF-8 byte becomes U+FFFD (from the views module).
pub const DisplayText = @import("../module.zig").DisplayText;
/// Nothing, taking no room (from the views module).
pub const Empty = @import("../module.zig").Empty;
/// The app's millisecond clock and scrollbar fade timing (`FrameClock.shared()`) (from the views module).
pub const FrameClock = @import("../module.zig").FrameClock;
/// Children side by side (from the views module).
pub const HStack = @import("../module.zig").HStack;
/// Flexible space in a stack (from the views module).
pub const Spacer = @import("../module.zig").Spacer;
/// A headless window for the unit tests (from the views module).
pub const TestWindow = @import("../module.zig").TestWindow;
/// One line of text (from the views module).
pub const Text = @import("../module.zig").Text;
/// A node of the view tree (from the views module).
pub const View = @import("../module.zig").View;
/// Children stacked vertically (from the views module).
pub const VStack = @import("../module.zig").VStack;
/// Text that wraps to the width it is given (from the views module).
pub const WrappedText = @import("../module.zig").WrappedText;
/// What a frame is painted with (from the views module).
pub const Context = @import("../module.zig").Context;
/// A headless frame for the view engine's unit tests (from the views module).
pub const TestEnvironment = @import("../module.zig").TestEnvironment;
/// Measures and renders view trees, drawing their overlays (`render`, `renderScaled`, `measure`) (from the views module).
pub const ViewRenderer = @import("../module.zig").ViewRenderer;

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
