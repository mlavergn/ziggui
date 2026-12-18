//! What a drawer (a `NavigationSplitView`'s sidebar, an `.inspector`) keeps
//! across frames: whether it shows, its width as dragged, and its slide.

const std = @import("std");
const log = std.log.scoped(.ziggui_drawer_state);
const mod = @import("module.zig");
const views = @import("../module.zig");
const renderer = @import("renderer");

/// A drawer's state, owned by the app at a stable address (like
/// `SplitState`): whether it shows, the width the user dragged it to, and
/// how far it has slid in. Its `binding` (or, for a sidebar,
/// `visibilityBinding`) is what the drawer's view and its `DrawerToggle`
/// take; a drawer given a binding of this state slides and drags, one given
/// any other binding shows and hides at once at its ideal width. `size` is
/// what `WindowMemory.notePanes` and `restore` keep, as a `SplitState`'s.
pub const DrawerState = struct {
    const Self = @This();

    /// Whether the drawer shows, as the app or its toggle last set it.
    shown: bool = true,
    /// The drawer's width as the user last dragged it, in points; negative
    /// until then, while the drawer opens at its ideal width. Layout clamps
    /// it to the drawer's widths without writing it back.
    size: f32 = -1,
    /// How far the drawer has slid in, 0 hidden to 1 shown; negative until
    /// its first frame, which shows it as `shown` says without a slide.
    fraction: f32 = -1,
    /// Where the slide in progress started.
    slide_from: f32 = 0,
    /// Where the slide in progress ends: 1 sliding in, 0 sliding out.
    slide_to: f32 = 1,
    /// When the slide in progress started, on `FrameClock`'s clock.
    slide_start_ms: u64 = 0,
    /// Whether the last `step` started a slide in: the frame the drawer
    /// opens, when it may widen the window.
    opening: bool = false,
    /// The drawer's widths at its last frame, filled, for dragging.
    widths: views.ColumnWidth = views.ColumnWidth.sidebar,
    /// The side the drawer opens from, at its last frame: a drag toward the
    /// window's middle widens a leading drawer and narrows a trailing one.
    edge: views.HorizontalEdge = .leading,
    /// Where the pointer has dragged the edge since the press, unclamped, so
    /// past a limit the edge waits for the pointer to come back.
    drag_at: f32 = 0,

    /// How long a slide takes, in milliseconds.
    pub const slide_ms: u64 = 200;

    /// Lets go of a drag of its edge the pointer still holds, so the pointer
    /// never calls into a freed state: call it before the state's memory goes.
    ///
    /// - `self`: the state.
    pub fn deinit(self: *Self) void {
        views.PointerInput.shared().forgetDrag(self);
    }

    /// The `Binding(bool)` on `shown` a drawer's view and toggle take.
    ///
    /// - `self`: the state; must outlive the frames that use the binding.
    /// - Returns: the binding.
    pub fn binding(self: *Self) renderer.Binding(bool) {
        return .{ .context = self, .get_fn = Self.readShown, .set_fn = Self.writeShown };
    }

    /// The `Binding(NavigationSplitViewVisibility)` on `shown` a
    /// `NavigationSplitView` takes as its `column_visibility`: `.all` while
    /// shown, `.detailOnly` while hidden.
    ///
    /// - `self`: the state; must outlive the frames that use the binding.
    /// - Returns: the binding.
    pub fn visibilityBinding(self: *Self) renderer.Binding(mod.NavigationSplitViewVisibility) {
        return .{ .context = self, .get_fn = Self.readVisibility, .set_fn = Self.writeVisibility };
    }

    /// The state behind a binding `binding` made, or null for any other.
    ///
    /// - `shown`: a drawer's binding.
    /// - Returns: the state, or null.
    pub fn of(shown: renderer.Binding(bool)) ?*Self {
        if (shown.get_fn != &Self.readShown) return null;
        return @ptrCast(@alignCast(shown.context));
    }

    /// The state behind a binding `visibilityBinding` made, or null for any other.
    ///
    /// - `visibility`: a sidebar's binding.
    /// - Returns: the state, or null.
    pub fn ofVisibility(visibility: renderer.Binding(mod.NavigationSplitViewVisibility)) ?*Self {
        if (visibility.get_fn != &Self.readVisibility) return null;
        return @ptrCast(@alignCast(visibility.context));
    }

    /// The width the drawer opens at: as dragged, else the ideal, held
    /// between the drawer's widths.
    ///
    /// - `self`: the state.
    /// - Returns: the width, in points.
    pub fn width(self: *const Self) f32 {
        return self.widths.clamp(if (self.size >= 0) self.size else self.widths.ideal);
    }

    /// Advances the slide to the frame's time and returns how far the drawer
    /// shows: a change of `shown` since the last frame starts a slide from
    /// where the drawer is, which asks `FrameClock` for frames until it ends.
    /// With no clock (a headless frame, time 0) the drawer goes straight to
    /// where `shown` says.
    ///
    /// - `self`: the state.
    /// - `now_ms`: the frame's time (`FrameClock.time`).
    /// - Returns: the shown fraction, 0 hidden to 1 shown.
    pub fn step(self: *Self, now_ms: u64) f32 {
        const target: f32 = if (self.shown) 1 else 0;
        self.opening = false;
        if (self.fraction < 0 or now_ms == 0) {
            self.opening = self.fraction >= 0 and target == 1 and self.slide_to != target;
            self.fraction = target;
            self.slide_to = target;
            return target;
        }
        if (target != self.slide_to) {
            self.slide_from = self.fraction;
            self.slide_to = target;
            self.slide_start_ms = now_ms;
            self.opening = target == 1;
        }
        if (self.fraction == target) return target;
        const elapsed: f32 = @floatFromInt(now_ms -| self.slide_start_ms);
        const progress = renderer.Easing.easeOut.apply(elapsed / @as(f32, @floatFromInt(slide_ms)));
        self.fraction = self.slide_from + (target - self.slide_from) * progress;
        if (progress >= 1) {
            self.fraction = target;
        } else {
            const clock = views.FrameClock.shared();
            clock.requestFrameAt(now_ms + @max(1, clock.frameInterval()));
        }
        return self.fraction;
    }

    /// Whether a slide is under way.
    ///
    /// - `self`: the state.
    /// - Returns: true between a change of `shown` and the slide's end.
    pub fn sliding(self: *const Self) bool {
        return self.fraction >= 0 and self.fraction != self.slide_to;
    }

    /// The drawer's edge handle's tap handler: a double click puts the
    /// drawer back at its ideal width (as a width, so `WindowMemory` saves it); a press starts a drag and arms
    /// `PointerInput` to feed it the pointer's movement until the button is up.
    ///
    /// - `self`: the state; must outlive the drag.
    /// - Returns: the callback, for the handle's `onTapGesture`.
    pub fn pressCallback(self: *Self) views.Callback {
        return .{ .context = self, .function = Self.onPress };
    }

    /// Starts a drag at the drawer's current width, as a press on its edge does.
    ///
    /// - `self`: the state.
    pub fn beginDrag(self: *Self) void {
        self.drag_at = self.width();
    }

    /// Widens or narrows the drawer by a drag's movement since the last
    /// event, held between its widths. The unclamped width is kept, so the
    /// edge and the pointer stay together past a limit and back.
    ///
    /// - `self`: the state.
    /// - `delta_x`: the drag's horizontal movement.
    pub fn drag(self: *Self, delta_x: f32) void {
        self.drag_at += if (self.edge == .leading) delta_x else -delta_x;
        self.size = self.widths.clamp(self.drag_at);
    }

    /// `binding`'s reader.
    ///
    /// - `context`: the state.
    /// - Returns: whether the drawer shows.
    fn readShown(context: *anyopaque) bool {
        const self: *Self = @ptrCast(@alignCast(context));
        return self.shown;
    }

    /// `binding`'s writer.
    ///
    /// - `context`: the state.
    /// - `value`: whether the drawer shows.
    fn writeShown(context: *anyopaque, value: bool) void {
        const self: *Self = @ptrCast(@alignCast(context));
        self.shown = value;
    }

    /// `visibilityBinding`'s reader.
    ///
    /// - `context`: the state.
    /// - Returns: `.all` while shown, `.detailOnly` while hidden.
    fn readVisibility(context: *anyopaque) mod.NavigationSplitViewVisibility {
        const self: *Self = @ptrCast(@alignCast(context));
        return if (self.shown) .all else .detailOnly;
    }

    /// `visibilityBinding`'s writer.
    ///
    /// - `context`: the state.
    /// - `value`: the visibility; anything but `.detailOnly` shows the drawer.
    fn writeVisibility(context: *anyopaque, value: mod.NavigationSplitViewVisibility) void {
        const self: *Self = @ptrCast(@alignCast(context));
        self.shown = value.showsSidebar();
    }

    /// The `pressCallback` thunk: resets the width on a double click, else
    /// starts a drag and arms it.
    ///
    /// - `pointer`: the `DrawerState`.
    fn onPress(pointer: ?*anyopaque) void {
        const self: *Self = @ptrCast(@alignCast(pointer.?));
        const input = views.PointerInput.shared();
        if (input.isDoubleClick()) {
            self.size = self.widths.ideal;
            return;
        }
        self.beginDrag();
        input.armDrag(.{ .context = self, .function = Self.onDrag });
    }

    /// The armed drag's thunk: feeds the pointer's movement to `drag`.
    ///
    /// - `pointer`: the `DrawerState`.
    /// - `delta_x`: the horizontal movement.
    /// - `delta_y`: the vertical movement (unused).
    fn onDrag(pointer: ?*anyopaque, delta_x: f32, delta_y: f32) void {
        _ = delta_y;
        const self: *Self = @ptrCast(@alignCast(pointer.?));
        self.drag(delta_x);
    }
};

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    std.testing.refAllDecls(DrawerState);
    // Nothing here does I/O to trace.
    _ = log;
}

test "a drawer shows at once on its first frame, then slides over slide_ms" {
    var state: DrawerState = .{ .shown = false };
    try std.testing.expectEqual(@as(f32, 0), state.step(1000));
    state.binding().set(true);
    try std.testing.expectEqual(@as(f32, 0), state.step(1000));
    try std.testing.expect(state.sliding());
    const halfway = state.step(1000 + DrawerState.slide_ms / 2);
    try std.testing.expect(halfway > 0.5 and halfway < 1);
    try std.testing.expectEqual(@as(f32, 1), state.step(1000 + DrawerState.slide_ms));
    try std.testing.expect(!state.sliding());
    // Hidden halfway through sliding in, it slides back from where it was.
    state.visibilityBinding().set(.detailOnly);
    try std.testing.expectEqual(@as(f32, 1), state.step(2000));
    try std.testing.expect(state.step(2000 + DrawerState.slide_ms / 2) < 0.5);
    try std.testing.expectEqual(@as(f32, 0), state.step(3000));
}

test "a drawer's drag holds between its widths; a trailing drawer widens leftward" {
    var state: DrawerState = .{ .widths = views.ColumnWidth.inspector, .edge = .trailing };
    try std.testing.expectEqual(@as(f32, 270), state.width());
    state.beginDrag();
    state.drag(-50);
    try std.testing.expectEqual(@as(f32, 320), state.width());
    state.drag(-500);
    try std.testing.expectEqual(@as(f32, 400), state.width());
    // Back past the maximum, the edge waits for the pointer.
    state.drag(400);
    try std.testing.expectEqual(@as(f32, 400), state.width());
    state.drag(200);
    try std.testing.expectEqual(@as(f32, 220), state.width());
}

test "a drawer's bindings are found again from the binding" {
    var state: DrawerState = .{};
    try std.testing.expectEqual(&state, DrawerState.of(state.binding()).?);
    try std.testing.expectEqual(&state, DrawerState.ofVisibility(state.visibilityBinding()).?);
    var other = renderer.State(bool).init(std.testing.allocator, true);
    defer other.deinit();
    try std.testing.expect(DrawerState.of(other.binding()) == null);
}
