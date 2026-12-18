//! The placement the arrange pass produces for a node.

const std = @import("std");
const log = std.log.scoped(.ziggui_layout_result);
const renderer = @import("../module.zig");

/// The placement result for a node: its frame plus the placed children.
pub const LayoutResult = struct {
    const Self = @This();

    /// The rect the node was placed in.
    frame: renderer.Rect,
    /// The placed children, in the node's order.
    children: []Self = &.{},

    /// Free the children, recursively.
    ///
    /// - `self`: the result.
    /// - `allocator`: the allocator `arrange` was given.
    pub fn deinit(self: *Self, allocator: std.mem.Allocator) void {
        for (self.children) |*child| child.deinit(allocator);
        if (self.children.len > 0) allocator.free(self.children);
    }

    /// A copy moved by `delta_x`, `delta_y`: every frame in it shifted alike;
    /// no move shares the children rather than copying them.
    ///
    /// - `self`: the result.
    /// - `allocator`: allocates the copy's children; an arena, as nothing frees them one by one.
    /// - `delta_x`: the move across.
    /// - `delta_y`: the move down.
    /// - Returns: the moved copy; propagates allocation failure.
    pub fn offsetBy(self: *const Self, allocator: std.mem.Allocator, delta_x: f32, delta_y: f32) std.mem.Allocator.Error!Self {
        if (delta_x == 0 and delta_y == 0) return self.*;
        const children = try allocator.alloc(Self, self.children.len);
        for (children, self.children) |*moved, *child| moved.* = try child.offsetBy(allocator, delta_x, delta_y);
        return .{ .frame = self.frame.offsetBy(delta_x, delta_y), .children = children };
    }
};

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    // Nothing here does I/O to trace.
    _ = log;
}

test "offsetBy moves every frame in the tree alike" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    var leaf = [_]LayoutResult{.{ .frame = .{ .x = 4, .y = 6, .width = 10, .height = 12 } }};
    const tree = LayoutResult{ .frame = .{ .x = 0, .y = 0, .width = 40, .height = 30 }, .children = &leaf };
    const moved = try tree.offsetBy(arena.allocator(), 5, -2);
    try std.testing.expectEqual(renderer.Rect{ .x = 5, .y = -2, .width = 40, .height = 30 }, moved.frame);
    try std.testing.expectEqual(renderer.Rect{ .x = 9, .y = 4, .width = 10, .height = 12 }, moved.children[0].frame);
    // The original is untouched.
    try std.testing.expectEqual(@as(f32, 4), tree.children[0].frame.x);
}
