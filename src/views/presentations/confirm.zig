//! A yes-or-no question an app asks, with an optional third answer, which
//! `ConfirmAlert` draws.

const std = @import("std");
const log = std.log.scoped(.ziggui_confirm);
const views = @import("../module.zig");

/// A question an app asks before something it cannot undo.
pub const Confirm = struct {
    const Self = @This();

    /// The question; in the app's modal memory.
    title: []const u8,
    /// A second line, or empty; in the app's modal memory.
    detail: []const u8 = "",
    /// The button that agrees ("Delete", "Discard").
    yes_label: []const u8,
    /// Whether agreeing destroys something: the agreeing button is drawn
    /// destructive, else prominent (a restart, a retry).
    destructive: bool = true,
    /// What agreeing does. The app closes the question before calling it
    /// (`ConfirmAlert`'s `on_yes`), so it runs once and never under the open question.
    on_yes: views.Callback,
    /// A third answer's button, drawn first, away from the other two, as
    /// macOS's "Don't Save"; drawn only with `on_alternate` too.
    alternate_label: []const u8 = "",
    /// What the third answer does (⌘D, Ctrl+D off macOS, by ziggui's apps'
    /// convention); the app closes the question in it. Null for none, as is
    /// an empty `alternate_label`.
    on_alternate: ?views.Callback = null,
};

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    // Nothing here does I/O to trace.
    _ = log;
}
