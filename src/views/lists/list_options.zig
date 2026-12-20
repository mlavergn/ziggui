//! How a `List` selects and draws (SwiftUI's `List(selection:)` and `.listStyle(_:)`).

const std = @import("std");
const log = std.log.scoped(.ziggui_list_options);
const mod = @import("module.zig");
const views = @import("../module.zig");
const renderer = @import("renderer");

/// The outline a `List` folds (SwiftUI's `List(_:children:selection:)`):
/// its rows are the nodes `state` shows (`OutlineState.visible`), each
/// named by its node's index (`.id(index)`).
pub const ListOutline = struct {
    const Self = @This();

    /// What is folded; app-owned.
    state: *mod.OutlineState,

    /// The outline, in pre-order.
    nodes: []const mod.OutlineNode,
};

/// How a `List` selects, SwiftUI's `List(selection:)` argument: one row
/// (`selection`) or several (`selections`), and how it draws (`style`).
/// With either selection, a tap selects a row, the list takes the keyboard
/// focus on a press or Tab, and the arrows, Page Up and Down, Home and End
/// move the selection. A row is named by its `.id(…)`, else by its position.
pub const ListOptions = struct {
    const Self = @This();

    /// The selected row's ID, app-owned; null for a list that selects its
    /// rows by `selections`, or none.
    selection: ?renderer.Binding(?u64) = null,

    /// The selected rows, app-owned (SwiftUI's selection over a `Set`): ⇧
    /// with a tap or a motion key extends the run, ⌘-tap toggles a row, ⌘A
    /// selects every row. In place of `selection`; null for none.
    selections: ?*mod.ListSelection = null,

    /// What a double click or Return on the selected row calls, with its
    /// position; with an `outline`, with its node's index.
    on_activate: ?views.IndexCallback = null,

    /// The outline the rows are, or null for a flat list: its keys then
    /// fold it too (→ opens or steps in, ← closes or goes up,
    /// `OutlineState.handleKey`), the selection being a node's index.
    outline: ?ListOutline = null,

    /// How it draws its rows and its sections' headers (SwiftUI's
    /// `.listStyle(_:)`): `.plain`, or `.sidebar` for a window's source list.
    style: mod.ListStyle = .plain,

    /// Where it is scrolled, app-owned at a stable address (SwiftUI's
    /// `.scrollPosition`), as a `VirtualList`'s is; null for a position kept
    /// for it by its place (`ScrollView`). With one, a selecting list's focus
    /// identity is its address (`Focus.holdsView(scroll)`), so two lists over
    /// one selection are told apart, and the app can bring a row into sight
    /// through `ScrollTarget` under that identity.
    scroll: ?*views.ScrollState = null,
};

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    // Nothing here does I/O to trace.
    _ = log;
}
