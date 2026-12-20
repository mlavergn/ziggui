//! Navigation: `NavigationSplitView` and its path, the drawers and
//! `TabView` (a sidebar's list is `List` with `ListStyle.sidebar`). A browser's `TabBar` is the window module's.

const std = @import("std");
const log = std.log.scoped(.ziggui_navigation_module);

/// A sidebar | detail split, the sidebar a drawer that shows and hides.
pub const NavigationSplitView = @import("navigation.zig").NavigationSplitView;
/// A `NavigationSplitView`'s visibility, style, fill and detail minimum.
pub const NavigationSplitViewOptions = @import("navigation_split_view_options.zig").NavigationSplitViewOptions;
/// Which of a `NavigationSplitView`'s columns show, as SwiftUI's `NavigationSplitViewVisibility`.
pub const NavigationSplitViewVisibility = @import("navigation_split_view_visibility.zig").NavigationSplitViewVisibility;
/// How a `NavigationSplitView` draws its sidebar: a column or an inset glass panel.
pub const NavigationSplitViewStyle = @import("navigation_split_view_style.zig").NavigationSplitViewStyle;
/// What a drawer keeps across frames: shown, its dragged width, its slide.
pub const DrawerState = @import("drawer_state.zig").DrawerState;
/// A drawer beside its content, as `NavigationSplitView` and `.inspector` lay them out.
pub const DrawerLayout = @import("drawer_layout.zig").DrawerLayout;
/// The round button that shows and hides a drawer.
pub const DrawerToggle = @import("drawer_toggle.zig").DrawerToggle;
/// A list row that pushes a route: its title and a trailing chevron.
pub const NavigationLink = @import("navigation.zig").NavigationLink;
/// A `NavigationLink` row led by an icon.
pub const NavigationLinkIcon = @import("navigation.zig").NavigationLinkIcon;
/// A button that pops a route.
pub const NavigationBackButton = @import("navigation.zig").NavigationBackButton;
/// A navigation stack of routes.
pub const NavigationPath = @import("navigation_path.zig").NavigationPath;
/// Tabs over one shown page.
pub const TabView = @import("tab_view.zig").TabView;
/// One tab of a `TabView`.
pub const Tab = @import("tab.zig").Tab;

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    // Nothing here does I/O to trace.
    _ = log;
}
