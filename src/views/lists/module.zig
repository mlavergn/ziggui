//! Lists: `List` and `VirtualList` with their keys, options and selection,
//! the rows a list is built from (selectable, outline, reorderable, check),
//! the drag state of `.draggable` cells,
//! `EditableText` (a row's name renamed in place) and `DisclosureGroup`.

const std = @import("std");
const log = std.log.scoped(.ziggui_lists_module);

/// A scrolling list of rows, divider-separated or a sidebar's source list.
pub const List = @import("list.zig").List;
/// A `List`'s section: a header over its rows, as SwiftUI's `Section(header:)`.
pub const ListSection = @import("list.zig").ListSection;
/// How a `List` draws its rows: plain, or a sidebar's source list.
pub const ListStyle = @import("list_style.zig").ListStyle;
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
/// The press-then-drag `ReorderState` and `SwapState` share: an item pressed, dragged past a threshold, let go.
pub const DragTracker = @import("drag_tracker.zig").DragTracker;
/// A finished reorder: `from`, `to` (`apply` makes it on a slice).
pub const ReorderMove = @import("reorder_state.zig").ReorderMove;
/// What a list of `ReorderableRow`s drags (`dropIndex`, `isDragging`, `takeMove`, `cancel`).
pub const ReorderState = @import("reorder_state.zig").ReorderState;
/// A list row dragged up or down to reorder its list.
pub const ReorderableRow = @import("reorderable_row.zig").ReorderableRow;
/// What a `.draggable` view carries and a `.dropDestination` takes, after SwiftUI's `Transferable`: its `index`, its `kind`, and whether it `takes_any` kind.
pub const Transferable = @import("transferable.zig").Transferable;
/// A finished swap: the cell dragged (`from`) and the cell it was dropped on (`to`).
pub const SwapMove = @import("swap_state.zig").SwapMove;
/// What a set of `.draggable` views drags (`isActive`, `isDragging`, `isTarget`, `offset`, `takeMove`, `cancel`).
pub const SwapState = @import("swap_state.zig").SwapState;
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
/// How a `List` selects and draws (SwiftUI's `List(selection:)`, `.listStyle`).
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
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    // Nothing here does I/O to trace.
    _ = log;
}
