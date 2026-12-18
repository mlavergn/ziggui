//! A stack in the layout tree.

const std = @import("std");
const log = std.log.scoped(.ziggui_stack_node);
const mod = @import("module.zig");
const renderer = @import("../module.zig");

/// A stack of children laid out along a direction.
pub const StackNode = struct {
    const Self = @This();

    /// The direction the children run in.
    direction: mod.Direction,
    /// The gap between neighbouring children.
    spacing: f32 = 0,
    /// Where each child sits on the cross axis (both axes for a depth stack;
    /// for a flow stack, each row across the width and each child in its row's height).
    alignment: renderer.Alignment = .center,
    /// The children, in order.
    children: []const mod.Node,

    /// A grid's gap between neighbouring columns (its `spacing` is the gap
    /// between rows); unused by other stacks.
    column_spacing: f32 = 0,

    /// A grid's columns' horizontal alignments, by column (`.gridColumnAlignment`);
    /// a column with none, or past the end, aligns by `alignment`. Unused by
    /// other stacks.
    column_alignments: []const ?renderer.HorizontalAlignment = &.{},
};

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    // Nothing here does I/O to trace.
    _ = log;
}
