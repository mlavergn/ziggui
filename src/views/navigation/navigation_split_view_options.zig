//! What a `NavigationSplitView` takes besides its columns: SwiftUI's labeled
//! arguments and split-view modifiers, as one struct.

const std = @import("std");
const log = std.log.scoped(.ziggui_navigation_split_view_options);
const mod = @import("module.zig");
const renderer = @import("renderer");

/// A `NavigationSplitView`'s options: SwiftUI's `columnVisibility:`
/// argument and `.navigationSplitViewStyle()`, with what ziggui adds.
pub const NavigationSplitViewOptions = struct {
    const Self = @This();

    /// Whether the sidebar shows (SwiftUI's `columnVisibility`); null shows
    /// it always. A `DrawerState`'s `visibilityBinding` makes it slide and
    /// drag; any other binding shows and hides it at once.
    column_visibility: ?renderer.Binding(mod.NavigationSplitViewVisibility) = null,
    /// How the sidebar draws.
    style: mod.NavigationSplitViewStyle = .automatic,
    /// The `.automatic` sidebar's fill; null for the theme's sidebar
    /// background (its secondary background when it has none).
    sidebar_fill: ?renderer.Color = null,
    /// Whether the `.automatic` sidebar draws a hairline toward the detail;
    /// false for none, as Xcode's navigator.
    divider: bool = true,
    /// The narrowest the detail should be, in points: never enforced in
    /// layout (the detail fits what fits), only asked of the window, whose
    /// minimum width counts it, and which widens to keep it when the sidebar
    /// opens in a window too narrow for both.
    detail_min_width: f32 = 320,
};

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    // Nothing here does I/O to trace.
    _ = log;
}
