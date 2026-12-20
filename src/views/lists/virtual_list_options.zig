//! How a `VirtualList` selects.

const std = @import("std");
const log = std.log.scoped(.ziggui_virtual_list_options);
const mod = @import("module.zig");
const views = @import("../module.zig");
const renderer = @import("renderer");

/// How a `VirtualList` (or `VirtualListBoth`) selects, one row or several: with either, the
/// list takes the keyboard focus on a press or Tab (its identity is its
/// `ScrollState`'s address, `Focus.holdsView`), and the arrows, Page Up and
/// Down, Home and End move the selection, scrolling it into view. The rows
/// draw it, from the selection and `Focus.holdsView(scroll)`. The list taps
/// each row itself (a tap selects it, a double click activates it), as
/// `List` does; a tap on a view in a row (a button) stays that view's.
///
/// - `T`: the row builder's context type.
/// - Returns: the options type.
pub fn VirtualListOptions(comptime T: type) type {
    return struct {
        const Self = @This();

        /// The selected row's ID, app-owned; null for a list that selects several rows, or none.
        selection: ?renderer.Binding(?u64) = null,

        /// The selected rows, app-owned, in place of `selection` (SwiftUI's
        /// selection over a `Set`): a tap selects a row, ⇧ extends the run,
        /// ⌘ toggles it; ⇧ with a motion key extends, ⌘A selects every row;
        /// null for none.
        selections: ?*mod.ListSelection = null,

        /// Names row `index` (`context`, `index`); null names each by its position.
        id_fn: ?*const fn (context: *const T, index: usize) u64 = null,

        /// Whether row `index` can be selected (`context`, `index`), as
        /// `.selectionDisabled()` says of a `List`'s row and `id_fn` stands for
        /// `.id(…)`, since only the rows in view are built: a row it refuses (a
        /// section's header, a control's row) gets no tap of the list's, and the
        /// keys, ⇧ runs and ⌘A pass over it. Null for every row.
        selectable_fn: ?*const fn (context: *const T, index: usize) bool = null,

        /// What Return or a double click on the selected row calls, with its position.
        on_activate: ?views.IndexCallback = null,
    };
}

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    // Nothing here does I/O to trace.
    _ = log;
}
