//! One page of a `TabView`.

const std = @import("std");
const log = std.log.scoped(.ziggui_tab);
const views = @import("../module.zig");
const renderer = @import("renderer");

/// One page of a `TabView` or `Settings`: a title for its tab, the content
/// shown when it is selected, and in `Settings` a symbol over the title.
pub const Tab = struct {
    const Self = @This();

    /// The tab-bar segment's title.
    label: []const u8,

    /// What the tab shows.
    content: views.View,

    /// The symbol over the title in a `Settings` toolbar (SwiftUI's
    /// `tabItem { Label(_, systemImage:) }`); a `TabView` shows none.
    icon: ?renderer.IconName = null,
    /// The hover hint on its tab in a `Settings` toolbar (`View.help`),
    /// saying what the page holds; empty for none. A `TabView` shows none.
    help: []const u8 = "",
    /// Whether a `Settings` page reaches the window's edges below the
    /// toolbar, laying out its own margins (a pane that pads itself, as a
    /// SwiftUI pane with its own `.padding()` or a split view does); false
    /// insets it by the theme's page margins.
    edge_to_edge: bool = false,
};

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    // Nothing here does I/O to trace.
    _ = log;
}
