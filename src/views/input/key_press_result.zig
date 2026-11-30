//! What a key press handler did with the key (SwiftUI's `KeyPress.Result`).

const std = @import("std");
const log = std.log.scoped(.ziggui_key_press_result);

/// What a `View.onKeyPress` handler did with a key (SwiftUI's
/// `KeyPress.Result`): a key ignored goes on up the focus chain.
pub const KeyPressResult = enum {
    const Self = @This();

    /// The handler took the key; nothing else hears it.
    handled,
    /// The handler left it, for the views around the one that has the focus.
    ignored,
};

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    // Nothing here does I/O to trace.
    _ = log;
}
