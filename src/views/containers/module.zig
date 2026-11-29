//! The containers: stacks, spacers, dividers, scroll views, the geometry
//! reader, lists, grids, tabs, navigation, menus, sidebars, radio groups,
//! tables, selectable and reorderable rows, pane headers and setting rows. View constructors
//! over the view engine in `core/`, and the types they take.

const std = @import("std");
const log = std.log.scoped(.ziggui_containers_module);

/// Children stacked vertically.
pub const VStack = @import("stacks.zig").VStack;
/// Children side by side.
pub const HStack = @import("stacks.zig").HStack;
/// Children layered front to back.
pub const ZStack = @import("stacks.zig").ZStack;
/// Children side by side, wrapping into rows as wide as offered.
pub const FlowStack = @import("stacks.zig").FlowStack;
/// A slice mapped to views, spliced into the enclosing stack.
pub const ForEach = @import("stacks.zig").ForEach;
/// Flexible space in a stack.
pub const Spacer = @import("spacer.zig").Spacer;
/// Flexible space with a least length.
pub const MinSpacer = @import("spacer.zig").MinSpacer;
/// A hairline across a stack.
pub const Divider = @import("divider.zig").Divider;
/// A vertical hairline.
pub const VDivider = @import("divider.zig").VDivider;
/// A view that draws nothing.
pub const Empty = @import("empty.zig").Empty;
/// A vertical scroll view at the top.
pub const ScrollView = @import("scroll_view.zig").ScrollView;
/// A scroll view at a fixed offset.
pub const ScrollViewOffset = @import("scroll_view.zig").ScrollViewOffset;
/// A scrolling viewport whose offset lives in a `ScrollState`.
pub const ScrollViewState = @import("scroll_view.zig").ScrollViewState;
/// A viewport that scrolls both ways, its offsets in a `ScrollState`.
pub const ScrollViewStateBoth = @import("scroll_view.zig").ScrollViewStateBoth;
/// Content built from the size it is laid out at.
pub const GeometryReader = @import("geometry_reader.zig").GeometryReader;
/// A scrolling list of divider-separated rows.
pub const List = @import("list.zig").List;
/// A grid that fills rows of a fixed column count.
pub const LazyVGrid = @import("grid.zig").LazyVGrid;
/// A grid that fills columns of a fixed row count.
pub const LazyHGrid = @import("grid.zig").LazyHGrid;
/// One tab of a `TabView`.
pub const Tab = @import("tab.zig").Tab;
/// Tabs over one shown page.
pub const TabView = @import("tab_view.zig").TabView;
/// One tab of a `TabBar`.
pub const TabBarItem = @import("tab_bar_item.zig").TabBarItem;
/// A browser's tab bar: a tab per document, close buttons, a new-tab button.
pub const TabBar = @import("tab_bar.zig").TabBar;
/// What a `TabBar` keeps across frames to reorder its tabs by dragging.
pub const TabBarState = @import("tab_bar_state.zig").TabBarState;
/// A navigation stack of routes.
pub const NavigationPath = @import("navigation_path.zig").NavigationPath;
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
/// A button that opens a popover of items.
pub const Menu = @import("menu.zig").Menu;
/// A trigger view that opens a popover of items.
pub const ContextMenu = @import("menu.zig").ContextMenu;
/// One entry of a pop-up menu, filled under the pointer.
pub const MenuItem = @import("menu.zig").MenuItem;
/// A pop-up menu's panel: its entries stacked at a fixed width.
pub const MenuList = @import("menu.zig").MenuList;
/// One option of a check list: a checkmark column before its content.
pub const CheckRow = @import("check_list.zig").CheckRow;
/// A choice's rows in a rounded group, hairlines between them.
pub const CheckList = @import("check_list.zig").CheckList;
/// An empty pane's message: a quiet title over a wrapped detail, centered.
pub const EmptyState = @import("empty_state.zig").EmptyState;
/// The notice strip: a busy mark, the last notice, and an optional action.
pub const NoticeBar = @import("notice_bar.zig").NoticeBar;
/// A pane's title row over a divider, in the accent while the pane has the keys.
pub const PaneTitle = @import("pane_title.zig").PaneTitle;
/// A form field: its label over the control, and a line of help under it.
pub const LabeledField = @import("labeled_field.zig").LabeledField;
/// A question an app asks before something it cannot undo.
pub const Confirm = @import("confirm.zig").Confirm;
/// A yes-or-no question's panel, the refusal first.
pub const ConfirmAlert = @import("confirm_alert.zig").ConfirmAlert;
/// One row of a `Sidebar`.
pub const SidebarItem = @import("sidebar_item.zig").SidebarItem;
/// How a `Sidebar` highlights its selection.
pub const SidebarStyle = @import("sidebar_style.zig").SidebarStyle;
/// A sidebar list driven by a selection binding.
pub const Sidebar = @import("sidebar.zig").Sidebar;
/// A `Sidebar` with an explicit selection style.
pub const SidebarStyled = @import("sidebar.zig").SidebarStyled;
/// A vertical group of radio buttons.
pub const RadioGroup = @import("radio_group.zig").RadioGroup;
/// A settings form in columns: labels right-aligned in one column, sections divided.
pub const Form = @import("form.zig").Form;
/// A group of a `Form`'s rows.
pub const Section = @import("form.zig").Section;
/// A `Form` row: a label in the form's label column, its controls beside it.
pub const LabeledContent = @import("form.zig").LabeledContent;
/// An app's settings: a toolbar of tabs over the selected page.
pub const Settings = @import("settings.zig").Settings;
/// The order a column is sorted in (`.forward`, `.reverse`), as SwiftUI's `SortOrder`.
pub const SortOrder = @import("sort_order.zig").SortOrder;
/// A `Table`'s sort column and order.
pub const SortColumn = @import("sort_column.zig").SortColumn;
/// One column of a `Table`.
pub const TableColumn = @import("table_column.zig").TableColumn;
/// What a `Table` selects: nothing, rows or a cell.
pub const TableSelectionMode = @import("table_state.zig").TableSelectionMode;
/// A `Table` cell, by position.
pub const TableCell = @import("table_state.zig").TableCell;
/// A ⇧-range of a `Table`'s rows, by position.
pub const TableSpan = @import("table_state.zig").TableSpan;
/// A `Table`'s row IDs, type-erased.
pub const TableIdSource = @import("table_state.zig").TableIdSource;
/// What a `Table` keeps between frames (`handleKey`, `invalidate`, the selection).
pub const TableState = @import("table_state.zig").TableState;
/// How a `Table` lays out, selects, sorts and draws its header.
pub const TableOptions = @import("table_options.zig").TableOptions;
/// How a `Table` lays its rows out: `.scrolling` or `.fitted`.
pub const TableLayout = @import("table_options.zig").TableLayout;
/// A `Table`'s context over rows of text, and the cell function that reads them.
pub const TableRows = @import("table_rows.zig").TableRows;
/// A table: a header over rows built while in view (or laid inline), with sortable, resizable columns and selection.
pub const Table = @import("table.zig").Table;
/// The colors a `SelectableRow`'s content is drawn in (`selectionText`).
pub const SelectableRowStyle = @import("selectable_row_style.zig").SelectableRowStyle;
/// A list row showing its selection and whether its list has the focus.
pub const SelectableRow = @import("selectable_row.zig").SelectableRow;
/// A `SelectableRow` of an icon, a title and a trailing value (`LabeledContent`).
pub const SelectableLabeledRow = @import("selectable_row.zig").SelectableLabeledRow;
/// A finished reorder: `from`, `to` (`apply` makes it on a slice).
pub const ReorderMove = @import("reorder_state.zig").ReorderMove;
/// What a list of `ReorderableRow`s drags (`dropIndex`, `isDragging`, `takeMove`, `cancel`).
pub const ReorderState = @import("reorder_state.zig").ReorderState;
/// A list row dragged up or down to reorder its list.
pub const ReorderableRow = @import("reorderable_row.zig").ReorderableRow;
/// One node of an outline: its key, depth and whether it can expand.
pub const OutlineNode = @import("outline_state.zig").OutlineNode;
/// What a list of `OutlineRow`s folds (`isExpanded`, `toggle`, `expandAll`, `collapseAll`, `visible`, `shownNode`).
pub const OutlineState = @import("outline_state.zig").OutlineState;
/// One row of an outline: indented, a chevron, then the app's content.
pub const OutlineRow = @import("outline_row.zig").OutlineRow;
/// A pane's title block: a title, a one-line description, an accessory.
pub const PaneHeader = @import("pane_header.zig").PaneHeader;
/// A settings row: a label and its description, a control at the far edge.
pub const SettingRow = @import("setting_row.zig").SettingRow;

/// A node of the view tree (from the views module).
pub const View = @import("../module.zig").View;
/// The build arena (from the views module).
pub const BuildScope = @import("../module.zig").BuildScope;
/// Where stateless scroll views keep their positions (from the views module).
pub const ScrollMemory = @import("../module.zig").ScrollMemory;
/// Builds stack views (from the views module).
pub const StackBuilder = @import("../module.zig").StackBuilder;
/// A scroll view's app-owned offsets (from the views module).
pub const ScrollState = @import("../module.zig").ScrollState;
/// A read/write handle on a `State` (from the views module).
pub const Binding = @import("../module.zig").Binding;
/// A type-erased tap handler (from the views module).
pub const Callback = @import("../module.zig").Callback;
/// What `View.onDrag` calls (from the views module).
pub const DragCallback = @import("../module.zig").DragCallback;
/// A `VirtualList` that also scrolls sideways (from the views module).
pub const VirtualListBoth = @import("../module.zig").VirtualListBoth;
/// A handler that takes a row's index (from the views module).
pub const IndexCallback = @import("../module.zig").IndexCallback;
/// A key press, platform-neutral (from the views module).
pub const Key = @import("../module.zig").Key;
/// Which window's frame drew a view (from the views module).
pub const FrameStamp = @import("../module.zig").FrameStamp;
/// Whether a part of a view shows (from the views module).
pub const Visibility = @import("../module.zig").Visibility;
/// The hover hint `View.help` shows (from the views module).
pub const HelpTip = @import("../module.zig").HelpTip;
/// Routes pointer events to a frame's regions (from the views module).
pub const PointerInput = @import("../module.zig").PointerInput;
/// The icon font's glyph names (from the views module).
pub const IconName = @import("../module.zig").IconName;
/// One line of text (from the views module).
pub const Text = @import("../module.zig").Text;
/// Text made safe to draw: each invalid UTF-8 byte becomes U+FFFD.
pub const DisplayText = @import("../module.zig").DisplayText;
/// Text that wraps to the width it is given (from the views module).
pub const WrappedText = @import("../module.zig").WrappedText;
/// A filled rectangle (from the views module).
pub const Rectangle = @import("../module.zig").Rectangle;
/// A headless window for the unit tests (from the views module).
pub const TestWindow = @import("../module.zig").TestWindow;
/// An icon from the icon font (from the views module).
pub const Icon = @import("../module.zig").Icon;
/// A toggle (a `Form` test's rows), from the views module.
pub const Toggle = @import("../module.zig").Toggle;
/// A filled circle (from the views module).
pub const Circle = @import("../module.zig").Circle;
/// A push button (from the views module).
pub const Button = @import("../module.zig").Button;
/// A push button with a role (from the views module).
pub const ButtonRoled = @import("../module.zig").ButtonRoled;
/// A button showing its keyboard shortcut (from the views module).
pub const ButtonKeyed = @import("../module.zig").ButtonKeyed;
/// A picker over a selection binding: segmented or a pop-up menu (from the views module).
pub const Picker = @import("../module.zig").Picker;

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    // Nothing here does I/O to trace.
    _ = log;
    _ = @import("stacks.zig");
    _ = @import("spacer.zig");
    _ = @import("divider.zig");
    _ = @import("empty.zig");
    _ = @import("scroll_view.zig");
    _ = @import("geometry_reader.zig");
    _ = @import("list.zig");
    _ = @import("grid.zig");
    _ = @import("tab.zig");
    _ = @import("tab_view.zig");
    _ = @import("tab_bar_item.zig");
    _ = @import("tab_bar.zig");
    _ = @import("tab_bar_state.zig");
    _ = @import("navigation_path.zig");
    _ = @import("navigation.zig");
    _ = @import("menu.zig");
    _ = @import("check_list.zig");
    _ = @import("empty_state.zig");
    _ = @import("notice_bar.zig");
    _ = @import("pane_title.zig");
    _ = @import("labeled_field.zig");
    _ = @import("confirm.zig");
    _ = @import("confirm_alert.zig");
    _ = @import("sidebar_item.zig");
    _ = @import("sidebar_style.zig");
    _ = @import("sidebar.zig");
    _ = @import("radio_group.zig");
    _ = @import("table_column.zig");
    _ = @import("table_options.zig");
    _ = @import("table_state.zig");
    _ = @import("table_rows.zig");
    _ = @import("table.zig");
    _ = @import("form.zig");
    _ = @import("settings.zig");
    _ = @import("sort_order.zig");
    _ = @import("sort_column.zig");
    _ = @import("selectable_row_style.zig");
    _ = @import("selectable_row.zig");
    _ = @import("reorder_state.zig");
    _ = @import("reorderable_row.zig");
    _ = @import("outline_state.zig");
    _ = @import("outline_row.zig");
    _ = @import("pane_header.zig");
    _ = @import("setting_row.zig");
}
