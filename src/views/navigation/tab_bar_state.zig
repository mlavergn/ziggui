//! What a `TabBar` keeps across frames to reorder its tabs by dragging.

const std = @import("std");
const log = std.log.scoped(.ziggui_tab_bar_state);
const mod = @import("module.zig");

/// A tab bar's drag state, owned by the app at a stable address (an armed
/// drag outlives the frame). Dragging a tab past the middle of its neighbour
/// calls `on_move` with the two places, once per place it passes, so the app
/// moves its own documents and the tabs swap as the pointer goes. The bar's
/// selection is a place, not a tab, and the state never changes it: `on_move`
/// keeps it on the tab it selected (a press on a tab selects it, so the
/// dragged tab is usually the selected one, and must stay selected).
pub const TabBarState = struct {
    const Self = @This();

    /// What `on_move` gets back.
    context: ?*anyopaque = null,

    /// Moves the app's tab `from` to `to`, moving the selection with the tab it
    /// selected; null leaves the tabs where they are.
    on_move: ?*const fn (?*anyopaque, from: usize, to: usize) void = null,

    /// The tab being dragged, where it is now; null while none is.
    dragging: ?usize = null,

    /// How far the pointer has moved since the dragged tab last changed places, in points.
    offset: f32 = 0,

    /// One tab's width plus the gap after it, as the bar was last laid out.
    stride: f32 = 0,

    /// How many tabs the bar last showed.
    count: usize = 0,

    /// A state calling `method` on `context` to move a tab.
    ///
    /// - `T`: the context's type.
    /// - `context`: the context; it must outlive the state.
    /// - `method`: moves the tab at one place to another, and the selection with it.
    /// - Returns: the state.
    pub fn init(comptime T: type, context: *T, comptime method: fn (*T, usize, usize) void) Self {
        const self = Self{ .context = context, .on_move = struct {
            const Self = @This();

            /// Calls `method` on the context.
            ///
            /// - `pointer`: the context.
            /// - `from`: the tab's place.
            /// - `to`: its new place.
            fn call(pointer: ?*anyopaque, from: usize, to: usize) void {
                method(@ptrCast(@alignCast(pointer.?)), from, to);
            }
        }.call };
        return self;
    }

    /// The drag callback for the tab at `index`.
    ///
    /// - `self`: the state.
    /// - `index`: the tab's place.
    /// - Returns: the callback.
    pub fn dragCallback(self: *Self, index: usize) mod.DragCallback {
        return .{ .context = self, .function = Self.moved, .begin = Self.began, .end = Self.ended, .tag = index };
    }

    /// A press arms a tab's drag.
    ///
    /// - `pointer`: the state.
    /// - `tag`: the tab's place.
    fn began(pointer: ?*anyopaque, tag: usize) void {
        const self: *Self = @ptrCast(@alignCast(pointer.?));
        self.dragging = tag;
        self.offset = 0;
    }

    /// The pointer moved: the dragged tab changes places each time it passes
    /// the middle of a neighbour. At the first or last place the offset stops
    /// at half a tab, so coming back moves the tab again as soon as the
    /// pointer passes the neighbour's middle.
    ///
    /// - `pointer`: the state.
    /// - `delta_x`: the movement across, in points.
    /// - `delta_y`: the movement down; ignored.
    fn moved(pointer: ?*anyopaque, delta_x: f32, delta_y: f32) void {
        _ = delta_y;
        const self: *Self = @ptrCast(@alignCast(pointer.?));
        var index = self.dragging orelse return;
        if (self.stride <= 0 or self.count < 2) return;
        self.offset += delta_x;
        while (self.offset > self.stride / 2 and index + 1 < self.count) : (index += 1) {
            self.move(index, index + 1);
            self.offset -= self.stride;
        }
        while (self.offset < -self.stride / 2 and index > 0) : (index -= 1) {
            self.move(index, index - 1);
            self.offset += self.stride;
        }
        if (index == 0) self.offset = @max(self.offset, -self.stride / 2);
        if (index + 1 == self.count) self.offset = @min(self.offset, self.stride / 2);
        self.dragging = index;
    }

    /// The button came up: the drag is over.
    ///
    /// - `pointer`: the state.
    fn ended(pointer: ?*anyopaque) void {
        const self: *Self = @ptrCast(@alignCast(pointer.?));
        self.dragging = null;
        self.offset = 0;
    }

    /// Tells the app to move a tab.
    ///
    /// - `self`: the state.
    /// - `from`: the tab's place.
    /// - `to`: its new place.
    fn move(self: *const Self, from: usize, to: usize) void {
        const on_move = self.on_move orelse return;
        on_move(self.context, from, to);
    }
};

// -----------------------------------------------------------------------------
// Unit Tests

/// Helpers shared by the tests below.
const TestSupport = struct {
    const Self = @This();

    /// The tabs' order, as the app keeps it.
    order: [3]u8 = .{ 'a', 'b', 'c' },

    /// Moves a tab, as the app would.
    ///
    /// - `self`: the order.
    /// - `from`: the tab's place.
    /// - `to`: its new place.
    fn move(self: *Self, from: usize, to: usize) void {
        std.mem.swap(u8, &self.order[from], &self.order[to]);
    }
};

test {
    std.testing.refAllDecls(@This());
    // Nothing here does I/O to trace.
    _ = log;
}

test "tab bar state moves a dragged tab each time it passes the middle of a neighbour" {
    var tabs: TestSupport = .{};
    var state = TabBarState.init(TestSupport, &tabs, TestSupport.move);
    state.stride = 100;
    state.count = 3;
    const callback = state.dragCallback(0);
    callback.begin.?(callback.context, callback.tag);
    // Less than half a tab: nothing moves.
    callback.function(callback.context, 40, 0);
    try std.testing.expectEqualSlices(u8, "abc", &tabs.order);
    // Past the middle of the second: the first takes its place.
    callback.function(callback.context, 20, 0);
    try std.testing.expectEqualSlices(u8, "bac", &tabs.order);
    try std.testing.expectEqual(@as(?usize, 1), state.dragging);
    // A long drag right passes the last one too, and no further.
    callback.function(callback.context, 300, 0);
    try std.testing.expectEqualSlices(u8, "bca", &tabs.order);
    // Back left, past both.
    callback.function(callback.context, -500, 0);
    try std.testing.expectEqualSlices(u8, "abc", &tabs.order);
    callback.end.?(callback.context);
    try std.testing.expect(state.dragging == null);
}

test "tab bar state keeps no overshoot past the last tab" {
    var tabs: TestSupport = .{};
    var state = TabBarState.init(TestSupport, &tabs, TestSupport.move);
    state.stride = 100;
    state.count = 3;
    const callback = state.dragCallback(0);
    callback.begin.?(callback.context, callback.tag);
    // Far past the last tab: two moves, and the offset stops at half a tab.
    callback.function(callback.context, 600, 0);
    try std.testing.expectEqualSlices(u8, "bca", &tabs.order);
    try std.testing.expectEqual(@as(f32, 50), state.offset);
    // Back past the neighbour's middle: the tab moves at once.
    callback.function(callback.context, -150, 0);
    try std.testing.expectEqualSlices(u8, "bac", &tabs.order);
    try std.testing.expectEqual(@as(?usize, 1), state.dragging);
    callback.end.?(callback.context);
}
