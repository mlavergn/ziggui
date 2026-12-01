//! Lists: `List` and `VirtualList` with their keys, options and selection,
//! the rows a list is built from (selectable, outline, reorderable, check),
//! `EditableText` (a row's name renamed in place) and `DisclosureGroup`.

const std = @import("std");
const log = std.log.scoped(.ziggui_lists_module);

/// A scrolling list of divider-separated rows.
pub const List = @import("list.zig").List;
/// One option of a check list: a checkmark column before its content.
pub const CheckRow = @import("check_list.zig").CheckRow;
/// A choice's rows in a rounded group, hairlines between them.
pub const CheckList = @import("check_list.zig").CheckList;
/// The colors a `SelectableRow`'s content is drawn in (`selectionText`).
pub const SelectableRowStyle = @import("selectable_row_style.zig").SelectableRowStyle;
/// A list row showing its selection and whether its list has the focus.
pub const SelectableRow = @import("selectable_row.zig").SelectableRow;
/// A `SelectableRow` for a dense list: 22pt (a file tree, a sidebar).
pub const SelectableCompactRow = @import("selectable_row.zig").SelectableCompactRow;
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
/// A header that folds content away, like SwiftUI's `DisclosureGroup`.
pub const DisclosureGroup = @import("disclosure_group.zig").DisclosureGroup;
/// A `DisclosureGroup` with an accessory at its header row's trailing edge.
pub const DisclosureGroupAccessory = @import("disclosure_group.zig").DisclosureGroupAccessory;
/// An `EditableText`'s text, edit and armed click; app-owned.
pub const EditableTextState = @import("editable_text_state.zig").EditableTextState;
/// A label renamed in place: a click while it is selected makes it a field.
pub const EditableText = @import("editable_text.zig").EditableText;

// -----------------------------------------------------------------------------
// From the views module

/// A read/write handle on a `State` (from the views module).
pub const Binding = @import("../module.zig").Binding;
/// The build arena (from the views module).
pub const BuildScope = @import("../module.zig").BuildScope;
/// A type-erased tap handler (from the views module).
pub const Callback = @import("../module.zig").Callback;
/// A full-width rule (from the views module).
pub const Divider = @import("../module.zig").Divider;
/// What `View.onDrag` calls (from the views module).
pub const DragCallback = @import("../module.zig").DragCallback;
/// Nothing, taking no room (from the views module).
pub const Empty = @import("../module.zig").Empty;
/// The keyboard focus (from the views module).
pub const Focus = @import("../module.zig").Focus;
/// Children side by side (from the views module).
pub const HStack = @import("../module.zig").HStack;
/// An icon from the icon font (from the views module).
pub const Icon = @import("../module.zig").Icon;
/// The icon font's glyph names (from the views module).
pub const IconName = @import("../module.zig").IconName;
/// A callback that takes a row's position (from the views module).
pub const IndexCallback = @import("../module.zig").IndexCallback;
/// A key typed, for an outline's arrow keys (from the views module).
pub const Key = @import("../module.zig").Key;
/// What `View.onKeyPress` calls (from the views module).
pub const KeyPressCallback = @import("../module.zig").KeyPressCallback;
/// What a key press handler did with the key (from the views module).
pub const KeyPressResult = @import("../module.zig").KeyPressResult;
/// Routes pointer events to a frame's regions (from the views module).
pub const PointerInput = @import("../module.zig").PointerInput;
/// A filled rectangle (from the views module).
pub const Rectangle = @import("../module.zig").Rectangle;
/// Where a list's selection goes for a motion key (from the views module).
pub const RowMotion = @import("../module.zig").RowMotion;
/// A scroll view's app-owned offsets (from the views module).
pub const ScrollState = @import("../module.zig").ScrollState;
/// The row a list's keys moved to, waiting to be scrolled into sight (from the views module).
pub const ScrollTarget = @import("../module.zig").ScrollTarget;
/// A scrolling viewport at the top (from the views module).
pub const ScrollView = @import("../module.zig").ScrollView;
/// A scrolling viewport whose offset lives in a `ScrollState` (from the views module).
pub const ScrollViewState = @import("../module.zig").ScrollViewState;
/// A viewport that scrolls both ways, its offsets in a `ScrollState` (from the views module).
pub const ScrollViewStateBoth = @import("../module.zig").ScrollViewStateBoth;
/// Flexible space in a stack (from the views module).
pub const Spacer = @import("../module.zig").Spacer;
/// Builds stack views (from the views module).
pub const StackBuilder = @import("../module.zig").StackBuilder;
/// A headless window for the unit tests (from the views module).
pub const TestWindow = @import("../module.zig").TestWindow;
/// One line of text (from the views module).
pub const Text = @import("../module.zig").Text;
/// A node of the view tree (from the views module).
pub const View = @import("../module.zig").View;
/// Children stacked vertically (from the views module).
pub const VStack = @import("../module.zig").VStack;
/// The built-in controls' geometry (from the views module).
pub const ControlMetrics = @import("../module.zig").ControlMetrics;
/// The frame clock the recorder and the clip player ask frames of (from the views module).
pub const FrameClock = @import("../module.zig").FrameClock;
/// SDL3 keycodes and modifier bits as named constants (from the views module).
pub const SdlKey = @import("../module.zig").SdlKey;
/// A one-line text field (from the views module).
pub const TextField = @import("../module.zig").TextField;
/// A text field's buffer, caret and selection (from the views module).
pub const TextFieldState = @import("../module.zig").TextFieldState;

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    // Nothing here does I/O to trace.
    _ = log;
    _ = @import("list.zig");
    _ = @import("list_keys.zig");
    _ = @import("list_options.zig");
    _ = @import("list_selection.zig");
    _ = @import("virtual_list.zig");
    _ = @import("virtual_list_options.zig");
    _ = @import("row_range.zig");
    _ = @import("selectable_row_style.zig");
    _ = @import("selectable_row.zig");
    _ = @import("outline_state.zig");
    _ = @import("outline_row.zig");
    _ = @import("reorder_state.zig");
    _ = @import("reorderable_row.zig");
    _ = @import("check_list.zig");
    _ = @import("disclosure_group.zig");
    _ = @import("editable_text_state.zig");
    _ = @import("editable_text.zig");
}
