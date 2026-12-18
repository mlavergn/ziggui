//! The press-then-drag a list's rows and a set's cells share: what
//! `ReorderState` and `SwapState` track of the pointer, by an item's tag.

const std = @import("std");
const log = std.log.scoped(.ziggui_drag_tracker);
const views = @import("../module.zig");
const renderer = @import("renderer");

/// One drag of an item by its tag (a row's index, a `Transferable`'s bits):
/// a press arms the item, it is dragged once the pointer has moved
/// `threshold` points, and the button coming up ends it. Its owner (a
/// `ReorderState`, a `SwapState`) reads it and decides what a finished drag
/// makes. No allocator: a value is all.
pub const DragTracker = struct {
    const Self = @This();

    /// How far, in points, the pointer moves after a press before the item
    /// is dragged, so a click's jitter never lifts it.
    pub const threshold: f32 = 3;

    /// Whether only the movement down counts (a list's rows move only up and down).
    vertical: bool = false,

    /// The item a press armed, until the button comes up.
    pressed: ?usize = null,

    /// The item being dragged: the pressed one, once the pointer has moved.
    dragging: ?usize = null,

    /// How far the pointer has moved since the press (across stays 0 when `vertical`).
    travel: renderer.Point = .{},

    /// The handler for an item's drag, for `View.onDrag`: a press arms it,
    /// movement drags it, and as the button comes up `released` is told of a
    /// dragged item before the tracker lets it go.
    ///
    /// - `Owner`: the type holding the tracker.
    /// - `owner`: the owner, which outlives the drag (its `deinit` forgets it).
    /// - `field`: the owner's field holding the tracker.
    /// - `tag`: the item.
    /// - `released`: what the owner makes of a finished drag, given the dragged item's tag.
    /// - Returns: the handler.
    pub fn callback(comptime Owner: type, owner: *Owner, comptime field: []const u8, tag: usize, comptime released: fn (*Owner, usize) void) views.DragCallback {
        const Bound = struct {
            const Self = @This();

            /// `DragCallback.begin`: a press on the item `tag` names.
            ///
            /// - `context`: the owner.
            /// - `pressed_tag`: the item.
            fn began(context: ?*anyopaque, pressed_tag: usize) void {
                const bound_owner: *Owner = @ptrCast(@alignCast(context.?));
                @field(bound_owner, field).press(pressed_tag);
            }

            /// `DragCallback.function`: the pointer moved.
            ///
            /// - `context`: the owner.
            /// - `delta_x`: the movement across.
            /// - `delta_y`: the movement down.
            fn moved(context: ?*anyopaque, delta_x: f32, delta_y: f32) void {
                const bound_owner: *Owner = @ptrCast(@alignCast(context.?));
                @field(bound_owner, field).moveBy(delta_x, delta_y);
            }

            /// `DragCallback.end`: the button came up.
            ///
            /// - `context`: the owner.
            fn ended(context: ?*anyopaque) void {
                const bound_owner: *Owner = @ptrCast(@alignCast(context.?));
                if (@field(bound_owner, field).dragging) |dragged| released(bound_owner, dragged);
                @field(bound_owner, field).cancel();
            }
        };
        return .{ .context = owner, .function = Bound.moved, .begin = Bound.began, .end = Bound.ended, .tag = tag };
    }

    /// Whether an item is being dragged.
    ///
    /// - `self`: the tracker.
    /// - Returns: true while one is.
    pub fn isActive(self: *const Self) bool {
        return self.dragging != null;
    }

    /// How far the dragged item has moved from where it was pressed.
    ///
    /// - `self`: the tracker.
    /// - Returns: the travel; zero with no drag.
    pub fn offset(self: *const Self) renderer.Point {
        return if (self.dragging != null) self.travel else .{};
    }

    /// A press armed the item `tag` names.
    ///
    /// - `self`: the tracker.
    /// - `tag`: the pressed item.
    pub fn press(self: *Self, tag: usize) void {
        self.pressed = tag;
        self.dragging = null;
        self.travel = .{};
    }

    /// The pointer moved with the button held: past `threshold`, the pressed item is dragged.
    ///
    /// - `self`: the tracker.
    /// - `delta_x`: the movement across since the last event; ignored when `vertical`.
    /// - `delta_y`: the movement down since the last event.
    pub fn moveBy(self: *Self, delta_x: f32, delta_y: f32) void {
        const tag = self.pressed orelse return;
        if (!self.vertical) self.travel.x += delta_x;
        self.travel.y += delta_y;
        if (self.dragging == null and @max(@abs(self.travel.x), @abs(self.travel.y)) >= threshold) self.dragging = tag;
    }

    /// Drops the press and the drag under way.
    ///
    /// - `self`: the tracker.
    pub fn cancel(self: *Self) void {
        self.pressed = null;
        self.dragging = null;
        self.travel = .{};
    }
};

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    // Nothing here does I/O to trace.
    _ = log;
}

test "a press drags past the threshold, a vertical tracker counts only the movement down, and a cancel lets go" {
    var tracker = DragTracker{};
    tracker.press(4);
    tracker.moveBy(2, 1);
    try std.testing.expect(!tracker.isActive());
    try std.testing.expectEqual(renderer.Point{}, tracker.offset());
    tracker.moveBy(0, 2);
    try std.testing.expectEqual(@as(?usize, 4), tracker.dragging);
    try std.testing.expectEqual(renderer.Point{ .x = 2, .y = 3 }, tracker.offset());
    tracker.cancel();
    try std.testing.expect(!tracker.isActive() and tracker.pressed == null);

    var rows = DragTracker{ .vertical = true };
    rows.press(1);
    rows.moveBy(40, 0);
    try std.testing.expect(!rows.isActive());
    rows.moveBy(0, -3);
    try std.testing.expectEqual(renderer.Point{ .x = 0, .y = -3 }, rows.offset());
}

test "the handler tells its owner of a finished drag, and only of a dragged item" {
    const Owner = struct {
        const Self = @This();

        /// The tracker.
        drag: DragTracker = .{},
        /// The last item a finished drag released.
        released: ?usize = null,

        /// Notes the released item.
        ///
        /// - `self`: the owner.
        /// - `tag`: the item.
        fn release(self: *Self, tag: usize) void {
            self.released = tag;
        }
    };
    var owner = Owner{};
    const handler = DragTracker.callback(Owner, &owner, "drag", 9, Owner.release);
    handler.begin.?(handler.context, handler.tag);
    handler.end.?(handler.context);
    try std.testing.expectEqual(@as(?usize, null), owner.released);
    handler.begin.?(handler.context, handler.tag);
    handler.function(handler.context, 10, 0);
    handler.end.?(handler.context);
    try std.testing.expectEqual(@as(?usize, 9), owner.released);
    try std.testing.expect(owner.drag.pressed == null);
}
