//! How a focusable view takes the keyboard focus (SwiftUI's `FocusInteractions`).

const std = @import("std");
const log = std.log.scoped(.ziggui_focus_interactions);

/// How a focusable view takes the keyboard focus (SwiftUI's
/// `FocusInteractions`, its `.focusable(interactions:)` argument as the
/// `View.focusInteractions` modifier).
pub const FocusInteractions = enum {
    const Self = @This();

    /// As `edit`: a press or Tab.
    automatic,
    /// A primary action the keyboard activates (a button, a toggle): Tab
    /// focuses it, a press leaves the focus where it was, as on macOS, and
    /// its focus ring shows only while focus came from the keyboard.
    activate,
    /// Takes the keys it is given (a list, a table, a custom view): a press
    /// or Tab focuses it.
    edit,

    /// Whether a press on the view focuses it.
    ///
    /// - `self`: the interactions.
    /// - Returns: true but for `activate`.
    pub fn takesPress(self: *const Self) bool {
        return self.* != .activate;
    }
};

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    // Nothing here does I/O to trace.
    _ = log;
}

test "only an activating view leaves a press's focus where it was" {
    const automatic: FocusInteractions = .automatic;
    const activate: FocusInteractions = .activate;
    const edit: FocusInteractions = .edit;
    try std.testing.expect(automatic.takesPress());
    try std.testing.expect(!activate.takesPress());
    try std.testing.expect(edit.takesPress());
}
