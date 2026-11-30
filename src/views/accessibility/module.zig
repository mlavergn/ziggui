//! The accessibility tree a frame collects: its nodes, their roles and traits.

const std = @import("std");
const log = std.log.scoped(.ziggui_accessibility_module);

/// One node of the accessibility tree.
pub const A11yNode = @import("a11y_node.zig").A11yNode;
/// An accessibility role.
pub const A11yRole = @import("a11y_role.zig").A11yRole;
/// A view's accessibility traits (`.isButton`, `.isSelected`), after SwiftUI's.
pub const AccessibilityTraits = @import("accessibility_traits.zig").AccessibilityTraits;

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    // Nothing here does I/O to trace.
    _ = log;
    _ = @import("a11y_node.zig");
    _ = @import("a11y_role.zig");
    _ = @import("accessibility_traits.zig");
}
