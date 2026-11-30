//! The containers: stacks, spacers, dividers, scroll views and the virtual
//! list, the geometry reader, lists, grids, menus, split views, hover popovers,
//! disclosure groups and the chat pieces, check lists, selectable and
//! reorderable rows, outlines, pane headers, notices, confirmations and empty
//! states. View constructors over the view engine in `core/`, and the types
//! they take.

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
/// SwiftUI's `ContentUnavailableView`: a glyph, a bold title, a description and actions, centered.
pub const ContentUnavailableView = @import("content_unavailable_view.zig").ContentUnavailableView;
/// The notice strip: a busy mark, the last notice, and an optional action.
pub const NoticeBar = @import("notice_bar.zig").NoticeBar;
/// A pane's title row over a divider, in the accent while the pane has the keys.
pub const PaneTitle = @import("pane_title.zig").PaneTitle;
/// A question an app asks before something it cannot undo.
pub const Confirm = @import("confirm.zig").Confirm;
/// A yes-or-no question's panel, the refusal first.
pub const ConfirmAlert = @import("confirm_alert.zig").ConfirmAlert;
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
/// A list that builds only the rows in view.
pub const VirtualList = @import("virtual_list.zig").VirtualList;
/// A `VirtualList` that also scrolls sideways, as wide as its widest row.
pub const VirtualListBoth = @import("virtual_list.zig").VirtualListBoth;
/// How a `VirtualList` selects: the selection, how rows are named, what Return calls.
pub const VirtualListOptions = @import("virtual_list_options.zig").VirtualListOptions;
/// How a `List` selects (SwiftUI's `List(selection:)`).
pub const ListOptions = @import("list_options.zig").ListOptions;
/// The outline a `List` folds (SwiftUI's `List(_:children:selection:)`).
pub const ListOutline = @import("list_options.zig").ListOutline;
/// A selecting list's key handler (internal to `List` and `VirtualList`).
pub const ListKeys = @import("list_keys.zig").ListKeys;
/// The rows a list selects several of (`.selections`).
pub const ListSelection = @import("list_selection.zig").ListSelection;
/// The rows a `VirtualList` builds (`visible` says which are in view).
pub const RowRange = @import("row_range.zig").RowRange;
/// A round mark for a row's state.
pub const StatusMark = @import("chat.zig").StatusMark;
/// A header that folds content away, like SwiftUI's `DisclosureGroup`.
pub const DisclosureGroup = @import("chat.zig").DisclosureGroup;
/// A `DisclosureGroup` with an accessory at its header row's trailing edge.
pub const DisclosureGroupAccessory = @import("chat.zig").DisclosureGroupAccessory;
/// A small capsule: a mode, a model, an attachment.
pub const Chip = @import("chat.zig").Chip;
/// Preformatted text on a tinted panel.
pub const CodeBlock = @import("chat.zig").CodeBlock;
/// A quoted block behind a bar.
pub const Quote = @import("chat.zig").Quote;
/// A message bubble.
pub const Bubble = @import("chat.zig").Bubble;
/// Where the thing a `StatusMark` stands for is.
pub const StatusMarkState = @import("status_mark_state.zig").StatusMarkState;
/// A view's details in a popover once the pointer rests on it.
pub const HoverPopover = @import("hover_popover.zig").HoverPopover;
/// Which row of a list the pointer rests on, and since when (a `HoverPopover`'s delay).
pub const HoverState = @import("hover_state.zig").HoverState;
/// Two panes side by side, like SwiftUI's `HSplitView`.
pub const HSplitView = @import("split_view.zig").HSplitView;
/// Two panes stacked, like SwiftUI's `VSplitView`.
pub const VSplitView = @import("split_view.zig").VSplitView;
/// Where a split view's divider sits.
pub const SplitState = @import("split_state.zig").SplitState;

/// A node of the view tree (from the views module).
pub const View = @import("../module.zig").View;
/// The build arena (from the views module).
pub const BuildScope = @import("../module.zig").BuildScope;
/// Where stateless scroll views keep their positions (from the views module).
pub const ScrollMemory = @import("../module.zig").ScrollMemory;
/// The row a list's keys moved to, waiting to be scrolled into sight (from the views module).
pub const ScrollTarget = @import("../module.zig").ScrollTarget;
/// Builds stack views (from the views module).
pub const StackBuilder = @import("../module.zig").StackBuilder;
/// A scroll view's app-owned offsets (from the views module).
pub const ScrollState = @import("../module.zig").ScrollState;
/// A key typed, for an outline's arrow keys (from the views module).
pub const Key = @import("../module.zig").Key;
/// A read/write handle on a `State` (from the views module).
pub const Binding = @import("../module.zig").Binding;
/// A callback that takes a row's position (from the views module).
pub const IndexCallback = @import("../module.zig").IndexCallback;
/// What `View.onKeyPress` calls (from the views module).
pub const KeyPressCallback = @import("../module.zig").KeyPressCallback;
/// What a key press handler did with the key (from the views module).
pub const KeyPressResult = @import("../module.zig").KeyPressResult;
/// The keyboard focus (from the views module).
pub const Focus = @import("../module.zig").Focus;
/// Where a list's selection goes for a motion key (from the views module).
pub const RowMotion = @import("../module.zig").RowMotion;
/// A type-erased tap handler (from the views module).
pub const Callback = @import("../module.zig").Callback;
/// What `View.onDrag` calls (from the views module).
pub const DragCallback = @import("../module.zig").DragCallback;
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
/// A filled circle (from the views module).
pub const Circle = @import("../module.zig").Circle;
/// A push button (from the views module).
pub const Button = @import("../module.zig").Button;
/// A push button with a role (from the views module).
pub const ButtonRoled = @import("../module.zig").ButtonRoled;
/// The app's millisecond clock and scrollbar fade timing (`FrameClock.shared()`) (from the views module).
pub const FrameClock = @import("../module.zig").FrameClock;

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
    _ = @import("menu.zig");
    _ = @import("check_list.zig");
    _ = @import("empty_state.zig");
    _ = @import("content_unavailable_view.zig");
    _ = @import("notice_bar.zig");
    _ = @import("pane_title.zig");
    _ = @import("confirm.zig");
    _ = @import("confirm_alert.zig");
    _ = @import("selectable_row_style.zig");
    _ = @import("selectable_row.zig");
    _ = @import("reorder_state.zig");
    _ = @import("reorderable_row.zig");
    _ = @import("outline_state.zig");
    _ = @import("outline_row.zig");
    _ = @import("pane_header.zig");
    _ = @import("virtual_list.zig");
    _ = @import("virtual_list_options.zig");
    _ = @import("list_options.zig");
    _ = @import("list_keys.zig");
    _ = @import("list_selection.zig");
    _ = @import("row_range.zig");
    _ = @import("chat.zig");
    _ = @import("status_mark_state.zig");
    _ = @import("hover_popover.zig");
    _ = @import("hover_state.zig");
    _ = @import("split_view.zig");
    _ = @import("split_state.zig");
}
