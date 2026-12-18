//! Routes the app's pointer events to what a frame painted: taps, right-clicks,
//! double and triple clicks, drags, hovers and wheel scrolls.

const std = @import("std");
const log = std.log.scoped(.ziggui_pointer_input);
const mod = @import("module.zig");
const views = @import("../module.zig");
const renderer = @import("renderer");

/// Points scrolled per unit of wheel delta. Negative so a wheel-up (positive
/// `delta_y` in SDL) moves the content toward the top (decreasing offset),
/// matching platform convention.
const scroll_speed: f32 = -28;

/// The pointer's routing state: the drag under way, where the last press
/// landed, the modifiers and click count of the tap being dispatched. The
/// app's event loop feeds it; a frame's hit regions are what it routes to.
pub const PointerInput = struct {
    const Self = @This();

    /// The `TextEditor` currently being drag-selected (set on mouse-down over its
    /// text, cleared on mouse-up). Identity only — the live geometry is re-read from
    /// the current frame's hit regions on each motion event (so scrolling mid-drag
    /// stays correct).
    text_drag: ?*views.TextFieldState = null,

    /// The binding of a slider being dragged (mouse held after a knob/track
    /// press). Identifies the slider's hit region across rebuilds, the way
    /// `text_drag` uses the `*TextFieldState` pointer for a text drag: by its
    /// context and its functions both, since sliders over one model (a
    /// settings pane's) share a context and differ only in their functions.
    slider_drag: ?renderer.Binding(f32) = null,

    /// The dragged slider's editing binding, told false when the drag ends.
    slider_editing: ?renderer.Binding(bool) = null,

    /// A drag-area handler armed by a press.
    area_drag: ?views.DragCallback = null,

    /// The pointer look of the region the last press landed on, kept while a
    /// drag it armed runs, so a divider keeps its resize cursor off its strip.
    press_style: ?views.PointerStyle = null,

    /// The last pointer position fed to `area_drag`.
    area_last: renderer.Point = .{ .x = 0, .y = 0 },

    /// Where the last primary press landed, for `armDrag` from inside a tap handler.
    press_point: renderer.Point = .{ .x = 0, .y = 0 },

    /// Called when a drag armed by `armDrag`/`onDrag` ends (mouse-up).
    drag_end: ?*const fn () void = null,

    /// Shift was held at the current tap's press.
    click_shift: bool = false,

    /// ⌘ (Ctrl off macOS) was held at the current tap's press.
    click_command: bool = false,

    /// The click count of the tap being dispatched: the presses in a row on the
    /// same target (`tapCount`).
    tap_clicks: u8 = 1,

    /// The target the last press landed on (`targetOf`), or null when it
    /// landed on none: the next press continues its count only on the same one.
    last_target: ?u64 = null,

    /// The count the last press reached on `last_target`.
    last_count: u8 = 0,

    /// The current thread's pointer state.
    threadlocal var shared_input: Self = .{};

    /// The current thread's pointer input.
    ///
    /// - Returns: the shared pointer input.
    pub fn shared() *Self {
        return &shared_input;
    }

    /// A tap handler turns the press it is handling into a drag: `callback`
    /// then gets pointer deltas.
    ///
    /// - `self`: the pointer input.
    /// - `callback`: the drag handler.
    pub fn armDrag(self: *Self, callback: views.DragCallback) void {
        self.arm(callback, self.press_point);
    }

    /// Sets what runs when an armed drag ends.
    ///
    /// - `self`: the pointer input.
    /// - `hook`: called on mouse-up after a drag; null for none.
    pub fn setDragEndHook(self: *Self, hook: ?*const fn () void) void {
        self.drag_end = hook;
    }

    /// Ends an in-progress mouse drag (the app calls this on mouse-up): an
    /// armed drag's own `end` runs, then the drag-end hook.
    ///
    /// - `self`: the pointer input.
    pub fn endDrag(self: *Self) void {
        const selection = mod.TextSelection.shared();
        if (selection.current) |*span| {
            span.dragging = false;
            if (span.anchor == span.head) selection.current = null;
        }
        if (self.area_drag) |armed| {
            if (armed.end) |end| end(armed.context);
            if (self.drag_end) |hook| hook();
        }
        // A slider let go: its editing ends, once.
        if (self.slider_editing) |editing| editing.set(false);
        self.slider_editing = null;
        self.text_drag = null;
        self.slider_drag = null;
        self.area_drag = null;
        self.press_style = null;
    }

    /// Drops every reference to `field`: a text drag on it ends. Its
    /// `TextFieldState.deinit` calls this, so a freed field is never matched.
    ///
    /// - `self`: the pointer input.
    /// - `field`: the field going away.
    pub fn forget(self: *Self, field: *const views.TextFieldState) void {
        if (self.text_drag == field) self.text_drag = null;
    }

    /// Drops an armed drag whose handler's context is `context`, without
    /// calling its `end`: the state behind it is going away, so a later move
    /// or mouse-up never calls into freed memory. A state that arms drags
    /// calls this from its `deinit`.
    ///
    /// - `self`: the pointer input.
    /// - `context`: the state going away.
    pub fn forgetDrag(self: *Self, context: *const anyopaque) void {
        const armed = self.area_drag orelse return;
        if (armed.context != @as(?*anyopaque, @constCast(context))) return;
        self.area_drag = null;
        self.press_style = null;
    }

    /// Continues a drag started by a mouse-down on a `TextEditor` (extend the
    /// caret), a `Slider` (set its value from `point.x`), selectable text or an
    /// armed drag area. The dragged control's hit region is re-emitted every
    /// frame, so this re-reads the current geometry. No-op when no drag is active.
    ///
    /// - `self`: the pointer input.
    /// - `regions`: the frame's hit regions.
    /// - `point`: the pointer.
    pub fn drag(self: *Self, regions: []const mod.HitRegion, point: renderer.Point) void {
        if (self.area_drag) |armed| {
            armed.function(armed.context, point.x - self.area_last.x, point.y - self.area_last.y);
            self.area_last = point;
            return;
        }
        if (mod.TextSelection.shared().current) |*span| if (span.dragging) {
            // The view's region is re-emitted each frame: find this frame's copy.
            var index = regions.len;
            while (index > 0) {
                index -= 1;
                switch (regions[index].action) {
                    .textSelect => |hit| if (hit.key == span.key) {
                        span.head = hit.indexAt(point);
                        return;
                    },
                    else => {},
                }
            }
            return;
        };
        if (self.text_drag == null and self.slider_drag == null) return;
        // One binding may drive two sliders (a toolbar's and a sheet's): the one pressed is the one under the press.
        if (self.slider_drag) |held| {
            var pressed: ?mod.SliderTrack = null;
            var fallback: ?mod.SliderTrack = null;
            var at = regions.len;
            while (at > 0) {
                at -= 1;
                if (regions[at].disabled) continue;
                switch (regions[at].action) {
                    .slider => |slider| if (held.sameAs(slider.binding)) {
                        if (fallback == null) fallback = slider;
                        if (pressed == null and regions[at].rect.contains(self.press_point)) pressed = slider;
                    },
                    else => {},
                }
            }
            if (pressed orelse fallback) |slider| slider.binding.set(slider.valueForX(point.x));
            return;
        }
        var index = regions.len;
        while (index > 0) {
            index -= 1;
            const region = regions[index];
            if (region.disabled) continue;
            switch (region.action) {
                .textClick => |click| if (click.state == self.text_drag) {
                    click.state.caret = click.caretIndexAt(point);
                    click.state.preferred_column = null;
                    return;
                },
                else => {},
            }
        }
    }

    /// Dispatches a tap at `point` to the top-most enabled hit region containing
    /// it. A plain tap (a callback or a selection) that arms no drag of its own
    /// also arms the nearest `onDrag` region beneath it under the point, so a
    /// tappable row inside a draggable one taps and can be dragged.
    ///
    /// - `self`: the pointer input.
    /// - `regions`: the frame's hit regions.
    /// - `point`: the tap.
    /// - Returns: true if a region took it.
    pub fn tap(self: *Self, regions: []const mod.HitRegion, point: renderer.Point) bool {
        self.press_point = point;
        self.press_style = null;
        const selection = mod.TextSelection.shared();
        // A press elsewhere clears it; a press on selectable text starts anew; a shift-press may extend it (`ended_by_press`).
        selection.ended_by_press = if (selection.current) |span| span.key else null;
        selection.current = null;
        var index = regions.len;
        while (index > 0) {
            index -= 1;
            const region = regions[index];
            if (region.action == .secondary) continue;
            if (!region.disabled and region.rect.contains(point)) {
                self.countPress(region);
                self.press_style = region.pointer_style;
                self.perform(region.action, point);
                if (self.passesDrag(region.action)) self.armBeneath(regions[0..index], point, region.rect);
                return true;
            }
        }
        // A press on nothing ends any run of clicks.
        self.last_target = null;
        self.last_count = 0;
        return false;
    }

    /// Right-click at `point`: runs the top-most `onSecondaryTap` handler under it.
    ///
    /// - `self`: the pointer input.
    /// - `regions`: the frame's hit regions.
    /// - `point`: the click.
    /// - Returns: true if a handler ran.
    pub fn secondaryTap(self: *Self, regions: []const mod.HitRegion, point: renderer.Point) bool {
        _ = self;
        var index = regions.len;
        while (index > 0) {
            index -= 1;
            const region = regions[index];
            if (region.disabled or !region.rect.contains(point)) continue;
            switch (region.action) {
                .secondary => |callback| {
                    callback.call();
                    return true;
                },
                else => {},
            }
        }
        return false;
    }

    /// Records the modifier keys held at a press so a tap handler can read them;
    /// the app runtime calls it, and tests do.
    ///
    /// - `self`: the pointer input.
    /// - `shift`: Shift was held.
    /// - `command`: ⌘ (Ctrl off macOS) was held.
    pub fn setClickModifiers(self: *Self, shift: bool, command: bool) void {
        self.click_shift = shift;
        self.click_command = command;
    }

    /// Whether Shift was held at the current tap's press (extend a selection).
    ///
    /// - `self`: the pointer input.
    /// - Returns: whether Shift was held.
    pub fn clickShift(self: *const Self) bool {
        return self.click_shift;
    }

    /// Whether ⌘ (Ctrl off macOS) was held at the current tap's press (add to a selection).
    ///
    /// - `self`: the pointer input.
    /// - Returns: whether it was held.
    pub fn clickCommand(self: *const Self) bool {
        return self.click_command;
    }

    /// Sets the click count of the tap about to be dispatched; the event loop
    /// sets it before dispatching.
    ///
    /// - `self`: the pointer input.
    /// - `count`: the click count (at least 1).
    pub fn setTapCount(self: *Self, count: u8) void {
        self.tap_clicks = @max(1, count);
    }

    /// The click count of the tap being dispatched: how many presses in a row,
    /// each within the platform's double-click time and distance, landed on the
    /// same target (its `View.id`, else its place and handler). It keeps
    /// counting past 2 (3 is a triple click) and starts again at 1 when a press
    /// lands on another target, such as a row that moved under the pointer
    /// after the first press. A row's action reads `isDoubleClick` instead.
    ///
    /// - `self`: the pointer input.
    /// - Returns: the click count.
    pub fn tapCount(self: *const Self) u8 {
        return self.tap_clicks;
    }

    /// Whether the tap being dispatched completes a double click: the second
    /// press of a pair on the same target (the 2nd, 4th, … of `tapCount`), so
    /// rapid clicks act once per pair, never on a third click, and never on a
    /// row that moved under the pointer between the two presses.
    ///
    /// - `self`: the pointer input.
    /// - Returns: true for the pair's second press.
    pub fn isDoubleClick(self: *const Self) bool {
        return self.tap_clicks >= 2 and self.tap_clicks % 2 == 0;
    }

    /// Handles a double-click at `point`: if the top-most region under it is an
    /// editable text field, selects the word there.
    ///
    /// - `self`: the pointer input.
    /// - `regions`: the frame's hit regions.
    /// - `point`: the click.
    /// - Returns: true when it selected a word; false so the caller can fall back to a tap.
    pub fn doubleClick(self: *Self, regions: []const mod.HitRegion, point: renderer.Point) bool {
        var index = regions.len;
        while (index > 0) {
            index -= 1;
            const region = regions[index];
            if (region.disabled or !region.rect.contains(point)) continue;
            switch (region.action) {
                .textClick => |click| {
                    mod.Focus.shared().set(click.state);
                    click.state.selectWordAt(click.caretIndexAt(point));
                    self.text_drag = null; // a double-click selects a word; it does not arm a drag
                    return true;
                },
                else => return false, // a non-text control is on top — let the caller tap it
            }
        }
        return false;
    }

    /// Handles a triple-click at `point`: if the top-most region under it is an
    /// editable text field, selects all of its text.
    ///
    /// - `self`: the pointer input.
    /// - `regions`: the frame's hit regions.
    /// - `point`: the click.
    /// - Returns: true when it selected the text.
    pub fn tripleClick(self: *Self, regions: []const mod.HitRegion, point: renderer.Point) bool {
        var index = regions.len;
        while (index > 0) {
            index -= 1;
            const region = regions[index];
            if (region.disabled or !region.rect.contains(point)) continue;
            switch (region.action) {
                .textClick => |click| {
                    mod.Focus.shared().set(click.state);
                    click.state.selectAll();
                    self.text_drag = null;
                    return true;
                },
                else => return false,
            }
        }
        return false;
    }

    /// The pointer moved from `from` to `to` (null = outside the window): tells
    /// each enabled hover region it left (`false`), then each it entered
    /// (`true`), so a menu bar hears the old title's leave before the new one's
    /// enter.
    ///
    /// - `self`: the pointer input.
    /// - `regions`: the frame's hover regions.
    /// - `from`: where the pointer was.
    /// - `to`: where it is.
    /// - Returns: whether any callback fired.
    pub fn hover(self: *const Self, regions: []const mod.HoverRegion, from: ?renderer.Point, to: ?renderer.Point) bool {
        _ = self;
        var fired = false;
        for ([_]bool{ false, true }) |entering| {
            for (regions) |region| {
                if (region.disabled) continue;
                const was = if (from) |point| region.rect.contains(point) else false;
                const now = if (to) |point| region.rect.contains(point) else false;
                if (was == now or now != entering) continue;
                region.callback.call(now);
                fired = true;
            }
        }
        return fired;
    }

    /// Routes a wheel delta to the top-most scroll region containing `point`
    /// (back-to-front, like `tap`): its `vertical_target` when it names one (a
    /// table's header scrolls the table's rows), else its own position. A
    /// region whose content fits, with nothing to scroll up or down, passes the
    /// delta on to what is behind it. A modal's absorbing region
    /// (`ScrollRegion.absorbing`) takes it outside its holes and moves nothing;
    /// inside one, it goes on behind.
    ///
    /// - `self`: the pointer input.
    /// - `regions`: the frame's scroll regions.
    /// - `point`: the pointer.
    /// - `delta_y`: SDL's `wheel.y`, positive away from the user.
    /// - Returns: true if a region consumed it.
    pub fn scroll(self: *const Self, regions: []const mod.ScrollRegion, point: renderer.Point, delta_y: f32) bool {
        _ = self;
        var index = regions.len;
        while (index > 0) {
            index -= 1;
            const region = regions[index];
            if (region.rect.contains(point)) {
                if (region.stops(point)) return true;
                if (region.absorbs) continue;
                const target = region.vertical_target orelse region.state;
                // Content that fits moves nothing: the delta goes on to what is behind.
                if (target.viewport_height > 0 and target.maxOffset() <= 0) continue;
                target.scrollBy(delta_y * scroll_speed);
                target.wheel_point = point;
                Self.showScrollbars(target);
                return true;
            }
        }
        return false;
    }

    /// Routes a wheel event with both deltas: `delta_y` as `scroll` does,
    /// and `delta_x` to the top-most horizontal region (`ScrollViewStateBoth`)
    /// containing `point`, passing over vertical-only ones in front of it, but
    /// never past a modal's absorbing region: a sideways delta over a sheet
    /// that only scrolls up and down moves nothing behind it. A zero delta is
    /// skipped.
    ///
    /// - `self`: the pointer input.
    /// - `regions`: the frame's scroll regions, back to front.
    /// - `point`: the pointer.
    /// - `delta_x`: SDL's `wheel.x`, positive to the right.
    /// - `delta_y`: SDL's `wheel.y`, positive away from the user.
    /// - Returns: true when a region took either delta.
    pub fn scrollBoth(self: *const Self, regions: []const mod.ScrollRegion, point: renderer.Point, delta_x: f32, delta_y: f32) bool {
        var consumed = false;
        if (delta_y != 0) consumed = self.scroll(regions, point, delta_y);
        if (delta_x == 0) return consumed;
        var index = regions.len;
        while (index > 0) {
            index -= 1;
            const region = regions[index];
            if (!region.rect.contains(point)) continue;
            if (region.stops(point)) return true;
            if (!region.horizontal) continue;
            // Content as narrow as the viewport moves nothing: the delta goes on to what is behind.
            if (region.state.viewport_width > 0 and region.state.maxOffsetX() <= 0) continue;
            // Positive x is to the right: the content moves left, so the offset grows.
            region.state.scrollByX(-delta_x * scroll_speed);
            Self.showScrollbars(region.state);
            return true;
        }
        return consumed;
    }

    /// What the pointer should look like at `point`: while a drag runs, the
    /// look of the region that armed it (a divider's resize, the closed hand
    /// for an open one, else the arrow; the I-beam while selecting text);
    /// otherwise the style of the top-most region under it
    /// (`View.pointerStyle`), else the I-beam over a text field, an editor or
    /// selectable text, else the arrow.
    ///
    /// - `self`: the pointer input.
    /// - `regions`: the frame's hit regions.
    /// - `point`: the pointer.
    /// - Returns: the pointer's look.
    pub fn pointerStyleAt(self: *const Self, regions: []const mod.HitRegion, point: renderer.Point) views.PointerStyle {
        if (mod.TextSelection.shared().current) |span| if (span.dragging) return .horizontalText;
        if (self.area_drag != null) {
            const style = self.press_style orelse return .default;
            return if (style == .grabIdle) .grabActive else style;
        }
        var index = regions.len;
        while (index > 0) {
            index -= 1;
            const region = regions[index];
            if (region.disabled or region.action == .secondary or !region.rect.contains(point)) continue;
            if (region.pointer_style) |style| return style;
            return switch (region.action) {
                .textClick, .focus, .textSelect => .horizontalText,
                else => .default,
            };
        }
        return .default;
    }

    /// Arms `callback` as the drag under way from `point`, telling it so (`begin`).
    ///
    /// - `self`: the pointer input.
    /// - `callback`: the drag handler.
    /// - `point`: where the drag starts.
    fn arm(self: *Self, callback: views.DragCallback, point: renderer.Point) void {
        self.area_drag = callback;
        self.area_last = point;
        if (callback.begin) |begin| begin(callback.context, callback.tag);
    }

    /// Whether a tap that ran `action` leaves the press free to arm an
    /// `onDrag` region beneath it: a plain tap that started no drag of its own.
    /// A toggle or a stepper changes on the press, so pressing one to drag its
    /// row would change it too: they keep the press to themselves.
    ///
    /// - `self`: the pointer input.
    /// - `action`: the tapped region's action, just performed.
    /// - Returns: whether to look beneath it.
    fn passesDrag(self: *const Self, action: mod.HitAction) bool {
        if (self.area_drag != null or self.text_drag != null or self.slider_drag != null) return false;
        return switch (action) {
            .callback, .select => true,
            else => false,
        };
    }

    /// Arms the nearest draggable view beneath a tapped region, when the tapped
    /// region is part of it: a tap on a sheet's button, or on a context menu's
    /// full-frame dismiss area, over a draggable row never drags the row.
    ///
    /// - `self`: the pointer input.
    /// - `regions`: the regions beneath the tapped one, in paint order.
    /// - `point`: the press.
    /// - `tapped`: the tapped region's rect.
    fn armBeneath(self: *Self, regions: []const mod.HitRegion, point: renderer.Point, tapped: renderer.Rect) void {
        var index = regions.len;
        while (index > 0) {
            index -= 1;
            const region = regions[index];
            if (region.disabled or !region.rect.contains(point)) continue;
            switch (region.action) {
                .drag => |armed| {
                    if (region.rect.containsRect(tapped, 0.5)) self.arm(armed, point);
                    return;
                },
                // A sheet's or popover's scrim: nothing under it takes the press.
                .dismiss => return,
                else => {},
            }
        }
    }

    /// Does what a tapped region does.
    ///
    /// - `self`: the pointer input.
    /// - `action`: the region's action.
    /// - `point`: the tap.
    fn perform(self: *Self, action: mod.HitAction, point: renderer.Point) void {
        switch (action) {
            .callback => |callback| callback.call(),
            .toggle, .dismiss => |binding| binding.set(!binding.get()),
            .slider => |slider| {
                // Editing begins before the press's value lands, as SwiftUI's `onEditingChanged`.
                if (slider.editing) |editing| editing.set(true);
                self.slider_editing = slider.editing;
                slider.binding.set(slider.valueForX(point.x));
                self.slider_drag = slider.binding; // arm a drag so mouse-move tracks the knob
            },
            .step => |step| {
                const next = std.math.clamp(step.binding.get() + step.delta, step.min, step.max);
                step.binding.set(next);
            },
            .focus => |field| mod.Focus.shared().set(field),
            .textClick => |click| {
                mod.Focus.shared().set(click.state);
                const caret = click.caretIndexAt(point);
                click.state.caret = caret;
                click.state.last_caret = caret;
                // Anchor the selection here: a pure click leaves anchor == caret (no
                // selection); a drag (see `drag`) then extends from this point.
                click.state.selection_anchor = caret;
                click.state.preferred_column = null;
                self.text_drag = click.state;
            },
            .select => |selected| selected.binding.set(selected.value),
            .drag => |armed| self.arm(armed, point),
            .textSelect => |hit| {
                const at = hit.indexAt(point);
                mod.TextSelection.shared().current = .{ .key = hit.key, .anchor = at, .head = at, .dragging = true };
            },
            .secondary => {},
        }
    }

    /// Counts a press on `region`: the platform's count (`setTapCount`)
    /// continues the run only when the press lands on the target the last one
    /// did; on another target it starts again at 1.
    ///
    /// - `self`: the pointer input.
    /// - `region`: the region pressed.
    fn countPress(self: *Self, region: mod.HitRegion) void {
        const target = Self.targetOf(region);
        const continues = self.tap_clicks > 1 and self.last_target == target;
        self.tap_clicks = if (continues) self.last_count +| 1 else 1;
        self.last_target = target;
        self.last_count = self.tap_clicks;
    }

    /// Surfaces a scrolled view's overlay scrollbar and keeps the loop awake
    /// long enough for it to fade back out (see `FrameClock.scrollbarsAnimating`).
    ///
    /// - `state`: the scroll position the wheel just moved.
    fn showScrollbars(state: *mod.ScrollState) void {
        const clock = views.FrameClock.shared();
        state.last_active_ms = clock.time_ms;
        clock.keepScrollbarsVisible();
    }

    /// What a region is, for counting clicks: its `View.id`, else its frame,
    /// the kind of its action and, for a callback, its handler (a tagged
    /// callback's context is rebuilt each frame, so its place tells rows apart).
    ///
    /// - `region`: the region.
    /// - Returns: the target's key.
    fn targetOf(region: mod.HitRegion) u64 {
        var hasher = std.hash.Wyhash.init(0);
        if (region.id) |identity| {
            hasher.update("id");
            hasher.update(std.mem.asBytes(&identity));
            return hasher.final();
        }
        hasher.update(std.mem.asBytes(&region.rect));
        hasher.update(@tagName(region.action));
        switch (region.action) {
            .callback => |callback| {
                const handler = @intFromPtr(callback.function);
                hasher.update(std.mem.asBytes(&handler));
            },
            else => {},
        }
        return hasher.final();
    }
};

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    // Nothing here does I/O to trace.
    _ = log;
}

test "view: dispatchScroll routes a wheel delta to the region under the point" {
    var first = mod.ScrollState{ .content_height = 200, .viewport_height = 100, .offset = 50 };
    var second = mod.ScrollState{ .content_height = 200, .viewport_height = 100, .offset = 50 };
    const regions = [_]mod.ScrollRegion{
        .{ .rect = .{ .x = 0, .y = 0, .width = 100, .height = 100 }, .state = &first },
        .{ .rect = .{ .x = 0, .y = 100, .width = 100, .height = 100 }, .state = &second },
    };
    const input = PointerInput.shared();
    // a point in region b's rect moves b, not a
    try std.testing.expect(input.scroll(&regions, .{ .x = 50, .y = 150 }, 1));
    try std.testing.expectEqual(@as(f32, 50), first.offset);
    try std.testing.expect(second.offset != 50);
    // a point outside every region consumes nothing
    try std.testing.expect(!input.scroll(&regions, .{ .x = 500, .y = 500 }, 1));
}

test "view: dispatchScrollXY sends sideways deltas only to horizontal regions" {
    var vertical = mod.ScrollState{ .content_height = 200, .viewport_height = 100, .offset = 50 };
    var both = mod.ScrollState{ .content_height = 200, .viewport_height = 100, .offset = 50, .content_width = 300, .viewport_width = 100, .offset_x = 50 };
    const regions = [_]mod.ScrollRegion{
        .{ .rect = .{ .x = 0, .y = 0, .width = 100, .height = 100 }, .state = &vertical },
        .{ .rect = .{ .x = 0, .y = 100, .width = 100, .height = 100 }, .state = &both, .horizontal = true },
    };
    const input = PointerInput.shared();
    // Sideways over the vertical region: nothing takes it.
    try std.testing.expect(!input.scrollBoth(&regions, .{ .x = 50, .y = 50 }, 1, 0));
    try std.testing.expectEqual(@as(f32, 50), vertical.offset);
    // Sideways over the horizontal region: to the right grows the offset; the vertical one is untouched.
    try std.testing.expect(input.scrollBoth(&regions, .{ .x = 50, .y = 150 }, 1, 0));
    try std.testing.expect(both.offset_x > 50);
    try std.testing.expectEqual(@as(f32, 50), both.offset);
    // Down still goes to the region under the point, as dispatchScroll does.
    try std.testing.expect(input.scrollBoth(&regions, .{ .x = 50, .y = 50 }, 0, -1));
    try std.testing.expect(vertical.offset > 50);
}

test "view: an absorbing region stops the wheel behind it; regions in front still scroll" {
    var behind = mod.ScrollState{ .content_height = 400, .viewport_height = 100, .offset = 50, .content_width = 400, .viewport_width = 100, .offset_x = 50 };
    var front = mod.ScrollState{ .content_height = 400, .viewport_height = 100, .offset = 50 };
    const everything: renderer.Rect = .{ .x = 0, .y = 0, .width = 200, .height = 200 };
    const hole: renderer.Rect = .{ .x = 150, .y = 150, .width = 50, .height = 50 };
    // Back to front: the view behind, the modal's scrim, the modal's vertical scroll view.
    const regions = [_]mod.ScrollRegion{
        .{ .rect = everything, .state = &behind, .horizontal = true },
        mod.ScrollRegion.absorbing(everything, &.{hole}),
        .{ .rect = .{ .x = 50, .y = 50, .width = 100, .height = 100 }, .state = &front },
    };
    const input = PointerInput.shared();

    // Over the modal's scroll view: down moves it; sideways stops at the scrim.
    try std.testing.expect(input.scrollBoth(&regions, .{ .x = 100, .y = 100 }, 0, -1));
    try std.testing.expect(front.offset > 50);
    try std.testing.expect(input.scrollBoth(&regions, .{ .x = 100, .y = 100 }, 1, 0));
    try std.testing.expectEqual(@as(f32, 50), behind.offset_x);

    // Over the scrim: taken, and nothing moves either way.
    try std.testing.expect(input.scrollBoth(&regions, .{ .x = 10, .y = 10 }, 1, -1));
    try std.testing.expectEqual(@as(f32, 50), behind.offset);
    try std.testing.expectEqual(@as(f32, 50), behind.offset_x);

    // Through the scrim's hole, the view behind scrolls.
    try std.testing.expect(input.scrollBoth(&regions, .{ .x = 175, .y = 175 }, 1, -1));
    try std.testing.expect(behind.offset > 50);
    try std.testing.expect(behind.offset_x > 50);
}

test "an armed drag hears its press, its moves and, once, its end" {
    const Probe = struct {
        const Self = @This();
        tag: ?usize = null,
        travel: f32 = 0,
        ends: u32 = 0,
        /// Notes the press that armed the drag.
        ///
        /// - `context`: the probe.
        /// - `tag`: the drag's tag.
        fn begin(context: ?*anyopaque, tag: usize) void {
            const self: *Self = @ptrCast(@alignCast(context.?));
            self.tag = tag;
        }
        /// Adds a move to the travel.
        ///
        /// - `context`: the probe.
        /// - `delta_x`: the sideways move.
        /// - `delta_y`: the downward move.
        fn move(context: ?*anyopaque, delta_x: f32, delta_y: f32) void {
            const self: *Self = @ptrCast(@alignCast(context.?));
            self.travel += delta_x + delta_y;
        }
        /// Counts the drag's end.
        ///
        /// - `context`: the probe.
        fn end(context: ?*anyopaque) void {
            const self: *Self = @ptrCast(@alignCast(context.?));
            self.ends += 1;
        }
    };
    var probe: Probe = .{};
    const regions = [_]mod.HitRegion{
        .{ .rect = .{ .x = 0, .y = 0, .width = 100, .height = 20 }, .action = .{ .drag = .{ .context = &probe, .function = Probe.move, .begin = Probe.begin, .end = Probe.end, .tag = 7 } }, .disabled = false },
    };
    const input = PointerInput.shared();
    defer input.endDrag();
    try std.testing.expect(input.tap(&regions, .{ .x = 10, .y = 10 }));
    try std.testing.expectEqual(@as(?usize, 7), probe.tag);
    input.drag(&regions, .{ .x = 10, .y = 16 });
    try std.testing.expectEqual(@as(f32, 6), probe.travel);
    input.endDrag();
    input.endDrag();
    try std.testing.expectEqual(@as(u32, 1), probe.ends);
}

test "a drag whose state goes away is dropped without its end" {
    const Probe = struct {
        const Self = @This();
        ends: u32 = 0,
        /// Ignores a move.
        ///
        /// - `context`: the probe.
        /// - `delta_x`: the sideways move.
        /// - `delta_y`: the downward move.
        fn move(context: ?*anyopaque, delta_x: f32, delta_y: f32) void {
            _ = context;
            _ = delta_x;
            _ = delta_y;
        }
        /// Counts the drag's end.
        ///
        /// - `context`: the probe.
        fn end(context: ?*anyopaque) void {
            const self: *Self = @ptrCast(@alignCast(context.?));
            self.ends += 1;
        }
    };
    var probe: Probe = .{};
    var other: Probe = .{};
    const regions = [_]mod.HitRegion{
        .{ .rect = .{ .x = 0, .y = 0, .width = 100, .height = 20 }, .action = .{ .drag = .{ .context = &probe, .function = Probe.move, .end = Probe.end } }, .disabled = false },
    };
    const input = PointerInput.shared();
    defer input.endDrag();
    try std.testing.expect(input.tap(&regions, .{ .x = 10, .y = 10 }));
    // Another state's going away leaves this drag armed.
    input.forgetDrag(&other);
    try std.testing.expect(input.area_drag != null);
    input.forgetDrag(&probe);
    try std.testing.expect(input.area_drag == null);
    input.endDrag();
    try std.testing.expectEqual(@as(u32, 0), probe.ends);
}

test "a tap on a tappable view inside a draggable one taps it and arms the drag" {
    const Probe = struct {
        const Self = @This();
        taps: u32 = 0,
        travel: f32 = 0,
        ends: u32 = 0,
        /// Counts a tap.
        ///
        /// - `self`: the probe.
        fn tapped(self: *Self) void {
            self.taps += 1;
        }
        /// Adds a move to the travel.
        ///
        /// - `context`: the probe.
        /// - `delta_x`: the sideways move.
        /// - `delta_y`: the downward move.
        fn move(context: ?*anyopaque, delta_x: f32, delta_y: f32) void {
            const self: *Self = @ptrCast(@alignCast(context.?));
            self.travel += delta_x + delta_y;
        }
        /// Counts the drag's end.
        ///
        /// - `context`: the probe.
        fn end(context: ?*anyopaque) void {
            const self: *Self = @ptrCast(@alignCast(context.?));
            self.ends += 1;
        }
    };
    var probe: Probe = .{};
    const outer: renderer.Rect = .{ .x = 0, .y = 0, .width = 100, .height = 40 };
    const regions = [_]mod.HitRegion{
        .{ .rect = outer, .action = .{ .drag = .{ .context = &probe, .function = Probe.move, .end = Probe.end } }, .disabled = false },
        .{ .rect = .{ .x = 0, .y = 0, .width = 100, .height = 20 }, .action = .{ .callback = views.Callback.init(Probe, &probe, Probe.tapped) }, .disabled = false },
    };
    const input = PointerInput.shared();
    defer input.endDrag();
    // On the tappable part: the tap runs, and the press drags.
    try std.testing.expect(input.tap(&regions, .{ .x = 10, .y = 10 }));
    try std.testing.expectEqual(@as(u32, 1), probe.taps);
    input.drag(&regions, .{ .x = 10, .y = 15 });
    try std.testing.expectEqual(@as(f32, 5), probe.travel);
    input.endDrag();
    try std.testing.expectEqual(@as(u32, 1), probe.ends);
    // Outside the draggable view, a tap arms nothing.
    try std.testing.expect(!input.tap(&regions, .{ .x = 10, .y = 90 }));
    try std.testing.expect(input.area_drag == null);
}

test "a tap on an overlay above a draggable view never arms its drag" {
    const Probe = struct {
        const Self = @This();
        taps: u32 = 0,
        /// Counts a tap.
        ///
        /// - `self`: the probe.
        fn tapped(self: *Self) void {
            self.taps += 1;
        }
        /// Ignores a move.
        fn move(_: ?*anyopaque, _: f32, _: f32) void {}
    };
    var probe: Probe = .{};
    var shown = renderer.State(bool).init(std.testing.allocator, true);
    defer shown.deinit();
    const row: renderer.Rect = .{ .x = 0, .y = 0, .width = 100, .height = 40 };
    const input = PointerInput.shared();
    defer input.endDrag();
    // A sheet: its scrim, then its button, both over the row.
    const sheet = [_]mod.HitRegion{
        .{ .rect = row, .action = .{ .drag = .{ .context = &probe, .function = Probe.move } }, .disabled = false },
        .{ .rect = .{ .x = 0, .y = 0, .width = 400, .height = 400 }, .action = .{ .dismiss = shown.binding() }, .disabled = false },
        .{ .rect = .{ .x = 5, .y = 5, .width = 300, .height = 30 }, .action = .{ .callback = views.Callback.init(Probe, &probe, Probe.tapped) }, .disabled = false },
    };
    try std.testing.expect(input.tap(&sheet, .{ .x = 10, .y = 10 }));
    try std.testing.expectEqual(@as(u32, 1), probe.taps);
    try std.testing.expect(input.area_drag == null);
    // A context menu's full-frame dismiss area over the row.
    const menu = [_]mod.HitRegion{
        .{ .rect = row, .action = .{ .drag = .{ .context = &probe, .function = Probe.move } }, .disabled = false },
        .{ .rect = .{ .x = 0, .y = 0, .width = 400, .height = 400 }, .action = .{ .callback = views.Callback.init(Probe, &probe, Probe.tapped) }, .disabled = false },
    };
    try std.testing.expect(input.tap(&menu, .{ .x = 10, .y = 10 }));
    try std.testing.expect(input.area_drag == null);
}

test "a toggle inside a draggable view flips on the press but never arms the drag" {
    const Probe = struct {
        const Self = @This();
        /// Ignores a move.
        fn move(_: ?*anyopaque, _: f32, _: f32) void {}
    };
    var probe: Probe = .{};
    var on = renderer.State(bool).init(std.testing.allocator, false);
    defer on.deinit();
    const input = PointerInput.shared();
    defer input.endDrag();
    const regions = [_]mod.HitRegion{
        .{ .rect = .{ .x = 0, .y = 0, .width = 100, .height = 40 }, .action = .{ .drag = .{ .context = &probe, .function = Probe.move } }, .disabled = false },
        .{ .rect = .{ .x = 60, .y = 10, .width = 30, .height = 20 }, .action = .{ .toggle = on.binding() }, .disabled = false },
    };
    try std.testing.expect(input.tap(&regions, .{ .x = 70, .y = 20 }));
    try std.testing.expect(on.get());
    try std.testing.expect(input.area_drag == null);
}

/// Records what a tap's handler heard, for the click-counting tests.
const ClickProbe = struct {
    const Self = @This();

    /// The count the last tap heard.
    var count: u8 = 0;
    /// Whether the last tap completed a double click.
    var double: bool = false;

    /// A row's tap handler: notes the count and the double click.
    fn heard() void {
        count = PointerInput.shared().tapCount();
        double = PointerInput.shared().isDoubleClick();
    }

    /// A press as the event loop makes one: the platform's raw click count,
    /// the tap, then the count put back.
    ///
    /// - `regions`: the frame's hit regions.
    /// - `point`: the press.
    /// - `raw`: the platform's click count.
    fn press(regions: []const mod.HitRegion, point: renderer.Point, raw: u8) void {
        const input = PointerInput.shared();
        input.setTapCount(raw);
        defer input.setTapCount(1);
        _ = input.tap(regions, point);
    }
};

test "a double click is a pair of presses on one target, not a third or a fourth click's" {
    const tapped = views.Callback.action(ClickProbe.heard);
    const regions = [_]mod.HitRegion{
        .{ .rect = .{ .x = 0, .y = 0, .width = 100, .height = 20 }, .action = .{ .callback = tapped }, .disabled = false },
        .{ .rect = .{ .x = 0, .y = 20, .width = 100, .height = 20 }, .action = .{ .callback = tapped }, .disabled = false },
    };
    const first_row = renderer.Point{ .x = 10, .y = 10 };
    ClickProbe.press(&regions, first_row, 1);
    try std.testing.expect(!ClickProbe.double);
    ClickProbe.press(&regions, first_row, 2);
    try std.testing.expect(ClickProbe.double);
    // A third rapid click is not another double click; the fourth completes a second pair.
    ClickProbe.press(&regions, first_row, 3);
    try std.testing.expectEqual(@as(u8, 3), ClickProbe.count);
    try std.testing.expect(!ClickProbe.double);
    ClickProbe.press(&regions, first_row, 4);
    try std.testing.expect(ClickProbe.double);
    // The platform still counting, a press on another row starts again at 1.
    ClickProbe.press(&regions, .{ .x = 10, .y = 30 }, 5);
    try std.testing.expectEqual(@as(u8, 1), ClickProbe.count);
    try std.testing.expect(!ClickProbe.double);
}

test "a row that moved under the pointer between two presses is no double click" {
    const tapped = views.Callback.action(ClickProbe.heard);
    const rect = renderer.Rect{ .x = 0, .y = 0, .width = 100, .height = 20 };
    const point = renderer.Point{ .x = 10, .y = 10 };
    // The first press lands on file A; the list then changes, and B is where A was.
    const before = [_]mod.HitRegion{.{ .rect = rect, .action = .{ .callback = tapped }, .disabled = false, .id = 0xA }};
    const after = [_]mod.HitRegion{.{ .rect = rect, .action = .{ .callback = tapped }, .disabled = false, .id = 0xB }};
    ClickProbe.press(&before, point, 1);
    ClickProbe.press(&after, point, 2);
    try std.testing.expectEqual(@as(u8, 1), ClickProbe.count);
    try std.testing.expect(!ClickProbe.double);
    // B clicked again stays B: that pair is a double click.
    ClickProbe.press(&after, point, 3);
    try std.testing.expect(ClickProbe.double);
}

test "pointer: a region's pointer style shows over it and through the drag it arms" {
    const Probe = struct {
        const Self = @This();

        /// Arms a drag that does nothing, as a divider's press does.
        fn press(_: ?*anyopaque) void {
            PointerInput.shared().armDrag(.{ .function = Self.moved });
        }

        /// A drag's move that does nothing.
        fn moved(_: ?*anyopaque, _: f32, _: f32) void {}

        /// A tap that does nothing.
        fn ignore(_: ?*anyopaque) void {}
    };
    const input = PointerInput.shared();
    defer input.endDrag();
    const regions = [_]mod.HitRegion{
        .{ .rect = .{ .x = 0, .y = 0, .width = 100, .height = 100 }, .action = .{ .callback = .{ .function = Probe.ignore } }, .disabled = false },
        .{ .rect = .{ .x = 48, .y = 0, .width = 4, .height = 100 }, .action = .{ .callback = .{ .function = Probe.press } }, .disabled = false, .pointer_style = .columnResize },
    };
    try std.testing.expectEqual(views.PointerStyle.default, input.pointerStyleAt(&regions, .{ .x = 10, .y = 10 }));
    try std.testing.expectEqual(views.PointerStyle.columnResize, input.pointerStyleAt(&regions, .{ .x = 50, .y = 10 }));
    try std.testing.expect(input.tap(&regions, .{ .x = 50, .y = 10 }));
    // Dragged off the strip, the divider keeps its look until the drag ends.
    try std.testing.expectEqual(views.PointerStyle.columnResize, input.pointerStyleAt(&regions, .{ .x = 10, .y = 10 }));
    input.endDrag();
    try std.testing.expectEqual(views.PointerStyle.default, input.pointerStyleAt(&regions, .{ .x = 10, .y = 10 }));
}

test "pointer: an open hand closes while the drag it arms runs" {
    const Probe = struct {
        const Self = @This();

        /// Arms a drag that does nothing, as a picture's press does.
        fn press(_: ?*anyopaque) void {
            PointerInput.shared().armDrag(.{ .function = Self.moved });
        }

        /// A drag's move that does nothing.
        fn moved(_: ?*anyopaque, _: f32, _: f32) void {}
    };
    const input = PointerInput.shared();
    defer input.endDrag();
    const regions = [_]mod.HitRegion{
        .{ .rect = .{ .x = 0, .y = 0, .width = 100, .height = 100 }, .action = .{ .callback = .{ .function = Probe.press } }, .disabled = false, .pointer_style = .grabIdle },
    };
    try std.testing.expectEqual(views.PointerStyle.grabIdle, input.pointerStyleAt(&regions, .{ .x = 10, .y = 10 }));
    try std.testing.expect(input.tap(&regions, .{ .x = 10, .y = 10 }));
    try std.testing.expectEqual(views.PointerStyle.grabActive, input.pointerStyleAt(&regions, .{ .x = 150, .y = 10 }));
    input.endDrag();
    try std.testing.expectEqual(views.PointerStyle.grabIdle, input.pointerStyleAt(&regions, .{ .x = 10, .y = 10 }));
}

test "pointer: a scroll view whose content fits passes the wheel on, and a header's goes to its target" {
    var page = mod.ScrollState{ .content_height = 1000, .viewport_height = 400 };
    var short = mod.ScrollState{ .content_height = 50, .viewport_height = 100, .content_width = 100, .viewport_width = 100 };
    var rows = mod.ScrollState{ .content_height = 2000, .viewport_height = 300 };
    var header = mod.ScrollState{ .content_height = 24, .viewport_height = 24 };
    const regions = [_]mod.ScrollRegion{
        .{ .rect = .{ .x = 0, .y = 0, .width = 400, .height = 400 }, .state = &page },
        .{ .rect = .{ .x = 0, .y = 0, .width = 100, .height = 100 }, .state = &short, .horizontal = true },
        .{ .rect = .{ .x = 200, .y = 0, .width = 200, .height = 24 }, .state = &header, .vertical_target = &rows },
    };
    const input = PointerInput.shared();
    // Over the short view, up and down and across, the page behind takes the wheel.
    try std.testing.expect(input.scrollBoth(&regions, .{ .x = 50, .y = 50 }, 1, -1));
    try std.testing.expect(page.offset > 0);
    try std.testing.expectEqual(@as(f32, 0), short.offset_x);
    // Over the header, the rows it names scroll, and its own position stays.
    try std.testing.expect(input.scroll(&regions, .{ .x = 300, .y = 12 }, -1));
    try std.testing.expect(rows.offset > 0);
    try std.testing.expectEqual(@as(f32, 0), header.offset);
}
