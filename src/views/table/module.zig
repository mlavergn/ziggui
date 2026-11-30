//! The `Table`: its columns, options, rows, app-owned state and sort order.

const std = @import("std");
const log = std.log.scoped(.ziggui_table_module);

/// A table: a header over rows built while in view (or laid inline), with sortable, resizable columns and selection.
pub const Table = @import("table.zig").Table;
/// One column of a `Table`.
pub const TableColumn = @import("table_column.zig").TableColumn;
/// How a `Table` lays out, selects, sorts and draws its header.
pub const TableOptions = @import("table_options.zig").TableOptions;
/// How a `Table` lays its rows out: `.scrolling` or `.fitted`.
pub const TableLayout = @import("table_options.zig").TableLayout;
/// A `Table`'s context over rows of text, and the cell function that reads them.
pub const TableRows = @import("table_rows.zig").TableRows;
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
/// A `Table`'s sort column and order.
pub const SortColumn = @import("sort_column.zig").SortColumn;
/// The order a column is sorted in (`.forward`, `.reverse`), as SwiftUI's `SortOrder`.
pub const SortOrder = @import("sort_order.zig").SortOrder;

// -----------------------------------------------------------------------------
// From the views module

/// The build arena, published theme and tokens, viewport, wrap cache and link handler (`BuildScope.shared()`) (from the views module).
pub const BuildScope = @import("../module.zig").BuildScope;
/// A push button (from the views module).
pub const Button = @import("../module.zig").Button;
/// A tap handler (`init` wraps a method, `action` a function, `select` a selection) (from the views module).
pub const Callback = @import("../module.zig").Callback;
/// A hairline across a stack (from the views module).
pub const Divider = @import("../module.zig").Divider;
/// A view that draws nothing (from the views module).
pub const Empty = @import("../module.zig").Empty;
/// Which window's frame drew a view (`BuildScope.stamp`, `isLatest`) (from the views module).
pub const FrameStamp = @import("../module.zig").FrameStamp;
/// Content built from the size it is laid out at (from the views module).
pub const GeometryReader = @import("../module.zig").GeometryReader;
/// Children side by side (from the views module).
pub const HStack = @import("../module.zig").HStack;
/// An icon from the icon font (from the views module).
pub const Icon = @import("../module.zig").Icon;
/// The icon font's glyph names (from the views module).
pub const IconName = @import("../module.zig").IconName;
/// A callback that takes a row index (`init` wraps a method, `bind` fixes the index) (from the views module).
pub const IndexCallback = @import("../module.zig").IndexCallback;
/// One key press as an app's screens read it (from the views module).
pub const Key = @import("../module.zig").Key;
/// Routes pointer events to a frame's regions (`PointerInput.shared()`) (from the views module).
pub const PointerInput = @import("../module.zig").PointerInput;
/// A filled rectangle (from the views module).
pub const Rectangle = @import("../module.zig").Rectangle;
/// A scroll view's app-owned offset and extents (from the views module).
pub const ScrollState = @import("../module.zig").ScrollState;
/// A viewport that scrolls both ways, its offsets in a `ScrollState` (from the views module).
pub const ScrollViewStateBoth = @import("../module.zig").ScrollViewStateBoth;
/// Flexible space in a stack (from the views module).
pub const Spacer = @import("../module.zig").Spacer;
/// Builds stack views from tuples or slices (`fromSlice` keeps its slice) (from the views module).
pub const StackBuilder = @import("../module.zig").StackBuilder;
/// A headless window for the unit tests (from the views module).
pub const TestWindow = @import("../module.zig").TestWindow;
/// One line of text (from the views module).
pub const Text = @import("../module.zig").Text;
/// Children stacked vertically (from the views module).
pub const VStack = @import("../module.zig").VStack;
/// A node of the view tree (from the views module).
pub const View = @import("../module.zig").View;
/// A `VirtualList` that also scrolls sideways, as wide as its widest row (from the views module).
pub const VirtualListBoth = @import("../module.zig").VirtualListBoth;
/// Whether a part of a view shows (`.automatic`, `.visible`, `.hidden`), as SwiftUI's `Visibility` (from the views module).
pub const Visibility = @import("../module.zig").Visibility;
/// Children layered front to back (from the views module).
pub const ZStack = @import("../module.zig").ZStack;

/// The keyboard focus (from the views module).
pub const Focus = @import("../module.zig").Focus;
/// What `View.onKeyPress` calls (from the views module).
pub const KeyPressCallback = @import("../module.zig").KeyPressCallback;
/// What a key press handler did with the key (from the views module).
pub const KeyPressResult = @import("../module.zig").KeyPressResult;

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    // Nothing here does I/O to trace.
    _ = log;
    _ = @import("table.zig");
    _ = @import("table_column.zig");
    _ = @import("table_options.zig");
    _ = @import("table_rows.zig");
    _ = @import("table_state.zig");
    _ = @import("sort_column.zig");
    _ = @import("sort_order.zig");
}
