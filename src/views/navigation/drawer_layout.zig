//! The layout a drawer and the content beside it share: a
//! `NavigationSplitView`'s sidebar and detail, a view and its `.inspector`.

const std = @import("std");
const log = std.log.scoped(.ziggui_drawer_layout);
const mod = @import("module.zig");
const views = @import("../module.zig");
const renderer = @import("renderer");

/// A drawer beside its content: the drawer a column at its width times how
/// far it has slid in, the content the rest. Composed from `GeometryReader`,
/// so both are laid out at the size the window gives them in the same frame.
/// It also asks the window for room (`BuildScope.requestWindowWidth`).
pub const DrawerLayout = struct {
    const Self = @This();

    /// The view beside the drawer: a split view's detail, the view an
    /// inspector is on.
    content: views.View,
    /// The drawer's own view.
    drawer: views.View,
    /// The side the drawer opens from.
    edge: views.HorizontalEdge,
    /// Whether the drawer shows; a `DrawerState`'s binding slides and drags.
    shown: renderer.Binding(bool),
    /// The drawer's widths, filled (`ColumnWidth.filled`).
    widths: views.ColumnWidth,
    /// The narrowest the content should be, asked of the window only.
    content_min_width: f32,
    /// The macOS 26 inset look: a glass panel set in from the edges.
    inset: bool = false,
    /// The drawer column's fill, when drawn as a column; null for none.
    fill: ?renderer.Color = null,
    /// Whether a column draws a hairline toward the content.
    divider: bool = true,
    /// What assistive technology calls the drawer ("Sidebar", "Inspector").
    name: []const u8,

    /// How far either side of the drawer's edge a press grabs it.
    const grab: f32 = 4;
    /// The inset panel's room from the window's edge, in points.
    const inset_outer: f32 = 10;
    /// The inset panel's room toward the content, in points.
    const inset_inner: f32 = 4;
    /// The inset panel's room above and below, in points.
    const inset_vertical: f32 = 10;
    /// The inset panel's corner radius.
    const inset_radius: f32 = 14;

    /// The drawer and its content, laid out together.
    ///
    /// - `layout`: what to lay out.
    /// - Returns: the view.
    pub fn view(layout: Self) views.View {
        const self = views.BuildScope.shared().allocator().create(Self) catch @panic("oom");
        self.* = layout;
        return views.GeometryReader(Self, self, Self.body);
    }

    /// The drawer's room beside the content, in points: its width and the
    /// hairline or inset around it, times how far it has slid in.
    ///
    /// - `self`: the layout.
    /// - `width`: the drawer's width.
    /// - `fraction`: how far it has slid in.
    /// - Returns: the room, rounded to whole points.
    fn room(self: *const Self, width: f32, fraction: f32) f32 {
        return @round((width + self.chrome()) * fraction);
    }

    /// What the drawer column holds besides the drawer: the hairline, or the inset's room.
    ///
    /// - `self`: the layout.
    /// - Returns: the width, in points.
    fn chrome(self: *const Self) f32 {
        return if (self.inset) inset_outer + inset_inner else if (self.divider) 1 else 0;
    }

    /// The drawer, the content and the drawer's edge handle at `size`.
    ///
    /// - `self`: the layout.
    /// - `size`: the size the layout is given.
    /// - Returns: the laid-out views.
    fn body(self: *const Self, size: renderer.Size) views.View {
        const state = mod.DrawerState.of(self.shown);
        const shown = self.shown.get();
        const fraction: f32 = if (state) |drawer_state| fraction: {
            drawer_state.widths = self.widths;
            drawer_state.edge = self.edge;
            break :fraction drawer_state.step(views.FrameClock.shared().time());
        } else if (shown) 1 else 0;
        const width = if (state) |drawer_state| drawer_state.width() else self.widths.ideal;
        const full = width + self.chrome();
        const taken = @min(self.room(width, fraction), @max(0, size.width));
        self.askWindow(size, state, shown, full, taken);
        if (taken <= 0) return self.content.frameMaxWidth().frameMaxHeight();
        const drawer_column = self.column(taken, width, size.height);
        const content = self.content.frameMaxWidth().frameMaxHeight();
        const panes = if (self.edge == .leading)
            views.StackBuilder.make(.horizontal, 0, .center, .{ drawer_column, content })
        else
            views.StackBuilder.make(.horizontal, 0, .center, .{ content, drawer_column });
        // A drag strip only once the drawer is still: a slide's edge moves under the pointer.
        if (state == null or state.?.sliding()) return panes;
        const handle = views.Empty().onTapGesture(state.?.pressCallback()).pointerStyle(.columnResize).frame(1 + 2 * grab, size.height);
        // From the window's side to the middle of the hairline or the inset's inner room.
        const line_at = if (self.inset) taken - inset_inner / 2 else if (self.divider) taken - 0.5 else taken;
        const before = views.Empty().frame(@max(0, line_at - 0.5 - grab), size.height);
        const strip = if (self.edge == .leading)
            views.StackBuilder.make(.horizontal, 0, .center, .{ before, handle, views.Spacer() })
        else
            views.StackBuilder.make(.horizontal, 0, .center, .{ views.Spacer(), handle, before });
        // The strip goes last, so it wins over the panes' edges.
        return views.ZStack(.{ panes, strip });
    }

    /// The drawer's column, `taken` wide: the drawer, filled, and the
    /// hairline toward the content; or the inset glass panel. The drawer
    /// keeps its full `width` however little of it shows: partly in (sliding,
    /// or the window too narrow for it), it stays at the window's edge and
    /// the content covers its inner side, so its outer side is what shows.
    ///
    /// - `self`: the layout.
    /// - `taken`: the column's width.
    /// - `width`: the drawer's own width.
    /// - `height`: its height.
    /// - Returns: the column.
    fn column(self: *const Self, taken: f32, width: f32, height: f32) views.View {
        if (self.inset) {
            const panel = self.drawer
                .frameWidth(width)
                .frameMaxHeight()
                .cornerRadius(inset_radius)
                .clipped()
                .glassEffect();
            const insets: renderer.EdgeInsets = if (self.edge == .leading)
                .{ .top = inset_vertical, .leading = inset_outer, .bottom = inset_vertical, .trailing = inset_inner }
            else
                .{ .top = inset_vertical, .leading = inset_inner, .bottom = inset_vertical, .trailing = inset_outer };
            const padded = views.StackBuilder.make(.vertical, 0, .center, .{panel})
                .paddingInsets(insets)
                .frameMaxHeight();
            const full = width + self.chrome();
            return Self.covered(self.edge, padded.frame(full, height), full, taken, height).accessibilityLabel(self.name);
        }
        var drawer = self.drawer.frameWidth(width).frameMaxHeight();
        // The fill under the drawer's content, never in place of a background the content set itself.
        if (self.fill) |fill| drawer = views.StackBuilder.make(.vertical, 0, .leading, .{drawer}).frameWidth(width).frameMaxHeight().background(fill);
        const shown = Self.covered(self.edge, drawer, width, @max(0, taken - self.chrome()), height);
        if (!self.divider) return shown.frame(taken, height).accessibilityLabel(self.name);
        const parts = if (self.edge == .leading)
            views.StackBuilder.make(.horizontal, 0, .center, .{ shown, views.VDivider() })
        else
            views.StackBuilder.make(.horizontal, 0, .center, .{ views.VDivider(), shown });
        return parts.frame(taken, height).accessibilityLabel(self.name);
    }

    /// A view `width` wide showing only its outer `visible` points at its
    /// full width, its inner side covered; all of it when `visible` reaches
    /// `width`.
    ///
    /// - `edge`: the drawer's side: a leading drawer shows its left part, a trailing one its right.
    /// - `drawer`: the drawer, framed to `width`.
    /// - `width`: its width.
    /// - `visible`: how much of it shows.
    /// - `height`: its height.
    /// - Returns: the view, `visible` wide.
    fn covered(edge: views.HorizontalEdge, drawer: views.View, width: f32, visible: f32, height: f32) views.View {
        if (visible >= width) return drawer;
        const offset: f32 = if (edge == .leading) 0 else width - visible;
        return views.ScrollViewOffset(.horizontal, offset, drawer).frame(visible, height);
    }

    /// Asks the window for the room the drawer and the content want, when
    /// the layout spans the window (nothing beside it but the drawers it
    /// sits in): its minimum width counts the content's minimum and, while
    /// the drawer shows, the drawer's least; and a window too narrow for the
    /// drawer it just opened widens. A layout inside a card or a fixed frame,
    /// which a wider window would not widen, asks nothing.
    ///
    /// - `self`: the layout.
    /// - `size`: the size the layout is given.
    /// - `state`: the drawer's state, or null for a plain binding (it never widens the window).
    /// - `shown`: whether the drawer shows (or is sliding in).
    /// - `full`: the drawer's room when all the way in.
    /// - `taken`: the room it takes this frame.
    fn askWindow(self: *const Self, size: renderer.Size, state: ?*const mod.DrawerState, shown: bool, full: f32, taken: f32) void {
        const scope = views.BuildScope.shared();
        const viewport = scope.viewport().width;
        if (viewport - size.width > scope.drawer_room_taken + 0.5) return;
        const least = if (shown) self.widths.min.? + self.chrome() else 0;
        const opening = if (state) |drawer_state| drawer_state.opening else false;
        const needed = scope.drawer_room_full + full + self.content_min_width;
        const wanted = if (opening and viewport < needed) needed else 0;
        scope.requestWindowWidth(scope.drawer_room_least + self.content_min_width + least, wanted);
        scope.noteDrawerRoom(taken, least, if (shown) full else 0);
    }
};

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    std.testing.refAllDecls(DrawerLayout);
    // Nothing here does I/O to trace.
    _ = log;
}

/// Draws the drawer tests' split views.
const Scene = struct {
    const Self = @This();

    /// A sidebar (red) beside a detail (blue), at `width` × 100 points.
    ///
    /// - `window`: the test window.
    /// - `state`: the sidebar's state.
    /// - `width`: the frame's width.
    /// - Returns: the pixels; propagates allocation failure.
    fn sidebar(window: *views.TestWindow, state: *mod.DrawerState, width: u32) !renderer.Framebuffer {
        window.begin(renderer.MacosTheme.light);
        const view = mod.NavigationSplitView(
            .{ .column_visibility = state.visibilityBinding(), .detail_min_width = 300 },
            views.Rectangle(renderer.Color.red).navigationSplitViewColumnWidth(.{ .min = 100, .ideal = 200, .max = 300 }),
            views.Rectangle(renderer.Color.blue),
        );
        window.end();
        views.BuildScope.shared().setViewport(@floatFromInt(width), 100);
        return window.render(view, width, 100);
    }

    /// A detail (blue) with an inspector (green), at `width` × 100 points.
    ///
    /// - `window`: the test window.
    /// - `shown`: the inspector's binding.
    /// - `width`: the frame's width.
    /// - Returns: the pixels; propagates allocation failure.
    fn inspector(window: *views.TestWindow, shown: renderer.Binding(bool), width: u32) !renderer.Framebuffer {
        window.begin(renderer.MacosTheme.light);
        const view = views.Rectangle(renderer.Color.blue).inspector(shown, views.Rectangle(renderer.Color.green).inspectorColumnWidth(.{ .ideal = 250 }));
        window.end();
        views.BuildScope.shared().setViewport(@floatFromInt(width), 100);
        return window.render(view, width, 100);
    }

    /// Whether a pixel is mostly `channel`.
    ///
    /// - `frame`: the pixels.
    /// - `x`: the column.
    /// - `channel`: 0 red, 1 green, 2 blue.
    /// - Returns: true when that channel leads.
    fn isChannel(frame: *const renderer.Framebuffer, x: u32, channel: usize) bool {
        const color = frame.at(x, 50);
        const values = [3]f32{ color.r, color.g, color.b };
        return values[channel] > 0.9 and values[(channel + 1) % 3] < 0.1 and values[(channel + 2) % 3] < 0.1;
    }
};

test "a sidebar drawer slides out and back in over slide_ms" {
    const window = try views.TestWindow.create(std.testing.allocator);
    defer window.destroy();
    const clock = views.FrameClock.shared();
    defer clock.setTime(0);
    clock.setTime(1000);
    var state: mod.DrawerState = .{};
    {
        var frame = try Scene.sidebar(window, &state, 800);
        defer frame.deinit();
        try std.testing.expect(Scene.isChannel(&frame, 199, 0));
        try std.testing.expect(Scene.isChannel(&frame, 201, 2));
    }
    // Hidden: the next frame starts the slide; halfway through it shows
    // less than half, then nothing.
    state.shown = false;
    {
        var frame = try Scene.sidebar(window, &state, 800);
        defer frame.deinit();
        try std.testing.expect(Scene.isChannel(&frame, 199, 0));
    }
    clock.setTime(1000 + mod.DrawerState.slide_ms / 2);
    {
        var frame = try Scene.sidebar(window, &state, 800);
        defer frame.deinit();
        try std.testing.expect(state.sliding());
        try std.testing.expect(Scene.isChannel(&frame, 10, 0));
        try std.testing.expect(Scene.isChannel(&frame, 150, 2));
    }
    clock.setTime(1000 + mod.DrawerState.slide_ms);
    {
        var frame = try Scene.sidebar(window, &state, 800);
        defer frame.deinit();
        try std.testing.expect(!state.sliding());
        try std.testing.expect(Scene.isChannel(&frame, 0, 2));
    }
}

test "a sidebar drawer's edge drags between its widths" {
    const window = try views.TestWindow.create(std.testing.allocator);
    defer window.destroy();
    defer views.PointerInput.shared().endDrag();
    var state: mod.DrawerState = .{};
    var first = try Scene.sidebar(window, &state, 800);
    first.deinit();
    // The hairline sits at 200: a press there arms the drag.
    try std.testing.expect(window.tap(.{ .x = 200, .y = 50 }));
    views.PointerInput.shared().drag(window.hits.items, .{ .x = 260, .y = 50 });
    try std.testing.expectEqual(@as(f32, 260), state.width());
    views.PointerInput.shared().drag(window.hits.items, .{ .x = 700, .y = 50 });
    try std.testing.expectEqual(@as(f32, 300), state.width());
    views.PointerInput.shared().drag(window.hits.items, .{ .x = 10, .y = 50 });
    try std.testing.expectEqual(@as(f32, 100), state.width());
    views.PointerInput.shared().endDrag();
    var frame = try Scene.sidebar(window, &state, 800);
    defer frame.deinit();
    try std.testing.expect(Scene.isChannel(&frame, 99, 0));
    try std.testing.expect(Scene.isChannel(&frame, 101, 2));
}

test "a drawer asks the window for its room, and to widen when it opens in too little" {
    const window = try views.TestWindow.create(std.testing.allocator);
    defer window.destroy();
    const request = &views.BuildScope.shared().window_width_request;
    var state: mod.DrawerState = .{};
    {
        var frame = try Scene.sidebar(window, &state, 800);
        defer frame.deinit();
        // The detail's 300 and the sidebar's least 100 and hairline; 800 is room enough.
        try std.testing.expectEqual(@as(f32, 401), request.minimum);
        try std.testing.expectEqual(@as(f32, 0), request.wanted);
    }
    {
        // At 400, already open, it asks for no widening (the user narrowed the
        // window): the detail shrinks to fit beside the sidebar.
        var frame = try Scene.sidebar(window, &state, 400);
        defer frame.deinit();
        try std.testing.expectEqual(@as(f32, 0), request.wanted);
        try std.testing.expect(Scene.isChannel(&frame, 199, 0));
        try std.testing.expect(Scene.isChannel(&frame, 300, 2));
    }
    // Hidden (headless, no clock: at once), the minimum is the detail's alone.
    state.shown = false;
    {
        var frame = try Scene.sidebar(window, &state, 400);
        defer frame.deinit();
        try std.testing.expectEqual(@as(f32, 300), request.minimum);
        try std.testing.expectEqual(@as(f32, 0), request.wanted);
    }
    // Opened in 400, the frame it opens asks the window to widen to 501; the next does not.
    state.shown = true;
    {
        var frame = try Scene.sidebar(window, &state, 400);
        defer frame.deinit();
        try std.testing.expectEqual(@as(f32, 501), request.wanted);
    }
    {
        var frame = try Scene.sidebar(window, &state, 400);
        defer frame.deinit();
        try std.testing.expectEqual(@as(f32, 0), request.wanted);
    }
}

test "a drawer in a fixed frame or a card asks nothing of the window" {
    const window = try views.TestWindow.create(std.testing.allocator);
    defer window.destroy();
    var state: mod.DrawerState = .{ .shown = false };
    var first = try Scene.sidebar(window, &state, 800);
    first.deinit();
    state.shown = true;
    window.begin(renderer.MacosTheme.light);
    const split = mod.NavigationSplitView(.{ .column_visibility = state.visibilityBinding() }, views.Rectangle(renderer.Color.red), views.Rectangle(renderer.Color.blue));
    const view = views.HStack(.{ split.frame(400, 100), views.Spacer() }).spacing(0);
    window.end();
    views.BuildScope.shared().setViewport(800, 100);
    var frame = try window.render(view, 800, 100);
    defer frame.deinit();
    // A wider window would not widen it: no minimum, no widening.
    try std.testing.expectEqual(@as(f32, 0), views.BuildScope.shared().windowWidthRequest().minimum);
    try std.testing.expectEqual(@as(f32, 0), views.BuildScope.shared().windowWidthRequest().wanted);
}

test "an inspector inside a sidebar's detail counts the sidebar in the window's minimum" {
    const window = try views.TestWindow.create(std.testing.allocator);
    defer window.destroy();
    var sidebar: mod.DrawerState = .{};
    var inspector: mod.DrawerState = .{};
    window.begin(renderer.MacosTheme.light);
    const detail = views.Rectangle(renderer.Color.blue).frameMinWidth(300).inspector(inspector.binding(), views.Rectangle(renderer.Color.green).inspectorColumnWidth(.{ .min = 150, .ideal = 200 }));
    const view = mod.NavigationSplitView(.{ .column_visibility = sidebar.visibilityBinding(), .detail_min_width = 300 }, views.Rectangle(renderer.Color.red).navigationSplitViewColumnWidth(.{ .min = 100, .ideal = 200 }), detail);
    window.end();
    views.BuildScope.shared().setViewport(1000, 100);
    var frame = try window.render(view, 1000, 100);
    defer frame.deinit();
    // The sidebar's least 101, the inspector's least 151, the content's 300.
    try std.testing.expectEqual(@as(f32, 552), views.BuildScope.shared().windowWidthRequest().minimum);
}

test "an inspector shows at the trailing edge at its ideal width, and a plain binding hides it at once" {
    const window = try views.TestWindow.create(std.testing.allocator);
    defer window.destroy();
    var shown = renderer.State(bool).init(std.testing.allocator, true);
    defer shown.deinit();
    {
        var frame = try Scene.inspector(window, shown.binding(), 800);
        defer frame.deinit();
        try std.testing.expect(Scene.isChannel(&frame, 548, 2));
        try std.testing.expect(Scene.isChannel(&frame, 551, 1));
        try std.testing.expect(Scene.isChannel(&frame, 799, 1));
    }
    shown.set(false);
    {
        var frame = try Scene.inspector(window, shown.binding(), 800);
        defer frame.deinit();
        try std.testing.expect(Scene.isChannel(&frame, 799, 2));
    }
}

test "a hidden drawer's views lose the keyboard focus" {
    const window = try views.TestWindow.create(std.testing.allocator);
    defer window.destroy();
    const focus = views.Focus.shared();
    defer focus.clear();
    var state: mod.DrawerState = .{};
    const Build = struct {
        const Self = @This();

        /// A sidebar holding one focusable view, id 42.
        ///
        /// - `test_window`: the test window.
        /// - `drawer`: the sidebar's state.
        /// - Returns: nothing; propagates allocation failure.
        fn draw(test_window: *views.TestWindow, drawer: *mod.DrawerState) !void {
            test_window.begin(renderer.MacosTheme.light);
            const view = mod.NavigationSplitView(
                .{ .column_visibility = drawer.visibilityBinding() },
                views.Rectangle(renderer.Color.red).focusable(true).id(42),
                views.Rectangle(renderer.Color.blue),
            );
            test_window.end();
            var frame = try test_window.render(view, 800, 100);
            frame.deinit();
        }
    };
    try Build.draw(window, &state);
    _ = window.press(.{ .x = 50, .y = 50 });
    try std.testing.expect(focus.isFocusedView(42, 0));
    state.shown = false;
    state.fraction = 0;
    state.slide_to = 0;
    try Build.draw(window, &state);
    try std.testing.expect(!window.key(.{ .char = 'j' }));
    try std.testing.expect(focus.focusedView() == null);
}

test "a sliding drawer keeps its width, its inner side under the content" {
    const window = try views.TestWindow.create(std.testing.allocator);
    defer window.destroy();
    const clock = views.FrameClock.shared();
    defer clock.setTime(0);
    clock.setTime(1000);
    var sidebar: mod.DrawerState = .{};
    var inspector: mod.DrawerState = .{};
    const Build = struct {
        const Self = @This();

        /// A sidebar red then green, a detail blue with an inspector green then red, each half 100 points.
        ///
        /// - `test_window`: the test window.
        /// - `left`: the sidebar's state.
        /// - `right`: the inspector's state.
        /// - Returns: the pixels; propagates allocation failure.
        fn draw(test_window: *views.TestWindow, left: *mod.DrawerState, right: *mod.DrawerState) !renderer.Framebuffer {
            test_window.begin(renderer.MacosTheme.light);
            const halves = [2]renderer.Color{ renderer.Color.red, renderer.Color.green };
            const detail = views.Rectangle(renderer.Color.blue).inspector(right.binding(), views.HStack(.{
                views.Rectangle(halves[1]).frameWidth(100),
                views.Rectangle(halves[0]).frameWidth(100),
            }).spacing(0).inspectorColumnWidth(.{ .min = 200, .ideal = 200, .max = 200 }));
            const view = mod.NavigationSplitView(
                .{ .column_visibility = left.visibilityBinding() },
                views.HStack(.{
                    views.Rectangle(halves[0]).frameWidth(100),
                    views.Rectangle(halves[1]).frameWidth(100),
                }).spacing(0).navigationSplitViewColumnWidth(.{ .min = 200, .ideal = 200, .max = 200 }),
                detail,
            );
            test_window.end();
            return test_window.render(view, 800, 100);
        }
    };
    var first = try Build.draw(window, &sidebar, &inspector);
    first.deinit();
    sidebar.shown = false;
    inspector.shown = false;
    var start = try Build.draw(window, &sidebar, &inspector);
    start.deinit();
    clock.setTime(1000 + mod.DrawerState.slide_ms / 2);
    var frame = try Build.draw(window, &sidebar, &inspector);
    defer frame.deinit();
    // About 50 points of each still show: the sidebar's red outer half, the
    // inspector's red outer half, no green squeezed in beside them.
    try std.testing.expect(Scene.isChannel(&frame, 5, 0));
    try std.testing.expect(Scene.isChannel(&frame, 40, 0));
    try std.testing.expect(Scene.isChannel(&frame, 100, 2));
    try std.testing.expect(Scene.isChannel(&frame, 760, 0));
    try std.testing.expect(Scene.isChannel(&frame, 795, 0));
    try std.testing.expect(Scene.isChannel(&frame, 700, 2));
}

test "a drawer drops its hairline when asked, the content meeting it" {
    const window = try views.TestWindow.create(std.testing.allocator);
    defer window.destroy();
    var shown = renderer.State(bool).init(std.testing.allocator, true);
    defer shown.deinit();
    window.begin(renderer.MacosTheme.light);
    const detail = views.Rectangle(renderer.Color.blue).inspector(shown.binding(), views.Rectangle(renderer.Color.green).inspectorColumnWidth(.{ .ideal = 250 }).inspectorDivider(false));
    const view = mod.NavigationSplitView(.{ .divider = false }, views.Rectangle(renderer.Color.red), detail);
    window.end();
    views.BuildScope.shared().setViewport(800, 100);
    var frame = try window.render(view, 800, 100);
    defer frame.deinit();
    try std.testing.expect(Scene.isChannel(&frame, 219, 0));
    try std.testing.expect(Scene.isChannel(&frame, 220, 2));
    try std.testing.expect(Scene.isChannel(&frame, 549, 2));
    try std.testing.expect(Scene.isChannel(&frame, 550, 1));
}
