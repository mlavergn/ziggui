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
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    // Nothing here does I/O to trace.
    _ = log;
}
