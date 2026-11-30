//! How a `NavigationSplitView` draws its sidebar, as SwiftUI's
//! `.navigationSplitViewStyle()` chooses it.

const std = @import("std");
const log = std.log.scoped(.ziggui_navigation_split_view_style);

/// How a `NavigationSplitView` draws its sidebar (its options' `style`).
pub const NavigationSplitViewStyle = enum {
    const Self = @This();

    /// A column filled with the sidebar's color, a hairline between it and
    /// the detail.
    automatic,
    /// The macOS 26 inset sidebar: a rounded Liquid Glass panel set in from
    /// the window's edges, no hairline, the detail over the same window
    /// background (the look of chat and notes apps). Pair with
    /// `SidebarStyled(…, .prominent)` for accent-selected rows.
    inset,
};

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    // Nothing here does I/O to trace.
    _ = log;
}
