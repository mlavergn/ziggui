//! The `Table`: its columns, options, rows, app-owned state and sort order.

const std = @import("std");
const log = std.log.scoped(.ziggui_table_module);
const mod = @import("../module.zig");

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
pub const BuildScope = mod.BuildScope;
/// A push button (from the views module).
pub const Button = mod.Button;
/// A tap handler (`init` wraps a method, `action` a function, `select` a selection) (from the views module).
pub const Callback = mod.Callback;
/// A hairline across a stack (from the views module).
pub const Divider = mod.Divider;
/// A view that draws nothing (from the views module).
pub const Empty = mod.Empty;
/// Which window's frame drew a view (`BuildScope.stamp`, `isLatest`) (from the views module).
pub const FrameStamp = mod.FrameStamp;
/// Content built from the size it is laid out at (from the views module).
pub const GeometryReader = mod.GeometryReader;
/// Children side by side (from the views module).
pub const HStack = mod.HStack;
/// An icon from the icon font (from the views module).
pub const Icon = mod.Icon;
/// The icon font's glyph names (from the views module).
pub const IconName = mod.IconName;
/// A callback that takes a row index (`init` wraps a method, `bind` fixes the index) (from the views module).
pub const IndexCallback = mod.IndexCallback;
/// One key press as an app's screens read it (from the views module).
pub const Key = mod.Key;
/// Routes pointer events to a frame's regions (`PointerInput.shared()`) (from the views module).
pub const PointerInput = mod.PointerInput;
/// A filled rectangle (from the views module).
pub const Rectangle = mod.Rectangle;
/// A scroll view's app-owned offset and extents (from the views module).
pub const ScrollState = mod.ScrollState;
/// A viewport that scrolls both ways, its offsets in a `ScrollState` (from the views module).
pub const ScrollViewStateBoth = mod.ScrollViewStateBoth;
/// Flexible space in a stack (from the views module).
pub const Spacer = mod.Spacer;
/// Builds stack views from tuples or slices (`fromSlice` keeps its slice) (from the views module).
pub const StackBuilder = mod.StackBuilder;
/// A headless window for the unit tests (from the views module).
pub const TestWindow = mod.TestWindow;
/// One line of text (from the views module).
pub const Text = mod.Text;
/// Children stacked vertically (from the views module).
pub const VStack = mod.VStack;
/// A node of the view tree (from the views module).
pub const View = mod.View;
/// A `VirtualList` that also scrolls sideways, as wide as its widest row (from the views module).
pub const VirtualListBoth = mod.VirtualListBoth;
/// Whether a part of a view shows (`.automatic`, `.visible`, `.hidden`), as SwiftUI's `Visibility` (from the views module).
pub const Visibility = mod.Visibility;
/// Children layered front to back (from the views module).
pub const ZStack = mod.ZStack;

/// The keyboard focus (from the views module).
pub const Focus = mod.Focus;
/// What `View.onKeyPress` calls (from the views module).
pub const KeyPressCallback = mod.KeyPressCallback;
/// What a key press handler did with the key (from the views module).
pub const KeyPressResult = mod.KeyPressResult;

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
