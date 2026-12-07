//! Navigation: `NavigationSplitView` and its path, the sidebar, `TabView`, and
//! a browser's `TabBar`.

const std = @import("std");
const log = std.log.scoped(.ziggui_navigation_module);
const mod = @import("../module.zig");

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
pub const Binding = mod.Binding;
/// The build arena, published theme and tokens, viewport, wrap cache and link handler (`BuildScope.shared()`) (from the views module).
pub const BuildScope = mod.BuildScope;
/// One key press as an app's screens read it (from the views module).
pub const Key = mod.Key;
/// The keyboard focus (from the views module).
pub const Focus = mod.Focus;
/// What `View.onKeyPress` calls (from the views module).
pub const KeyPressCallback = mod.KeyPressCallback;
/// What a key press handler did with the key (from the views module).
pub const KeyPressResult = mod.KeyPressResult;
/// Where a list's selection goes for a motion key (from the views module).
pub const RowMotion = mod.RowMotion;
/// A push button with a role (default, cancel, destructive) (from the views module).
pub const ButtonRoled = mod.ButtonRoled;
/// A tap handler (`init` wraps a method, `action` a function, `select` a selection) (from the views module).
pub const Callback = mod.Callback;
/// A filled circle (from the views module).
pub const Circle = mod.Circle;
/// A hairline across a stack (from the views module).
pub const Divider = mod.Divider;
/// What `View.onDrag` calls (from the views module).
pub const DragCallback = mod.DragCallback;
/// A view that draws nothing (from the views module).
pub const Empty = mod.Empty;
/// Content built from the size it is laid out at (from the views module).
pub const GeometryReader = mod.GeometryReader;
/// Children side by side (from the views module).
pub const HStack = mod.HStack;
/// An icon from the icon font (from the views module).
pub const Icon = mod.Icon;
/// The icon font's glyph names (from the views module).
pub const IconName = mod.IconName;
/// A picker over a selection binding: segmented or a pop-up menu (`.pickerStyle()`) (from the views module).
pub const Picker = mod.Picker;
/// Flexible space in a stack (from the views module).
pub const Spacer = mod.Spacer;
/// Builds stack views from tuples or slices (`fromSlice` keeps its slice) (from the views module).
pub const StackBuilder = mod.StackBuilder;
/// A headless window for the unit tests (from the views module).
pub const TestWindow = mod.TestWindow;
/// One line of text (from the views module).
pub const Text = mod.Text;
/// A vertical hairline (from the views module).
pub const VDivider = mod.VDivider;
/// Children stacked vertically (from the views module).
pub const VStack = mod.VStack;
/// A node of the view tree (from the views module).
pub const View = mod.View;
/// A drawer column's min, ideal and max widths (from the views module).
pub const ColumnWidth = mod.ColumnWidth;
/// The leading or trailing side of a view (from the views module).
pub const HorizontalEdge = mod.HorizontalEdge;
/// The frame clock: the frame's time, frames asked for (from the views module).
pub const FrameClock = mod.FrameClock;
/// Routes pointer events to a frame's regions (from the views module).
pub const PointerInput = mod.PointerInput;
/// A tap button showing an icon (from the views module).
pub const IconButton = mod.IconButton;
/// Children layered front to back (from the views module).
pub const ZStack = mod.ZStack;
/// The measures every control shares (from the views module).
pub const ControlMetrics = mod.ControlMetrics;
/// A scroll view at a fixed offset (from the views module).
pub const ScrollViewOffset = mod.ScrollViewOffset;
/// A filled rectangle (from the views module).
pub const Rectangle = mod.Rectangle;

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
