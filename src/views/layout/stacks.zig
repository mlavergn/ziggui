//! Stacks: children stacked vertically, side by side, or layered; and `ForEach`.

// View constructors are PascalCase functions, as in SwiftUI.
// zlint-disable case-convention

const std = @import("std");
const log = std.log.scoped(.ziggui_stacks);
const views = @import("../module.zig");

/// Children stacked vertically, 8 points apart, centered.
///
/// - `children`: a tuple literal or a slice of views.
/// - Returns: the stack.
pub fn VStack(children: anytype) views.View {
    return views.StackBuilder.make(.vertical, 8, .center, children);
}

/// Children side by side, 8 points apart, centered.
///
/// - `children`: a tuple literal or a slice of views.
/// - Returns: the stack.
pub fn HStack(children: anytype) views.View {
    return views.StackBuilder.make(.horizontal, 8, .center, children);
}

/// Children side by side, 8 points apart, wrapping into rows as wide as the
/// stack is offered (a row of tags or chips), each row at the leading edge
/// and each child centred in its row's height; `.alignment()` moves both, and
/// `.spacing()` sets the gap between children and between rows alike. A child
/// wider than a row gets the row's width; a `Spacer` takes no room.
///
/// - `children`: a tuple literal or a slice of views.
/// - Returns: the stack.
pub fn FlowStack(children: anytype) views.View {
    return views.StackBuilder.make(.flow, 8, .leading, children);
}

/// Children layered front to back, centered.
///
/// - `children`: a tuple literal or a slice of views.
/// - Returns: the stack.
pub fn ZStack(children: anytype) views.View {
    return views.StackBuilder.make(.depth, 0, .center, children);
}

/// Maps a slice to views; the result is spliced into the enclosing stack.
///
/// - `items`: the slice.
/// - `map`: makes an item's view.
/// - Returns: a group of the views.
pub fn ForEach(items: anytype, comptime map: anytype) views.View {
    var item_views = views.BuildScope.shared().allocator().alloc(views.View, items.len) catch @panic("oom");
    for (items, 0..) |item, index| item_views[index] = map(item);
    return .{ .kind = .{ .group = item_views } };
}

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    // Nothing here does I/O to trace.
    _ = log;
}
