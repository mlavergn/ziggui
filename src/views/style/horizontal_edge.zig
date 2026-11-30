//! A side of a view along the reading direction, as SwiftUI's `HorizontalEdge`.

const std = @import("std");
const log = std.log.scoped(.ziggui_horizontal_edge);

/// The leading or trailing side of a view (SwiftUI's `HorizontalEdge`):
/// which side a drawer opens from (`DrawerToggle`).
pub const HorizontalEdge = enum {
    const Self = @This();

    /// The side reading starts from: the left.
    leading,
    /// The side reading ends at: the right.
    trailing,
};

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    // Nothing here does I/O to trace.
    _ = log;
}
