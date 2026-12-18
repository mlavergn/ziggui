//! What a set of views made `.draggable` and `.dropDestination` drags: the
//! cell under way, how far it has moved, the cell the pointer is over, and
//! the swap a finished drag makes.

const std = @import("std");
const log = std.log.scoped(.ziggui_swap_state);
const mod = @import("module.zig");
const views = @import("../module.zig");
const renderer = @import("renderer");

/// A finished swap: the cell dragged, and the cell it was dropped on. The
/// app decides what it means (trading two cells' contents, moving one into
/// a folder).
pub const SwapMove = struct {
    const Self = @This();

    /// The cell dragged.
    from: mod.Transferable,
    /// The cell it was dropped on.
    to: mod.Transferable,
};

/// A hover handler's context: the state and the cell it reports.
const Hovered = struct {
    const Self = @This();

    /// The state told.
    state: *SwapState,
    /// The cell entered or left.
    transferable: mod.Transferable,

    /// `HoverCallback.function`.
    ///
    /// - `context`: the `Hovered`.
    /// - `inside`: true on entering, false on leaving.
    fn call(context: ?*anyopaque, inside: bool) void {
        const self: *Self = @ptrCast(@alignCast(context.?));
        self.state.hover(self.transferable, inside);
    }
};

/// The app-owned state of one set of draggable cells. A press on a cell arms
/// its drag; once the pointer moves the cell is dragged (`isDragging`), the
/// cell under the pointer is the target (`isTarget`), and the mouse-up records
/// the swap (`takeMove`). No allocator: `init` is all, and `deinit` only lets
/// go of a drag under way.
pub const SwapState = struct {
    const Self = @This();

    /// The press and the drag, by the cells' tags (`Transferable.tag`).
    drag: mod.DragTracker = .{},

    /// The cell the pointer is over, dragging or not.
    over: ?mod.Transferable = null,

    /// The swap the last finished drag made, until `takeMove` takes it.
    finished: ?SwapMove = null,

    /// Makes the state of a set with no drag under way.
    ///
    /// - Returns: the state.
    pub fn init() Self {
        const self = Self{};
        return self;
    }

    /// Lets go of a drag under way, so the pointer never calls into a freed
    /// state: call it before the state's memory goes.
    ///
    /// - `self`: the state.
    pub fn deinit(self: *Self) void {
        views.PointerInput.shared().forgetDrag(self);
        self.cancel();
    }

    /// Whether a cell is being dragged.
    ///
    /// - `self`: the state.
    /// - Returns: true while one is.
    pub fn isActive(self: *const Self) bool {
        return self.drag.isActive();
    }

    /// The cell being dragged.
    ///
    /// - `self`: the state.
    /// - Returns: the cell; null with no drag.
    pub fn dragged(self: *const Self) ?mod.Transferable {
        const tag = self.drag.dragging orelse return null;
        return mod.Transferable.fromTag(tag);
    }

    /// Whether `transferable` is the cell being dragged.
    ///
    /// - `self`: the state.
    /// - `transferable`: the cell.
    /// - Returns: whether it is dragged.
    pub fn isDragging(self: *const Self, transferable: mod.Transferable) bool {
        return self.dragged() == transferable;
    }

    /// The cell the dragged one would drop on: the one under the pointer,
    /// when it accepts the drag.
    ///
    /// - `self`: the state.
    /// - Returns: the cell; null with no drag, or none that accepts it.
    pub fn target(self: *const Self) ?mod.Transferable {
        const from = self.dragged() orelse return null;
        const over = self.over orelse return null;
        return if (over.accepts(from)) over else null;
    }

    /// Whether `transferable` is the cell the dragged one would drop on.
    ///
    /// - `self`: the state.
    /// - `transferable`: the cell.
    /// - Returns: whether it is the target.
    pub fn isTarget(self: *const Self, transferable: mod.Transferable) bool {
        return self.target() == transferable;
    }

    /// How far the dragged cell has moved from where it was pressed.
    ///
    /// - `self`: the state.
    /// - Returns: the travel; zero with no drag.
    pub fn offset(self: *const Self) renderer.Point {
        return self.drag.offset();
    }

    /// The swap the last finished drag made, once: the app makes it as it
    /// builds the next frame.
    ///
    /// - `self`: the state.
    /// - Returns: the swap; null when no drag ended since, or it ended on no target.
    pub fn takeMove(self: *Self) ?SwapMove {
        const move = self.finished;
        self.finished = null;
        return move;
    }

    /// Drops the drag under way and any swap not yet taken.
    ///
    /// - `self`: the state.
    pub fn cancel(self: *Self) void {
        self.drag.cancel();
        self.finished = null;
    }

    /// The drag handler for `transferable`, for `View.onDrag` (`View.draggable` sets it).
    ///
    /// - `self`: the state, which outlives the drag (`deinit` forgets it).
    /// - `transferable`: the cell.
    /// - Returns: the handler.
    pub fn dragCallback(self: *Self, transferable: mod.Transferable) views.DragCallback {
        return mod.DragTracker.callback(Self, self, "drag", transferable.tag(), Self.released);
    }

    /// The hover handler for `transferable`, for `View.onHover`
    /// (`View.dropDestination` sets it): how the state learns which cell the
    /// pointer is over while the button is held. Its context lives in the
    /// build scope's arena, as hover regions are made each frame.
    ///
    /// - `self`: the state, which outlives the frame.
    /// - `transferable`: the cell.
    /// - Returns: the handler.
    pub fn hoverCallback(self: *Self, transferable: mod.Transferable) views.HoverCallback {
        const bound = views.BuildScope.shared().allocator().create(Hovered) catch @panic("oom");
        bound.* = .{ .state = self, .transferable = transferable };
        return .{ .context = bound, .function = Hovered.call };
    }

    /// The pointer entered or left `transferable`.
    ///
    /// - `self`: the state.
    /// - `transferable`: the cell.
    /// - `inside`: true on entering, false on leaving.
    fn hover(self: *Self, transferable: mod.Transferable, inside: bool) void {
        if (inside) {
            self.over = transferable;
        } else if (self.over == transferable) {
            self.over = null;
        }
    }

    /// The button came up on a dragged cell: over a target, the finished swap.
    ///
    /// - `self`: the state.
    /// - `tag`: the dragged cell's tag.
    fn released(self: *Self, tag: usize) void {
        if (self.target()) |to| self.finished = .{ .from = mod.Transferable.fromTag(tag), .to = to };
    }
};

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    // Nothing here does I/O to trace.
    _ = log;
}

/// Drives a state's drag handler for a cell as the pointer would: a press,
/// a move, the button up.
const TestDrag = struct {
    const Self = @This();

    /// The cell's handler.
    handler: views.DragCallback,

    /// The handler for `transferable` on `state`.
    ///
    /// - `state`: the set's state.
    /// - `transferable`: the cell.
    /// - Returns: the driver.
    fn init(state: *SwapState, transferable: mod.Transferable) Self {
        const self = Self{ .handler = state.dragCallback(transferable) };
        return self;
    }

    /// A press on the cell.
    ///
    /// - `self`: the driver.
    fn press(self: *const Self) void {
        self.handler.begin.?(self.handler.context, self.handler.tag);
    }

    /// The pointer moving with the button held.
    ///
    /// - `self`: the driver.
    /// - `delta_x`: the movement across.
    /// - `delta_y`: the movement down.
    fn move(self: *const Self, delta_x: f32, delta_y: f32) void {
        self.handler.function(self.handler.context, delta_x, delta_y);
    }

    /// The button coming up.
    ///
    /// - `self`: the driver.
    fn release(self: *const Self) void {
        self.handler.end.?(self.handler.context);
    }
};

test "a swap lifts past the threshold, targets its own kind or a cell that takes any, and is taken once" {
    const key0 = mod.Transferable{ .index = 0 };
    const key3 = mod.Transferable{ .index = 3 };
    const knob1 = mod.Transferable{ .index = 1, .kind = 1 };
    const folder = mod.Transferable{ .index = 2, .kind = 2, .takes_any = true };
    var state = SwapState.init();
    defer state.deinit();
    const drag = TestDrag.init(&state, key0);

    state.hover(key0, true);
    drag.press();
    // Under the threshold: pressed, not dragged.
    drag.move(2, 1);
    try std.testing.expect(!state.isActive() and !state.isDragging(key0));
    try std.testing.expectEqual(renderer.Point{}, state.offset());
    drag.move(0, 2);
    try std.testing.expect(state.isActive() and state.isDragging(key0));
    try std.testing.expectEqual(renderer.Point{ .x = 2, .y = 3 }, state.offset());
    // Over itself: no target.
    try std.testing.expectEqual(@as(?mod.Transferable, null), state.target());
    // Over a knob: another kind, no target.
    state.hover(key0, false);
    state.hover(knob1, true);
    try std.testing.expect(!state.isTarget(knob1));
    // Over a folder: it takes any kind.
    state.hover(knob1, false);
    state.hover(folder, true);
    try std.testing.expect(state.isTarget(folder));
    // Over another key: the target, and the drop.
    state.hover(folder, false);
    state.hover(key3, true);
    try std.testing.expect(state.isTarget(key3));
    drag.release();
    try std.testing.expect(!state.isActive());
    try std.testing.expectEqual(SwapMove{ .from = key0, .to = key3 }, state.takeMove().?);
    try std.testing.expectEqual(@as(?SwapMove, null), state.takeMove());
}

test "a press without a drag, or a drop on no target, makes no swap" {
    const key0 = mod.Transferable{ .index = 0 };
    const knob0 = mod.Transferable{ .index = 0, .kind = 1 };
    var state = SwapState.init();
    defer state.deinit();
    const drag = TestDrag.init(&state, key0);
    drag.press();
    drag.release();
    try std.testing.expectEqual(@as(?SwapMove, null), state.takeMove());
    // Dropped on a knob: no swap.
    drag.press();
    drag.move(40, 0);
    state.hover(knob0, true);
    drag.release();
    try std.testing.expectEqual(@as(?SwapMove, null), state.takeMove());
    // Dropped outside every cell: no swap.
    state.hover(knob0, false);
    drag.press();
    drag.move(0, -40);
    drag.release();
    try std.testing.expectEqual(@as(?SwapMove, null), state.takeMove());
    // A cancel drops the drag under way.
    drag.press();
    drag.move(10, 10);
    state.cancel();
    try std.testing.expect(!state.isActive());
}

test "deinit lets go of a drag the pointer armed on the state" {
    const window = try views.TestWindow.create(std.testing.allocator);
    defer window.destroy();
    const input = views.PointerInput.shared();
    defer input.endDrag();
    var state = SwapState.init();
    window.begin(renderer.MacosTheme.light);
    const view = views.Rectangle(renderer.Color.black).frame(40, 40).onDrag(state.dragCallback(.{ .index = 0 }));
    window.end();
    var frame = try window.render(view, 40, 40);
    frame.deinit();
    try std.testing.expect(window.press(.{ .x = 20, .y = 20 }));
    input.drag(window.hits.items, .{ .x = 30, .y = 20 });
    try std.testing.expect(state.isActive());
    state.deinit();
    try std.testing.expect(!state.isActive());
    // The armed drag is forgotten: ending it calls nothing on the state.
    state.drag.press(0);
    input.endDrag();
    try std.testing.expect(state.drag.pressed != null);
}
