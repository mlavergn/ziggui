//! Navigation: `NavigationSplitView` and its path, the sidebar, `TabView`, and
//! a browser's `TabBar`.

const std = @import("std");
const log = std.log.scoped(.ziggui_navigation_module);

/// A sidebar | detail split with a fixed sidebar.
pub const NavigationSplitView = @import("navigation.zig").NavigationSplitView;
/// A `NavigationSplitView` whose sidebar is an inset panel.
pub const NavigationSplitViewInset = @import("navigation.zig").NavigationSplitViewInset;
/// A list row that pushes a route: its title and a trailing chevron.
pub const NavigationLink = @import("navigation.zig").NavigationLink;
/// A `NavigationLink` row led by an icon.
pub const NavigationLinkIcon = @import("navigation.zig").NavigationLinkIcon;
/// A button that pops a route.
pub const NavigationBackButton = @import("navigation.zig").NavigationBackButton;
/// A navigation stack of routes.
pub const NavigationPath = @import("navigation_path.zig").NavigationPath;
/// A sidebar list driven by a selection binding.
pub const Sidebar = @import("sidebar.zig").Sidebar;
/// A `Sidebar` with an explicit selection style.
pub const SidebarStyled = @import("sidebar.zig").SidebarStyled;
/// One row of a `Sidebar`.
pub const SidebarItem = @import("sidebar_item.zig").SidebarItem;
/// How a `Sidebar` highlights its selection.
pub const SidebarStyle = @import("sidebar_style.zig").SidebarStyle;
/// Tabs over one shown page.
pub const TabView = @import("tab_view.zig").TabView;
/// One tab of a `TabView`.
pub const Tab = @import("tab.zig").Tab;
/// A browser's tab bar: a tab per document, close buttons, a new-tab button.
pub const TabBar = @import("tab_bar.zig").TabBar;
/// One tab of a `TabBar`.
pub const TabBarItem = @import("tab_bar_item.zig").TabBarItem;
/// What a `TabBar` keeps across frames to reorder its tabs by dragging.
pub const TabBarState = @import("tab_bar_state.zig").TabBarState;

// -----------------------------------------------------------------------------
// From the views module

/// A read/write handle on a `State` (from the views module).
pub const Binding = @import("../module.zig").Binding;
/// The build arena, published theme and tokens, viewport, wrap cache and link handler (`BuildScope.shared()`) (from the views module).
pub const BuildScope = @import("../module.zig").BuildScope;
/// A push button with a role (default, cancel, destructive) (from the views module).
pub const ButtonRoled = @import("../module.zig").ButtonRoled;
/// A tap handler (`init` wraps a method, `action` a function, `select` a selection) (from the views module).
pub const Callback = @import("../module.zig").Callback;
/// A hairline across a stack (from the views module).
pub const Divider = @import("../module.zig").Divider;
/// What `View.onDrag` calls (from the views module).
pub const DragCallback = @import("../module.zig").DragCallback;
/// A view that draws nothing (from the views module).
pub const Empty = @import("../module.zig").Empty;
/// Content built from the size it is laid out at (from the views module).
pub const GeometryReader = @import("../module.zig").GeometryReader;
/// Children side by side (from the views module).
pub const HStack = @import("../module.zig").HStack;
/// An icon from the icon font (from the views module).
pub const Icon = @import("../module.zig").Icon;
/// The icon font's glyph names (from the views module).
pub const IconName = @import("../module.zig").IconName;
/// A picker over a selection binding: segmented or a pop-up menu (`.pickerStyle()`) (from the views module).
pub const Picker = @import("../module.zig").Picker;
/// Flexible space in a stack (from the views module).
pub const Spacer = @import("../module.zig").Spacer;
/// Builds stack views from tuples or slices (`fromSlice` keeps its slice) (from the views module).
pub const StackBuilder = @import("../module.zig").StackBuilder;
/// A headless window for the unit tests (from the views module).
pub const TestWindow = @import("../module.zig").TestWindow;
/// One line of text (from the views module).
pub const Text = @import("../module.zig").Text;
/// A vertical hairline (from the views module).
pub const VDivider = @import("../module.zig").VDivider;
/// Children stacked vertically (from the views module).
pub const VStack = @import("../module.zig").VStack;
/// A node of the view tree (from the views module).
pub const View = @import("../module.zig").View;

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    // Nothing here does I/O to trace.
    _ = log;
    _ = @import("navigation.zig");
    _ = @import("navigation_path.zig");
    _ = @import("sidebar.zig");
    _ = @import("sidebar_item.zig");
    _ = @import("sidebar_style.zig");
    _ = @import("tab_view.zig");
    _ = @import("tab.zig");
    _ = @import("tab_bar.zig");
    _ = @import("tab_bar_item.zig");
    _ = @import("tab_bar_state.zig");
}
