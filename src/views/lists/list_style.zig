//! How a `List` draws its rows (SwiftUI's `.listStyle(_:)`).

const std = @import("std");
const log = std.log.scoped(.ziggui_list_style);

/// How a `List` draws its rows and its `ListSection` headers (SwiftUI's
/// `.listStyle(_:)`): `plain` is a content list, full-width rows with a
/// hairline between each two; `sidebar` is a window's source list, rows
/// inset and rounded with no hairlines, at least a `SelectableRow` tall
/// (`SelectableRowStyle.height`) and as tall as a two-line row needs, a hover
/// fill on the rows not selected, over no background of its own, so it sits
/// on the sidebar pane's material.
pub const ListStyle = enum {
    const Self = @This();

    /// Full-width rows, hairlines between them.
    plain,
    /// A source list: inset, rounded rows, no hairlines.
    sidebar,
};

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    // Nothing here does I/O to trace.
    _ = log;
}
