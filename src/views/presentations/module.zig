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
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    // Nothing here does I/O to trace.
    _ = log;
}
