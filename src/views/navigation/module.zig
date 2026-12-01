//! Navigation: `NavigationSplitView` and its path, the sidebar, `TabView`, and
//! a browser's `TabBar`.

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
/// One key press as an app's screens read it (from the views module).
pub const Key = @import("../module.zig").Key;
/// The keyboard focus (from the views module).
pub const Focus = @import("../module.zig").Focus;
/// What `View.onKeyPress` calls (from the views module).
pub const KeyPressCallback = @import("../module.zig").KeyPressCallback;
/// What a key press handler did with the key (from the views module).
pub const KeyPressResult = @import("../module.zig").KeyPressResult;
/// Where a list's selection goes for a motion key (from the views module).
pub const RowMotion = @import("../module.zig").RowMotion;
/// A push button with a role (default, cancel, destructive) (from the views module).
pub const ButtonRoled = @import("../module.zig").ButtonRoled;
/// A tap handler (`init` wraps a method, `action` a function, `select` a selection) (from the views module).
pub const Callback = @import("../module.zig").Callback;
/// A filled circle (from the views module).
pub const Circle = @import("../module.zig").Circle;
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
/// A drawer column's min, ideal and max widths (from the views module).
pub const ColumnWidth = @import("../module.zig").ColumnWidth;
/// The leading or trailing side of a view (from the views module).
pub const HorizontalEdge = @import("../module.zig").HorizontalEdge;
/// The frame clock: the frame's time, frames asked for (from the views module).
pub const FrameClock = @import("../module.zig").FrameClock;
/// Routes pointer events to a frame's regions (from the views module).
pub const PointerInput = @import("../module.zig").PointerInput;
/// A tap button showing an icon (from the views module).
pub const IconButton = @import("../module.zig").IconButton;
/// Children layered front to back (from the views module).
pub const ZStack = @import("../module.zig").ZStack;
/// The measures every control shares (from the views module).
pub const ControlMetrics = @import("../module.zig").ControlMetrics;
/// A scroll view at a fixed offset (from the views module).
pub const ScrollViewOffset = @import("../module.zig").ScrollViewOffset;
/// A filled rectangle (from the views module).
pub const Rectangle = @import("../module.zig").Rectangle;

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
    _ = @import("navigation_split_view_options.zig");
    _ = @import("navigation_split_view_visibility.zig");
    _ = @import("navigation_split_view_style.zig");
    _ = @import("drawer_state.zig");
    _ = @import("drawer_layout.zig");
    _ = @import("drawer_toggle.zig");
}
