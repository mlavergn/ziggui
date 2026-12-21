//! The view engine's pipeline tests: views built, lowered, laid out, painted
//! and tapped through `ViewRenderer` and `PointerInput`, as an app runs them.

const std = @import("std");
const log = std.log.scoped(.ziggui_view_engine_test);
const mod = @import("module.zig");
const renderer = @import("renderer");
const scenes = @import("scenes");
const events = @import("events");
const task = @import("task");

/// Every theme family's light and dark themes, macOS in both its looks: what
/// the painter tests run each control in.
const painter_families = [_]renderer.Theme{
    renderer.MacosTheme.light,
    renderer.MacosTheme.dark,
    renderer.MacosTheme.flat_light,
    renderer.MacosTheme.flat_dark,
    renderer.Win2000Theme.light,
    renderer.Win2000Theme.dark,
    renderer.Windows10Theme.light,
    renderer.Windows10Theme.dark,
    renderer.KdeTheme.light,
    renderer.KdeTheme.dark,
    renderer.MuiTheme.light,
    renderer.MuiTheme.dark,
};

/// Counts the taps `Callback.action` handlers make.
const Counter = struct {
    const Self = @This();

    /// Primary taps.
    var value: u32 = 0;

    /// Secondary taps.
    var secondary: u32 = 0;

    /// Counts a primary tap.
    fn increment() void {
        value += 1;
    }

    /// Counts a secondary tap.
    fn incrementSecondary() void {
        secondary += 1;
    }
};

/// Records an armed drag's travel and its end.
const DragProbe = struct {
    const Self = @This();

    /// How far the pointer moved down.
    var travel: f32 = 0;

    /// How many times the drag ended.
    var ended: u32 = 0;

    /// Adds a move's vertical delta.
    ///
    /// - `delta_y`: how far the pointer moved down.
    fn move(_: ?*anyopaque, _: f32, delta_y: f32) void {
        travel += delta_y;
    }

    /// Counts the drag's end.
    fn end() void {
        ended += 1;
    }
};

/// Builders and probes the tests share.
const Fixtures = struct {
    const Self = @This();

    /// A row for `ForEach`.
    ///
    /// - `string`: the row's text.
    /// - Returns: the row.
    fn makeRow(string: []const u8) mod.View {
        return mod.Text(string);
    }

    /// A grid cell of a color, 20 points tall.
    ///
    /// - `cell_color`: the cell's color.
    /// - Returns: the cell.
    fn gridCell(cell_color: renderer.Color) mod.View {
        return mod.Rectangle(cell_color).frameHeight(20);
    }

    /// The coverage width of the first glyph a display list holds.
    ///
    /// - `display_list`: the commands.
    /// - Returns: the width, or null without a glyph.
    fn firstGlyphCoverageWidth(display_list: *const renderer.DisplayList) ?u32 {
        for (display_list.commands.items) |command| {
            if (command == .glyph) return command.glyph.coverage.width;
        }
        return null;
    }
};

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    // Nothing here does I/O to trace.
    _ = log;
}

test "view: a second background replaces the first and is counted in Debug; replacingBackground is not" {
    const before = mod.View.replaced_backgrounds.load(.monotonic);
    const twice = mod.Text("x").background(renderer.Color.white).padding(4).background(renderer.Color.black);
    try std.testing.expectEqual(renderer.Color.black, twice.modifiers.background.?.color);
    const counted: u32 = if (mod.is_debug) 1 else 0;
    try std.testing.expectEqual(before + counted, mod.View.replaced_backgrounds.load(.monotonic));
    // Meant: not counted.
    _ = mod.Text("x").background(renderer.Color.white).replacingBackground(renderer.Color.black);
    try std.testing.expectEqual(before + counted, mod.View.replaced_backgrounds.load(.monotonic));
    // Layered in a stack: nothing replaced.
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    mod.BuildScope.shared().begin(arena.allocator());
    defer mod.BuildScope.shared().end();
    _ = mod.VStack(.{mod.Text("x").background(renderer.Color.white)}).background(renderer.Color.black);
    try std.testing.expectEqual(before + counted, mod.View.replaced_backgrounds.load(.monotonic));
}

test "view: modifiers chain and set fields" {
    var environment = mod.TestEnvironment.init();
    environment.setup();
    defer environment.deinit();
    const view = mod.Text("Hi").padding(8).foregroundStyle(renderer.Color.red).font(.title).opacity(0.5);
    try std.testing.expectEqual(renderer.EdgeInsets.all(8), view.modifiers.padding.?);
    try std.testing.expectEqual(renderer.Color.red, view.modifiers.foreground.?);
    try std.testing.expectEqual(mod.FontToken.title, view.modifiers.font.?);
    try std.testing.expectEqual(@as(f32, 0.5), view.modifiers.opacity);
}

test "view: frameMinWidth floors a filling frame's width, and a wider proposal still fills" {
    var environment = mod.TestEnvironment.init();
    environment.setup();
    defer environment.deinit();
    var context = environment.context();
    const tree = mod.Text("Hi").frameMaxWidth().frameMinWidth(300);
    try std.testing.expectApproxEqAbs(@as(f32, 300), (try mod.ViewRenderer.measure(&context, tree, .{ .width = 200, .height = null })).width, 0.5);
    try std.testing.expectApproxEqAbs(@as(f32, 500), (try mod.ViewRenderer.measure(&context, tree, .{ .width = 500, .height = null })).width, 0.5);
}

test "view: fixedSize keeps a Toggle at its ideal width beside a Spacer" {
    var environment = mod.TestEnvironment.init();
    environment.setup();
    defer environment.deinit();
    var context = environment.context();
    var display_list = renderer.DisplayList.init(std.testing.allocator);
    defer display_list.deinit();
    var on = renderer.State(bool).init(std.testing.allocator, false);
    defer on.deinit();
    const ideal = (try mod.ViewRenderer.measure(&context, mod.Toggle("Amend", on.binding()), .unspecified)).width;
    // Alone it fills what it is offered; fixed, it stays at its ideal width.
    try std.testing.expectApproxEqAbs(@as(f32, 400), (try mod.ViewRenderer.measure(&context, mod.Toggle("Amend", on.binding()), .{ .width = 400, .height = null })).width, 0.5);
    try std.testing.expectApproxEqAbs(ideal, (try mod.ViewRenderer.measure(&context, mod.Toggle("Amend", on.binding()).fixedSize(), .{ .width = 400, .height = null })).width, 0.5);
    // In a row the Spacer takes all the slack, so the switch stays by its label.
    const row = mod.HStack(.{ mod.Toggle("Amend", on.binding()).fixedSize(), mod.Spacer() });
    try mod.ViewRenderer.render(&context, row, .{ .x = 0, .y = 0, .width = 400, .height = 30 }, &display_list);
    try std.testing.expectEqual(@as(usize, 1), environment.hits.items.len);
    try std.testing.expectApproxEqAbs(@as(f32, 0), environment.hits.items[0].rect.x, 0.5);
    try std.testing.expectApproxEqAbs(ideal, environment.hits.items[0].rect.width, 0.5);
}

test "view: VStack measures to sum of child heights plus spacing" {
    var environment = mod.TestEnvironment.init();
    environment.setup();
    defer environment.deinit();
    var context = environment.context();
    const tree = mod.VStack(.{ mod.Text("AAAA"), mod.Text("B") }).spacing(10);
    const size = try mod.ViewRenderer.measure(&context, tree, .unspecified);
    const line_height = renderer.TextShaper.init(&environment.font.face).lineHeight(environment.context().theme.typography.body.size);
    try std.testing.expectApproxEqAbs(2 * line_height + 10, size.height, 0.5);
    // width = wider of the two lines (the 4-char line)
    const four_width = renderer.TextShaper.init(&environment.font.face).measureLineWidth("AAAA", context.theme.typography.body.size);
    try std.testing.expectApproxEqAbs(four_width, size.width, 0.5);
}

test "view: Rectangle fills its frame with color" {
    var environment = mod.TestEnvironment.init();
    environment.setup();
    defer environment.deinit();
    var context = environment.context();
    var display_list = renderer.DisplayList.init(std.testing.allocator);
    defer display_list.deinit();
    const tree = mod.Rectangle(renderer.Color.red);
    try mod.ViewRenderer.render(&context, tree, .{ .x = 0, .y = 0, .width = 20, .height = 20 }, &display_list);

    var framebuffer = try renderer.Framebuffer.init(std.testing.allocator, 20, 20);
    defer framebuffer.deinit();
    framebuffer.clear(renderer.Color.white);
    try renderer.Rasterizer.init(std.testing.allocator, &framebuffer).render(display_list.commands.items);
    try std.testing.expect(framebuffer.at(10, 10).approxEql(renderer.Color.red, 0.02));
}

test "view: padding insets the content" {
    var environment = mod.TestEnvironment.init();
    environment.setup();
    defer environment.deinit();
    var context = environment.context();
    var display_list = renderer.DisplayList.init(std.testing.allocator);
    defer display_list.deinit();
    // A red rectangle padded 5 inside a 20x20 frame -> red only in the inner 10x10.
    const tree = mod.Rectangle(renderer.Color.red).padding(5);
    try mod.ViewRenderer.render(&context, tree, .{ .x = 0, .y = 0, .width = 20, .height = 20 }, &display_list);

    var framebuffer = try renderer.Framebuffer.init(std.testing.allocator, 20, 20);
    defer framebuffer.deinit();
    framebuffer.clear(renderer.Color.white);
    try renderer.Rasterizer.init(std.testing.allocator, &framebuffer).render(display_list.commands.items);
    try std.testing.expect(framebuffer.at(10, 10).approxEql(renderer.Color.red, 0.02)); // inside
    try std.testing.expect(framebuffer.at(1, 1).approxEql(renderer.Color.white, 0.05)); // padding margin
}

test "view: background paints behind text" {
    var environment = mod.TestEnvironment.init();
    environment.setup();
    defer environment.deinit();
    var context = environment.context();
    var display_list = renderer.DisplayList.init(std.testing.allocator);
    defer display_list.deinit();
    const tree = mod.Text("A").padding(4).background(renderer.Color.blue);
    const size = try mod.ViewRenderer.measure(&context, tree, .unspecified);
    try mod.ViewRenderer.render(&context, tree, renderer.Rect.fromOriginSize(.{}, size), &display_list);
    // first command should be the background fill
    try std.testing.expect(display_list.commands.items[0] == .fillRoundedRect);
    try std.testing.expect(display_list.commands.items[0].fillRoundedRect.color.approxEql(renderer.Color.blue, 0.02));
}

test "view: Button registers a hit region and tap fires the action" {
    var environment = mod.TestEnvironment.init();
    environment.setup();
    defer environment.deinit();
    var context = environment.context();
    var display_list = renderer.DisplayList.init(std.testing.allocator);
    defer display_list.deinit();

    Counter.value = 0;
    const tree = mod.Button("Click", mod.Callback.action(Counter.increment));
    const size = try mod.ViewRenderer.measure(&context, tree, .unspecified);
    try mod.ViewRenderer.render(&context, tree, renderer.Rect.fromOriginSize(.{}, size), &display_list);

    try std.testing.expectEqual(@as(usize, 1), environment.hits.items.len);
    // tap inside -> fires
    try std.testing.expect(mod.PointerInput.shared().tap(environment.hits.items, .{ .x = size.width / 2, .y = size.height / 2 }));
    try std.testing.expectEqual(@as(u32, 1), Counter.value);
    // tap outside -> nothing
    try std.testing.expect(!mod.PointerInput.shared().tap(environment.hits.items, .{ .x = 9999, .y = 9999 }));
    try std.testing.expectEqual(@as(u32, 1), Counter.value);
}

test "view: disabled view's tap region does not fire" {
    var environment = mod.TestEnvironment.init();
    environment.setup();
    defer environment.deinit();
    var context = environment.context();
    var display_list = renderer.DisplayList.init(std.testing.allocator);
    defer display_list.deinit();
    Counter.value = 0;
    const tree = mod.Rectangle(renderer.Color.red).frame(20, 20).onTapGesture(mod.Callback.action(Counter.increment)).disabled(true);
    try mod.ViewRenderer.render(&context, tree, .{ .x = 0, .y = 0, .width = 20, .height = 20 }, &display_list);
    try std.testing.expect(!mod.PointerInput.shared().tap(environment.hits.items, .{ .x = 10, .y = 10 }));
    try std.testing.expectEqual(@as(u32, 0), Counter.value);
}

test "view: a right-click handler fires on secondary only, a tap on primary only" {
    var environment = mod.TestEnvironment.init();
    environment.setup();
    defer environment.deinit();
    var context = environment.context();
    var display_list = renderer.DisplayList.init(std.testing.allocator);
    defer display_list.deinit();
    Counter.value = 0;
    const tree = mod.Rectangle(renderer.Color.red).frame(20, 20).onTapGesture(mod.Callback.action(Counter.increment)).onSecondaryTap(mod.Callback.action(Counter.incrementSecondary));
    try mod.ViewRenderer.render(&context, tree, .{ .x = 0, .y = 0, .width = 20, .height = 20 }, &display_list);
    try std.testing.expect(mod.PointerInput.shared().tap(environment.hits.items, .{ .x = 10, .y = 10 }));
    try std.testing.expectEqual(@as(u32, 1), Counter.value);
    try std.testing.expectEqual(@as(u32, 0), Counter.secondary);
    try std.testing.expect(mod.PointerInput.shared().secondaryTap(environment.hits.items, .{ .x = 10, .y = 10 }));
    try std.testing.expectEqual(@as(u32, 1), Counter.value);
    try std.testing.expectEqual(@as(u32, 1), Counter.secondary);
    try std.testing.expect(!mod.PointerInput.shared().secondaryTap(environment.hits.items, .{ .x = 99, .y = 99 }));
}

test "view: a tap handler can arm a drag from its own press; the end hook fires once" {
    var environment = mod.TestEnvironment.init();
    environment.setup();
    defer environment.deinit();
    var context = environment.context();
    var display_list = renderer.DisplayList.init(std.testing.allocator);
    defer display_list.deinit();
    DragProbe.travel = 0;
    DragProbe.ended = 0;
    const tree = mod.Rectangle(renderer.Color.red).frame(20, 20).onTapGesture(mod.Callback.action(struct {
        const Self = @This();

        /// Arms a drag from the tap.
        fn arm() void {
            mod.PointerInput.shared().armDrag(.{ .function = DragProbe.move });
        }
    }.arm));
    try mod.ViewRenderer.render(&context, tree, .{ .x = 0, .y = 0, .width = 20, .height = 20 }, &display_list);
    mod.PointerInput.shared().setDragEndHook(DragProbe.end);
    defer mod.PointerInput.shared().setDragEndHook(null);
    try std.testing.expect(mod.PointerInput.shared().tap(environment.hits.items, .{ .x = 10, .y = 4 }));
    mod.PointerInput.shared().drag(environment.hits.items, .{ .x = 10, .y = 14 });
    mod.PointerInput.shared().drag(environment.hits.items, .{ .x = 10, .y = 19 });
    try std.testing.expectEqual(@as(f32, 15), DragProbe.travel);
    mod.PointerInput.shared().endDrag();
    mod.PointerInput.shared().endDrag();
    try std.testing.expectEqual(@as(u32, 1), DragProbe.ended);
}

test "view: ForEach expands into stack children" {
    var environment = mod.TestEnvironment.init();
    environment.setup();
    defer environment.deinit();
    var context = environment.context();
    const items = [_][]const u8{ "a", "b", "c" };
    const tree = mod.VStack(.{mod.ForEach(&items, Fixtures.makeRow)});
    try std.testing.expectEqual(@as(usize, 3), tree.kind.stack.children.len);
    const size = try mod.ViewRenderer.measure(&context, tree, .unspecified);
    try std.testing.expect(size.height > 0);
}

test "view: HStack lays children left to right" {
    var environment = mod.TestEnvironment.init();
    environment.setup();
    defer environment.deinit();
    var context = environment.context();
    const tree = mod.HStack(.{ mod.Rectangle(renderer.Color.red).frame(10, 10), mod.Rectangle(renderer.Color.blue).frame(10, 10) }).spacing(5);
    const size = try mod.ViewRenderer.measure(&context, tree, .unspecified);
    try std.testing.expectApproxEqAbs(@as(f32, 25), size.width, 0.01); // 10 + 5 + 10
    try std.testing.expectApproxEqAbs(@as(f32, 10), size.height, 0.01);
}

test "view: fmt allocates state-derived text in the build arena" {
    var environment = mod.TestEnvironment.init();
    environment.setup();
    defer environment.deinit();
    const text = mod.BuildScope.shared().print("Count: {d}", .{42});
    try std.testing.expectEqualStrings("Count: 42", text);
}

test "view: Toggle reflects and mutates its binding" {
    var environment = mod.TestEnvironment.init();
    environment.setup();
    defer environment.deinit();
    var context = environment.context();
    var value = renderer.State(bool).init(std.testing.allocator, false);
    defer value.deinit();

    // off: little/no accent in the switch
    var off_framebuffer = try environment.renderToFramebuffer(&context, mod.Toggle("", value.binding()).frame(60, 30), .{ .x = 0, .y = 0, .width = 60, .height = 30 }, 60, 30);
    defer off_framebuffer.deinit();
    const off_blue = mod.TestEnvironment.countBlue(&off_framebuffer);

    // tapping flips the binding
    try std.testing.expect(mod.PointerInput.shared().tap(environment.hits.items, .{ .x = 45, .y = 15 }));
    try std.testing.expect(value.get());

    // on: accent track now visible
    environment.hits.clearRetainingCapacity();
    var on_framebuffer = try environment.renderToFramebuffer(&context, mod.Toggle("", value.binding()).frame(60, 30), .{ .x = 0, .y = 0, .width = 60, .height = 30 }, 60, 30);
    defer on_framebuffer.deinit();
    try std.testing.expect(mod.TestEnvironment.countBlue(&on_framebuffer) > off_blue + 20);
}

test "view: Slider sets value from tap position" {
    var environment = mod.TestEnvironment.init();
    environment.setup();
    defer environment.deinit();
    var context = environment.context();
    var value = renderer.State(f32).init(std.testing.allocator, 0);
    defer value.deinit();
    var framebuffer = try environment.renderToFramebuffer(&context, mod.Slider(value.binding(), 0, 1), .{ .x = 0, .y = 0, .width = 100, .height = 20 }, 100, 20);
    defer framebuffer.deinit();
    // tap near the right end -> value near max
    try std.testing.expect(mod.PointerInput.shared().tap(environment.hits.items, .{ .x = 95, .y = 10 }));
    try std.testing.expect(value.get() > 0.8);
    // tap near the left -> value near min
    try std.testing.expect(mod.PointerInput.shared().tap(environment.hits.items, .{ .x = 5, .y = 10 }));
    try std.testing.expect(value.get() < 0.2);
}

test "view: Slider follows mouse drag after press" {
    var environment = mod.TestEnvironment.init();
    environment.setup();
    defer environment.deinit();
    var context = environment.context();
    var value = renderer.State(f32).init(std.testing.allocator, 0);
    defer value.deinit();
    var framebuffer = try environment.renderToFramebuffer(&context, mod.Slider(value.binding(), 0, 1), .{ .x = 0, .y = 0, .width = 100, .height = 20 }, 100, 20);
    defer framebuffer.deinit();

    // Press near the left arms a drag.
    try std.testing.expect(mod.PointerInput.shared().tap(environment.hits.items, .{ .x = 5, .y = 10 }));
    try std.testing.expect(value.get() < 0.2);
    // Dragging the mouse right (button held) tracks the knob.
    mod.PointerInput.shared().drag(environment.hits.items, .{ .x = 95, .y = 10 });
    try std.testing.expect(value.get() > 0.8);
    // Dragging past the right edge clamps to max, not beyond.
    mod.PointerInput.shared().drag(environment.hits.items, .{ .x = 500, .y = 10 });
    try std.testing.expectApproxEqAbs(@as(f32, 1.0), value.get(), 0.001);
    // After release, a stray move no longer changes the value.
    mod.PointerInput.shared().endDrag();
    mod.PointerInput.shared().drag(environment.hits.items, .{ .x = 5, .y = 10 });
    try std.testing.expectApproxEqAbs(@as(f32, 1.0), value.get(), 0.001);
}

test "view: sliders over one model drag only the one pressed" {
    // Two values in one model: their bindings share a context and differ in their functions, as a settings pane's do.
    const Pair = struct {
        const Self = @This();

        first: f32 = 0,
        second: f32 = 0,

        /// Reads the first value.
        ///
        /// - `context`: the pair.
        /// - Returns: the first value.
        fn getFirst(context: *anyopaque) f32 {
            return @as(*Self, @ptrCast(@alignCast(context))).first;
        }

        /// Sets the first value.
        ///
        /// - `context`: the pair.
        /// - `value`: the new value.
        fn setFirst(context: *anyopaque, value: f32) void {
            @as(*Self, @ptrCast(@alignCast(context))).first = value;
        }

        /// Reads the second value.
        ///
        /// - `context`: the pair.
        /// - Returns: the second value.
        fn getSecond(context: *anyopaque) f32 {
            return @as(*Self, @ptrCast(@alignCast(context))).second;
        }

        /// Sets the second value.
        ///
        /// - `context`: the pair.
        /// - `value`: the new value.
        fn setSecond(context: *anyopaque, value: f32) void {
            @as(*Self, @ptrCast(@alignCast(context))).second = value;
        }
    };
    var environment = mod.TestEnvironment.init();
    environment.setup();
    defer environment.deinit();
    var context = environment.context();
    var pair = Pair{};
    const tree = mod.VStack(.{
        mod.Slider(.{ .context = &pair, .get_fn = Pair.getFirst, .set_fn = Pair.setFirst }, 0, 1),
        mod.Slider(.{ .context = &pair, .get_fn = Pair.getSecond, .set_fn = Pair.setSecond }, 0, 1),
    });
    var framebuffer = try environment.renderToFramebuffer(&context, tree, .{ .x = 0, .y = 0, .width = 100, .height = 60 }, 100, 60);
    defer framebuffer.deinit();
    // Press the top slider's left end, then drag right: the top one follows, the bottom one stays.
    var top: ?f32 = null;
    for (environment.hits.items) |region| switch (region.action) {
        .slider => |slider| if (slider.binding.set_fn == Pair.setFirst) {
            top = region.rect.midY();
        },
        else => {},
    };
    try std.testing.expect(mod.PointerInput.shared().tap(environment.hits.items, .{ .x = 5, .y = top.? }));
    mod.PointerInput.shared().drag(environment.hits.items, .{ .x = 95, .y = top.? + 25 });
    mod.PointerInput.shared().endDrag();
    try std.testing.expect(pair.first > 0.8);
    try std.testing.expectEqual(@as(f32, 0), pair.second);
}

test "view: a stepped Slider lands on its steps and tells when a press starts and ends" {
    var environment = mod.TestEnvironment.init();
    environment.setup();
    defer environment.deinit();
    var context = environment.context();
    var value = renderer.State(f32).init(std.testing.allocator, 0);
    defer value.deinit();
    var editing = renderer.State(bool).init(std.testing.allocator, false);
    defer editing.deinit();
    const slider = mod.Slider(value.binding(), 0, 10).sliderStep(2.5).onEditingChanged(editing.binding());
    var framebuffer = try environment.renderToFramebuffer(&context, slider, .{ .x = 0, .y = 0, .width = 100, .height = 20 }, 100, 20);
    defer framebuffer.deinit();
    try std.testing.expect(mod.PointerInput.shared().tap(environment.hits.items, .{ .x = 40, .y = 10 }));
    try std.testing.expect(editing.get());
    const landed = value.get();
    try std.testing.expectApproxEqAbs(@round(landed / 2.5) * 2.5, landed, 1e-5);
    mod.PointerInput.shared().drag(environment.hits.items, .{ .x = 500, .y = 10 });
    try std.testing.expectApproxEqAbs(@as(f32, 10), value.get(), 1e-5);
    try std.testing.expect(editing.get());
    mod.PointerInput.shared().endDrag();
    try std.testing.expect(!editing.get());
}

test "view: Icon paints a glyph from the bundled set" {
    var environment = mod.TestEnvironment.init();
    environment.setup();
    defer environment.deinit();
    var context = environment.context();
    var framebuffer = try environment.renderToFramebuffer(&context, mod.Icon(.heart, 24, renderer.Color.red), .{ .x = 0, .y = 0, .width = 24, .height = 24 }, 24, 24);
    defer framebuffer.deinit();
    // Some red pixels were inked somewhere in the box.
    var inked: usize = 0;
    var y: u32 = 0;
    while (y < 24) : (y += 1) {
        var x: u32 = 0;
        while (x < 24) : (x += 1) {
            if (framebuffer.at(x, y).r > 0.3) inked += 1;
        }
    }
    try std.testing.expect(inked > 0);
}

test "view: ButtonIcon reserves space for its leading glyph" {
    var environment = mod.TestEnvironment.init();
    environment.setup();
    defer environment.deinit();
    var context = environment.context();
    const plain = try mod.ViewRenderer.measure(&context, mod.Button("Think", mod.Callback.action(Counter.increment)), .unspecified);
    const iconed = try mod.ViewRenderer.measure(&context, mod.ButtonIcon("Think", .sparkles, mod.Callback.action(Counter.increment)), .unspecified);
    try std.testing.expectEqual(plain.height, iconed.height);
    try std.testing.expectEqual(plain.width + mod.ControlMetrics.button_icon_size + mod.ControlMetrics.button_icon_gap, iconed.width);
}

test "view: glassEffect draws the theme's glass surface behind content" {
    var environment = mod.TestEnvironment.init();
    environment.setup();
    defer environment.deinit();
    var context = environment.context();
    var display_list = renderer.DisplayList.init(std.testing.allocator);
    defer display_list.deinit();
    // The macOS painter's glass surface starts with a backdrop frost.
    try mod.ViewRenderer.render(&context, mod.Empty().frame(80, 28).glassEffect(), .{ .x = 0, .y = 0, .width = 80, .height = 28 }, &display_list);
    var saw_blur = false;
    for (display_list.commands.items) |command| {
        if (command == .blurRect) saw_blur = true;
    }
    try std.testing.expect(saw_blur);
}

test "view: IconButton fires its callback on tap" {
    var environment = mod.TestEnvironment.init();
    environment.setup();
    defer environment.deinit();
    var context = environment.context();
    const TapCounter = struct {
        const Self = @This();
        var hits: u32 = 0;
        /// Counts a hit.
        fn tap(_: ?*anyopaque) void {
            hits += 1;
        }
    };
    TapCounter.hits = 0;
    const callback = mod.Callback{ .function = TapCounter.tap };
    var framebuffer = try environment.renderToFramebuffer(&context, mod.IconButton(.trash, 20, callback), .{ .x = 0, .y = 0, .width = 32, .height = 32 }, 32, 32);
    defer framebuffer.deinit();
    try std.testing.expect(mod.PointerInput.shared().tap(environment.hits.items, .{ .x = 16, .y = 16 }));
    try std.testing.expectEqual(@as(u32, 1), TapCounter.hits);
}

test "view: Icon paints nothing when no icon cache is wired" {
    var environment = mod.TestEnvironment.init();
    environment.setup();
    defer environment.deinit();
    var context = environment.context();
    context.icon_cache = null; // simulate an app that didn't wire the icon font
    var display_list = renderer.DisplayList.init(std.testing.allocator);
    defer display_list.deinit();
    try mod.ViewRenderer.render(&context, mod.Icon(.heart, 24, renderer.Color.red), .{ .x = 0, .y = 0, .width = 24, .height = 24 }, &display_list);
    // No glyph command emitted for the icon.
    for (display_list.commands.items) |command| try std.testing.expect(command != .glyph);
}

test "view: Stepper increments and clamps" {
    var environment = mod.TestEnvironment.init();
    environment.setup();
    defer environment.deinit();
    var context = environment.context();
    var value = renderer.State(i64).init(std.testing.allocator, 5);
    defer value.deinit();
    var framebuffer = try environment.renderToFramebuffer(&context, mod.Stepper("Count", value.binding(), 0, 6, 1), .{ .x = 0, .y = 0, .width = 120, .height = 28 }, 120, 28);
    defer framebuffer.deinit();
    // the chevron column hugs the trailing edge: up = top half increments
    try std.testing.expect(mod.PointerInput.shared().tap(environment.hits.items, .{ .x = 110, .y = 6 }));
    try std.testing.expectEqual(@as(i64, 6), value.get());
    try std.testing.expect(mod.PointerInput.shared().tap(environment.hits.items, .{ .x = 110, .y = 6 })); // clamp at max
    try std.testing.expectEqual(@as(i64, 6), value.get());
    // down = bottom half decrements
    try std.testing.expect(mod.PointerInput.shared().tap(environment.hits.items, .{ .x = 110, .y = 22 }));
    try std.testing.expectEqual(@as(i64, 5), value.get());
}

test "view: ProgressView fills proportionally" {
    var environment = mod.TestEnvironment.init();
    environment.setup();
    defer environment.deinit();
    var context = environment.context();
    var framebuffer = try environment.renderToFramebuffer(&context, mod.ProgressView(0.5), .{ .x = 0, .y = 0, .width = 100, .height = 20 }, 100, 20);
    defer framebuffer.deinit();
    try std.testing.expect(framebuffer.at(10, 10).b > framebuffer.at(10, 10).r); // left half accent
    try std.testing.expect(!(framebuffer.at(90, 10).b > framebuffer.at(90, 10).r + 0.2)); // right half unfilled
}

test "view: LinearGradient interpolates across its frame" {
    var environment = mod.TestEnvironment.init();
    environment.setup();
    defer environment.deinit();
    var context = environment.context();
    var framebuffer = try environment.renderToFramebuffer(&context, mod.LinearGradient(renderer.Color.red, renderer.Color.blue, .{ .x = 0, .y = 0 }, .{ .x = 1, .y = 0 }), .{ .x = 0, .y = 0, .width = 100, .height = 10 }, 100, 10);
    defer framebuffer.deinit();
    try std.testing.expect(framebuffer.at(2, 5).r > 0.8);
    try std.testing.expect(framebuffer.at(97, 5).b > 0.8);
}

test "view: Image blits pixels" {
    var environment = mod.TestEnvironment.init();
    environment.setup();
    defer environment.deinit();
    var context = environment.context();
    // 4x4 opaque green image; an Image keeps its intrinsic size by default.
    var pixels: [64]u8 = undefined;
    for (0..16) |index| pixels[index * 4 ..][0..4].* = .{ 0, 255, 0, 255 };
    const image = renderer.Image{ .width = 4, .height = 4, .pixels = &pixels };
    var framebuffer = try environment.renderToFramebuffer(&context, mod.Image(image), .{ .x = 0, .y = 0, .width = 4, .height = 4 }, 4, 4);
    defer framebuffer.deinit();
    try std.testing.expect(framebuffer.at(2, 2).approxEql(renderer.Color.green, 0.02));
}

test "view: Label draws an icon swatch then the title" {
    var environment = mod.TestEnvironment.init();
    environment.setup();
    defer environment.deinit();
    var context = environment.context();
    var display_list = renderer.DisplayList.init(std.testing.allocator);
    defer display_list.deinit();
    const tree = mod.Label("Wi-Fi", renderer.Color.blue);
    const size = try mod.ViewRenderer.measure(&context, tree, .unspecified);
    try mod.ViewRenderer.render(&context, tree, renderer.Rect.fromOriginSize(.{}, size), &display_list);
    try std.testing.expect(display_list.commands.items[0] == .fillRoundedRect); // the icon swatch
    try std.testing.expect(display_list.commands.items[0].fillRoundedRect.color.approxEql(renderer.Color.blue, 0.02));
    try std.testing.expect(display_list.count() > 1); // plus glyphs
}

test "view: WrappedText measures taller at a narrow width than a wide one" {
    var environment = mod.TestEnvironment.init();
    environment.setup();
    defer environment.deinit();
    var context = environment.context();
    const sentence = "the quick brown fox jumps over the lazy dog";
    const pixel_size = context.theme.typography.body.size;
    const full = renderer.TextShaper.init(&environment.font.face).measureLineWidth(sentence, pixel_size);
    const line_height = renderer.TextShaper.init(&environment.font.face).lineHeight(pixel_size);

    const tree = mod.WrappedText(sentence);
    // proposed half the single-line width -> wraps to at least two lines
    const narrow = try mod.ViewRenderer.measure(&context, tree, .{ .width = full / 2, .height = null });
    try std.testing.expect(narrow.height >= 2 * line_height - 0.5);
    try std.testing.expect(narrow.width <= full / 2 + 0.5);
    // proposed the full width -> a single line
    const wide = try mod.ViewRenderer.measure(&context, tree, .{ .width = full + 10, .height = null });
    try std.testing.expectApproxEqAbs(line_height, wide.height, 0.5);
}

test "view: WrappedText breaks on an explicit newline" {
    var environment = mod.TestEnvironment.init();
    environment.setup();
    defer environment.deinit();
    var context = environment.context();
    const pixel_size = context.theme.typography.body.size;
    const line_height = renderer.TextShaper.init(&environment.font.face).lineHeight(pixel_size);
    const size = try mod.ViewRenderer.measure(&context, mod.WrappedText("a\nb"), .{ .width = 1000, .height = null });
    try std.testing.expectApproxEqAbs(2 * line_height, size.height, 0.5);
}

test "view: WrappedText renders ink spanning more than one line vertically" {
    var environment = mod.TestEnvironment.init();
    environment.setup();
    defer environment.deinit();
    var context = environment.context();
    const sentence = "hello wonderful wrapping world";
    const pixel_size = context.theme.typography.body.size;
    const full = renderer.TextShaper.init(&environment.font.face).measureLineWidth(sentence, pixel_size);
    const line_height = renderer.TextShaper.init(&environment.font.face).lineHeight(pixel_size);
    const width: u32 = @intFromFloat(@ceil(full / 2));
    const tree = mod.WrappedText(sentence).foregroundStyle(renderer.Color.black);
    var framebuffer = try environment.renderToFramebuffer(&context, tree, .{ .x = 0, .y = 0, .width = @floatFromInt(width), .height = 120 }, width, 120);
    defer framebuffer.deinit();
    // top-most and bottom-most inked rows should differ by more than a line —
    // proof the text occupies at least two stacked lines.
    var top: ?u32 = null;
    var bottom: u32 = 0;
    var y: u32 = 0;
    while (y < framebuffer.height) : (y += 1) {
        var inked = false;
        var x: u32 = 0;
        while (x < framebuffer.width) : (x += 1) {
            if (framebuffer.at(x, y).luminance() < 0.5) {
                inked = true;
                break;
            }
        }
        if (inked) {
            if (top == null) top = y;
            bottom = y;
        }
    }
    try std.testing.expect(top != null);
    try std.testing.expect(@as(f32, @floatFromInt(bottom - top.?)) > line_height);
}

test "view: ScrollViewState registers one region and offset moves the content" {
    var environment = mod.TestEnvironment.init();
    environment.setup();
    defer environment.deinit();
    var context = environment.context();
    var regions: std.ArrayList(mod.ScrollRegion) = .empty;
    context.scroll_regions = &regions;
    var scroll_state = mod.ScrollState{};
    const content = mod.VStack(.{
        mod.Rectangle(renderer.Color.red).frame(50, 30),
        mod.Rectangle(renderer.Color.blue).frame(50, 30),
    }).spacing(0);

    // offset 0: content top (red) is visible, geometry recorded, one region.
    var framebuffer0 = try environment.renderToFramebuffer(&context, mod.ScrollViewState(&scroll_state, content), .{ .x = 0, .y = 0, .width = 50, .height = 40 }, 50, 40);
    defer framebuffer0.deinit();
    try std.testing.expectEqual(@as(usize, 1), regions.items.len);
    try std.testing.expectApproxEqAbs(@as(f32, 60), scroll_state.content_height, 0.5);
    try std.testing.expectApproxEqAbs(@as(f32, 40), scroll_state.viewport_height, 0.5);
    try std.testing.expect(framebuffer0.at(25, 8).approxEql(renderer.Color.red, 0.05));

    // scroll to the bottom: the second (blue) rectangle is now at the bottom.
    scroll_state.scrollToBottom();
    regions.clearRetainingCapacity();
    environment.hits.clearRetainingCapacity();
    var framebuffer1 = try environment.renderToFramebuffer(&context, mod.ScrollViewState(&scroll_state, content), .{ .x = 0, .y = 0, .width = 50, .height = 40 }, 50, 40);
    defer framebuffer1.deinit();
    try std.testing.expect(framebuffer1.at(25, 35).approxEql(renderer.Color.blue, 0.05));
}

test "view: .scrollIndicators(.visible) keeps the bar up, headless and never scrolled" {
    var environment = mod.TestEnvironment.init();
    environment.setup();
    defer environment.deinit();
    var context = environment.context();
    var scroll_state = mod.ScrollState{};
    const content = mod.Rectangle(renderer.Color.white).frame(50, 200);
    const viewport = renderer.Rect{ .x = 0, .y = 0, .width = 50, .height = 40 };

    // Automatic: the overlay bar shows only after a scroll, so not here.
    var automatic = try environment.renderToFramebuffer(&context, mod.ScrollViewState(&scroll_state, content), viewport, 50, 40);
    defer automatic.deinit();
    try std.testing.expect(automatic.at(46, 10).approxEql(renderer.Color.white, 0.01));

    // Visible: the thumb sits on the right edge at the top.
    environment.hits.clearRetainingCapacity();
    var visible = try environment.renderToFramebuffer(&context, mod.ScrollViewState(&scroll_state, content).scrollIndicators(.visible), viewport, 50, 40);
    defer visible.deinit();
    try std.testing.expect(!visible.at(46, 10).approxEql(renderer.Color.white, 0.05));

    // A shown bar's edge strip takes presses.
    try std.testing.expectEqual(@as(usize, 1), environment.hits.items.len);

    // Inherited from an ancestor; `.hidden` below it draws none, and leaves
    // no strip to take the content's taps at its edge.
    environment.hits.clearRetainingCapacity();
    var hidden = try environment.renderToFramebuffer(&context, mod.VStack(.{mod.ScrollViewState(&scroll_state, content).scrollIndicators(.hidden)}).scrollIndicators(.visible), viewport, 50, 40);
    defer hidden.deinit();
    try std.testing.expect(hidden.at(46, 10).approxEql(renderer.Color.white, 0.01));
    try std.testing.expectEqual(@as(usize, 0), environment.hits.items.len);
}

test "view: ScrollView clips content to its frame" {
    var environment = mod.TestEnvironment.init();
    environment.setup();
    defer environment.deinit();
    var context = environment.context();
    // content is taller (60) than the scroll frame (40)
    const content = mod.VStack(.{
        mod.Rectangle(renderer.Color.red).frame(50, 30),
        mod.Rectangle(renderer.Color.blue).frame(50, 30),
    }).spacing(0);
    const tree = mod.ScrollView(content);
    var framebuffer = try environment.renderToFramebuffer(&context, tree, .{ .x = 0, .y = 0, .width = 50, .height = 40 }, 50, 80);
    defer framebuffer.deinit();
    try std.testing.expect(framebuffer.at(25, 10).approxEql(renderer.Color.red, 0.05)); // visible top
    try std.testing.expect(framebuffer.at(25, 60).approxEql(renderer.Color.white, 0.05)); // below frame -> clipped
}

test "view: EditorMetrics.prefixWidth snaps tabs to tab stops" {
    var environment = mod.TestEnvironment.init();
    environment.setup();
    defer environment.deinit();
    const face = &environment.font.face;
    const pixel_size: f32 = 14;
    const tab_width = mod.EditorMetrics.init(face, pixel_size).tabMetrics().tab;
    // A leading tab advances exactly one tab stop.
    try std.testing.expectApproxEqAbs(tab_width, mod.EditorMetrics.init(face, pixel_size).prefixWidth("\t"), 0.01);
    // Text then a tab snaps forward to the *next* stop (never less than the text).
    const ab_width = renderer.TextShaper.init(face).measureLineWidth("ab", pixel_size);
    const after = mod.EditorMetrics.init(face, pixel_size).prefixWidth("ab\t");
    try std.testing.expect(after > ab_width);
    try std.testing.expectApproxEqAbs(@as(f32, 0), @mod(after, tab_width), 0.01);
}

test "view: TextEditor paints line numbers and places the caret on click" {
    var environment = mod.TestEnvironment.init();
    environment.setup();
    defer environment.deinit();
    var context = environment.context();
    var editor = mod.TextFieldState.init(std.testing.allocator);
    defer editor.deinit();
    defer mod.PointerInput.shared().endDrag(); // a tap arms a text drag on it
    defer mod.Focus.shared().clear(); // a tap focuses it
    var scroll = mod.ScrollState{};
    try editor.setText("alpha\nbeta\ngamma");
    editor.caret = 0;
    editor.last_caret = 0;

    var framebuffer = try environment.renderToFramebuffer(&context, mod.TextEditor(&editor, &scroll, true), .{ .x = 0, .y = 0, .width = 300, .height = 200 }, 300, 200);
    defer framebuffer.deinit();
    // The editor registers one hit region (the whole rect) carrying a text_click.
    try std.testing.expectEqual(@as(usize, 1), environment.hits.items.len);
    try std.testing.expect(environment.hits.items[0].action == .textClick);

    // Click on the second visible line -> caret lands on line 1 ("beta").
    const line_height = renderer.TextShaper.init(&environment.font.face).lineHeight(context.theme.typography.body.size);
    try std.testing.expect(mod.PointerInput.shared().tap(environment.hits.items, .{ .x = 200, .y = 8 + line_height + 2 }));
    try std.testing.expect(editor.focused);
    try std.testing.expectEqual(@as(usize, 1), mod.TextLines.init(editor.text()).lineIndex(editor.caret));
}

test "view: a TextEditor draws and drags the overlay scrollbar as .scrollIndicators() says" {
    var environment = mod.TestEnvironment.init();
    environment.setup();
    defer environment.deinit();
    var context = environment.context();
    var editor = mod.TextFieldState.init(std.testing.allocator);
    defer editor.deinit();
    defer mod.PointerInput.shared().endDrag(); // a strip press arms the thumb's drag
    var scroll = mod.ScrollState{};
    var text: std.ArrayList(u8) = .empty;
    defer text.deinit(std.testing.allocator);
    for (0..100) |_| try text.appendSlice(std.testing.allocator, "line\n");
    try editor.setText(text.items);
    editor.caret = 0;
    editor.last_caret = 0;
    const viewport = renderer.Rect{ .x = 0, .y = 0, .width = 300, .height = 100 };

    // Automatic, never scrolled: no bar and no strip, so the lines running to
    // the edge keep their clicks there.
    var automatic = try environment.renderToFramebuffer(&context, mod.TextEditor(&editor, &scroll, false), viewport, 300, 100);
    defer automatic.deinit();
    const ground = automatic.at(296, 20);
    try std.testing.expectEqual(@as(usize, 1), environment.hits.items.len);
    try std.testing.expect(environment.hits.items[0].action == .textClick);

    // Visible: the thumb is up on the right edge at the top.
    environment.hits.clearRetainingCapacity();
    var visible = try environment.renderToFramebuffer(&context, mod.TextEditor(&editor, &scroll, false).scrollIndicators(.visible), viewport, 300, 100);
    defer visible.deinit();
    try std.testing.expect(!visible.at(296, 20).approxEql(ground, 0.02));

    // A press low on the track, over the text's click region, jumps there.
    try std.testing.expect(mod.PointerInput.shared().tap(environment.hits.items, .{ .x = 296, .y = 88 }));
    try std.testing.expect(scroll.offset > scroll.maxOffset() * 0.8);
    try std.testing.expectEqual(@as(usize, 0), editor.caret);

    // Hidden: no bar and no strip; the text takes the whole rect.
    environment.hits.clearRetainingCapacity();
    var hidden = try environment.renderToFramebuffer(&context, mod.TextEditor(&editor, &scroll, false).scrollIndicators(.hidden), viewport, 300, 100);
    defer hidden.deinit();
    try std.testing.expectEqual(@as(usize, 1), environment.hits.items.len);
    try std.testing.expect(environment.hits.items[0].action == .textClick);
}

test "view: TextEditor mouse drag selects a range" {
    var environment = mod.TestEnvironment.init();
    environment.setup();
    defer environment.deinit();
    var context = environment.context();
    var editor = mod.TextFieldState.init(std.testing.allocator);
    defer editor.deinit();
    defer mod.PointerInput.shared().endDrag(); // a tap arms a text drag on it
    defer mod.Focus.shared().clear(); // a tap focuses it
    var scroll = mod.ScrollState{};
    try editor.setText("alpha\nbeta\ngamma");

    var framebuffer = try environment.renderToFramebuffer(&context, mod.TextEditor(&editor, &scroll, true), .{ .x = 0, .y = 0, .width = 300, .height = 200 }, 300, 200);
    defer framebuffer.deinit();
    const line_height = renderer.TextShaper.init(&environment.font.face).lineHeight(context.theme.typography.body.size);

    // Press near the start of line 0 ("alpha"), then drag to the end of line 1.
    try std.testing.expect(mod.PointerInput.shared().tap(environment.hits.items, .{ .x = 2, .y = 8 + 2 }));
    try std.testing.expect(!editor.hasSelection()); // a press alone is just a caret
    mod.PointerInput.shared().drag(environment.hits.items, .{ .x = 250, .y = 8 + line_height + 2 });
    const range = editor.selectionRange().?;
    try std.testing.expectEqual(@as(usize, 0), range.start);
    try std.testing.expectEqual(@as(usize, 10), range.end); // through the end of "beta"
    mod.PointerInput.shared().endDrag();
    // After the drag ends, a further "motion" must not change the selection.
    mod.PointerInput.shared().drag(environment.hits.items, .{ .x = 10, .y = 8 + 2 });
    try std.testing.expectEqual(@as(usize, 10), editor.selectionRange().?.end);
}

test "view: TextField paints, focuses on tap, and shows a caret" {
    var environment = mod.TestEnvironment.init();
    environment.setup();
    defer environment.deinit();
    var context = environment.context();
    var field = mod.TextFieldState.init(std.testing.allocator);
    defer field.deinit();
    defer mod.PointerInput.shared().endDrag(); // a tap arms a text drag on it
    defer mod.Focus.shared().clear(); // a tap focuses it
    try field.setText("hi");

    var display_list = renderer.DisplayList.init(std.testing.allocator);
    defer display_list.deinit();
    try mod.ViewRenderer.render(&context, mod.TextField("type…", &field), .{ .x = 0, .y = 0, .width = 180, .height = 28 }, &display_list);
    const before = display_list.count();
    // tap focuses
    try std.testing.expect(mod.PointerInput.shared().tap(environment.hits.items, .{ .x = 20, .y = 14 }));
    try std.testing.expect(field.focused);

    // focused render draws an extra caret line
    display_list.clearCommands();
    try mod.ViewRenderer.render(&context, mod.TextField("type…", &field), .{ .x = 0, .y = 0, .width = 180, .height = 28 }, &display_list);
    var has_line = false;
    for (display_list.commands.items) |command| {
        if (command == .line) has_line = true;
    }
    try std.testing.expect(has_line);
    _ = before;
}

test "view: an accessory-bar IconButton has a ground only under the pointer" {
    var environment = mod.TestEnvironment.init();
    environment.setup();
    defer environment.deinit();
    var context = environment.context();
    var display_list = renderer.DisplayList.init(std.testing.allocator);
    defer display_list.deinit();
    const Grounds = struct {
        const Self = @This();

        /// The filled shapes painted.
        ///
        /// - `list`: the painted commands.
        /// - Returns: how many.
        fn count(list: *const renderer.DisplayList) usize {
            var fills: usize = 0;
            for (list.commands.items) |command| switch (command) {
                .fillRoundedRect => fills += 1,
                else => {},
            };
            return fills;
        }
    };
    const button = mod.IconButton(.plus, 16, mod.Callback.action(Counter.increment)).buttonStyle(.accessoryBar);
    try mod.ViewRenderer.render(&context, button, .{ .x = 0, .y = 0, .width = 38, .height = 32 }, &display_list);
    try std.testing.expectEqual(@as(usize, 0), Grounds.count(&display_list));
    display_list.clearCommands();
    context.hover_point = .{ .x = 19, .y = 16 };
    try mod.ViewRenderer.render(&context, button, .{ .x = 0, .y = 0, .width = 38, .height = 32 }, &display_list);
    try std.testing.expect(Grounds.count(&display_list) > 0);
}

test "view: a plain trailing TextField ends its text at its trailing edge" {
    var environment = mod.TestEnvironment.init();
    environment.setup();
    defer environment.deinit();
    var context = environment.context();
    var field = mod.TextFieldState.init(std.testing.allocator);
    defer field.deinit();
    try field.setText("hi");
    var display_list = renderer.DisplayList.init(std.testing.allocator);
    defer display_list.deinit();
    const Ink = struct {
        const Self = @This();

        /// The glyphs' horizontal extent.
        ///
        /// - `list`: the painted commands.
        /// - Returns: the leftmost and rightmost glyph edges.
        fn span(list: *const renderer.DisplayList) [2]f32 {
            var extent = [2]f32{ std.math.floatMax(f32), 0 };
            for (list.commands.items) |command| if (command == .glyph) {
                extent[0] = @min(extent[0], command.glyph.rect.x);
                extent[1] = @max(extent[1], command.glyph.rect.x + command.glyph.rect.width);
            };
            return extent;
        }
    };
    // Leading, as always: the text starts past the field's inset.
    try mod.ViewRenderer.render(&context, mod.TextField("", &field).textFieldStyle(.plain), .{ .x = 0, .y = 0, .width = 180, .height = 28 }, &display_list);
    try std.testing.expect(Ink.span(&display_list)[0] < 20);
    // Trailing and plain: it ends at the edge, with no inset.
    display_list.clearCommands();
    try mod.ViewRenderer.render(&context, mod.TextField("", &field).textFieldStyle(.plain).multilineTextAlignment(.trailing), .{ .x = 0, .y = 0, .width = 180, .height = 28 }, &display_list);
    const trailing = Ink.span(&display_list);
    try std.testing.expect(trailing[0] > 150);
    try std.testing.expect(trailing[1] <= 180.5 and trailing[1] > 172);
}

test "view: onSubmit fires only for a focused field with a callback" {
    var environment = mod.TestEnvironment.init();
    environment.setup();
    defer environment.deinit();
    var context = environment.context();
    var field = mod.TextFieldState.init(std.testing.allocator);
    defer field.deinit();
    Counter.value = 0;
    var display_list = renderer.DisplayList.init(std.testing.allocator);
    defer display_list.deinit();

    // Focus this field directly (avoids touching any stale global focus pointer
    // a prior test may have left behind).
    field.focused = true;
    mod.Focus.shared().focused_field = &field;
    defer mod.Focus.shared().clear();

    // Focused but no onSubmit -> Focus.submit is a no-op.
    try mod.ViewRenderer.render(&context, mod.TextField("msg", &field), .{ .x = 0, .y = 0, .width = 180, .height = 28 }, &display_list);
    mod.Focus.shared().submit();
    try std.testing.expectEqual(@as(u32, 0), Counter.value);

    // With onSubmit, render (stashing it on the focused field) then submit fires.
    display_list.clearCommands();
    try mod.ViewRenderer.render(&context, mod.TextField("msg", &field).onSubmit(mod.Callback.action(Counter.increment)), .{ .x = 0, .y = 0, .width = 180, .height = 28 }, &display_list);
    mod.Focus.shared().submit();
    try std.testing.expectEqual(@as(u32, 1), Counter.value);
}

test "view: Picker selects a segment on tap" {
    var environment = mod.TestEnvironment.init();
    environment.setup();
    defer environment.deinit();
    var context = environment.context();
    var selection = renderer.State(i64).init(std.testing.allocator, 0);
    defer selection.deinit();
    const options = [_][]const u8{ "Low", "Medium", "High" };
    var display_list = renderer.DisplayList.init(std.testing.allocator);
    defer display_list.deinit();
    try mod.ViewRenderer.render(&context, mod.Picker(selection.binding(), &options), .{ .x = 0, .y = 0, .width = 300, .height = 28 }, &display_list);
    try std.testing.expectEqual(@as(usize, 3), environment.hits.items.len); // one region per segment
    // tap the third segment (x ~ 250)
    try std.testing.expect(mod.PointerInput.shared().tap(environment.hits.items, .{ .x = 250, .y = 14 }));
    try std.testing.expectEqual(@as(i64, 2), selection.get());
}

test "view: RadioGroup selects an option on tap" {
    var environment = mod.TestEnvironment.init();
    environment.setup();
    defer environment.deinit();
    var context = environment.context();
    var selection = renderer.State(i64).init(std.testing.allocator, 0);
    defer selection.deinit();
    const options = [_][]const u8{ "One", "Two", "Three" };
    var display_list = renderer.DisplayList.init(std.testing.allocator);
    defer display_list.deinit();
    try mod.ViewRenderer.render(&context, mod.RadioGroup(selection.binding(), &options), .{ .x = 0, .y = 0, .width = 200, .height = 120 }, &display_list);
    try std.testing.expectEqual(@as(usize, 3), environment.hits.items.len); // one tap target per option
    // tapping the second row sets the binding to index 1
    try std.testing.expect(mod.PointerInput.shared().tap(environment.hits.items, environment.hits.items[1].rect.center()));
    try std.testing.expectEqual(@as(i64, 1), selection.get());
}

test "view: truncateToWidth shortens overflowing text with an ellipsis" {
    var environment = mod.TestEnvironment.init();
    environment.setup();
    defer environment.deinit();
    var context = environment.context();
    const long = "Qwen3.6-40B-Claude-4.6-Opus-Deckard-Heretic-Uncensored-Thinking-NEO-CODE";
    const pixel_size: f32 = 13;
    const full = renderer.TextShaper.init(context.cache.face).measureLineWidth(long, pixel_size);

    // Ample room → returned unchanged.
    try std.testing.expectEqualStrings(long, try context.truncateToWidth(long, pixel_size, full + 10));

    // Constrained → shortened, ends with the ellipsis, and fits the budget.
    const out = try context.truncateToWidth(long, pixel_size, full / 2);
    try std.testing.expect(out.len < long.len);
    try std.testing.expect(std.mem.endsWith(u8, out, "…"));
    try std.testing.expect(renderer.TextShaper.init(context.cache.face).measureLineWidth(out, pixel_size) <= full / 2);
}

test "view: a Text too long for its column shrinks to it, its label beside it whole" {
    var environment = mod.TestEnvironment.init();
    environment.setup();
    defer environment.deinit();
    var context = environment.context();
    const long = "A line far too long for the hundred and twenty points it is offered here";
    const natural = try mod.ViewRenderer.measure(&context, mod.Text(long), .unspecified);
    // Open, it is as wide as its line; offered less, it takes what it is offered.
    try std.testing.expect(natural.width > 300);
    try std.testing.expectEqual(@as(f32, 80), (try mod.ViewRenderer.measure(&context, mod.Text(long), .{ .width = 80 })).width);
    // Beside a short label in a row 120 wide, the label keeps its width and the
    // long text the rest, so the row is no wider than offered.
    const label = try mod.ViewRenderer.measure(&context, mod.Text("Name:"), .unspecified);
    const row = mod.HStack(.{ mod.Text("Name:"), mod.Text(long) }).spacing(8);
    try std.testing.expectEqual(@as(f32, 120), (try mod.ViewRenderer.measure(&context, row, .{ .width = 120 })).width);
    const node = try mod.ViewLowering.buildNode(&context, row);
    const layout = try renderer.LayoutEngine.shared().arrange(context.arena, node, .{ .x = 0, .y = 0, .width = 120, .height = 20 });
    try std.testing.expectEqual(label.width, layout.children[0].frame.width);
    try std.testing.expectApproxEqAbs(@as(f32, 120), layout.children[1].frame.maxX(), 0.01);
}

test "view: LazyVGrid lays items into ceil(n/cols) rows of horizontal stacks" {
    var environment = mod.TestEnvironment.init();
    environment.setup();
    defer environment.deinit();
    var context = environment.context();
    const items = [_]renderer.Color{ renderer.Color.red, renderer.Color.green, renderer.Color.blue, renderer.Color.red, renderer.Color.green };
    const tree = mod.LazyVGrid(2, 4, &items, Fixtures.gridCell);
    // a vertical stack of 3 rows (ceil(5/2))
    try std.testing.expect(tree.kind == .stack);
    try std.testing.expectEqual(renderer.Direction.vertical, tree.kind.stack.direction);
    try std.testing.expectEqual(@as(usize, 3), tree.kind.stack.children.len);
    // each row is a horizontal stack of `cols` cells
    const row0 = tree.kind.stack.children[0];
    try std.testing.expect(row0.kind == .stack);
    try std.testing.expectEqual(renderer.Direction.horizontal, row0.kind.stack.direction);
    try std.testing.expectEqual(@as(usize, 2), row0.kind.stack.children.len);
    // measured height ≈ 3 rows·20 + 2 gaps·4
    const size = try mod.ViewRenderer.measure(&context, tree, .{ .width = 200, .height = null });
    try std.testing.expectApproxEqAbs(@as(f32, 3 * 20 + 2 * 4), size.height, 0.5);
}

test "view: LazyVGrid renders cells across rows and columns" {
    var environment = mod.TestEnvironment.init();
    environment.setup();
    defer environment.deinit();
    var context = environment.context();
    const items = [_]renderer.Color{ renderer.Color.red, renderer.Color.red, renderer.Color.red, renderer.Color.red };
    const tree = mod.LazyVGrid(2, 0, &items, Fixtures.gridCell);
    var framebuffer = try environment.renderToFramebuffer(&context, tree, .{ .x = 0, .y = 0, .width = 40, .height = 40 }, 40, 40);
    defer framebuffer.deinit();
    // 2×2 grid of 20×20 cells -> all four cell centers are red
    try std.testing.expect(framebuffer.at(10, 5).approxEql(renderer.Color.red, 0.05)); // row0 col0
    try std.testing.expect(framebuffer.at(30, 5).approxEql(renderer.Color.red, 0.05)); // row0 col1
    try std.testing.expect(framebuffer.at(10, 25).approxEql(renderer.Color.red, 0.05)); // row1 col0
    try std.testing.expect(framebuffer.at(30, 25).approxEql(renderer.Color.red, 0.05)); // row1 col1
}

test "view: LazyHGrid lays items into ceil(n/rows) columns of vertical stacks" {
    var environment = mod.TestEnvironment.init();
    environment.setup();
    defer environment.deinit();
    const items = [_]renderer.Color{ renderer.Color.red, renderer.Color.green, renderer.Color.blue };
    const tree = mod.LazyHGrid(2, 4, &items, Fixtures.gridCell);
    // a horizontal stack of 2 columns (ceil(3/2))
    try std.testing.expect(tree.kind == .stack);
    try std.testing.expectEqual(renderer.Direction.horizontal, tree.kind.stack.direction);
    try std.testing.expectEqual(@as(usize, 2), tree.kind.stack.children.len);
    try std.testing.expectEqual(renderer.Direction.vertical, tree.kind.stack.children[0].kind.stack.direction);
}

test "view: a Grid lines its rows' cells up in columns, a Divider across them all" {
    var environment = mod.TestEnvironment.init();
    environment.setup();
    defer environment.deinit();
    var context = environment.context();
    const grid = mod.GridBuilder.make(.{ .alignment = .leading, .horizontal_spacing = 16, .vertical_spacing = 6 }, .{
        mod.GridRow(.{ mod.Text("Name").fontWeight(.semibold), mod.Text("Size").fontWeight(.semibold).gridColumnAlignment(.trailing) }),
        mod.Divider(),
        mod.GridRow(.{ mod.Text("alpha"), mod.Text("1") }),
        mod.GridRow(.{ mod.Text("a much longer name"), mod.Text("12,345") }),
        mod.GridRow(.{mod.Text("only one cell")}),
    });
    const name_width = (try mod.ViewRenderer.measure(&context, mod.Text("a much longer name"), .unspecified)).width;
    const size_width = (try mod.ViewRenderer.measure(&context, mod.Text("12,345"), .unspecified)).width;
    const line_height = (try mod.ViewRenderer.measure(&context, mod.Text("alpha"), .unspecified)).height;
    // Open, the grid is its columns: the widest name, the widest size, a gap.
    const natural = try mod.ViewRenderer.measure(&context, grid, .unspecified);
    try std.testing.expectApproxEqAbs(name_width + 16 + size_width, natural.width, 0.01);
    try std.testing.expectApproxEqAbs(4 * line_height + context.theme.metrics.hairline + 4 * 6, natural.height, 0.01);
    // Offered more, the divider takes it and the columns share it equally.
    const node = try mod.ViewLowering.buildNode(&context, grid);
    const layout = try renderer.LayoutEngine.shared().arrange(context.arena, node, .{ .x = 0, .y = 0, .width = 400, .height = natural.height });
    try std.testing.expectEqual(@as(f32, 400), layout.children[1].frame.width);
    // Leading in the first column, trailing in the second.
    try std.testing.expectEqual(@as(f32, 0), layout.children[2].children[0].frame.x);
    try std.testing.expectApproxEqAbs(@as(f32, 400), layout.children[3].children[1].frame.maxX(), 0.01);
    try std.testing.expectApproxEqAbs(@as(f32, 400), layout.children[0].children[1].frame.maxX(), 0.01);
    try std.testing.expectApproxEqAbs(400 - size_width, layout.children[3].children[1].frame.x, 0.01);
    // A cell's row spans the grid.
    try std.testing.expectEqual(@as(f32, 400), layout.children[3].frame.width);
    // A row of one cell fills only the first column.
    try std.testing.expectEqual(@as(usize, 1), layout.children[4].children.len);
    try std.testing.expectEqual(@as(f32, 0), layout.children[4].children[0].frame.x);
}

test "view: a Grid offered too little width wraps the text of its widest column" {
    var environment = mod.TestEnvironment.init();
    environment.setup();
    defer environment.deinit();
    var context = environment.context();
    const long = "a cell with far more words in it than the narrow grid has room for";
    const grid = mod.GridBuilder.make(.{ .alignment = .leading, .horizontal_spacing = 16, .vertical_spacing = 6 }, .{
        mod.GridRow(.{ mod.Text("Key"), mod.Text("Value") }),
        mod.GridRow(.{ mod.Text("k"), mod.RichText(&.{.{ .text = long }}) }),
    });
    const key_width = (try mod.ViewRenderer.measure(&context, mod.Text("Key"), .unspecified)).width;
    const line_height = (try mod.ViewRenderer.measure(&context, mod.Text("Key"), .unspecified)).height;
    const narrow = try mod.ViewRenderer.measure(&context, grid, .{ .width = 200 });
    try std.testing.expect(narrow.width <= 200);
    // The rigid key column keeps its width; the text wraps onto more lines.
    const node = try mod.ViewLowering.buildNode(&context, grid);
    const layout = try renderer.LayoutEngine.shared().arrange(context.arena, node, .{ .x = 0, .y = 0, .width = 200, .height = narrow.height });
    try std.testing.expectApproxEqAbs(key_width + 16, layout.children[1].children[1].frame.x, 0.01);
    try std.testing.expect(layout.children[1].frame.height > 2 * line_height);
    try std.testing.expect(narrow.height > 2 * line_height + 6 + line_height);
}

test "view: a Grid gives a column holding a filler the width the others leave, as an HStack does" {
    var environment = mod.TestEnvironment.init();
    environment.setup();
    defer environment.deinit();
    var context = environment.context();
    const grid = mod.GridBuilder.make(.{ .alignment = .leading, .horizontal_spacing = 16, .vertical_spacing = 6 }, .{
        mod.GridRow(.{ mod.Text("Name"), mod.Text("value").frameMaxWidth().frameAlign(.leading) }),
        mod.GridRow(.{ mod.Text("Longer key"), mod.Text("1") }),
    });
    const key_width = (try mod.ViewRenderer.measure(&context, mod.Text("Longer key"), .unspecified)).width;
    const value_width = (try mod.ViewRenderer.measure(&context, mod.Text("value"), .unspecified)).width;
    // Open, each column is its ideal; offered 400, the filler's column takes
    // what the key column leaves.
    try std.testing.expectApproxEqAbs(key_width + 16 + value_width, (try mod.ViewRenderer.measure(&context, grid, .unspecified)).width, 0.01);
    const offered = try mod.ViewRenderer.measure(&context, grid, .{ .width = 400 });
    try std.testing.expectEqual(@as(f32, 400), offered.width);
    const node = try mod.ViewLowering.buildNode(&context, grid);
    const layout = try renderer.LayoutEngine.shared().arrange(context.arena, node, .{ .x = 0, .y = 0, .width = 400, .height = offered.height });
    try std.testing.expectApproxEqAbs(key_width + 16, layout.children[0].children[1].frame.x, 0.01);
    try std.testing.expectApproxEqAbs(400 - key_width - 16, layout.children[0].children[1].frame.width, 0.01);
    // The rigid cell below it keeps its own width.
    try std.testing.expectApproxEqAbs(key_width + 16, layout.children[1].children[1].frame.x, 0.01);
    try std.testing.expect(layout.children[1].children[1].frame.width < 400 - key_width - 16);
}

test "view: a GridRow with a padding is a row of its own, its cells aligning no column" {
    var environment = mod.TestEnvironment.init();
    environment.setup();
    defer environment.deinit();
    var context = environment.context();
    const padded = mod.GridRow(.{ mod.Text("a"), mod.Text("b").gridColumnAlignment(.trailing) }).padding(4);
    const bare = mod.GridRow(.{ mod.Text("x"), mod.Text("y") });
    try std.testing.expect(!mod.ViewLowering.isGridRow(padded));
    try std.testing.expect(mod.ViewLowering.isGridRow(bare));
    const grid = mod.GridBuilder.make(.{}, .{ padded, bare });
    const node = try mod.ViewLowering.buildNode(&context, grid);
    // Lowered, the padded row is a padding node, laid out across the grid;
    // the columns are the bare row's, aligned as the grid is.
    try std.testing.expect(node.stack.children[0] == .padding);
    try std.testing.expectEqual(@as(usize, 2), node.stack.column_alignments.len);
    try std.testing.expectEqual(@as(?renderer.HorizontalAlignment, null), node.stack.column_alignments[1]);
    // Unpadded, its alignment is its column's.
    const aligned = mod.GridBuilder.make(.{}, .{ mod.GridRow(.{ mod.Text("a"), mod.Text("b").gridColumnAlignment(.trailing) }), bare });
    const aligned_node = try mod.ViewLowering.buildNode(&context, aligned);
    try std.testing.expectEqual(@as(?renderer.HorizontalAlignment, .trailing), aligned_node.stack.column_alignments[1]);
}

test "view: a Grid's cells select, read out and tap as a stack's do" {
    var environment = mod.TestEnvironment.init();
    environment.setup();
    defer environment.deinit();
    var context = environment.context();
    var a11y: std.ArrayList(mod.A11yNode) = .empty;
    context.a11y = &a11y;
    var display_list = renderer.DisplayList.init(std.testing.allocator);
    defer display_list.deinit();
    Counter.value = 0;
    const tree = mod.GridBuilder.make(.{ .alignment = .topLeading }, .{
        mod.GridRow(.{ mod.RichText(&.{.{ .text = "left cell" }}).textSelection(.enabled), mod.RichText(&.{.{ .text = "right cell" }}).textSelection(.enabled) }),
        mod.Divider(),
        mod.GridRow(.{ mod.Text("Title"), mod.Button("Increment", mod.Callback.action(Counter.increment)) }),
    });
    const root = renderer.Rect{ .x = 0, .y = 0, .width = 400, .height = 100 };
    try mod.ViewRenderer.render(&context, tree, root, &display_list);
    var has_title = false;
    var has_button = false;
    for (a11y.items) |node| {
        has_title = has_title or (node.role == .staticText and std.mem.eql(u8, node.label, "Title"));
        has_button = has_button or (node.role == .button and std.mem.eql(u8, node.label, "Increment"));
    }
    try std.testing.expect(has_title and has_button);
    // A drag across the first cell selects its text alone.
    const node = try mod.ViewLowering.buildNode(&context, tree);
    const layout = try renderer.LayoutEngine.shared().arrange(context.arena, node, root);
    const left = layout.children[0].children[0].frame;
    try std.testing.expect(mod.PointerInput.shared().tap(context.hit_regions.items, .{ .x = left.x + 1, .y = left.y + left.height / 2 }));
    mod.PointerInput.shared().drag(context.hit_regions.items, .{ .x = left.maxX() + 2, .y = left.y + left.height / 2 });
    mod.PointerInput.shared().endDrag();
    try mod.ViewRenderer.render(&context, tree, root, &display_list);
    try std.testing.expectEqualStrings("left cell", mod.TextSelection.shared().selectedText().?);
    _ = mod.PointerInput.shared().tap(&.{}, .{ .x = 500, .y = 500 });
    // The button in its cell takes the tap.
    const button = layout.children[2].children[1].frame;
    try std.testing.expect(mod.PointerInput.shared().tap(context.hit_regions.items, .{ .x = button.x + button.width / 2, .y = button.y + button.height / 2 }));
    try std.testing.expectEqual(@as(u32, 1), Counter.value);
}

test "view: NavigationLink pushes its route, NavigationBackButton pops" {
    var environment = mod.TestEnvironment.init();
    environment.setup();
    defer environment.deinit();
    var context = environment.context();
    var navigation = mod.NavigationPath.init(std.testing.allocator);
    defer navigation.deinit();

    var display_list = renderer.DisplayList.init(std.testing.allocator);
    defer display_list.deinit();
    try mod.ViewRenderer.render(&context, mod.NavigationLink("Details", 42, &navigation), .{ .x = 0, .y = 0, .width = 120, .height = 28 }, &display_list);
    try std.testing.expect(mod.PointerInput.shared().tap(environment.hits.items, .{ .x = 60, .y = 14 }));
    try std.testing.expectEqual(@as(usize, 1), navigation.depth());
    try std.testing.expectEqual(@as(i64, 42), navigation.top().?);

    // a back button pops it
    environment.hits.clearRetainingCapacity();
    display_list.clearCommands();
    try mod.ViewRenderer.render(&context, mod.NavigationBackButton("Back", &navigation), .{ .x = 0, .y = 0, .width = 80, .height = 28 }, &display_list);
    try std.testing.expect(mod.PointerInput.shared().tap(environment.hits.items, .{ .x = 40, .y = 14 }));
    try std.testing.expectEqual(@as(usize, 0), navigation.depth());
}

test "view: NavigationSplitView is a 220 sidebar, divider, filling detail" {
    const window = try mod.TestWindow.create(std.testing.allocator);
    defer window.destroy();
    window.begin(renderer.MacosTheme.light);
    const tree = mod.NavigationSplitView(.{}, mod.Rectangle(renderer.Color.red), mod.Rectangle(renderer.Color.blue));
    window.end();
    var frame = try window.render(tree, 600, 100);
    defer frame.deinit();
    // The sidebar fills 220 points, the hairline follows, the detail the rest.
    try std.testing.expect(frame.at(219, 50).r > 0.9 and frame.at(219, 50).b < 0.1);
    try std.testing.expect(frame.at(220, 50).r < 0.95 and frame.at(220, 50).b < 0.95);
    try std.testing.expect(frame.at(221, 50).b > 0.9 and frame.at(221, 50).r < 0.1);
    try std.testing.expect(frame.at(599, 50).b > 0.9);
}

test "view: renderScaled rasterizes glyphs at device resolution (crisp, not upscaled)" {
    var environment = mod.TestEnvironment.init();
    environment.setup();
    defer environment.deinit();
    var context = environment.context();
    const root = renderer.Rect{ .x = 0, .y = 0, .width = 60, .height = 30 };
    const tree = mod.Text("A").font(.title);

    var canvas1 = renderer.DisplayList.init(std.testing.allocator);
    defer canvas1.deinit();
    try mod.ViewRenderer.renderScaled(&context, tree, root, 1, &canvas1);

    var canvas2 = renderer.DisplayList.init(std.testing.allocator);
    defer canvas2.deinit();
    try mod.ViewRenderer.renderScaled(&context, tree, root, 2, &canvas2);

    const scale1_width = Fixtures.firstGlyphCoverageWidth(&canvas1).?;
    const scale2_width = Fixtures.firstGlyphCoverageWidth(&canvas2).?;
    // the 2× coverage bitmap is genuinely ~2× wider — rasterized at device px,
    // not a stretched 1× glyph (which would keep the same coverage width)
    try std.testing.expect(scale2_width >= scale1_width * 2 - 2 and scale2_width <= scale1_width * 2 + 2);
}

test "view: renderScaled doubles shape coordinates and ~4×s glyph ink at scale 2" {
    var environment = mod.TestEnvironment.init();
    environment.setup();
    defer environment.deinit();
    var context = environment.context();

    // (a) a shape's device coordinates scale by the factor
    const shape_tree = mod.Rectangle(renderer.Color.red).frame(10, 10);
    const root = renderer.Rect{ .x = 0, .y = 0, .width = 40, .height = 40 };
    var shape_canvas1 = renderer.DisplayList.init(std.testing.allocator);
    defer shape_canvas1.deinit();
    try mod.ViewRenderer.renderScaled(&context, shape_tree, root, 1, &shape_canvas1);
    var framebuffer1 = try renderer.Framebuffer.init(std.testing.allocator, 40, 40);
    defer framebuffer1.deinit();
    framebuffer1.clear(renderer.Color.white);
    try renderer.Rasterizer.init(std.testing.allocator, &framebuffer1).render(shape_canvas1.commands.items);

    var shape_canvas2 = renderer.DisplayList.init(std.testing.allocator);
    defer shape_canvas2.deinit();
    try mod.ViewRenderer.renderScaled(&context, shape_tree, root, 2, &shape_canvas2);
    var framebuffer2 = try renderer.Framebuffer.init(std.testing.allocator, 80, 80);
    defer framebuffer2.deinit();
    framebuffer2.clear(renderer.Color.white);
    try renderer.Rasterizer.init(std.testing.allocator, &framebuffer2).render(shape_canvas2.commands.items);

    // the 10×10 shape is centered at point (20,20); at scale 2 its center lands
    // at device (40,40) and it is absent where the scale-1 block sat (20,20)
    try std.testing.expect(framebuffer1.at(20, 20).approxEql(renderer.Color.red, 0.1));
    try std.testing.expect(framebuffer2.at(40, 40).approxEql(renderer.Color.red, 0.1));
    try std.testing.expect(framebuffer2.at(20, 20).approxEql(renderer.Color.white, 0.1));

    // (b) glyph ink area roughly quadruples (2× linear) between scales
    const text_tree = mod.Text("Ag").font(.title);
    var text_canvas1 = renderer.DisplayList.init(std.testing.allocator);
    defer text_canvas1.deinit();
    try mod.ViewRenderer.renderScaled(&context, text_tree, .{ .x = 0, .y = 0, .width = 80, .height = 40 }, 1, &text_canvas1);
    var text_framebuffer1 = try renderer.Framebuffer.init(std.testing.allocator, 80, 40);
    defer text_framebuffer1.deinit();
    text_framebuffer1.clear(renderer.Color.white);
    try renderer.Rasterizer.init(std.testing.allocator, &text_framebuffer1).render(text_canvas1.commands.items);

    var text_canvas2 = renderer.DisplayList.init(std.testing.allocator);
    defer text_canvas2.deinit();
    try mod.ViewRenderer.renderScaled(&context, text_tree, .{ .x = 0, .y = 0, .width = 80, .height = 40 }, 2, &text_canvas2);
    var text_framebuffer2 = try renderer.Framebuffer.init(std.testing.allocator, 160, 80);
    defer text_framebuffer2.deinit();
    text_framebuffer2.clear(renderer.Color.white);
    try renderer.Rasterizer.init(std.testing.allocator, &text_framebuffer2).render(text_canvas2.commands.items);

    const ink1 = mod.TestEnvironment.countDark(&text_framebuffer1);
    const ink2 = mod.TestEnvironment.countDark(&text_framebuffer2);
    try std.testing.expect(ink1 > 10);
    try std.testing.expect(ink2 > ink1 * 3); // ~4× the inked area
}

test "view: backgroundMaterial frosts the backdrop drawn beneath it" {
    var environment = mod.TestEnvironment.init();
    environment.setup();
    defer environment.deinit();
    var context = environment.context();
    var display_list = renderer.DisplayList.init(std.testing.allocator);
    defer display_list.deinit();
    // a sharp red→blue gradient backdrop, then a centered 40×40 material panel
    const tree = mod.ZStack(.{
        mod.LinearGradient(renderer.Color.red, renderer.Color.blue, .{ .x = 0, .y = 0 }, .{ .x = 1, .y = 0 }).frameMaxWidth().frameMaxHeight(),
        mod.Empty().frame(40, 40).backgroundMaterial(.regular),
    });
    const root = renderer.Rect{ .x = 0, .y = 0, .width = 100, .height = 100 };
    try mod.ViewRenderer.render(&context, tree, root, &display_list);

    // the material emits a blur command
    var has_blur = false;
    for (display_list.commands.items) |command| {
        if (command == .blurRect) has_blur = true;
    }
    try std.testing.expect(has_blur);

    var framebuffer = try renderer.Framebuffer.init(std.testing.allocator, 100, 100);
    defer framebuffer.deinit();
    framebuffer.clear(renderer.Color.white);
    try renderer.Rasterizer.init(std.testing.allocator, &framebuffer).render(display_list.commands.items);
    // inside the panel the frost lightens the gradient vs. the raw backdrop above it
    try std.testing.expect(framebuffer.at(50, 50).luminance() > framebuffer.at(50, 5).luminance() + 0.2);
}

test "a11y: emits a node per meaningful component with roles, labels, values" {
    var environment = mod.TestEnvironment.init();
    environment.setup();
    defer environment.deinit();
    var context = environment.context();
    var a11y: std.ArrayList(mod.A11yNode) = .empty;
    context.a11y = &a11y;
    var on = renderer.State(bool).init(std.testing.allocator, true);
    defer on.deinit();
    var amount = renderer.State(f32).init(std.testing.allocator, 0.5);
    defer amount.deinit();

    var display_list = renderer.DisplayList.init(std.testing.allocator);
    defer display_list.deinit();
    const tree = mod.VStack(.{
        mod.Text("Title"),
        mod.Button("Increment", mod.Callback.action(Counter.increment)),
        mod.Toggle("Wi-Fi", on.binding()),
        mod.Slider(amount.binding(), 0, 1),
    });
    try mod.ViewRenderer.render(&context, tree, .{ .x = 0, .y = 0, .width = 200, .height = 200 }, &display_list);

    var has_text = false;
    var has_button = false;
    var switch_on = false;
    var has_slider = false;
    for (a11y.items) |node| {
        switch (node.role) {
            .staticText => if (std.mem.eql(u8, node.label, "Title")) {
                has_text = true;
            },
            .button => if (std.mem.eql(u8, node.label, "Increment")) {
                has_button = true;
            },
            .toggle => if (std.mem.eql(u8, node.value, "on")) {
                switch_on = true;
            },
            .slider => has_slider = true,
            else => {},
        }
    }
    try std.testing.expect(has_text);
    try std.testing.expect(has_button);
    try std.testing.expect(switch_on);
    try std.testing.expect(has_slider);
}

test "a11y: a field's text and a slider's value are built only for an accessibility pass" {
    var environment = mod.TestEnvironment.init();
    environment.setup();
    defer environment.deinit();
    var field = mod.TextFieldState.init(std.testing.allocator);
    defer field.deinit();
    var editor = mod.TextFieldState.init(std.testing.allocator);
    defer editor.deinit();
    var scroll = mod.ScrollState{};
    var amount = renderer.State(f32).init(std.testing.allocator, 0.5);
    defer amount.deinit();
    const long_text: [4096]u8 = @splat('x');
    try field.setText(&long_text);
    try editor.setText(&long_text);
    var display_list = renderer.DisplayList.init(std.testing.allocator);
    defer display_list.deinit();
    const tree = mod.VStack(.{
        mod.TextField("ph", &field),
        mod.TextEditor(&editor, &scroll, false).frameHeight(60),
        mod.Slider(amount.binding(), 0, 1),
    });

    // The same frame twice, counting what it asks of the arena: without an
    // accessibility sink, then with one.
    var counted: [2]usize = undefined;
    for (&counted, 0..) |*bytes, pass| {
        var counting = std.testing.FailingAllocator.init(environment.arena_state.allocator(), .{});
        var context = environment.context();
        context.arena = counting.allocator();
        environment.hits = .empty;
        var a11y: std.ArrayList(mod.A11yNode) = .empty;
        if (pass == 1) context.a11y = &a11y;
        display_list.clearCommands();
        try mod.ViewRenderer.render(&context, tree, .{ .x = 0, .y = 0, .width = 300, .height = 200 }, &display_list);
        bytes.* = counting.allocated_bytes;
        for (a11y.items) |node| if (node.role == .textField) try std.testing.expectEqual(long_text.len, node.value.len);
    }
    // Only the accessibility pass copies the two buffers.
    try std.testing.expect(counted[1] >= counted[0] + 2 * long_text.len);
}

test "a11y: accessibilityHidden drops a node; accessibilityLabel overrides it" {
    var environment = mod.TestEnvironment.init();
    environment.setup();
    defer environment.deinit();
    var context = environment.context();
    var a11y: std.ArrayList(mod.A11yNode) = .empty;
    context.a11y = &a11y;

    var display_list = renderer.DisplayList.init(std.testing.allocator);
    defer display_list.deinit();
    const tree = mod.VStack(.{
        mod.Text("secret").accessibilityHidden(true),
        mod.Text("raw").accessibilityLabel("Friendly"),
    });
    try mod.ViewRenderer.render(&context, tree, .{ .x = 0, .y = 0, .width = 200, .height = 100 }, &display_list);

    var saw_secret = false;
    var saw_friendly = false;
    var saw_raw = false;
    for (a11y.items) |node| {
        if (std.mem.eql(u8, node.label, "secret")) saw_secret = true;
        if (std.mem.eql(u8, node.label, "Friendly")) saw_friendly = true;
        if (std.mem.eql(u8, node.label, "raw")) saw_raw = true;
    }
    try std.testing.expect(!saw_secret); // hidden from the tree
    try std.testing.expect(saw_friendly); // label overridden
    try std.testing.expect(!saw_raw); // original label replaced, not duplicated
}

test "a11y: accessibilityIdentifier names a control's node, whatever its label, and a hidden view's goes too" {
    var environment = mod.TestEnvironment.init();
    environment.setup();
    defer environment.deinit();
    var context = environment.context();
    var a11y: std.ArrayList(mod.A11yNode) = .empty;
    context.a11y = &a11y;
    var on = renderer.State(bool).init(std.testing.allocator, true);
    defer on.deinit();
    const Probe = struct {
        const Self = @This();
        /// A tap that does nothing.
        fn noop(_: ?*anyopaque) void {}
    };
    const tap: mod.Callback = .{ .function = Probe.noop };

    var display_list = renderer.DisplayList.init(std.testing.allocator);
    defer display_list.deinit();
    const tree = mod.VStack(.{
        mod.Button("Enregistrer", tap).accessibilityIdentifier("save-button"),
        mod.Toggle("Wi-Fi", on.binding()).accessibilityIdentifier("wifi-toggle"),
        mod.Text("Untitled").accessibilityLabel("Document name").accessibilityIdentifier("document-name"),
        mod.Text("secret").accessibilityIdentifier("secret").accessibilityHidden(true),
        mod.Text("plain"),
    });
    try mod.ViewRenderer.render(&context, tree, .{ .x = 0, .y = 0, .width = 300, .height = 200 }, &display_list);

    // Found by identifier, whatever the label says or the language it is in.
    try std.testing.expectEqualStrings("Enregistrer", mod.A11yNode.find(a11y.items, "save-button").?.label);
    try std.testing.expect(mod.A11yNode.find(a11y.items, "wifi-toggle") != null);
    try std.testing.expectEqualStrings("Document name", mod.A11yNode.find(a11y.items, "document-name").?.label);
    try std.testing.expectEqual(null, mod.A11yNode.find(a11y.items, "secret"));
    // A view without one emits a node with none.
    for (a11y.items) |node| {
        if (std.mem.eql(u8, node.label, "plain")) try std.testing.expectEqualStrings("", node.identifier);
    }
}

test "a11y: an icon segmented control's segments are buttons named by their titles, the chosen one selected" {
    var environment = mod.TestEnvironment.init();
    environment.setup();
    defer environment.deinit();
    var context = environment.context();
    var a11y: std.ArrayList(mod.A11yNode) = .empty;
    context.a11y = &a11y;
    var selection = renderer.State(i64).init(std.testing.allocator, 1);
    defer selection.deinit();

    var display_list = renderer.DisplayList.init(std.testing.allocator);
    defer display_list.deinit();
    const segments = [_]mod.IconSegment{ .{ .icon = .gitBranch, .title = "Git" }, .{ .icon = .code, .title = "Files" } };
    try mod.ViewRenderer.render(&context, mod.IconSegmentedControl(selection.binding(), &segments), .{ .x = 0, .y = 0, .width = 200, .height = 24 }, &display_list);

    var git: ?mod.A11yNode = null;
    var files: ?mod.A11yNode = null;
    for (a11y.items) |node| {
        if (std.mem.eql(u8, node.label, "Git")) git = node;
        if (std.mem.eql(u8, node.label, "Files")) files = node;
    }
    try std.testing.expectEqual(mod.A11yRole.button, git.?.role);
    try std.testing.expectEqual(mod.A11yRole.button, files.?.role);
    try std.testing.expect(!git.?.selected);
    try std.testing.expect(files.?.selected);
}

test "a11y: a picker is a pop-up button, or a group of segments named by their titles" {
    var environment = mod.TestEnvironment.init();
    environment.setup();
    defer environment.deinit();
    var context = environment.context();
    var a11y: std.ArrayList(mod.A11yNode) = .empty;
    context.a11y = &a11y;
    var chosen = renderer.State(i64).init(std.testing.allocator, 1);
    defer chosen.deinit();
    var none = renderer.State(i64).init(std.testing.allocator, -1);
    defer none.deinit();
    defer mod.PickerMenu.shared().close();

    var display_list = renderer.DisplayList.init(std.testing.allocator);
    defer display_list.deinit();
    const options = [_][]const u8{ "Day", "Week", "Month" };
    const tree = mod.VStack(.{
        mod.Picker(chosen.binding(), &options).pickerStyle(.segmented).accessibilityLabel("Range"),
        mod.Picker(chosen.binding(), &options).pickerStyle(.menu).accessibilityIdentifier("range-menu"),
        mod.Picker(none.binding(), &options).pickerStyle(.menu).prompt("Choose a range").accessibilityIdentifier("range-prompt"),
    });
    try mod.ViewRenderer.render(&context, tree, .{ .x = 0, .y = 0, .width = 300, .height = 200 }, &display_list);

    // The segmented picker: its group, named by its label, then each segment.
    try std.testing.expectEqual(mod.A11yRole.radioGroup, a11y.items[0].role);
    try std.testing.expectEqualStrings("Range", a11y.items[0].label);
    try std.testing.expectEqualStrings("Week", a11y.items[0].value);
    for (a11y.items[1..4], options, 0..) |node, option, index| {
        try std.testing.expectEqual(mod.A11yRole.radioButton, node.role);
        try std.testing.expectEqualStrings(option, node.label);
        try std.testing.expectEqual(index == 1, node.selected);
        try std.testing.expect(a11y.items[0].rect.contains(node.rect.center()));
    }
    // The segments run leading to trailing.
    try std.testing.expect(a11y.items[2].rect.x > a11y.items[1].rect.x);
    // A menu picker: a pop-up button, its value the chosen option.
    const menu = mod.A11yNode.find(a11y.items, "range-menu").?;
    try std.testing.expectEqual(mod.A11yRole.popUpButton, menu.role);
    try std.testing.expectEqualStrings("Week", menu.value);
    // With nothing chosen, no value, and its prompt for a label.
    const prompted = mod.A11yNode.find(a11y.items, "range-prompt").?;
    try std.testing.expectEqualStrings("", prompted.value);
    try std.testing.expectEqualStrings("Choose a range", prompted.label);
}

test "a selectable row's id rides its tap region" {
    const window = try mod.TestWindow.create(std.testing.allocator);
    defer window.destroy();
    const Probe = struct {
        const Self = @This();

        /// Does nothing: the test reads the region, not the tap.
        fn tapped() void {}
    };
    window.begin(renderer.MacosTheme.light);
    const row = mod.SelectableRow(mod.Text("file"), false, true, mod.Callback.action(Probe.tapped)).id(42);
    window.end();
    var frame = try window.render(row, 200, 22);
    defer frame.deinit();
    var found = false;
    for (window.hits.items) |region| {
        if (region.action == .callback and region.id == 42) found = true;
    }
    try std.testing.expect(found);
}

test "view: sheet enqueues an overlay, draws a scrim over content, dismisses on a scrim tap, never on its panel" {
    var environment = mod.TestEnvironment.init();
    environment.setup();
    defer environment.deinit();
    var context = environment.context();
    var overlays: std.ArrayList(mod.OverlayRequest) = .empty;
    context.overlays = &overlays;
    var presented = renderer.State(bool).init(std.testing.allocator, true);
    defer presented.deinit();

    var display_list = renderer.DisplayList.init(std.testing.allocator);
    defer display_list.deinit();
    const root = renderer.Rect{ .x = 0, .y = 0, .width = 200, .height = 200 };
    const sheet_content = mod.Rectangle(renderer.Color.red).frame(120, 60);
    try mod.ViewRenderer.render(&context, mod.Text("Base").sheet(presented.binding(), sheet_content), root, &display_list);

    // one overlay collected with the right style
    try std.testing.expectEqual(@as(usize, 1), overlays.items.len);
    try std.testing.expectEqual(mod.OverlayStyle.sheet, overlays.items[0].style);

    // a full-root, semi-transparent scrim fill is appended AFTER the base content
    var scrim_index: ?usize = null;
    for (display_list.commands.items, 0..) |command, index| {
        if (command == .fillRoundedRect) {
            const fill = command.fillRoundedRect;
            if (fill.rect.width == 200 and fill.rect.height == 200 and fill.color.a > 0 and fill.color.a < 0.5) scrim_index = index;
        }
    }
    try std.testing.expect(scrim_index != null);
    try std.testing.expect(scrim_index.? > 0); // base glyphs were drawn first

    // dismiss region is last; tapping the scrim flips presented to false
    const last = environment.hits.items[environment.hits.items.len - 1];
    try std.testing.expect(last.action == .dismiss);
    // A tap on the panel, where its content has no control, keeps it.
    try std.testing.expect(!mod.PointerInput.shared().tap(environment.hits.items, .{ .x = 100, .y = 100 }));
    try std.testing.expect(presented.get());
    try std.testing.expect(mod.PointerInput.shared().tap(environment.hits.items, .{ .x = 5, .y = 5 }));
    try std.testing.expect(!presented.get());

    // sheet content inks over the root, and the top is dimmed by the scrim
    var framebuffer = try renderer.Framebuffer.init(std.testing.allocator, 200, 200);
    defer framebuffer.deinit();
    framebuffer.clear(renderer.Color.white);
    try renderer.Rasterizer.init(std.testing.allocator, &framebuffer).render(display_list.commands.items);
    try std.testing.expect(mod.TestEnvironment.countRed(&framebuffer) > 100);
    try std.testing.expect(framebuffer.at(100, 20).luminance() < 0.95);
}

test "view: a test window replays the wheel on what it drew" {
    const window = try mod.TestWindow.create(std.testing.allocator);
    defer window.destroy();
    var scroll: mod.ScrollState = .{};

    window.begin(renderer.MacosTheme.light);
    const view = mod.ScrollViewState(&scroll, mod.Rectangle(renderer.Color.red).frame(100, 1000)).frameMaxWidth().frameMaxHeight();
    window.end();
    var framebuffer = try window.render(view, 200, 200);
    framebuffer.deinit();

    try std.testing.expect(window.scroll(.{ .x = 100, .y = 100 }, 0, -1));
    try std.testing.expect(scroll.offset > 0);
    try std.testing.expect(!window.scroll(.{ .x = 500, .y = 500 }, 0, -1));
}

test "view: a sheet stops the wheel over what it covers; its own scroll view still scrolls" {
    const window = try mod.TestWindow.create(std.testing.allocator);
    defer window.destroy();
    var presented = renderer.State(bool).init(std.testing.allocator, true);
    defer presented.deinit();
    var wide: mod.ScrollState = .{};
    var tall: mod.ScrollState = .{};

    // A view that scrolls both ways, under a sheet whose body scrolls only down.
    window.begin(renderer.MacosTheme.light);
    var tree = mod.ScrollViewStateBoth(&wide, mod.Rectangle(renderer.Color.red).frame(2000, 2000)).frameMaxWidth().frameMaxHeight()
        .sheet(presented.binding(), mod.ScrollViewState(&tall, mod.Rectangle(renderer.Color.blue).frame(200, 1000)).frameHeight(150));
    window.end();
    var framebuffer = try window.render(tree, 600, 400);
    framebuffer.deinit();

    // Over the sheet's body: down scrolls it; sideways moves nothing behind it.
    try std.testing.expect(window.scroll(.{ .x = 300, .y = 200 }, 0, -1));
    try std.testing.expect(tall.offset > 0);
    try std.testing.expect(window.scroll(.{ .x = 300, .y = 200 }, 1, 0));
    try std.testing.expectEqual(@as(f32, 0), wide.offset_x);

    // Over the scrim: either way, nothing behind moves.
    try std.testing.expect(window.scroll(.{ .x = 10, .y = 10 }, 1, -1));
    try std.testing.expectEqual(@as(f32, 0), wide.offset);
    try std.testing.expectEqual(@as(f32, 0), wide.offset_x);

    // Dismissed, the view scrolls again.
    presented.set(false);
    window.begin(renderer.MacosTheme.light);
    tree = mod.ScrollViewStateBoth(&wide, mod.Rectangle(renderer.Color.red).frame(2000, 2000)).frameMaxWidth().frameMaxHeight()
        .sheet(presented.binding(), mod.Empty());
    window.end();
    framebuffer = try window.render(tree, 600, 400);
    framebuffer.deinit();
    try std.testing.expect(window.scroll(.{ .x = 10, .y = 10 }, 1, -1));
    try std.testing.expect(wide.offset_x > 0);
    try std.testing.expect(wide.offset > 0);
}

test "view: chaining .sheet and .alert keeps both overlays (neither clobbers)" {
    var environment = mod.TestEnvironment.init();
    environment.setup();
    defer environment.deinit();
    var context = environment.context();
    var overlays: std.ArrayList(mod.OverlayRequest) = .empty;
    context.overlays = &overlays;
    var sheet_on = renderer.State(bool).init(std.testing.allocator, true);
    defer sheet_on.deinit();
    var alert_on = renderer.State(bool).init(std.testing.allocator, false);
    defer alert_on.deinit();

    var display_list = renderer.DisplayList.init(std.testing.allocator);
    defer display_list.deinit();
    const root = renderer.Rect{ .x = 0, .y = 0, .width = 200, .height = 200 };
    const base = mod.Text("Base")
        .sheet(sheet_on.binding(), mod.Rectangle(renderer.Color.red).frame(80, 40))
        .alert(alert_on.binding(), mod.Rectangle(renderer.Color.blue).frame(80, 40));

    // Only the sheet is presented → exactly one overlay, and it's the sheet.
    try mod.ViewRenderer.render(&context, base, root, &display_list);
    try std.testing.expectEqual(@as(usize, 1), overlays.items.len);
    try std.testing.expectEqual(mod.OverlayStyle.sheet, overlays.items[0].style);

    // Turn the alert on too → both present (the .alert did not overwrite .sheet).
    overlays.clearRetainingCapacity();
    environment.hits.clearRetainingCapacity();
    display_list.clearCommands();
    alert_on.set(true);
    try mod.ViewRenderer.render(&context, base, root, &display_list);
    try std.testing.expectEqual(@as(usize, 2), overlays.items.len);
    try std.testing.expectEqual(mod.OverlayStyle.sheet, overlays.items[0].style);
    try std.testing.expectEqual(mod.OverlayStyle.alert, overlays.items[1].style);
}

test "view: onHover fires once on enter and once on leave, and only on movement" {
    var environment = mod.TestEnvironment.init();
    environment.setup();
    defer environment.deinit();
    var context = environment.context();
    var hovers: std.ArrayList(mod.HoverRegion) = .empty;
    context.hover_regions = &hovers;

    const Probe = struct {
        const Self = @This();
        var enters: u32 = 0;
        var leaves: u32 = 0;
        /// Counts an enter or a leave.
        ///
        /// - `inside`: true on entering.
        fn seen(_: ?*anyopaque, inside: bool) void {
            if (inside) enters += 1 else leaves += 1;
        }
    };
    var display_list = renderer.DisplayList.init(std.testing.allocator);
    defer display_list.deinit();
    const root = renderer.Rect{ .x = 0, .y = 0, .width = 200, .height = 200 };
    const tree = mod.VStack(.{
        mod.Rectangle(renderer.Color.red).frame(100, 40).onHover(.{ .function = Probe.seen }),
        mod.Rectangle(renderer.Color.blue).frame(100, 40).onHover(.{ .function = Probe.seen }).disabled(true),
        mod.Spacer(),
    }).alignment(.leading).frameMaxWidth().frameMaxHeight();
    try mod.ViewRenderer.render(&context, tree, root, &display_list);
    try std.testing.expectEqual(@as(usize, 2), hovers.items.len);
    const box = hovers.items[0].rect;
    const inside = renderer.Point{ .x = box.x + 10, .y = box.y + 10 };
    const outside = renderer.Point{ .x = 190, .y = 190 };

    // No movement, or movement within or outside the frame: nothing fires.
    try std.testing.expect(!mod.PointerInput.shared().hover(hovers.items, inside, inside));
    try std.testing.expect(!mod.PointerInput.shared().hover(hovers.items, outside, .{ .x = 180, .y = 180 }));
    try std.testing.expect(!mod.PointerInput.shared().hover(hovers.items, inside, .{ .x = box.x + 20, .y = box.y + 20 }));
    // Entering fires once; leaving (or the pointer leaving the window) once.
    try std.testing.expect(mod.PointerInput.shared().hover(hovers.items, outside, inside));
    try std.testing.expect(mod.PointerInput.shared().hover(hovers.items, inside, null));
    try std.testing.expectEqual(@as(u32, 1), Probe.enters);
    try std.testing.expectEqual(@as(u32, 1), Probe.leaves);
    // The disabled view never fires.
    const disabled_rect = hovers.items[1].rect;
    try std.testing.expect(!mod.PointerInput.shared().hover(hovers.items, outside, .{ .x = disabled_rect.x + 5, .y = disabled_rect.y + 5 }));
    try std.testing.expectEqual(@as(u32, 1), Probe.enters);
}

test "view: a hover scope reveals one view and conceals another in its place" {
    const window = try mod.TestWindow.create(std.testing.allocator);
    defer window.destroy();
    // The row is 100 wide, centered in the window's 200: from 50 to 150.
    const pointers = [_]?renderer.Point{ null, .{ .x = 190, .y = 90 }, .{ .x = 60, .y = 5 } };
    // The concealed square (20) paints away from the row, the revealed one (10) on it.
    const sides = [_]f32{ 20, 20, 10 };
    for (pointers, sides) |point, side| {
        window.begin(renderer.MacosTheme.light);
        window.hover_point = point;
        const row = mod.HStack(.{
            mod.ZStack(.{
                mod.Rectangle(renderer.Color.red).frame(20, 20).onTapGesture(mod.Callback.action(Counter.increment)).concealOnHover(),
                mod.Rectangle(renderer.Color.blue).frame(10, 10).onTapGesture(mod.Callback.action(Counter.increment)).revealOnHover(),
            }),
            mod.Spacer(),
        }).frameWidth(100).hoverScope();
        const view = mod.VStack(.{ row, mod.Spacer() }).frameMaxWidth().frameMaxHeight();
        window.end();
        var frame = try window.render(view, 200, 100);
        defer frame.deinit();
        // One of the two paints and takes taps.
        try std.testing.expectEqual(@as(usize, 1), window.hits.items.len);
        try std.testing.expectEqual(side, window.hits.items[0].rect.width);
    }
}

test "view: a popoverPassthrough view takes taps while a popover is open" {
    var environment = mod.TestEnvironment.init();
    environment.setup();
    defer environment.deinit();
    var context = environment.context();
    var overlays: std.ArrayList(mod.OverlayRequest) = .empty;
    context.overlays = &overlays;
    var presented = renderer.State(bool).init(std.testing.allocator, true);
    defer presented.deinit();

    const Probe = struct {
        const Self = @This();
        var taps: u32 = 0;
        /// Counts a tap.
        fn tapped(_: ?*anyopaque) void {
            taps += 1;
        }
    };
    var display_list = renderer.DisplayList.init(std.testing.allocator);
    defer display_list.deinit();
    const root = renderer.Rect{ .x = 0, .y = 0, .width = 300, .height = 300 };
    const tree = mod.VStack(.{
        mod.HStack(.{
            mod.Rectangle(renderer.Color.red).frame(60, 30).popover(presented.binding(), mod.Rectangle(renderer.Color.blue).frame(80, 80)),
            mod.Rectangle(renderer.Color.green).frame(60, 30).onTapGesture(.{ .function = Probe.tapped }).popoverPassthrough(),
            mod.Spacer(),
        }),
        mod.Spacer(),
    }).frameMaxWidth().frameMaxHeight();
    try mod.ViewRenderer.render(&context, tree, root, &display_list);

    // The second box sits at x 60..120 on the top row: a tap there reaches it
    // and leaves the popover up.
    try std.testing.expect(mod.PointerInput.shared().tap(environment.hits.items, .{ .x = 90, .y = 15 }));
    try std.testing.expectEqual(@as(u32, 1), Probe.taps);
    try std.testing.expect(presented.get());
    // A tap anywhere else outside the popover still closes it.
    try std.testing.expect(mod.PointerInput.shared().tap(environment.hits.items, .{ .x = 250, .y = 250 }));
    try std.testing.expect(!presented.get());
    try std.testing.expectEqual(@as(u32, 1), Probe.taps);
}

test "view: a modalPassthrough view takes taps under an alert; a popoverPassthrough one does not" {
    var environment = mod.TestEnvironment.init();
    environment.setup();
    defer environment.deinit();
    var context = environment.context();
    var overlays: std.ArrayList(mod.OverlayRequest) = .empty;
    context.overlays = &overlays;
    var presented = renderer.State(bool).init(std.testing.allocator, true);
    defer presented.deinit();

    const Probe = struct {
        const Self = @This();
        var modal: u32 = 0;
        var popover: u32 = 0;
        /// Counts a tap on the modal.
        fn modalTap(_: ?*anyopaque) void {
            modal += 1;
        }
        /// Counts a tap on the popover.
        fn popoverTap(_: ?*anyopaque) void {
            popover += 1;
        }
    };
    var display_list = renderer.DisplayList.init(std.testing.allocator);
    defer display_list.deinit();
    const root = renderer.Rect{ .x = 0, .y = 0, .width = 300, .height = 300 };
    const tree = mod.VStack(.{
        mod.HStack(.{
            mod.Rectangle(renderer.Color.green).frame(60, 30).onTapGesture(.{ .function = Probe.modalTap }).modalPassthrough(),
            mod.Rectangle(renderer.Color.red).frame(60, 30).onTapGesture(.{ .function = Probe.popoverTap }).popoverPassthrough(),
            mod.Spacer(),
        }),
        mod.Spacer(),
    }).frameMaxWidth().frameMaxHeight().alert(presented.binding(), mod.Rectangle(renderer.Color.blue).frame(80, 80));
    try mod.ViewRenderer.render(&context, tree, root, &display_list);

    try std.testing.expect(mod.PointerInput.shared().tap(environment.hits.items, .{ .x = 30, .y = 15 }));
    try std.testing.expectEqual(@as(u32, 1), Probe.modal);
    try std.testing.expect(presented.get());
    // The popover's passthrough means nothing to a modal: the scrim takes it.
    try std.testing.expect(mod.PointerInput.shared().tap(environment.hits.items, .{ .x = 90, .y = 15 }));
    try std.testing.expectEqual(@as(u32, 0), Probe.popover);
    try std.testing.expect(!presented.get());
}

test "view: a popover taller than the window is cut to fit and scrolls" {
    var environment = mod.TestEnvironment.init();
    environment.setup();
    defer environment.deinit();
    var context = environment.context();
    var overlays: std.ArrayList(mod.OverlayRequest) = .empty;
    context.overlays = &overlays;
    var scrolls: std.ArrayList(mod.ScrollRegion) = .empty;
    context.scroll_regions = &scrolls;
    var presented = renderer.State(bool).init(std.testing.allocator, true);
    defer presented.deinit();
    var display_list = renderer.DisplayList.init(std.testing.allocator);
    defer display_list.deinit();
    const root = renderer.Rect{ .x = 0, .y = 0, .width = 300, .height = 300 };
    const tree = mod.VStack(.{ mod.Spacer(), mod.Text("anchor").popover(presented.binding(), mod.Rectangle(renderer.Color.blue).frame(80, 2000)) });
    // The app paints after the build pass ends; so does this test.
    mod.BuildScope.shared().end();
    try mod.ViewRenderer.render(&context, tree, root, &display_list);
    // A scroll region for the popover, inside the window.
    try std.testing.expectEqual(@as(usize, 1), scrolls.items.len);
    try std.testing.expect(scrolls.items[0].rect.y >= 0 and scrolls.items[0].rect.maxY() <= 300);
}

test "view: press-drag over selectable text selects it for copying" {
    var environment = mod.TestEnvironment.init();
    environment.setup();
    defer environment.deinit();
    var context = environment.context();
    var display_list = renderer.DisplayList.init(std.testing.allocator);
    defer display_list.deinit();
    const root = renderer.Rect{ .x = 0, .y = 0, .width = 400, .height = 40 };
    const tree = mod.RichText(&.{.{ .text = "hello world" }}).textSelection(.enabled).frameMaxWidth().frameAlign(.leading);
    try mod.ViewRenderer.render(&context, tree, root, &display_list);
    // Press at the far left, drag past the end: the whole text.
    try std.testing.expect(mod.PointerInput.shared().tap(context.hit_regions.items, .{ .x = 1, .y = 20 }));
    mod.PointerInput.shared().drag(context.hit_regions.items, .{ .x = 399, .y = 20 });
    mod.PointerInput.shared().endDrag();
    try mod.ViewRenderer.render(&context, tree, root, &display_list); // paints the highlight, refreshes the text
    try std.testing.expectEqualStrings("hello world", mod.TextSelection.shared().selectedText().?);
    // A press elsewhere clears it.
    _ = mod.PointerInput.shared().tap(&.{}, .{ .x = 500, .y = 500 });
    try std.testing.expect(mod.TextSelection.shared().selectedText() == null);
}

test "view: identical selectable paragraphs select apart, and stay apart frame to frame and scrolled" {
    var environment = mod.TestEnvironment.init();
    environment.setup();
    defer environment.deinit();
    var context = environment.context();
    var display_list = renderer.DisplayList.init(std.testing.allocator);
    defer display_list.deinit();
    defer mod.TextSelection.shared().current = null;
    var scroll = mod.ScrollState{};
    const Transcript = struct {
        const Self = @This();

        /// Two "OK" replies, 100 points apart, in a scroll view (a chat transcript).
        ///
        /// - `scroll_state`: the transcript's scroll.
        /// - Returns: the transcript.
        fn build(scroll_state: *mod.ScrollState) mod.View {
            const reply = mod.RichText(&.{.{ .text = "OK" }});
            return mod.ScrollViewState(scroll_state, mod.VStack(.{
                reply.textSelection(.enabled).frameMaxWidth().frameAlign(.leading),
                mod.Rectangle(renderer.Color.white).frame(10, 100),
                reply.textSelection(.enabled).frameMaxWidth().frameAlign(.leading),
            }).spacing(0));
        }

        /// The frame's selectable paragraphs, top to bottom.
        ///
        /// - `regions`: the frame's hit regions.
        /// - `found`: where they go.
        /// - Returns: how many there are.
        fn selectables(regions: []const mod.HitRegion, found: []*const mod.SelectHit) usize {
            var count: usize = 0;
            for (regions) |region| switch (region.action) {
                .textSelect => |hit| {
                    found[count] = hit;
                    count += 1;
                },
                else => {},
            };
            return count;
        }
    };
    var found: [4]*const mod.SelectHit = undefined;

    // Both shown: they are told apart, and a drag over the second selects it alone.
    try mod.ViewRenderer.render(&context, Transcript.build(&scroll), .{ .x = 0, .y = 0, .width = 400, .height = 200 }, &display_list);
    try std.testing.expectEqual(@as(usize, 2), Transcript.selectables(environment.hits.items, &found));
    const first_key = found[0].key;
    const second_key = found[1].key;
    try std.testing.expect(first_key != second_key);
    const second_y = found[1].origin.y + 5;
    try std.testing.expect(mod.PointerInput.shared().tap(environment.hits.items, .{ .x = 1, .y = second_y }));
    mod.PointerInput.shared().drag(environment.hits.items, .{ .x = 399, .y = second_y });
    mod.PointerInput.shared().endDrag();
    try std.testing.expectEqual(second_key, mod.TextSelection.shared().current.?.key);
    try std.testing.expectEqual(@as(usize, 2), mod.TextSelection.shared().current.?.head);

    // The next frame builds them anew: the same keys, the selection stays put.
    mod.BuildScope.shared().begin(environment.arena_state.allocator());
    environment.hits.clearRetainingCapacity();
    display_list.clearCommands();
    try mod.ViewRenderer.render(&context, Transcript.build(&scroll), .{ .x = 0, .y = 0, .width = 400, .height = 200 }, &display_list);
    try std.testing.expectEqual(@as(usize, 2), Transcript.selectables(environment.hits.items, &found));
    try std.testing.expectEqual(first_key, found[0].key);
    try std.testing.expectEqual(second_key, found[1].key);
    try std.testing.expectEqualStrings("OK", mod.TextSelection.shared().selectedText().?);

    // Scrolled so the first is hidden (not painted): the second keeps its key.
    for (0..2) |_| {
        mod.BuildScope.shared().begin(environment.arena_state.allocator());
        environment.hits.clearRetainingCapacity();
        display_list.clearCommands();
        try mod.ViewRenderer.render(&context, Transcript.build(&scroll), .{ .x = 0, .y = 0, .width = 400, .height = 40 }, &display_list);
        scroll.scrollToBottom();
    }
    try std.testing.expectEqual(@as(usize, 1), Transcript.selectables(environment.hits.items, &found));
    try std.testing.expectEqual(second_key, found[0].key);

    // An explicit id stands in for the text and its order.
    const tagged = mod.RichText(&.{.{ .text = "OK" }}).textSelection(.enabled).selectionId(7);
    const retagged = mod.RichText(&.{.{ .text = "other" }}).textSelection(.enabled).selectionId(7);
    const spans = [_]mod.Span{.{ .text = "OK" }};
    try std.testing.expectEqual(mod.TextSelection.keyFor(&spans, 13, &tagged.modifiers), mod.TextSelection.keyFor(&spans, 13, &retagged.modifiers));
    try std.testing.expect(mod.TextSelection.keyFor(&spans, 13, &tagged.modifiers) != first_key);
}

test "view: ScrollViewStateBoth lays content out at its width and scrolls it sideways" {
    var environment = mod.TestEnvironment.init();
    environment.setup();
    defer environment.deinit();
    var context = environment.context();
    var regions: std.ArrayList(mod.ScrollRegion) = .empty;
    context.scroll_regions = &regions;
    var scroll_state = mod.ScrollState{};
    const content = mod.HStack(.{
        mod.Rectangle(renderer.Color.red).frame(30, 20),
        mod.Rectangle(renderer.Color.blue).frame(30, 20),
    }).spacing(0);

    // offset 0: the left (red) half shows, the width is recorded, one horizontal region.
    var framebuffer0 = try environment.renderToFramebuffer(&context, mod.ScrollViewStateBoth(&scroll_state, content), .{ .x = 0, .y = 0, .width = 40, .height = 20 }, 40, 20);
    defer framebuffer0.deinit();
    try std.testing.expectEqual(@as(usize, 1), regions.items.len);
    try std.testing.expect(regions.items[0].horizontal);
    try std.testing.expectApproxEqAbs(@as(f32, 60), scroll_state.content_width, 0.5);
    try std.testing.expectApproxEqAbs(@as(f32, 40), scroll_state.viewport_width, 0.5);
    try std.testing.expect(framebuffer0.at(5, 10).approxEql(renderer.Color.red, 0.05));

    // Past the end clamps to it: the right (blue) half reaches the right edge.
    scroll_state.offset_x = 1000;
    regions.clearRetainingCapacity();
    environment.hits.clearRetainingCapacity();
    var framebuffer1 = try environment.renderToFramebuffer(&context, mod.ScrollViewStateBoth(&scroll_state, content), .{ .x = 0, .y = 0, .width = 40, .height = 20 }, 40, 20);
    defer framebuffer1.deinit();
    try std.testing.expectApproxEqAbs(@as(f32, 20), scroll_state.offset_x, 0.5);
    try std.testing.expect(framebuffer1.at(35, 10).approxEql(renderer.Color.blue, 0.05));

    // A plain ScrollViewState records no width and registers a vertical region
    // (its own, registered first; the 60-wide row it squeezes to 40 scrolls sideways itself).
    var plain = mod.ScrollState{};
    regions.clearRetainingCapacity();
    environment.hits.clearRetainingCapacity();
    var framebuffer2 = try environment.renderToFramebuffer(&context, mod.ScrollViewState(&plain, content), .{ .x = 0, .y = 0, .width = 40, .height = 20 }, 40, 20);
    defer framebuffer2.deinit();
    try std.testing.expect(!regions.items[regions.items.len - 1].horizontal);
    try std.testing.expectEqual(@as(f32, 0), plain.content_width);
}

test "view: a Canvas paints into its frame" {
    var environment = mod.TestEnvironment.init();
    environment.setup();
    defer environment.deinit();
    var context = environment.context();
    var display_list = renderer.DisplayList.init(std.testing.allocator);
    defer display_list.deinit();
    const Box = struct {
        const Self = @This();
        color: renderer.Color,
        /// Fills the frame's left half with the probe's color.
        ///
        /// - `self`: the probe.
        /// - `graphics`: what it draws with.
        /// - `rect`: the frame.
        /// - Returns: nothing; propagates allocation failure.
        fn draw(self: *const Self, graphics: *mod.GraphicsContext, rect: renderer.Rect) std.mem.Allocator.Error!void {
            try graphics.fill(.{ .x = rect.x, .y = rect.y, .width = rect.width / 2, .height = rect.height }, 0, self.color);
        }
    };
    const box = Box{ .color = renderer.Color.blue };
    try mod.ViewRenderer.render(&context, mod.Canvas(Box, &box, Box.draw).frame(40, 20), .{ .x = 0, .y = 0, .width = 40, .height = 20 }, &display_list);
    var framebuffer = try renderer.Framebuffer.init(std.testing.allocator, 40, 20);
    defer framebuffer.deinit();
    framebuffer.clear(renderer.Color.white);
    try renderer.Rasterizer.init(std.testing.allocator, &framebuffer).render(display_list.commands.items);
    try std.testing.expect(framebuffer.at(5, 10).b > 0.9 and framebuffer.at(5, 10).r < 0.1);
    try std.testing.expect(framebuffer.at(35, 10).r > 0.9);
}

test "view: a Canvas's picture skips the atlas and stays inside the clip" {
    var environment = mod.TestEnvironment.init();
    environment.setup();
    defer environment.deinit();
    var context = environment.context();
    var display_list = renderer.DisplayList.init(std.testing.allocator);
    defer display_list.deinit();
    const Photo = struct {
        const Self = @This();
        pixels: [4 * 4 * 4]u8,
        /// Draws the picture twice the frame's width, so half of it falls past the frame.
        ///
        /// - `self`: the probe.
        /// - `graphics`: what it draws with.
        /// - `rect`: the frame.
        /// - Returns: nothing; propagates allocation failure.
        fn draw(self: *const Self, graphics: *mod.GraphicsContext, rect: renderer.Rect) std.mem.Allocator.Error!void {
            const image = renderer.Image{ .width = 4, .height = 4, .pixels = &self.pixels };
            try graphics.picture(.{ .x = rect.x, .y = rect.y, .width = rect.width * 2, .height = rect.height }, image, @intFromPtr(&self.pixels), 1);
        }
    };
    var photo = Photo{ .pixels = undefined };
    for (0..16) |index| photo.pixels[index * 4 ..][0..4].* = .{ 255, 0, 0, 255 };
    const root = renderer.Rect{ .x = 0, .y = 0, .width = 60, .height = 20 };
    try mod.ViewRenderer.render(&context, mod.HStack(.{ mod.Canvas(Photo, &photo, Photo.draw).frame(40, 20).clipped(), mod.Spacer() }).spacing(0).frame(60, 20), root, &display_list);

    var pictures: usize = 0;
    for (display_list.commands.items) |command| {
        if (command == .videoFrame) pictures += 1;
        try std.testing.expect(command != .image);
    }
    try std.testing.expectEqual(1, pictures);

    var framebuffer = try renderer.Framebuffer.init(std.testing.allocator, 60, 20);
    defer framebuffer.deinit();
    framebuffer.clear(renderer.Color.white);
    try renderer.Rasterizer.init(std.testing.allocator, &framebuffer).render(display_list.commands.items);
    try std.testing.expect(framebuffer.at(20, 10).r > 0.9 and framebuffer.at(20, 10).g < 0.1);
    // Past the clip the picture is not drawn.
    try std.testing.expect(framebuffer.at(50, 10).g > 0.9);
}

test "view: a ZoomableImage lays its picture out, draws its overlay, and chips a zoom" {
    var environment = mod.TestEnvironment.init();
    environment.setup();
    defer environment.deinit();
    var context = environment.context();
    var display_list = renderer.DisplayList.init(std.testing.allocator);
    defer display_list.deinit();
    const Overlay = struct {
        const Self = @This();
        drawn_at: *renderer.Point,
        /// Marks the picture's centre, through the geometry.
        ///
        /// - `self`: the probe.
        /// - `graphics`: what it draws with.
        /// - `geometry`: the picture's layout.
        /// - Returns: nothing; propagates allocation failure.
        fn draw(self: *const Self, graphics: *mod.GraphicsContext, geometry: mod.ZoomGeometry) std.mem.Allocator.Error!void {
            self.drawn_at.* = geometry.at(.{ .x = 2, .y = 2 });
            try mod.CanvasMarkers.crosshair(graphics, self.drawn_at.*, 4, renderer.Color.blue, renderer.Color.white);
        }
    };
    var pixels: [4 * 4 * 4]u8 = undefined;
    for (0..16) |index| pixels[index * 4 ..][0..4].* = .{ 255, 0, 0, 255 };
    var drawn_at = renderer.Point{ .x = 0, .y = 0 };
    const overlay = Overlay{ .drawn_at = &drawn_at };
    var state = mod.ZoomState{};
    const picture = mod.ZoomPicture{ .image = .{ .width = 4, .height = 4, .pixels = &pixels }, .key = @intFromPtr(&pixels) };
    const root = renderer.Rect{ .x = 0, .y = 0, .width = 80, .height = 40 };
    try mod.ViewRenderer.render(&context, mod.ZoomableImage(Overlay, &overlay, Overlay.draw, &state, picture).frame(80, 40), root, &display_list);
    // Fitted: 4 px to 40 pt high, centered across; the overlay saw the picture's centre; no chip.
    try std.testing.expectApproxEqAbs(@as(f32, 10), state.geometry.scale, 1e-4);
    try std.testing.expectApproxEqAbs(@as(f32, 40), drawn_at.x, 1e-3);
    try std.testing.expectEqual(null, state.chip);

    // Zoomed: the chip is drawn and a click on it would fit.
    state.zoomAt(.{ .x = 40, .y = 20 }, 2);
    display_list.clearCommands();
    try mod.ViewRenderer.render(&context, mod.ZoomableImage(Overlay, &overlay, Overlay.draw, &state, picture).frame(80, 40), root, &display_list);
    const chip = state.chip.?;
    try std.testing.expect(state.chipContains(.{ .x = chip.x + 1, .y = chip.y + 1 }));
    try std.testing.expectApproxEqAbs(@as(f32, 20), state.geometry.scale, 1e-4);
}

test "view: an alert widens to content that cannot be narrower" {
    var environment = mod.TestEnvironment.init();
    environment.setup();
    defer environment.deinit();
    var context = environment.context();
    var overlays: std.ArrayList(mod.OverlayRequest) = .empty;
    context.overlays = &overlays;
    var presented = renderer.State(bool).init(std.testing.allocator, true);
    defer presented.deinit();
    var choice = renderer.State(i64).init(std.testing.allocator, 0);
    defer choice.deinit();
    var display_list = renderer.DisplayList.init(std.testing.allocator);
    defer display_list.deinit();
    const root = renderer.Rect{ .x = 0, .y = 0, .width = 900, .height = 400 };
    const options = [_][]const u8{ "A long first option", "A long second option", "A long third option", "Fourth" };
    const picker = mod.Picker(choice.binding(), &options);
    const least = try mod.ViewRenderer.measure(&context, picker, .{ .width = 0, .height = null });
    try std.testing.expect(least.width > 320);
    // A filling picker under a heading, padded: as a settings sheet is built.
    const content = mod.VStack(.{ mod.Text("Settings"), picker.frameMaxWidth() }).alignment(.leading).padding(20);
    const tree = mod.Rectangle(renderer.Color.white).alert(presented.binding(), content);
    mod.BuildScope.shared().end();
    try mod.ViewRenderer.render(&context, tree, root, &display_list);
    // The panel holds every segment: none reaches its clip, which is the panel.
    var clip: ?renderer.Rect = null;
    for (display_list.commands.items) |command| if (command == .pushClip) {
        clip = command.pushClip.rect;
    };
    try std.testing.expect(clip.?.width >= least.width + 40 - 0.5);
    try std.testing.expect(clip.?.x >= 0 and clip.?.maxX() <= root.width);
    for (context.hit_regions.items) |region| if (region.action == .select) {
        try std.testing.expect(region.rect.x >= clip.?.x - 0.5 and region.rect.maxX() <= clip.?.maxX() + 0.5);
    };
}

test "view: an alert placed .top keeps its top as its height changes, raised only to stay in the window" {
    var environment = mod.TestEnvironment.init();
    environment.setup();
    defer environment.deinit();
    var context = environment.context();
    var overlays: std.ArrayList(mod.OverlayRequest) = .empty;
    context.overlays = &overlays;
    var presented = renderer.State(bool).init(std.testing.allocator, true);
    defer presented.deinit();
    var display_list = renderer.DisplayList.init(std.testing.allocator);
    defer display_list.deinit();
    const root = renderer.Rect{ .x = 0, .y = 0, .width = 600, .height = 500 };
    // Each case's alert panel (a placement and a content height): the last clip, which is the panel.
    var panels: [5]renderer.Rect = undefined;
    const cases = [_]struct { mod.PresentationPlacement, f32 }{
        .{ .top, 40 },
        .{ .top, 160 },
        .{ .center, 40 },
        .{ .center, 160 },
        // Too tall to hang at its usual top: raised to keep its bottom in the window.
        .{ .top, 460 },
    };
    for (cases, &panels) |case, *panel| {
        overlays.clearRetainingCapacity();
        environment.hits.clearRetainingCapacity();
        display_list.clearCommands();
        const content = mod.Rectangle(renderer.Color.blue).frame(120, case[1]).presentationPlacement(case[0]);
        try mod.ViewRenderer.render(&context, mod.Text("Base").alert(presented.binding(), content), root, &display_list);
        for (display_list.commands.items) |command| if (command == .pushClip) {
            panel.* = command.pushClip.rect;
        };
    }
    const held = root.height * mod.PresentationPlacement.top_fraction;
    try std.testing.expectApproxEqAbs(held, panels[0].y, 0.5);
    try std.testing.expectApproxEqAbs(held, panels[1].y, 0.5);
    try std.testing.expect(panels[1].height > panels[0].height);
    // Centred, the taller one's top moves up.
    try std.testing.expect(panels[3].y < panels[2].y - 1);
    try std.testing.expect(panels[4].y < held and panels[4].maxY() <= root.height + 0.5);
    try std.testing.expect(panels[4].y >= 0);
}

test "view: popover content is positioned near its (top) anchor" {
    var environment = mod.TestEnvironment.init();
    environment.setup();
    defer environment.deinit();
    var context = environment.context();
    var overlays: std.ArrayList(mod.OverlayRequest) = .empty;
    context.overlays = &overlays;
    var presented = renderer.State(bool).init(std.testing.allocator, true);
    defer presented.deinit();

    var display_list = renderer.DisplayList.init(std.testing.allocator);
    defer display_list.deinit();
    const root = renderer.Rect{ .x = 0, .y = 0, .width = 300, .height = 300 };
    const popover_content = mod.Rectangle(renderer.Color.blue).frame(80, 40);
    const tree = mod.VStack(.{ mod.Text("anchor").popover(presented.binding(), popover_content), mod.Spacer() });
    try mod.ViewRenderer.render(&context, tree, root, &display_list);
    try std.testing.expectEqual(@as(usize, 1), overlays.items.len);
    try std.testing.expectEqual(mod.OverlayStyle.popover, overlays.items[0].style);

    var framebuffer = try renderer.Framebuffer.init(std.testing.allocator, 300, 300);
    defer framebuffer.deinit();
    framebuffer.clear(renderer.Color.white);
    try renderer.Rasterizer.init(std.testing.allocator, &framebuffer).render(display_list.commands.items);
    // the anchor sits at the top, so the popover renders in the top half only
    var top_blue: u32 = 0;
    var bottom_blue: u32 = 0;
    var y: u32 = 0;
    while (y < 300) : (y += 1) {
        var x: u32 = 0;
        while (x < 300) : (x += 1) {
            const pixel = framebuffer.at(x, y);
            if (pixel.b > pixel.r + 0.2 and pixel.b > 0.4) {
                if (y < 150) top_blue += 1 else bottom_blue += 1;
            }
        }
    }
    try std.testing.expect(top_blue > 100);
    try std.testing.expectEqual(@as(u32, 0), bottom_blue);
}

test "view: nested overlays drain once each without recursion" {
    var environment = mod.TestEnvironment.init();
    environment.setup();
    defer environment.deinit();
    var context = environment.context();
    var overlays: std.ArrayList(mod.OverlayRequest) = .empty;
    context.overlays = &overlays;
    var outer = renderer.State(bool).init(std.testing.allocator, true);
    defer outer.deinit();
    var inner = renderer.State(bool).init(std.testing.allocator, true);
    defer inner.deinit();

    var display_list = renderer.DisplayList.init(std.testing.allocator);
    defer display_list.deinit();
    // the sheet's content itself presents an alert
    const inner_content = mod.Rectangle(renderer.Color.green).frame(60, 40);
    const sheet_content = mod.Text("sheet").alert(inner.binding(), inner_content);
    try mod.ViewRenderer.render(&context, mod.Text("base").sheet(outer.binding(), sheet_content), .{ .x = 0, .y = 0, .width = 200, .height = 200 }, &display_list);

    try std.testing.expectEqual(@as(usize, 2), overlays.items.len);
    try std.testing.expectEqual(mod.OverlayStyle.sheet, overlays.items[0].style);
    try std.testing.expectEqual(mod.OverlayStyle.alert, overlays.items[1].style);
}

test "view: double-click selects the word; TextField exposes text_click" {
    var environment = mod.TestEnvironment.init();
    environment.setup();
    defer environment.deinit();
    var context = environment.context();

    var field = mod.TextFieldState.init(std.testing.allocator);
    defer field.deinit();
    defer mod.Focus.shared().clear(); // a double-click focuses it
    try field.setText("foo barbaz qux");

    // selectWordAt expands to the word boundaries around an index.
    field.selectWordAt(5); // inside "barbaz"
    const range = field.selectionRange().?;
    try std.testing.expectEqualStrings("barbaz", field.text()[range.start..range.end]);

    // A run of whitespace selects together (not a word).
    field.selectWordAt(3); // the space after "foo"
    const space_range = field.selectionRange().?;
    try std.testing.expectEqualStrings(" ", field.text()[space_range.start..space_range.end]);

    // The single-line field now registers a `text_click`, so a double-click
    // dispatch near the left edge selects the first word.
    var display_list = renderer.DisplayList.init(std.testing.allocator);
    defer display_list.deinit();
    try mod.ViewRenderer.render(&context, mod.TextField("ph", &field), .{ .x = 0, .y = 0, .width = 200, .height = 40 }, &display_list);
    try std.testing.expectEqual(@as(usize, 1), environment.hits.items.len);
    try std.testing.expect(environment.hits.items[0].action == .textClick);
    try std.testing.expect(mod.PointerInput.shared().doubleClick(environment.hits.items, .{ .x = 12, .y = 20 }));
    const word_range = field.selectionRange().?;
    try std.testing.expectEqualStrings("foo", field.text()[word_range.start..word_range.end]);

    // Triple-click selects the whole field.
    try std.testing.expect(mod.PointerInput.shared().tripleClick(environment.hits.items, .{ .x = 12, .y = 20 }));
    const whole_range = field.selectionRange().?;
    try std.testing.expectEqual(@as(usize, 0), whole_range.start);
    try std.testing.expectEqual(field.text().len, whole_range.end);
}

test "view: TextField selection highlight is visible" {
    var environment = mod.TestEnvironment.init();
    environment.setup();
    defer environment.deinit();
    var context = environment.context();

    var field = mod.TextFieldState.init(std.testing.allocator);
    defer field.deinit();
    try field.setText("hello");
    mod.Focus.shared().set(&field);
    defer mod.Focus.shared().clear();

    const rect = renderer.Rect{ .x = 0, .y = 0, .width = 140, .height = 36 };

    // The focus border is also blue, so diff a no-selection render against a
    // fully-selected one — the difference is the highlight block.
    field.selection_anchor = null; // just a caret
    var framebuffer0 = try environment.renderToFramebuffer(&context, mod.TextField("ph", &field), rect, 140, 36);
    defer framebuffer0.deinit();
    const before = mod.TestEnvironment.countBlue(&framebuffer0);

    environment.hits.clearRetainingCapacity();
    field.selectAll();
    var framebuffer1 = try environment.renderToFramebuffer(&context, mod.TextField("ph", &field), rect, 140, 36);
    defer framebuffer1.deinit();
    const after = mod.TestEnvironment.countBlue(&framebuffer1);

    try std.testing.expect(after > before + 50); // the selection adds a solid blue block
}

test "view: Menu toggles a popover of items" {
    var environment = mod.TestEnvironment.init();
    environment.setup();
    defer environment.deinit();
    var context = environment.context();
    var overlays: std.ArrayList(mod.OverlayRequest) = .empty;
    context.overlays = &overlays;
    var open = renderer.State(bool).init(std.testing.allocator, false);
    defer open.deinit();

    var display_list = renderer.DisplayList.init(std.testing.allocator);
    defer display_list.deinit();
    // closed: no overlay; tapping the button opens the menu
    try mod.ViewRenderer.render(&context, mod.Menu("Options", &open, .{mod.Button("A", mod.Callback.action(Counter.increment))}), .{ .x = 0, .y = 0, .width = 100, .height = 200 }, &display_list);
    try std.testing.expectEqual(@as(usize, 0), overlays.items.len);
    try std.testing.expect(mod.PointerInput.shared().tap(environment.hits.items, .{ .x = 50, .y = 14 }));
    try std.testing.expect(open.get());

    // open: a single popover overlay holds the menu items
    environment.hits.clearRetainingCapacity();
    overlays.clearRetainingCapacity();
    display_list.clearCommands();
    try mod.ViewRenderer.render(&context, mod.Menu("Options", &open, .{mod.Button("A", mod.Callback.action(Counter.increment))}), .{ .x = 0, .y = 0, .width = 100, .height = 200 }, &display_list);
    try std.testing.expectEqual(@as(usize, 1), overlays.items.len);
    try std.testing.expectEqual(mod.OverlayStyle.popover, overlays.items[0].style);
}

test "view: TabView shows the selected tab and switches on tab-bar tap" {
    var environment = mod.TestEnvironment.init();
    environment.setup();
    defer environment.deinit();
    var context = environment.context();
    var selection = renderer.State(i64).init(std.testing.allocator, 0);
    defer selection.deinit();
    const tabs = [_]mod.Tab{
        .{ .label = "One", .content = mod.Rectangle(renderer.Color.red).frame(80, 40) },
        .{ .label = "Two", .content = mod.Rectangle(renderer.Color.blue).frame(80, 40) },
    };
    // tab 0 selected -> red content shows. (The tab bar's selected segment is
    // an accent chip, so some blue is always present; the blue *content* is
    // asserted as a large relative jump after switching tabs.)
    var framebuffer0 = try environment.renderToFramebuffer(&context, mod.TabView(selection.binding(), &tabs), .{ .x = 0, .y = 0, .width = 200, .height = 100 }, 200, 100);
    defer framebuffer0.deinit();
    try std.testing.expect(mod.TestEnvironment.countRed(&framebuffer0) > 100);
    const blue_with_red_tab = mod.TestEnvironment.countBlue(&framebuffer0);

    // tap the second tab-bar segment (a .select hit region targeting value 1)
    var tapped = false;
    for (environment.hits.items) |region| {
        if (region.action == .select and region.action.select.value == 1) {
            try std.testing.expect(mod.PointerInput.shared().tap(environment.hits.items, region.rect.center()));
            tapped = true;
            break;
        }
    }
    try std.testing.expect(tapped);
    try std.testing.expectEqual(@as(i64, 1), selection.get());

    // re-render -> tab 1 (blue) content now shows, red is gone
    environment.hits.clearRetainingCapacity();
    var framebuffer1 = try environment.renderToFramebuffer(&context, mod.TabView(selection.binding(), &tabs), .{ .x = 0, .y = 0, .width = 200, .height = 100 }, 200, 100);
    defer framebuffer1.deinit();
    try std.testing.expect(mod.TestEnvironment.countBlue(&framebuffer1) > blue_with_red_tab + 100);
    try std.testing.expect(mod.TestEnvironment.countRed(&framebuffer1) < 100);
}

test "view: List wraps rows in a scroll + divider-separated stack" {
    var environment = mod.TestEnvironment.init();
    environment.setup();
    defer environment.deinit();
    const tree = mod.List(.{}, .{ mod.Text("a"), mod.Text("b") });
    // A List scrolls on its own: its position kept in `ScrollMemory`.
    try std.testing.expect(tree.kind == .scrollState);
    const inner = tree.kind.scrollState.content.*;
    try std.testing.expect(inner.kind == .stack);
    // 2 rows + 1 divider between them
    try std.testing.expectEqual(@as(usize, 3), inner.kind.stack.children.len);
}

// ── Painter seam ────────────────────────────────────────────────────────────

test "painter: macOS draws glass where Win2000 chisels a bevel" {
    var environment = mod.TestEnvironment.init();
    environment.setup();
    defer environment.deinit();
    const tree = mod.Button("OK", mod.Callback.action(Counter.increment));

    // macOS prominent button: a blue glass gradient.
    const prominent = mod.ButtonRoled("OK", .prominent, mod.Callback.action(Counter.increment));
    var macos_context = environment.context();
    macos_context.theme = renderer.MacosTheme.light;
    const macos_size = try mod.ViewRenderer.measure(&macos_context, prominent, .unspecified);
    const macos_width: u32 = @intFromFloat(@ceil(macos_size.width));
    const macos_height: u32 = @intFromFloat(@ceil(macos_size.height));
    environment.hits.clearRetainingCapacity();
    var macos_framebuffer = try environment.renderToFramebuffer(&macos_context, prominent, renderer.Rect.fromOriginSize(.{}, macos_size), macos_width, macos_height);
    defer macos_framebuffer.deinit();

    // Win2000 button: a silver face with a dark-shadow bottom bevel.
    var win2000_context = environment.context();
    win2000_context.theme = renderer.Win2000Theme.light;
    const win2000_size = try mod.ViewRenderer.measure(&win2000_context, tree, .unspecified);
    const win2000_width: u32 = @intFromFloat(@ceil(win2000_size.width));
    const win2000_height: u32 = @intFromFloat(@ceil(win2000_size.height));
    environment.hits.clearRetainingCapacity();
    var win2000_framebuffer = try environment.renderToFramebuffer(&win2000_context, tree, renderer.Rect.fromOriginSize(.{}, win2000_size), win2000_width, win2000_height);
    defer win2000_framebuffer.deinit();

    // Win2000's outer bottom edge is the dark-shadow grey; macOS's body is blue.
    const win2000_bottom = win2000_framebuffer.at(win2000_width / 2, win2000_height - 1);
    try std.testing.expect(win2000_bottom.approxEql(renderer.Win2000Theme.light.colors.control_dark_shadow, 0.2));
    const macos_middle = macos_framebuffer.at(macos_width / 2, macos_height / 2);
    try std.testing.expect(macos_middle.b > macos_middle.r); // glass gradient is blue, not grey
    // ...and that same spot in Win2000 is the neutral silver face, not blue.
    const win2000_middle = win2000_framebuffer.at(win2000_width / 2, win2000_height / 2);
    try std.testing.expect(!(win2000_middle.b > win2000_middle.r + 0.1));
}

test "painter: Material tint follows the color scheme" {
    var environment = mod.TestEnvironment.init();
    environment.setup();
    defer environment.deinit();
    // A frosted panel over a known (white) backdrop: the glass tint comes from
    // the theme's scheme-correct `Palette.glass`, so light vs dark differ.
    const tree = mod.Empty().frame(40, 40).backgroundMaterial(.regular);
    const rect = renderer.Rect{ .x = 0, .y = 0, .width = 40, .height = 40 };

    var light_context = environment.context();
    light_context.theme = renderer.MacosTheme.light;
    var light_framebuffer = try environment.renderToFramebuffer(&light_context, tree, rect, 40, 40);
    defer light_framebuffer.deinit();

    var dark_context = environment.context();
    dark_context.theme = renderer.MacosTheme.dark;
    var dark_framebuffer = try environment.renderToFramebuffer(&dark_context, tree, rect, 40, 40);
    defer dark_framebuffer.deinit();

    // Light glass keeps the white backdrop bright; dark glass darkens it.
    try std.testing.expect(light_framebuffer.at(20, 20).luminance() > dark_framebuffer.at(20, 20).luminance() + 0.2);
}

test "painter: every family paints all controls without error" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    const rect = renderer.Rect{ .x = 0, .y = 0, .width = 60, .height = 24 };
    const knob = renderer.Rect{ .x = 0, .y = 0, .width = 18, .height = 18 };
    for (painter_families) |theme| {
        var display_list = renderer.DisplayList.init(arena.allocator());
        const surface = renderer.Surface{ .display_list = &display_list, .palette = &theme.colors, .metrics = &theme.metrics, .scheme = theme.scheme };
        const painter = theme.painter;
        _ = try painter.button(surface, rect, .normal, .{});
        try painter.field(surface, rect, 4, .{});
        try painter.segmented_track(surface, rect, .{});
        _ = try painter.segmented_selection(surface, rect, .{});
        try painter.switch_track(surface, rect, true, .{});
        try painter.switch_knob(surface, knob, true, .{});
        try painter.slider(surface, rect, 0.5, knob, .{});
        try painter.stepper_box(surface, rect, .{});
        try painter.progress(surface, rect, 0.5);
        try painter.panel(surface, rect, 8, .modal);
        try painter.panel(surface, rect, 8, .popover);
        try std.testing.expect(display_list.commands.items.len > 0);
    }
}

test "painter: every family draws its controls disabled, never in the accent, in high contrast too" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    const Slot = enum {
        const Self = @This();

        button,
        field,
        segmentedSelection,
        switchOn,
        switchOff,
        slider,
    };
    const Probe = struct {
        const Self = @This();

        /// The colors a control's painter draws in a theme and state: each
        /// command's, then the label color it returns, if any.
        ///
        /// - `allocator`: where the display list and the colors grow.
        /// - `theme`: the theme painted in.
        /// - `slot`: the control painted.
        /// - `state`: the control's state.
        /// - Returns: the colors, in drawing order; propagates allocation failure.
        fn colors(allocator: std.mem.Allocator, theme: renderer.Theme, slot: Slot, state: renderer.ControlState) ![]const renderer.Color {
            var display_list = renderer.DisplayList.init(allocator);
            const surface = renderer.Surface{ .display_list = &display_list, .palette = &theme.colors, .metrics = &theme.metrics, .scheme = theme.scheme };
            const rect = renderer.Rect{ .x = 0, .y = 0, .width = 60, .height = 24 };
            const knob = renderer.Rect{ .x = 40, .y = 3, .width = 18, .height = 18 };
            const painter = theme.painter;
            const label: ?renderer.Color = switch (slot) {
                .button => try painter.button(surface, rect, .prominent, state),
                .field => blk: {
                    try painter.field(surface, rect, 4, state);
                    break :blk null;
                },
                .segmentedSelection => try painter.segmented_selection(surface, rect, state),
                .switchOn, .switchOff => blk: {
                    try painter.switch_track(surface, rect, slot == .switchOn, state);
                    try painter.switch_knob(surface, knob, slot == .switchOn, state);
                    break :blk null;
                },
                .slider => blk: {
                    try painter.slider(surface, .{ .x = 9, .y = 10, .width = 100, .height = 4 }, 0.5, knob, state);
                    break :blk null;
                },
            };
            var drawn: std.ArrayList(renderer.Color) = .empty;
            for (display_list.commands.items) |command| switch (command) {
                .fillRoundedRect => |fill| try drawn.append(allocator, fill.color),
                .strokeRoundedRect => |stroke| try drawn.append(allocator, stroke.color),
                .linearGradient => |gradient| try drawn.appendSlice(allocator, &.{ gradient.start_color, gradient.end_color }),
                .line => |line| try drawn.append(allocator, line.color),
                else => {},
            };
            if (label) |color| try drawn.append(allocator, color);
            return drawn.items;
        }

        /// Whether a color list holds a color.
        ///
        /// - `list`: the colors.
        /// - `wanted`: the color looked for.
        /// - Returns: whether any color in `list` is `wanted`.
        fn holds(list: []const renderer.Color, wanted: renderer.Color) bool {
            for (list) |color| if (color.approxEql(wanted, 0.001)) return true;
            return false;
        }

        /// Whether two color lists differ.
        ///
        /// - `first`: one list.
        /// - `second`: the other.
        /// - Returns: whether they differ in length or in any color.
        fn differ(first: []const renderer.Color, second: []const renderer.Color) bool {
            if (first.len != second.len) return true;
            for (first, second) |one, other| if (!one.approxEql(other, 0.0001)) return true;
            return false;
        }
    };
    for (painter_families) |family| {
        for ([_]renderer.Theme{ family, mod.AppearanceSettings.withHighContrast(family) }) |theme| {
            for (std.enums.values(Slot)) |slot| {
                const enabled = try Probe.colors(arena.allocator(), theme, slot, .{});
                const disabled = try Probe.colors(arena.allocator(), theme, slot, .{ .disabled = true });
                // Every family draws each of these differently once disabled ...
                try std.testing.expect(Probe.differ(enabled, disabled));
                // ... draws none of it in the full accent, and adds no ink (high
                // contrast's `label`) its enabled look lacks, as a grey taken from
                // `tertiary_label` would. A returned label may be `label`: the
                // view layer fades it.
                const chrome = if (slot == .button or slot == .segmentedSelection) disabled[0 .. disabled.len - 1] else disabled;
                for (chrome) |color| {
                    try std.testing.expect(!color.approxEql(theme.colors.accent, 0.001));
                    try std.testing.expect(!color.approxEql(theme.colors.selection, 0.001));
                    if (color.approxEql(theme.colors.label, 0.001)) try std.testing.expect(Probe.holds(enabled, color));
                }
            }
        }
    }
}

test "view: a disabled control's labels, glyphs and text fade in every family" {
    var environment = mod.TestEnvironment.init();
    environment.setup();
    defer environment.deinit();
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    var on = renderer.State(bool).init(std.testing.allocator, true);
    defer on.deinit();
    var count = renderer.State(i64).init(std.testing.allocator, 3);
    defer count.deinit();
    // No segment selected: every label is the view layer's, none the theme's chip's.
    var no_segment = renderer.State(i64).init(std.testing.allocator, -1);
    defer no_segment.deinit();
    var field = mod.TextFieldState.init(std.testing.allocator);
    defer field.deinit();
    try field.setText("Typed");
    const options = [_][]const u8{ "One", "Two" };
    const Glyphs = struct {
        const Self = @This();

        /// The colors of the glyphs a view paints, in drawing order.
        ///
        /// - `allocator`: where the display list and the colors grow.
        /// - `context`: the context painted in.
        /// - `view`: the view.
        /// - Returns: the colors; propagates allocation failure.
        fn colors(allocator: std.mem.Allocator, context: *mod.Context, view: mod.View) ![]const renderer.Color {
            var display_list = renderer.DisplayList.init(allocator);
            try mod.ViewRenderer.render(context, view, .{ .x = 0, .y = 0, .width = 320, .height = 40 }, &display_list);
            var drawn: std.ArrayList(renderer.Color) = .empty;
            for (display_list.commands.items) |command| switch (command) {
                .glyph => |glyph| try drawn.append(allocator, glyph.color),
                else => {},
            };
            return drawn.items;
        }

        /// How far a color stands out from a light ground: its opacity times its darkness.
        ///
        /// - `color`: the color.
        /// - Returns: 0 (invisible) to 1 (opaque black).
        fn contrast(color: renderer.Color) f32 {
            return color.a * (1 - color.luminance());
        }
    };
    for (painter_families) |theme| {
        // Contrast is measured against a light ground.
        if (theme.scheme == .dark) continue;
        var context = environment.context();
        context.theme = theme;
        const views = [_]mod.View{
            mod.Toggle("Wi-Fi", on.binding()),
            mod.Stepper("Quantity", count.binding(), 0, 10, 1),
            mod.Picker(no_segment.binding(), &options),
            mod.TextField("", &field),
        };
        for (views) |view| {
            environment.hits.clearRetainingCapacity();
            const enabled = try Glyphs.colors(arena.allocator(), &context, view);
            const disabled = try Glyphs.colors(arena.allocator(), &context, view.disabled(true));
            try std.testing.expect(enabled.len > 0);
            try std.testing.expectEqual(enabled.len, disabled.len);
            for (enabled, disabled) |enabled_color, disabled_color| {
                try std.testing.expect(Glyphs.contrast(disabled_color) < Glyphs.contrast(enabled_color));
            }
        }
    }
}

test "view: a focused field or editor drawn disabled gives the keyboard up" {
    var environment = mod.TestEnvironment.init();
    environment.setup();
    defer environment.deinit();
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    var field = mod.TextFieldState.init(std.testing.allocator);
    defer field.deinit();
    var scroll_state = mod.ScrollState{};
    const focus = mod.Focus.shared();
    defer focus.clear();
    var context = environment.context();
    const rect = renderer.Rect{ .x = 0, .y = 0, .width = 240, .height = 80 };
    for ([_]mod.View{ mod.TextField("Name", &field), mod.TextEditor(&field, &scroll_state, false) }) |view| {
        focus.set(&field);
        var display_list = renderer.DisplayList.init(arena.allocator());
        // Enabled, it keeps the keyboard ...
        try mod.ViewRenderer.render(&context, view, rect, &display_list);
        try std.testing.expectEqual(@as(?*mod.TextFieldState, &field), focus.focused());
        // ... disabled, it lets go, so typed text cannot reach it.
        try mod.ViewRenderer.render(&context, view.disabled(true), rect, &display_list);
        try std.testing.expectEqual(@as(?*mod.TextFieldState, null), focus.focused());
        try std.testing.expect(!field.focused);
    }
}

test "view: a text field types in the font set on it, as SwiftUI's does" {
    var environment = mod.TestEnvironment.init();
    environment.setup();
    defer environment.deinit();
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    var field = mod.TextFieldState.init(std.testing.allocator);
    defer field.deinit();
    try field.setText("Filter");
    var context = environment.context();
    const rect = renderer.Rect{ .x = 0, .y = 0, .width = 240, .height = 24 };
    const sizes = [_]struct { mod.View, f32 }{
        .{ mod.TextField("Name", &field), context.theme.typography.body.size },
        .{ mod.TextField("Name", &field).textFieldStyle(.plain).font(.caption), @as(mod.FontToken, .caption).style(context.theme).size },
    };
    for (sizes) |pair| {
        context.hit_regions.clearRetainingCapacity();
        var display_list = renderer.DisplayList.init(arena.allocator());
        try mod.ViewRenderer.render(&context, pair[0], rect, &display_list);
        var seen: ?f32 = null;
        for (context.hit_regions.items) |region| switch (region.action) {
            .textClick => |click| seen = click.pixel_size,
            else => {},
        };
        try std.testing.expectEqual(@as(?f32, pair[1]), seen);
    }
}

test "view: a text field in a larger font grows to hold its line, and one in the body font stays a control tall" {
    var environment = mod.TestEnvironment.init();
    environment.setup();
    defer environment.deinit();
    var field = mod.TextFieldState.init(std.testing.allocator);
    defer field.deinit();
    const context = environment.context();
    const control_height = context.theme.metrics.control_height;
    const body = renderer.LayoutEngine.shared().measure(try mod.ViewLowering.buildNode(&context, mod.TextField("Name", &field)), .unspecified);
    try std.testing.expectEqual(control_height, body.height);
    const title = renderer.LayoutEngine.shared().measure(try mod.ViewLowering.buildNode(&context, mod.TextField("Name", &field).font(.title)), .unspecified);
    const title_size = @as(mod.FontToken, .title).style(context.theme).size;
    const line_height = renderer.TextShaper.init(context.cache.face).lineHeight(title_size);
    try std.testing.expect(title.height > control_height);
    try std.testing.expectApproxEqAbs(line_height + 2 * mod.ControlMetrics.text_field_vertical_padding, title.height, 0.01);
}

test "view: GeometryReader builds its content for the size it is laid out at" {
    var environment = mod.TestEnvironment.init();
    environment.setup();
    defer environment.deinit();
    var context = environment.context();
    const Probe = struct {
        const Self = @This();
        seen: renderer.Size = .{},
        /// Notes the size offered and fills it, red on the left half, blue on the right.
        ///
        /// - `self`: the probe.
        /// - `size`: the size offered.
        /// - Returns: the content.
        fn body(self: *const Self, size: renderer.Size) mod.View {
            @constCast(self).seen = size;
            // Red on the left half, blue on the right: the halves follow the size.
            return mod.HStack(.{
                mod.Rectangle(renderer.Color.red).frame(size.width / 2, size.height),
                mod.Rectangle(renderer.Color.blue).frame(size.width / 2, size.height),
            }).spacing(0);
        }
    };
    var probe: Probe = .{};
    const view = mod.GeometryReader(Probe, &probe, Probe.body);
    var framebuffer = try environment.renderToFramebuffer(&context, view, .{ .x = 0, .y = 0, .width = 100, .height = 40 }, 100, 40);
    defer framebuffer.deinit();
    try std.testing.expectEqual(@as(f32, 100), probe.seen.width);
    try std.testing.expectEqual(@as(f32, 40), probe.seen.height);
    try std.testing.expect(framebuffer.at(30, 20).r > framebuffer.at(30, 20).b);
    try std.testing.expect(framebuffer.at(70, 20).b > framebuffer.at(70, 20).r);
}

test "view: clipped keeps content inside the frame" {
    var environment = mod.TestEnvironment.init();
    environment.setup();
    defer environment.deinit();
    var context = environment.context();
    // A 90-wide red row laid out in a 40-wide clipped frame runs past its
    // trailing edge (x 0..90), and paints only the frame.
    const view = mod.HStack(.{
        mod.HStack(.{ mod.Rectangle(renderer.Color.red).frame(30, 20), mod.Rectangle(renderer.Color.red).frame(60, 20) }).spacing(0).frame(40, 20).clipped(),
        mod.Spacer(),
    }).spacing(0).frameMaxWidth().frameAlign(.leading);
    var framebuffer = try environment.renderToFramebuffer(&context, view, .{ .x = 0, .y = 0, .width = 100, .height = 20 }, 100, 20);
    defer framebuffer.deinit();
    try std.testing.expect(framebuffer.at(20, 10).r > 0.9 and framebuffer.at(20, 10).g < 0.2);
    try std.testing.expect(framebuffer.at(55, 10).g > 0.9);
}

test "view: clipped content takes no taps outside the frame" {
    var environment = mod.TestEnvironment.init();
    environment.setup();
    defer environment.deinit();
    var context = environment.context();
    const Probe = struct {
        const Self = @This();
        var taps: u32 = 0;
        /// Counts a tap.
        fn tapped(_: ?*anyopaque) void {
            taps += 1;
        }
    };
    // A 90-wide row laid out in a 40-wide frame overflows its trailing edge:
    // its tappable second box spans x 30..90, but only x 30..40 is visible,
    // so only that part takes taps.
    const view = mod.HStack(.{
        mod.HStack(.{
            mod.Rectangle(renderer.Color.red).frame(30, 20),
            mod.Rectangle(renderer.Color.red).frame(60, 20).onTapGesture(.{ .function = Probe.tapped }),
        }).spacing(0).frame(40, 20).clipped(),
        mod.Spacer(),
    }).spacing(0).frameMaxWidth().frameAlign(.leading);
    var display_list = renderer.DisplayList.init(std.testing.allocator);
    defer display_list.deinit();
    try mod.ViewRenderer.render(&context, view, .{ .x = 0, .y = 0, .width = 100, .height = 20 }, &display_list);
    try std.testing.expect(!mod.PointerInput.shared().tap(environment.hits.items, .{ .x = 55, .y = 10 }));
    try std.testing.expect(mod.PointerInput.shared().tap(environment.hits.items, .{ .x = 35, .y = 10 }));
    try std.testing.expectEqual(@as(u32, 1), Probe.taps);
}

test "view: a row scrolled up under a header leaves the header its taps" {
    var environment = mod.TestEnvironment.init();
    environment.setup();
    defer environment.deinit();
    var context = environment.context();
    const Probe = struct {
        const Self = @This();
        var header: u32 = 0;
        var rows: u32 = 0;
        /// Counts a tap on the header.
        fn headerTap(_: ?*anyopaque) void {
            header += 1;
        }
        /// Counts a tap on a row.
        fn rowTap(_: ?*anyopaque) void {
            rows += 1;
        }
    };
    var scroll: mod.ScrollState = .{ .offset = 30 };
    const row = mod.Rectangle(renderer.Color.blue).frame(200, 40).onTapGesture(.{ .function = Probe.rowTap });
    // Scrolled by 30, the first row's frame (y 0..40) reaches up over the
    // header (y 0..30), though the viewport (y 30..130) hides that part.
    const view = mod.VStack(.{
        mod.Rectangle(renderer.Color.red).frame(200, 30).onTapGesture(.{ .function = Probe.headerTap }),
        mod.ScrollViewState(&scroll, mod.VStack(.{ row, row, row, row, row }).spacing(0)).frameHeight(100),
        mod.Spacer(),
    }).spacing(0).frameMaxWidth().frameMaxHeight();
    var display_list = renderer.DisplayList.init(std.testing.allocator);
    defer display_list.deinit();
    try mod.ViewRenderer.render(&context, view, .{ .x = 0, .y = 0, .width = 200, .height = 200 }, &display_list);
    try std.testing.expect(mod.PointerInput.shared().tap(environment.hits.items, .{ .x = 100, .y = 15 }));
    try std.testing.expectEqual(@as(u32, 1), Probe.header);
    try std.testing.expectEqual(@as(u32, 0), Probe.rows);
    // Inside the viewport the row still takes it.
    try std.testing.expect(mod.PointerInput.shared().tap(environment.hits.items, .{ .x = 100, .y = 35 }));
    try std.testing.expectEqual(@as(u32, 1), Probe.rows);
}

test "view: a passthrough row scrolled under a header leaves no hole there" {
    var environment = mod.TestEnvironment.init();
    environment.setup();
    defer environment.deinit();
    var context = environment.context();
    var overlays: std.ArrayList(mod.OverlayRequest) = .empty;
    context.overlays = &overlays;
    var presented = renderer.State(bool).init(std.testing.allocator, true);
    defer presented.deinit();

    var scroll: mod.ScrollState = .{ .offset = 30 };
    const row = mod.Rectangle(renderer.Color.blue).frame(200, 40);
    // Scrolled by 30, the passthrough row's frame (y 0..40) reaches up over
    // the header (y 0..30), though the viewport (y 30..130) hides that part.
    const view = mod.VStack(.{
        mod.Rectangle(renderer.Color.red).frame(200, 30),
        mod.ScrollViewState(&scroll, mod.VStack(.{ row.popoverPassthrough(), row, row, row, row }).spacing(0)).frameHeight(100),
        mod.Rectangle(renderer.Color.green).frame(60, 30).popover(presented.binding(), mod.Rectangle(renderer.Color.white).frame(40, 40)),
        mod.Spacer(),
    }).spacing(0).frameMaxWidth().frameMaxHeight();
    var display_list = renderer.DisplayList.init(std.testing.allocator);
    defer display_list.deinit();
    try mod.ViewRenderer.render(&context, view, .{ .x = 0, .y = 0, .width = 200, .height = 200 }, &display_list);
    // The header is no hole: a tap there dismisses the popover.
    try std.testing.expect(mod.PointerInput.shared().tap(environment.hits.items, .{ .x = 100, .y = 15 }));
    try std.testing.expect(!presented.get());
}

test "a soft-wrap editor ending in a newline has a row for its empty last line" {
    var environment = mod.TestEnvironment.init();
    environment.setup();
    defer environment.deinit();
    var context = environment.context();
    var field = mod.TextFieldState.init(std.testing.allocator);
    defer field.deinit();
    try field.setText("abc\n");
    mod.Focus.shared().set(&field);
    defer mod.Focus.shared().clear();
    var scroll: mod.ScrollState = .{};
    var display_list = renderer.DisplayList.init(std.testing.allocator);
    defer display_list.deinit();
    try mod.ViewRenderer.render(&context, mod.TextEditor(&field, &scroll, false).softWrap(), .{ .x = 0, .y = 0, .width = 300, .height = 200 }, &display_list);

    // Two rows tall, and a click on the second line puts the caret after the newline.
    var clicked: ?usize = null;
    for (environment.hits.items) |hit| switch (hit.action) {
        .textClick => |click| {
            try std.testing.expectEqual(@as(usize, 2), click.rows.len);
            try std.testing.expectEqual(2 * click.line_height, scroll.content_height);
            clicked = click.caretIndexAt(.{ .x = click.origin.x + 2, .y = click.origin.y + click.line_height * 1.5 });
        },
        else => {},
    };
    try std.testing.expectEqual(@as(?usize, 4), clicked);
}

test "video player: in a window it erases its frame and registers it, the visible part cut by its viewport" {
    var environment = mod.TestEnvironment.init();
    environment.setup();
    defer environment.deinit();
    var context = environment.context();
    var regions: std.ArrayList(mod.VideoRegion) = .empty;
    context.video_regions = &regions;
    var player = mod.Player.init(std.testing.allocator);
    defer player.deinit();
    var display_list = renderer.DisplayList.init(std.testing.allocator);
    defer display_list.deinit();

    const tree = mod.VStack(.{ mod.VideoPlayer(&player).cornerRadius(8), mod.Text("Below") }).clipped();
    try mod.ViewRenderer.render(&context, tree, .{ .x = 0, .y = 0, .width = 320, .height = 200 }, &display_list);

    try std.testing.expectEqual(@as(usize, 1), regions.items.len);
    const region = regions.items[0];
    try std.testing.expect(region.player == &player);
    try std.testing.expectEqual(@as(f32, 8), region.corner_radius);
    try std.testing.expectApproxEqAbs(@as(f32, 320), region.rect.width, 0.5);
    try std.testing.expect(region.visible.width > 0 and region.visible.height <= region.rect.height);
    var erased = false;
    for (display_list.commands.items) |command| switch (command) {
        .eraseRect => |erase| erased = erase.rect.width == region.rect.width and erase.radius == 8,
        else => {},
    };
    try std.testing.expect(erased);
}

test "video player: headless it is a black frame and registers nothing" {
    var environment = mod.TestEnvironment.init();
    environment.setup();
    defer environment.deinit();
    var context = environment.context();
    var player = mod.Player.init(std.testing.allocator);
    defer player.deinit();
    var framebuffer = try environment.renderToFramebuffer(&context, mod.VideoPlayer(&player), .{ .x = 0, .y = 0, .width = 64, .height = 36 }, 64, 36);
    defer framebuffer.deinit();
    try std.testing.expect(framebuffer.at(2, 2).approxEql(renderer.Color.black, 0.02));
    try std.testing.expectEqual(@as(f32, 1), framebuffer.at(2, 2).a);
}

/// A player backend that hands its frames to ziggui, for the test below.
const FramedBackend = struct {
    const Self = @This();

    /// The handle `create` hands out.
    var handle_storage: u8 = 0;
    /// A 4x2 picture: red, then green, columns.
    const pixels = [_]u8{
        255, 0, 0, 255, 255, 0, 0, 255, 0, 255, 0, 255, 0, 255, 0, 255,
        255, 0, 0, 255, 255, 0, 0, 255, 0, 255, 0, 255, 0, 255, 0, 255,
    };

    /// The backend over these functions.
    const backend: mod.PlayerBackend = .{
        .create = Self.create,
        .destroy = Self.ignore,
        .load = Self.load,
        .set_rate = Self.setRate,
        .seek = Self.seek,
        .set_volume = Self.setRate,
        .set_muted = Self.setMuted,
        .observe = Self.observe,
        .tracks = Self.tracks,
        .select_track = Self.selectTrack,
        .frame = Self.frame,
    };

    /// Makes a player.
    ///
    /// - Returns: the one handle.
    fn create() ?*anyopaque {
        return &handle_storage;
    }

    /// Does nothing.
    ///
    /// - `handle`: the player.
    fn ignore(handle: *anyopaque) void {
        _ = handle;
    }

    /// Does nothing.
    ///
    /// - `handle`: the player.
    /// - `url`: the item.
    fn load(handle: *anyopaque, url: ?[:0]const u8) void {
        _ = handle;
        _ = url;
    }

    /// Does nothing.
    ///
    /// - `handle`: the player.
    /// - `value`: the rate or volume.
    fn setRate(handle: *anyopaque, value: f32) void {
        _ = handle;
        _ = value;
    }

    /// Does nothing.
    ///
    /// - `handle`: the player.
    /// - `seconds`: where to.
    fn seek(handle: *anyopaque, seconds: f64) void {
        _ = handle;
        _ = seconds;
    }

    /// Does nothing.
    ///
    /// - `handle`: the player.
    /// - `muted`: the mute.
    fn setMuted(handle: *anyopaque, muted: bool) void {
        _ = handle;
        _ = muted;
    }

    /// Reports a ready, paused item.
    ///
    /// - `handle`: the player.
    /// - Returns: the sample.
    fn observe(handle: *anyopaque) mod.PlayerObservation {
        _ = handle;
        return .{ .status = .readyToPlay, .has_item = true };
    }

    /// Lists no tracks.
    ///
    /// - `handle`: the player.
    /// - `allocator`: unused.
    /// - `kind`: unused.
    /// - Returns: none.
    fn tracks(handle: *anyopaque, allocator: std.mem.Allocator, kind: mod.PlayerTrackKind) std.mem.Allocator.Error![]mod.PlayerTrack {
        _ = handle;
        _ = allocator;
        _ = kind;
        return &.{};
    }

    /// Does nothing.
    ///
    /// - `handle`: the player.
    /// - `kind`: unused.
    /// - `index`: unused.
    fn selectTrack(handle: *anyopaque, kind: mod.PlayerTrackKind, index: ?usize) void {
        _ = handle;
        _ = kind;
        _ = index;
    }

    /// The picture.
    ///
    /// - `handle`: the player.
    /// - Returns: the 4x2 picture, its first generation.
    fn frame(handle: *anyopaque) ?mod.PlayerFrame {
        _ = handle;
        return .{ .image = .{ .width = 4, .height = 2, .pixels = &pixels }, .generation = 1 };
    }
};

test "video player: where the platform hands its frames over, it draws the latest, aspect-fit" {
    var environment = mod.TestEnvironment.init();
    environment.setup();
    defer environment.deinit();
    var context = environment.context();
    mod.Player.setBackend(&FramedBackend.backend);
    defer mod.Player.setBackend(null);
    var player = mod.Player.init(std.testing.allocator);
    defer player.deinit();
    var display_list = renderer.DisplayList.init(std.testing.allocator);
    defer display_list.deinit();

    try mod.ViewRenderer.render(&context, mod.VideoPlayer(&player), .{ .x = 0, .y = 0, .width = 200, .height = 200 }, &display_list);

    var frames: usize = 0;
    var glyphs: usize = 0;
    for (display_list.commands.items) |command| switch (command) {
        .videoFrame => |picture| {
            frames += 1;
            try std.testing.expectEqual(@as(u32, 4), picture.image.width);
            try std.testing.expectEqual(@intFromPtr(&player), picture.key);
            try std.testing.expectEqual(@as(u64, 1), picture.generation);
            // A 2:1 picture fit into a square: full width, half height, centered.
            try std.testing.expectApproxEqAbs(@as(f32, 200), picture.rect.width, 0.5);
            try std.testing.expectApproxEqAbs(@as(f32, 100), picture.rect.height, 0.5);
            try std.testing.expectApproxEqAbs(@as(f32, 50), picture.rect.y, 0.5);
        },
        .glyph => glyphs += 1,
        else => {},
    };
    try std.testing.expectEqual(@as(usize, 1), frames);
    // No placeholder glyph over a picture.
    try std.testing.expectEqual(@as(usize, 0), glyphs);
}

test "video player: a scrolled-away player registers an empty visible part" {
    var environment = mod.TestEnvironment.init();
    environment.setup();
    defer environment.deinit();
    var context = environment.context();
    var regions: std.ArrayList(mod.VideoRegion) = .empty;
    context.video_regions = &regions;
    context.visible = .{ .x = 0, .y = 500, .width = 320, .height = 100 };
    var player = mod.Player.init(std.testing.allocator);
    defer player.deinit();
    var display_list = renderer.DisplayList.init(std.testing.allocator);
    defer display_list.deinit();
    // A frame wholly outside the viewport skips painting altogether.
    try mod.ViewRenderer.render(&context, mod.VideoPlayer(&player), .{ .x = 0, .y = 0, .width = 320, .height = 180 }, &display_list);
    try std.testing.expectEqual(@as(usize, 0), regions.items.len);
    // One straddling its edge registers only the part inside.
    try mod.ViewRenderer.render(&context, mod.VideoPlayer(&player), .{ .x = 0, .y = 450, .width = 320, .height = 180 }, &display_list);
    try std.testing.expectEqual(@as(usize, 1), regions.items.len);
    try std.testing.expectApproxEqAbs(@as(f32, 500), regions.items[0].visible.y, 0.5);
    try std.testing.expectApproxEqAbs(@as(f32, 100), regions.items[0].visible.height, 0.5);
}

test "native view: in a window it registers its frame and paints nothing" {
    var environment = mod.TestEnvironment.init();
    environment.setup();
    defer environment.deinit();
    var context = environment.context();
    var regions: std.ArrayList(mod.NativeRegion) = .empty;
    context.native_regions = &regions;
    var marker: u8 = 0;
    var display_list = renderer.DisplayList.init(std.testing.allocator);
    defer display_list.deinit();

    const tree = mod.VStack(.{ mod.NativeView(&marker).cornerRadius(6), mod.Text("Below") }).clipped();
    try mod.ViewRenderer.render(&context, tree, .{ .x = 0, .y = 0, .width = 320, .height = 200 }, &display_list);

    try std.testing.expectEqual(@as(usize, 1), regions.items.len);
    const region = regions.items[0];
    try std.testing.expect(region.handle == @as(*anyopaque, &marker));
    try std.testing.expectEqual(@as(f32, 6), region.corner_radius);
    try std.testing.expectApproxEqAbs(@as(f32, 320), region.rect.width, 0.5);
    try std.testing.expect(region.visible.width > 0 and region.visible.height <= region.rect.height);
    for (display_list.commands.items) |command| switch (command) {
        .fillRoundedRect => |fill| try std.testing.expect(fill.rect.width != region.rect.width or fill.rect.height != region.rect.height),
        else => {},
    };
}

test "native view: headless, or with no handle, it is a placeholder and registers nothing" {
    var environment = mod.TestEnvironment.init();
    environment.setup();
    defer environment.deinit();
    var context = environment.context();
    var marker: u8 = 0;
    var framebuffer = try environment.renderToFramebuffer(&context, mod.NativeView(&marker), .{ .x = 0, .y = 0, .width = 64, .height = 40 }, 64, 40);
    defer framebuffer.deinit();
    try std.testing.expect(framebuffer.at(4, 4).approxEql(context.theme.colors.control_background, 0.02));

    var regions: std.ArrayList(mod.NativeRegion) = .empty;
    context.native_regions = &regions;
    var display_list = renderer.DisplayList.init(std.testing.allocator);
    defer display_list.deinit();
    try mod.ViewRenderer.render(&context, mod.NativeView(null), .{ .x = 0, .y = 0, .width = 64, .height = 40 }, &display_list);
    try std.testing.expectEqual(@as(usize, 0), regions.items.len);
}

test "native view: a scrolled-away view registers nothing, one straddling the edge only its visible part" {
    var environment = mod.TestEnvironment.init();
    environment.setup();
    defer environment.deinit();
    var context = environment.context();
    var regions: std.ArrayList(mod.NativeRegion) = .empty;
    context.native_regions = &regions;
    context.visible = .{ .x = 0, .y = 500, .width = 320, .height = 100 };
    var marker: u8 = 0;
    var display_list = renderer.DisplayList.init(std.testing.allocator);
    defer display_list.deinit();
    try mod.ViewRenderer.render(&context, mod.NativeView(&marker), .{ .x = 0, .y = 0, .width = 320, .height = 180 }, &display_list);
    try std.testing.expectEqual(@as(usize, 0), regions.items.len);
    try mod.ViewRenderer.render(&context, mod.NativeView(&marker), .{ .x = 0, .y = 450, .width = 320, .height = 180 }, &display_list);
    try std.testing.expectEqual(@as(usize, 1), regions.items.len);
    try std.testing.expectApproxEqAbs(@as(f32, 500), regions.items[0].visible.y, 0.5);
    try std.testing.expectApproxEqAbs(@as(f32, 100), regions.items[0].visible.height, 0.5);
}

/// A body for the mono editor test: one editor, its face chosen by `mono`.
const EditorProbe = struct {
    const Self = @This();

    /// The editor's text.
    field: mod.TextFieldState,

    /// The editor's scroll.
    scroll: mod.ScrollState = .{},

    /// Whether the editor draws in the fixed-width face.
    mono: bool,

    /// The editor, with no gutter, filling the frame.
    ///
    /// - `self`: the probe.
    /// - Returns: the tree.
    fn body(self: *Self) mod.View {
        const editor = mod.TextEditor(&self.field, &self.scroll, false);
        return if (self.mono) editor.monospaced() else editor;
    }

    /// The rightmost column of the frame's top 30 rows that differs from the
    /// editor's ground (sampled at its top left, inside the border): where the
    /// text ends.
    ///
    /// - `rgba`: the frame, `width` pixels wide.
    /// - `width`: the frame's width.
    /// - Returns: the column.
    fn inkRight(rgba: []const u8, width: usize) usize {
        const ground = rgba[(4 * width + 4) * 4 ..][0..3];
        var right: usize = 0;
        for (4..30) |row| {
            for (4..width - 4) |column| {
                const pixel = rgba[(row * width + column) * 4 ..][0..3];
                if (@abs(@as(i32, pixel[0]) - ground[0]) > 60) right = @max(right, column);
            }
        }
        return right;
    }
};

test "view: a TextEditor's .monospaced() draws it in the fixed-width face" {
    const allocator = std.testing.allocator;
    const previous = mod.BuildScope.shared().viewport();
    defer mod.BuildScope.shared().setViewport(previous.width, previous.height);
    var rights: [2]usize = undefined;
    for ([_]bool{ false, true }, &rights) |mono, *right| {
        var probe: EditorProbe = .{ .field = mod.TextFieldState.init(allocator), .mono = mono };
        defer probe.field.deinit();
        try probe.field.setText("iiiiiiiiii");
        const rgba = try mod.Screenshot.render(allocator, &probe, EditorProbe.body, .{ .width = 400, .height = 40, .theme = renderer.MacosTheme.light });
        defer allocator.free(rgba);
        right.* = EditorProbe.inkRight(rgba, 400);
    }
    // Ten narrow i's in the proportional face; ten full cells in the mono one.
    try std.testing.expect(rights[0] > 8);
    try std.testing.expect(rights[1] > rights[0] + 30);
}

/// Draws a menu-style picker alone, for the tests.
const PickerProbe = struct {
    const Self = @This();

    /// The options the tests' picker offers.
    const options = [_][]const u8{ "Plain Text", "Rich Text", "Markdown" };

    /// Draws the picker 80 points in from the window's top leading corner
    /// (room for its menu above it), in `theme`.
    ///
    /// - `window`: the window.
    /// - `theme`: the theme.
    /// - `selection`: the picker's selection.
    /// - Returns: nothing; propagates a failed draw.
    fn draw(window: *mod.TestWindow, theme: renderer.Theme, selection: *renderer.State(i64)) !void {
        window.begin(theme);
        const view = mod.VStack(.{ mod.HStack(.{ mod.Picker(selection.binding(), &options).pickerStyle(.menu), mod.Spacer() }), mod.Spacer() }).padding(80);
        window.end();
        var frame = try window.render(view, 400, 300);
        frame.deinit();
    }

    /// Draws the picker as `draw` does, borderless (a find bar's menus) or
    /// not, and returns its tap region.
    ///
    /// - `window`: the window.
    /// - `theme`: the theme.
    /// - `selection`: the picker's selection.
    /// - `borderless`: whether it draws `.buttonStyle(.borderless)`.
    /// - Returns: the picker's frame; propagates a failed draw.
    fn frameOf(window: *mod.TestWindow, theme: renderer.Theme, selection: *renderer.State(i64), borderless: bool) !renderer.Rect {
        window.begin(theme);
        const picker = mod.Picker(selection.binding(), &options).pickerStyle(.menu).buttonStyle(if (borderless) .borderless else .automatic);
        const view = mod.VStack(.{ mod.HStack(.{ picker, mod.Spacer() }), mod.Spacer() }).padding(80);
        window.end();
        var frame = try window.render(view, 400, 300);
        frame.deinit();
        try std.testing.expectEqual(@as(usize, 1), window.hits.items.len);
        return window.hits.items[0].rect;
    }
};

test "a borderless menu picker is as wide as its chosen title and mark, from its leading edge, in either macOS look" {
    const window = try mod.TestWindow.create(std.testing.allocator);
    defer window.destroy();
    var selection = renderer.State(i64).init(std.testing.allocator, 1);
    defer selection.deinit();
    defer mod.PickerMenu.shared().close();

    for ([_]renderer.Theme{ renderer.MacosTheme.light, renderer.MacosTheme.flat_dark }) |theme| {
        selection.set(1);
        const framed = try PickerProbe.frameOf(window, theme, &selection, false);
        const short = try PickerProbe.frameOf(window, theme, &selection, true);
        // Narrower than one sized to its widest option, and where its row starts.
        try std.testing.expect(short.width < framed.width);
        try std.testing.expectApproxEqAbs(@as(f32, 80), short.x, 0.5);
        // "Plain Text" is wider than "Rich Text": the picker follows the choice.
        selection.set(0);
        const long = try PickerProbe.frameOf(window, theme, &selection, true);
        try std.testing.expect(long.width > short.width);
    }
}

test "a menu picker's tap opens its menu over it, and a row's tap chooses and closes" {
    const window = try mod.TestWindow.create(std.testing.allocator);
    defer window.destroy();
    var selection = renderer.State(i64).init(std.testing.allocator, 1);
    defer selection.deinit();
    defer mod.PickerMenu.shared().close();

    try PickerProbe.draw(window, renderer.MacosTheme.light, &selection);
    try std.testing.expectEqual(@as(usize, 0), window.overlays.items.len);
    try std.testing.expect(window.tap(.{ .x = 90, .y = 94 }));
    try std.testing.expect(mod.PickerMenu.shared().isOpenFor(selection.binding()));

    // Open: presented over the picker, the chosen (second) row over its title.
    try PickerProbe.draw(window, renderer.MacosTheme.light, &selection);
    try std.testing.expectEqual(@as(usize, 1), window.overlays.items.len);
    const request = window.overlays.items[0];
    try std.testing.expect(request.content_anchor != null and request.content_anchor.?.y > 0);
    // The second row's middle lies on the picker's: one row below it is the
    // third. Its offset is the inset, a row and a half, less half the picker.
    const row_height = (request.content_anchor.?.y + request.anchor.height / 2 - mod.ControlMetrics.popup_menu_inset) / 1.5;
    try std.testing.expect(window.tap(.{ .x = request.anchor.x + 20, .y = request.anchor.midY() + row_height }));
    try std.testing.expectEqual(@as(i64, 2), selection.get());
    try std.testing.expect(!mod.PickerMenu.shared().isOpen());
}

test "a flat macOS menu picker is bare: its tap region as tall as its disc's row, and it still opens" {
    const window = try mod.TestWindow.create(std.testing.allocator);
    defer window.destroy();
    var selection = renderer.State(i64).init(std.testing.allocator, 1);
    defer selection.deinit();
    defer mod.PickerMenu.shared().close();

    try PickerProbe.draw(window, renderer.MacosTheme.flat_dark, &selection);
    try std.testing.expectEqual(@as(usize, 1), window.hits.items.len);
    const rect = window.hits.items[0].rect;
    try std.testing.expectEqual(mod.ControlMetrics.popup_bare_height, rect.height);
    try std.testing.expect(window.tap(.{ .x = rect.midX(), .y = rect.midY() }));
    try std.testing.expect(mod.PickerMenu.shared().isOpenFor(selection.binding()));
}

test "a menu picker opens below on Windows, and the keys move the highlight and choose" {
    const window = try mod.TestWindow.create(std.testing.allocator);
    defer window.destroy();
    var selection = renderer.State(i64).init(std.testing.allocator, 0);
    defer selection.deinit();
    defer mod.PickerMenu.shared().close();

    try PickerProbe.draw(window, renderer.Windows10Theme.light, &selection);
    try std.testing.expect(window.tap(.{ .x = 90, .y = 94 }));
    try PickerProbe.draw(window, renderer.Windows10Theme.light, &selection);
    try std.testing.expectEqual(@as(usize, 1), window.overlays.items.len);
    try std.testing.expect(window.overlays.items[0].content_anchor == null);

    mod.PickerMenu.shared().moveHighlight(1);
    mod.PickerMenu.shared().moveHighlight(1);
    mod.PickerMenu.shared().moveHighlight(1);
    mod.PickerMenu.shared().chooseHighlighted();
    try std.testing.expectEqual(@as(i64, 2), selection.get());
    try std.testing.expect(!mod.PickerMenu.shared().isOpen());

    // Return with no key moved keeps the choice; a tap beside the menu closes it.
    mod.PickerMenu.shared().open(selection.binding());
    mod.PickerMenu.shared().chooseHighlighted();
    try std.testing.expectEqual(@as(i64, 2), selection.get());
    mod.PickerMenu.shared().open(selection.binding());
    try PickerProbe.draw(window, renderer.Windows10Theme.light, &selection);
    try std.testing.expect(window.tap(.{ .x = 390, .y = 290 }));
    try std.testing.expect(!mod.PickerMenu.shared().isOpen());
}

/// Draws two menu-style pickers bound to one value, one above the other, for
/// the tests.
const TwinPickers = struct {
    const Self = @This();

    /// The options both pickers offer.
    const options = [_][]const u8{ "One", "Two", "Three" };

    /// Draws both pickers 80 points in from the window's top leading corner.
    ///
    /// - `window`: the window.
    /// - `selection`: the value both are bound to.
    /// - Returns: nothing; propagates a failed draw.
    fn draw(window: *mod.TestWindow, selection: *renderer.State(i64)) !void {
        window.begin(renderer.MacosTheme.light);
        const view = mod.VStack(.{
            mod.HStack(.{ mod.Picker(selection.binding(), &options).pickerStyle(.menu), mod.Spacer() }),
            mod.HStack(.{ mod.Picker(selection.binding(), &options).pickerStyle(.menu), mod.Spacer() }),
            mod.Spacer(),
        }).spacing(60).padding(80);
        window.end();
        var frame = try window.render(view, 400, 400);
        frame.deinit();
    }
};

test "two menu pickers bound to one value open their own menus, never both" {
    const window = try mod.TestWindow.create(std.testing.allocator);
    defer window.destroy();
    var selection = renderer.State(i64).init(std.testing.allocator, 0);
    defer selection.deinit();
    defer mod.PickerMenu.shared().close();

    // Opened in code: the first picker's menu, once.
    mod.PickerMenu.shared().open(selection.binding());
    try TwinPickers.draw(window, &selection);
    try std.testing.expectEqual(@as(usize, 1), window.overlays.items.len);
    const first = window.overlays.items[0].anchor;
    mod.PickerMenu.shared().close();

    // A tap on the second opens the second's, once.
    try TwinPickers.draw(window, &selection);
    try std.testing.expect(window.tap(.{ .x = first.x + 10, .y = first.midY() + first.height + 60 }));
    try TwinPickers.draw(window, &selection);
    try std.testing.expectEqual(@as(usize, 1), window.overlays.items.len);
    try std.testing.expect(window.overlays.items[0].anchor.y > first.maxY());
}

test "a menu picker whose selection names no option lays its first row over it" {
    const window = try mod.TestWindow.create(std.testing.allocator);
    defer window.destroy();
    var none = renderer.State(i64).init(std.testing.allocator, -1);
    defer none.deinit();
    var second = renderer.State(i64).init(std.testing.allocator, 1);
    defer second.deinit();
    defer mod.PickerMenu.shared().close();

    mod.PickerMenu.shared().open(none.binding());
    try PickerProbe.draw(window, renderer.MacosTheme.light, &none);
    const unchosen = window.overlays.items[0].content_anchor.?.y;
    mod.PickerMenu.shared().open(second.binding());
    try PickerProbe.draw(window, renderer.MacosTheme.light, &second);
    // The second row lies a row lower than the first.
    try std.testing.expect(window.overlays.items[0].content_anchor.?.y > unchosen);
    try std.testing.expectEqual(@as(i64, -1), none.get());
}

test "a menu picker with nothing chosen shows its prompt, and nothing without one" {
    const window = try mod.TestWindow.create(std.testing.allocator);
    defer window.destroy();
    var none = renderer.State(i64).init(std.testing.allocator, -1);
    defer none.deinit();
    defer mod.PickerMenu.shared().close();

    const options = [_][]const u8{ "d6", "d12" };
    var frames: [3]renderer.Framebuffer = undefined;
    for (&frames, [_]?[]const u8{ null, "Choose a model", "Choose a model" }, 0..) |*frame, prompt, index| {
        if (index == 2) none.set(0);
        window.begin(renderer.MacosTheme.light);
        const picker = mod.Picker(none.binding(), &options).pickerStyle(.menu).frameWidth(160);
        const view = mod.VStack(.{ mod.HStack(.{ if (prompt) |text| picker.prompt(text) else picker, mod.Spacer() }), mod.Spacer() }).padding(40);
        window.end();
        frame.* = try window.render(view, 300, 120);
    }
    defer for (&frames) |*frame| frame.deinit();
    // The prompt draws where an empty picker draws nothing.
    try std.testing.expect(!std.mem.eql(u8, std.mem.sliceAsBytes(frames[0].pixels), std.mem.sliceAsBytes(frames[1].pixels)));
    // Once an option is chosen, its title replaces the prompt.
    try std.testing.expect(!std.mem.eql(u8, std.mem.sliceAsBytes(frames[1].pixels), std.mem.sliceAsBytes(frames[2].pixels)));
}

test "the text of a key the picker menu took is dropped, once" {
    const menu = mod.PickerMenu.shared();
    menu.noteKey(true);
    try std.testing.expect(menu.takesText());
    try std.testing.expect(!menu.takesText());
    menu.noteKey(false);
    try std.testing.expect(!menu.takesText());
}

test "a letter moves a picker menu's highlight to the next option starting with it, around" {
    const window = try mod.TestWindow.create(std.testing.allocator);
    defer window.destroy();
    var selection = renderer.State(i64).init(std.testing.allocator, 0);
    defer selection.deinit();
    defer mod.PickerMenu.shared().close();

    mod.PickerMenu.shared().open(selection.binding());
    try TwinPickers.draw(window, &selection);
    // "One", "Two", "Three": T steps through Two and Three, then back.
    mod.PickerMenu.shared().typeSelect('T');
    mod.PickerMenu.shared().typeSelect('t');
    mod.PickerMenu.shared().typeSelect('t');
    mod.PickerMenu.shared().chooseHighlighted();
    try std.testing.expectEqual(@as(i64, 1), selection.get());
    // A letter no option starts with moves nothing.
    mod.PickerMenu.shared().open(selection.binding());
    try TwinPickers.draw(window, &selection);
    mod.PickerMenu.shared().typeSelect('x');
    mod.PickerMenu.shared().chooseHighlighted();
    try std.testing.expectEqual(@as(i64, 1), selection.get());
}

test "a picker menu closes once the window under the pointer draws without its picker" {
    const window = try mod.TestWindow.create(std.testing.allocator);
    defer window.destroy();
    var selection = renderer.State(i64).init(std.testing.allocator, 0);
    defer selection.deinit();
    defer mod.PickerMenu.shared().close();

    mod.PickerMenu.shared().open(selection.binding());
    window.hover_point = .{ .x = 10, .y = 10 };
    try TwinPickers.draw(window, &selection);
    try std.testing.expect(mod.PickerMenu.shared().isOpen());

    // A window the pointer is not over (a popover window) closes nothing.
    window.begin(renderer.MacosTheme.light);
    window.hover_point = null;
    var view = mod.Text("elsewhere");
    window.end();
    var frame = try window.render(view, 200, 100);
    frame.deinit();
    try std.testing.expect(mod.PickerMenu.shared().isOpen());

    // The window the pointer is over, its picker gone: closed.
    window.begin(renderer.MacosTheme.light);
    window.hover_point = .{ .x = 10, .y = 10 };
    view = mod.Text("elsewhere");
    window.end();
    frame = try window.render(view, 200, 100);
    frame.deinit();
    try std.testing.expect(!mod.PickerMenu.shared().isOpen());
}

test "a form label is centered beside a pop-up's row, and keeps to the top beside a line of text" {
    var environment = mod.TestEnvironment.init();
    environment.setup();
    defer environment.deinit();
    const context = environment.context();
    var selection = renderer.State(i64).init(std.testing.allocator, 0);
    defer selection.deinit();
    const options = [_][]const u8{ "One", "Two" };

    const beside_picker = try mod.ViewLowering.buildNode(&context, mod.LabeledContent("Format:", mod.Picker(selection.binding(), &options).pickerStyle(.menu)));
    const level = beside_picker.frame.child.stack.children[0].frame;
    try std.testing.expect(level.height != null);
    try std.testing.expectEqual(renderer.Alignment.trailing, level.alignment);

    const beside_text = try mod.ViewLowering.buildNode(&context, mod.LabeledContent("Name:", mod.Text("A line")));
    const top = beside_text.frame.child.stack.children[0].frame;
    try std.testing.expect(top.height == null);
    try std.testing.expectEqual(renderer.Alignment.topTrailing, top.alignment);
}

test "view: an icon button stands as tall as a titled button in every theme family" {
    var environment = mod.TestEnvironment.init();
    environment.setup();
    defer environment.deinit();
    const Probe = struct {
        const Self = @This();

        /// A tap that does nothing.
        fn ignore(_: ?*anyopaque) void {}
    };
    const callback: mod.Callback = .{ .function = Probe.ignore };
    for (renderer.ThemeFamily.all) |family| {
        var context = environment.context();
        context.theme = family.forScheme(.light);
        const titled = renderer.LayoutEngine.shared().measure(try mod.ViewLowering.buildNode(&context, mod.ButtonIcon("Think", .sparkles, callback)), .{});
        const icon = renderer.LayoutEngine.shared().measure(try mod.ViewLowering.buildNode(&context, mod.IconButton(.settings, 15, callback)), .{});
        try std.testing.expectEqual(titled.height, icon.height);
        try std.testing.expect(icon.width >= icon.height);
    }
}

test "view: a stateless ScrollView scrolls under the wheel and keeps its offset from frame to frame" {
    const window = try mod.TestWindow.create(std.testing.allocator);
    defer window.destroy();
    const rows = [_]mod.View{ mod.Rectangle(renderer.Color.red).frameHeight(80), mod.Rectangle(renderer.Color.blue).frameHeight(80), mod.Rectangle(renderer.Color.green).frameHeight(80) };
    window.begin(renderer.MacosTheme.light);
    var view = mod.ScrollView(mod.VStack(@as([]const mod.View, &rows)));
    window.end();
    var first = try window.render(view, 100, 100);
    first.deinit();
    try std.testing.expect(window.scroll(.{ .x = 50, .y = 50 }, 0, -3));
    // Built again, as the next frame builds it, it is still scrolled.
    window.begin(renderer.MacosTheme.light);
    view = mod.ScrollView(mod.VStack(@as([]const mod.View, &rows)));
    window.end();
    var second = try window.render(view, 100, 100);
    defer second.deinit();
    try std.testing.expect(view.kind.scrollState.state.offset > 0);
}

test "a segmented picker's segments are each its label and room either side, as macOS sizes them" {
    var environment = mod.TestEnvironment.init();
    environment.setup();
    defer environment.deinit();
    var context = environment.context();
    var choice = renderer.State(i64).init(std.testing.allocator, 1);
    defer choice.deinit();
    const options = [_][]const u8{ "As I Type", "When I Click Send", "Never" };
    const picker = mod.Picker(choice.binding(), &options);
    const size = try mod.ViewRenderer.measure(&context, picker, .unspecified);
    const shaper = renderer.TextShaper.init(context.cache.face);
    const pixel_size = context.theme.typography.body.size;
    const padding = 2 * mod.ControlMetrics.picker_segment_padding;
    var natural: f32 = 0;
    for (options) |option| natural += shaper.measureLineWidth(option, pixel_size) + padding;
    try std.testing.expectApproxEqAbs(natural, size.width, 0.01);
    try std.testing.expectApproxEqAbs(natural, mod.ControlPainter.segmentsWidth(&context, &options), 0.01);

    var display_list = renderer.DisplayList.init(std.testing.allocator);
    defer display_list.deinit();
    try mod.ViewRenderer.render(&context, picker, .{ .x = 0, .y = 0, .width = size.width, .height = size.height }, &display_list);
    // One tap region per segment, left to right, each its label and the padding.
    var index: usize = 0;
    var x: f32 = 0;
    for (environment.hits.items) |hit| {
        if (hit.action != .select) continue;
        try std.testing.expectApproxEqAbs(x, hit.rect.x, 0.01);
        try std.testing.expectApproxEqAbs(shaper.measureLineWidth(options[index], pixel_size) + padding, hit.rect.width, 0.01);
        x += hit.rect.width;
        index += 1;
    }
    try std.testing.expectEqual(options.len, index);
}

test "a SceneView paints its background, then the scene's command, and notes where it drew it" {
    var environment = mod.TestEnvironment.init();
    environment.setup();
    defer environment.deinit();
    var context = environment.context();
    var scene = try scenes.Scene.init(std.testing.allocator);
    defer scene.deinit();
    scene.background = renderer.Color.black;
    const view = mod.SceneView(&scene, .{ .allows_camera_control = true });
    var display_list = renderer.DisplayList.init(std.testing.allocator);
    defer display_list.deinit();
    const rect = renderer.Rect{ .x = 10, .y = 20, .width = 300, .height = 200 };
    try mod.ViewRenderer.render(&context, view, rect, &display_list);

    var background_at: ?usize = null;
    var scene_at: ?usize = null;
    for (display_list.commands.items, 0..) |command, index| switch (command) {
        .fillRoundedRect => |fill| if (fill.rect.x == rect.x and fill.color.approxEql(renderer.Color.black, 0)) {
            background_at = index;
        },
        .scene => |drawn| {
            try std.testing.expectEqual(rect, drawn.rect);
            try std.testing.expectEqual(@as(*const anyopaque, &scene), drawn.scene);
            scene_at = index;
        },
        else => {},
    };
    try std.testing.expect(background_at.? < scene_at.?);
    const viewport = scene.viewport.?;
    try std.testing.expectEqual([4]f32{ 10, 20, 300, 200 }, viewport.rect);
    try std.testing.expect(viewport.camera_control);
    try std.testing.expect(mod.BuildScope.shared().isLatest(.{ .popover_window = viewport.popover_window, .number = viewport.frame_number }));
    // With camera control, a drag region covers the view.
    var drags: usize = 0;
    for (environment.hits.items) |hit| {
        if (hit.action == .drag) drags += 1;
    }
    try std.testing.expectEqual(@as(usize, 1), drags);
}

test "a SceneView ignores .opacity(): its background draws at full strength" {
    var environment = mod.TestEnvironment.init();
    environment.setup();
    defer environment.deinit();
    var context = environment.context();
    var scene = try scenes.Scene.init(std.testing.allocator);
    defer scene.deinit();
    scene.background = renderer.Color.black;
    var display_list = renderer.DisplayList.init(std.testing.allocator);
    defer display_list.deinit();
    const rect = renderer.Rect{ .x = 0, .y = 0, .width = 100, .height = 100 };
    try mod.ViewRenderer.render(&context, mod.SceneView(&scene, .{}).opacity(0.5), rect, &display_list);
    var backgrounds: usize = 0;
    for (display_list.commands.items) |command| switch (command) {
        .fillRoundedRect => |fill| if (fill.color.approxEql(renderer.Color.black, 0)) {
            backgrounds += 1;
        },
        else => {},
    };
    try std.testing.expectEqual(@as(usize, 1), backgrounds);
}

test "a compact checkbox is the small box beside a footnote label, the whole of it the toggle's tap" {
    var environment = mod.TestEnvironment.init();
    environment.setup();
    defer environment.deinit();
    var context = environment.context();
    var display_list = renderer.DisplayList.init(std.testing.allocator);
    defer display_list.deinit();
    var on = renderer.State(bool).init(std.testing.allocator, false);
    defer on.deinit();
    const view = mod.Toggle("Wrap", on.binding()).toggleStyle(.checkbox).checkboxStyle(.compact);
    const footnote = context.theme.typography.footnote.size;
    const label_width = renderer.TextShaper.init(context.cache.face).measureLineWidth("Wrap", footnote);
    const size = try mod.ViewRenderer.measure(&context, view, .unspecified);
    try std.testing.expectApproxEqAbs(mod.ControlMetrics.compact_checkbox_size + mod.ControlMetrics.compact_checkbox_gap + label_width, size.width, 0.01);
    // The whole of it, label included, is the toggle's tap.
    try mod.ViewRenderer.render(&context, view, .{ .x = 0, .y = 0, .width = size.width, .height = size.height }, &display_list);
    try std.testing.expectEqual(@as(usize, 1), environment.hits.items.len);
    try std.testing.expectApproxEqAbs(size.width, environment.hits.items[0].rect.width, 0.01);
}

test "view: text buttons in a row too narrow for them shrink to fit it, labels cut" {
    const window = try mod.TestWindow.create(std.testing.allocator);
    defer window.destroy();
    const Probe = struct {
        const Self = @This();

        /// Does nothing: the test reads the regions, not the taps.
        fn tapped() void {}
    };
    const callback = mod.Callback.action(Probe.tapped);
    window.begin(renderer.MacosTheme.light);
    const alone = mod.Button("Alpha Bravo Charlie", callback);
    const row = mod.HStack(.{ alone, mod.Button("Delta Echo Foxtrot", callback), mod.Button("Golf Hotel India", callback) }).spacing(4).frameMaxWidth().frameMaxHeight();
    window.end();
    var framebuffer = try window.render(row, 150, 40);
    framebuffer.deinit();
    try window.expectHitsWithin(.{ .x = 0, .y = 0, .width = 150, .height = 40 });
    // Shrinking was enough: nothing scrolls.
    try std.testing.expectEqual(@as(usize, 0), window.scrolls.items.len);
    try std.testing.expectEqual(@as(usize, 3), window.hits.items.len);
    for (window.hits.items) |hit| {
        // Narrower than the whole label, never narrower than its chrome and "…".
        try std.testing.expect(hit.rect.width < 120);
        try std.testing.expect(hit.rect.width > 2 * mod.ControlMetrics.control_horizontal_padding);
    }
}

test "view: a text button given its ideal width or more keeps its whole label" {
    var environment = mod.TestEnvironment.init();
    environment.setup();
    defer environment.deinit();
    var context = environment.context();
    const Probe = struct {
        const Self = @This();

        /// Does nothing: the test reads the region, not the tap.
        fn tapped() void {}
    };
    const button = mod.Button("Alpha Bravo Charlie", mod.Callback.action(Probe.tapped));
    const ideal = try mod.ViewRenderer.measure(&context, button, .{ .width = null, .height = null });
    try std.testing.expectApproxEqAbs(mod.ViewLowering.buttonSize(&context, button.kind.button).width, ideal.width, 0.01);
    var display_list = renderer.DisplayList.init(std.testing.allocator);
    defer display_list.deinit();
    const row = mod.HStack(.{ button, mod.Spacer() }).spacing(0);
    try mod.ViewRenderer.render(&context, row, .{ .x = 0, .y = 0, .width = ideal.width + 50, .height = 30 }, &display_list);
    try std.testing.expectApproxEqAbs(ideal.width, environment.hits.items[environment.hits.items.len - 1].rect.width, 0.01);
}

test "view: fixed icons past a row's end scroll it sideways, clipped to it" {
    const window = try mod.TestWindow.create(std.testing.allocator);
    defer window.destroy();
    const Probe = struct {
        const Self = @This();
        var taps: u32 = 0;

        /// Counts a tap on the third icon.
        fn tapped() void {
            taps += 1;
        }
    };
    Probe.taps = 0;
    for (0..2) |pass| {
        window.begin(renderer.MacosTheme.light);
        const row = mod.HStack(.{
            mod.Icon(.heart, 40, renderer.Color.red),
            mod.Icon(.heart, 40, renderer.Color.red),
            mod.Icon(.heart, 40, renderer.Color.red).onTapGesture(mod.Callback.action(Probe.tapped)),
        }).spacing(0).frame(100, 40);
        window.end();
        var framebuffer = try window.render(row, 100, 40);
        framebuffer.deinit();
        try window.expectHitsWithin(.{ .x = 0, .y = 0, .width = 100, .height = 40 });
        try std.testing.expectEqual(@as(usize, 1), window.scrolls.items.len);
        try std.testing.expect(window.scrolls.items[0].horizontal);
        if (pass == 0) {
            // The third icon (x 80..120) is cut at the row's end: x 65 is the second's; a swipe left scrolls the row.
            try std.testing.expectApproxEqAbs(@as(f32, 20), window.hits.items[0].rect.width, 0.01);
            try std.testing.expect(!window.tap(.{ .x = 65, .y = 20 }));
            try std.testing.expect(window.scroll(.{ .x = 50, .y = 20 }, 100, 0));
        } else {
            // Scrolled to the end, the third icon is whole, at x 60..100.
            try std.testing.expectApproxEqAbs(@as(f32, 40), window.hits.items[0].rect.width, 0.01);
            try std.testing.expect(window.tap(.{ .x = 65, .y = 20 }));
        }
    }
    try std.testing.expectEqual(@as(u32, 1), Probe.taps);
}

test "painter: a disabled borderless button's title is the tertiary label color, dimmed once" {
    var environment = mod.TestEnvironment.init();
    environment.setup();
    defer environment.deinit();
    var context = environment.context();
    context.disabled = true;
    context.button_style = .borderless;
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    var display_list = renderer.DisplayList.init(arena.allocator());
    const Idle = struct {
        const Self = @This();
        /// Does nothing: the button is only painted.
        fn nothing() void {}
    };
    const button = mod.Button("Add", mod.Callback.action(Idle.nothing));
    try mod.ControlPainter.paintButton(&context, button.kind.button, .{ .x = 0, .y = 0, .width = 80, .height = 24 }, &display_list);
    var glyphs: usize = 0;
    for (display_list.commands.items) |command| switch (command) {
        .glyph => |glyph| {
            glyphs += 1;
            try std.testing.expect(glyph.color.approxEql(context.theme.colors.tertiary_label, 0.001));
        },
        else => {},
    };
    try std.testing.expect(glyphs > 0);
}

test "painter: a link button is its title alone, unpadded, in the accent and the font around it" {
    var environment = mod.TestEnvironment.init();
    environment.setup();
    defer environment.deinit();
    var context = environment.context();
    context.button_style = .link;
    context.font_size = 11;
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    var display_list = renderer.DisplayList.init(arena.allocator());
    const Idle = struct {
        const Self = @This();
        /// Does nothing: the button is only painted.
        fn nothing() void {}
    };
    const button = mod.Button("Start fresh", mod.Callback.action(Idle.nothing));
    const size = mod.ViewLowering.buttonSize(&context, button.kind.button);
    const shaper = renderer.TextShaper.init(context.cache.face);
    try std.testing.expectApproxEqAbs(shaper.measureLineWidth("Start fresh", 11), size.width, 0.01);
    try std.testing.expectApproxEqAbs(shaper.lineHeight(11), size.height, 0.01);
    try mod.ControlPainter.paintButton(&context, button.kind.button, .{ .x = 0, .y = 0, .width = size.width, .height = size.height }, &display_list);
    var glyphs: usize = 0;
    for (display_list.commands.items) |command| switch (command) {
        .glyph => |glyph| {
            glyphs += 1;
            try std.testing.expect(glyph.color.approxEql(context.theme.colors.accent, 0.001));
        },
        .fillRoundedRect, .strokeRoundedRect, .linearGradient => return error.TestUnexpectedResult,
        else => {},
    };
    try std.testing.expect(glyphs > 0);
}

test "painter: a link button with a glyph draws it before its title, as SwiftUI's link Label" {
    var environment = mod.TestEnvironment.init();
    environment.setup();
    defer environment.deinit();
    var context = environment.context();
    context.button_style = .link;
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    var display_list = renderer.DisplayList.init(arena.allocator());
    const Idle = struct {
        const Self = @This();
        /// Does nothing: the button is only painted.
        fn nothing() void {}
    };
    const button = mod.ButtonIcon("Open", .mail, mod.Callback.action(Idle.nothing));
    const size = mod.ViewLowering.buttonSize(&context, button.kind.button);
    const shaper = renderer.TextShaper.init(context.cache.face);
    const lead = mod.ControlMetrics.button_icon_size + mod.ControlMetrics.button_icon_gap;
    try std.testing.expectApproxEqAbs(lead + shaper.measureLineWidth("Open", context.font_size), size.width, 0.01);
    try mod.ControlPainter.paintButton(&context, button.kind.button, .{ .x = 0, .y = 0, .width = size.width, .height = size.height }, &display_list);
    // The glyph in the lead, the title's letters after it, all in the accent.
    var in_lead: usize = 0;
    var after: usize = 0;
    for (display_list.commands.items) |command| switch (command) {
        .glyph => |glyph| {
            try std.testing.expect(glyph.color.approxEql(context.theme.colors.accent, 0.001));
            if (glyph.rect.x + glyph.rect.width <= lead) in_lead += 1 else after += 1;
        },
        .fillRoundedRect, .strokeRoundedRect, .linearGradient => return error.TestUnexpectedResult,
        else => {},
    };
    try std.testing.expectEqual(@as(usize, 1), in_lead);
    try std.testing.expect(after >= 4);
}

test "painter: in high contrast a disabled borderless button's title stays grey, never the ink of enabled text" {
    var environment = mod.TestEnvironment.init();
    environment.setup();
    defer environment.deinit();
    var context = environment.context();
    context.theme = mod.AppearanceSettings.withHighContrast(renderer.MacosTheme.dark);
    context.disabled = true;
    context.button_style = .borderless;
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    var display_list = renderer.DisplayList.init(arena.allocator());
    const Idle = struct {
        const Self = @This();
        /// Does nothing: the button is only painted.
        fn nothing() void {}
    };
    const button = mod.Button("Add", mod.Callback.action(Idle.nothing));
    try mod.ControlPainter.paintButton(&context, button.kind.button, .{ .x = 0, .y = 0, .width = 80, .height = 24 }, &display_list);
    var glyphs: usize = 0;
    for (display_list.commands.items) |command| switch (command) {
        .glyph => |glyph| {
            glyphs += 1;
            try std.testing.expect(glyph.color.approxEql(renderer.MacosTheme.dark.colors.tertiary_label, 0.001));
            try std.testing.expect(!glyph.color.approxEql(renderer.Color.white, 0.05));
        },
        else => {},
    };
    try std.testing.expect(glyphs > 0);
}

test "view: a disabled MenuItem draws greyed, lights nothing under the pointer and takes no tap" {
    var environment = mod.TestEnvironment.init();
    environment.setup();
    defer environment.deinit();
    var context = environment.context();
    var display_list = renderer.DisplayList.init(std.testing.allocator);
    defer display_list.deinit();
    const Drawn = struct {
        const Self = @This();

        /// The color of the first glyph a display list holds.
        ///
        /// - `list`: the commands.
        /// - Returns: the color, or null without a glyph.
        fn glyphColor(list: *const renderer.DisplayList) ?renderer.Color {
            for (list.commands.items) |command| if (command == .glyph) return command.glyph.color;
            return null;
        }

        /// The fills a display list holds.
        ///
        /// - `list`: the commands.
        /// - Returns: their count.
        fn fills(list: *const renderer.DisplayList) usize {
            var count: usize = 0;
            for (list.commands.items) |command| switch (command) {
                .fillRoundedRect => count += 1,
                else => {},
            };
            return count;
        }
    };
    const rect: renderer.Rect = .{ .x = 0, .y = 0, .width = 160, .height = 24 };
    context.hover_point = .{ .x = 40, .y = 12 };
    Counter.value = 0;

    // Enabled: lit under the pointer, in the label color, and a tap chooses it.
    const item = mod.MenuItem("Open", mod.Callback.action(Counter.increment));
    try mod.ViewRenderer.render(&context, mod.MenuList(&.{item}, 160), rect, &display_list);
    const enabled_color = Drawn.glyphColor(&display_list).?;
    try std.testing.expect(Drawn.fills(&display_list) > 0);
    try std.testing.expect(mod.PointerInput.shared().tap(environment.hits.items, .{ .x = 40, .y = 12 }));
    try std.testing.expectEqual(@as(u32, 1), Counter.value);

    // Disabled: greyed, unlit, and the tap does nothing.
    environment.hits.clearRetainingCapacity();
    display_list.clearCommands();
    try mod.ViewRenderer.render(&context, mod.MenuList(&.{item.disabled(true)}, 160), rect, &display_list);
    const disabled_color = Drawn.glyphColor(&display_list).?;
    try std.testing.expectEqual(context.theme.colors.disabledLabel(), disabled_color);
    try std.testing.expect(!std.meta.eql(enabled_color, disabled_color));
    try std.testing.expectEqual(@as(usize, 0), Drawn.fills(&display_list));
    try std.testing.expect(!mod.PointerInput.shared().tap(environment.hits.items, .{ .x = 40, .y = 12 }));
    try std.testing.expectEqual(@as(u32, 1), Counter.value);
}

/// The cells of the drag-and-drop tests: three 40pt squares in a row, the third a folder
/// that takes any kind.
const DragCells = struct {
    const Self = @This();

    /// The cells' drag state.
    state: mod.SwapState = mod.SwapState.init(),

    /// The cells.
    ///
    /// - `self`: the cells.
    /// - Returns: the row.
    fn body(self: *Self) mod.View {
        const tokens = mod.BuildScope.shared().tokens();
        return mod.HStack(.{
            mod.Rectangle(tokens.label).frame(40, 40).draggable(.{ .index = 0 }, &self.state, null).dropDestination(.{ .index = 0 }, &self.state),
            mod.Rectangle(tokens.label).frame(40, 40).draggable(.{ .index = 1 }, &self.state, null).dropDestination(.{ .index = 1 }, &self.state),
            mod.Rectangle(tokens.label).frame(40, 40).draggable(.{ .index = 2, .kind = 1, .takes_any = true }, &self.state, null).dropDestination(.{ .index = 2, .kind = 1, .takes_any = true }, &self.state),
        }).spacing(0);
    }
};

test "a dragged .draggable cell is veiled under its preview, outlines the .dropDestination under the pointer, and drops onto it" {
    const window = try mod.TestWindow.create(std.testing.allocator);
    defer window.destroy();
    var cells = DragCells{};
    const input = mod.PointerInput.shared();
    defer input.endDrag();

    window.begin(renderer.MacosTheme.light);
    var view = cells.body();
    window.end();
    var frame = try window.render(view, 120, 40);
    frame.deinit();

    // Press cell 0, drag it over cell 1.
    _ = window.hover(null, .{ .x = 20, .y = 20 });
    try std.testing.expect(window.press(.{ .x = 20, .y = 20 }));
    input.drag(window.hits.items, .{ .x = 60, .y = 20 });
    _ = window.hover(.{ .x = 20, .y = 20 }, .{ .x = 60, .y = 20 });
    try std.testing.expect(cells.state.isDragging(.{ .index = 0 }));
    try std.testing.expect(cells.state.isTarget(.{ .index = 1 }));

    window.begin(renderer.MacosTheme.light);
    view = cells.body();
    window.end();
    // Cell 0 dims under a veil, its drag preview moved 40pt across; cell 1 is outlined.
    const dragged = view.kind.stack.children[0];
    try std.testing.expect(dragged.modifiers.overlay_fill != null);
    try std.testing.expectEqual(renderer.Point{ .x = 40, .y = 0 }, dragged.modifiers.drag_preview.?.modifiers.offset);
    try std.testing.expect(view.kind.stack.children[1].modifiers.border_color != null);
    frame = try window.render(view, 120, 40);
    frame.deinit();

    input.endDrag();
    try std.testing.expectEqual(mod.SwapMove{ .from = .{ .index = 0 }, .to = .{ .index = 1 } }, cells.state.takeMove().?);
}

test "a cell dropped on a folder that takes any kind makes a swap onto it" {
    const window = try mod.TestWindow.create(std.testing.allocator);
    defer window.destroy();
    var cells = DragCells{};
    const input = mod.PointerInput.shared();
    defer input.endDrag();

    window.begin(renderer.MacosTheme.light);
    const view = cells.body();
    window.end();
    var frame = try window.render(view, 120, 40);
    frame.deinit();

    _ = window.hover(null, .{ .x = 60, .y = 20 });
    try std.testing.expect(window.press(.{ .x = 60, .y = 20 }));
    input.drag(window.hits.items, .{ .x = 100, .y = 20 });
    _ = window.hover(.{ .x = 60, .y = 20 }, .{ .x = 100, .y = 20 });
    input.endDrag();
    try std.testing.expectEqual(mod.SwapMove{ .from = .{ .index = 1 }, .to = .{ .index = 2, .kind = 1, .takes_any = true } }, cells.state.takeMove().?);
}

/// A set whose first cell is dragged, for the drag preview tests.
const DraggedCell = struct {
    const Self = @This();

    /// A swap state with cell 0 dragged by `travel`.
    ///
    /// - `travel`: how far the pointer has moved since the press.
    /// - Returns: the state.
    fn state(travel: renderer.Point) mod.SwapState {
        const tag = (mod.Transferable{ .index = 0 }).tag();
        const dragged = mod.SwapState{ .drag = .{ .pressed = tag, .dragging = tag, .travel = travel } };
        return dragged;
    }
};

test "a dragged cell's preview shows over the cells painted after it" {
    const window = try mod.TestWindow.create(std.testing.allocator);
    defer window.destroy();
    var state = DraggedCell.state(.{ .x = 40, .y = 0 });
    window.begin(renderer.MacosTheme.light);
    const tokens = mod.BuildScope.shared().tokens();
    const view = mod.HStack(.{
        mod.Rectangle(tokens.accent_mark).frame(40, 40).draggable(.{ .index = 0 }, &state, null).dropDestination(.{ .index = 0 }, &state),
        mod.Rectangle(renderer.Color.black).frame(40, 40).draggable(.{ .index = 1 }, &state, null).dropDestination(.{ .index = 1 }, &state),
    }).spacing(0);
    window.end();
    var frame = try window.render(view, 80, 40);
    defer frame.deinit();
    // Cell 1, painted after cell 0, is under cell 0's accent preview.
    const over = frame.at(60, 20);
    try std.testing.expect(over.b > over.r + 0.3);
}

test "a drag preview shows while its cell is scrolled out of sight" {
    const window = try mod.TestWindow.create(std.testing.allocator);
    defer window.destroy();
    var state = DraggedCell.state(.{ .x = -60, .y = 0 });
    window.begin(renderer.MacosTheme.light);
    const tokens = mod.BuildScope.shared().tokens();
    // The cell sits past a clipped 40-point frame's edge; its preview is moved back into it.
    const view = mod.HStack(.{
        mod.Spacer().frameWidth(60),
        mod.Rectangle(tokens.accent_mark).frame(40, 40).draggable(.{ .index = 0 }, &state, null),
    }).spacing(0).frame(40, 40).frameAlign(.leading).clipped();
    window.end();
    var frame = try window.render(view, 40, 40);
    defer frame.deinit();
    const shown = frame.at(20, 20);
    try std.testing.expect(shown.b > shown.r + 0.3);
}

test "a drag preview is for show: it takes no taps, and keeps the preview's own offset" {
    const window = try mod.TestWindow.create(std.testing.allocator);
    defer window.destroy();
    const Tapped = struct {
        const Self = @This();

        /// Taps counted.
        count: u32 = 0,

        /// Counts a tap.
        ///
        /// - `self`: the counter.
        fn hit(self: *Self) void {
            self.count += 1;
        }
    };
    var tapped = Tapped{};
    var state = DraggedCell.state(.{ .x = 40, .y = 0 });
    window.begin(renderer.MacosTheme.light);
    const tokens = mod.BuildScope.shared().tokens();
    const preview = mod.Rectangle(tokens.accent_mark).frame(40, 40).offset(10, 0).onTapGesture(mod.Callback.init(Tapped, &tapped, Tapped.hit));
    const cell = mod.Rectangle(renderer.Color.black).frame(40, 40).draggable(.{ .index = 0 }, &state, preview);
    const view = mod.HStack(.{ cell, mod.Spacer().frameWidth(80) }).spacing(0);
    window.end();
    // Moved by the drag from where its own `.offset` put it.
    try std.testing.expectEqual(renderer.Point{ .x = 50, .y = 0 }, cell.modifiers.drag_preview.?.modifiers.offset);
    var frame = try window.render(view, 120, 40);
    defer frame.deinit();
    const shown = frame.at(70, 20);
    try std.testing.expect(shown.b > shown.r + 0.3);
    // A tap on the preview reaches nothing.
    try std.testing.expect(!window.tap(.{ .x = 70, .y = 20 }));
    try std.testing.expectEqual(@as(u32, 0), tapped.count);
}

test "an offset view paints and takes taps where it is moved, and leaves its siblings where they were" {
    const window = try mod.TestWindow.create(std.testing.allocator);
    defer window.destroy();
    const Tapped = struct {
        const Self = @This();

        /// Taps counted.
        count: u32 = 0,

        /// Counts a tap.
        ///
        /// - `self`: the counter.
        fn hit(self: *Self) void {
            self.count += 1;
        }
    };
    var tapped = Tapped{};
    window.begin(renderer.MacosTheme.light);
    const tokens = mod.BuildScope.shared().tokens();
    const view = mod.HStack(.{
        mod.Rectangle(tokens.accent_mark).frame(20, 20).offset(60, 0).onTapGesture(mod.Callback.init(Tapped, &tapped, Tapped.hit)),
        mod.Rectangle(renderer.Color.black).frame(20, 20),
    }).spacing(0);
    window.end();
    var frame = try window.render(view, 100, 20);
    defer frame.deinit();
    // The second square stays at 20pt; the first paints at 60pt, not 0.
    const moved = frame.at(70, 10);
    try std.testing.expect(moved.b > moved.r + 0.3);
    const left = frame.at(10, 10);
    try std.testing.expect(!(left.b > left.r + 0.3));
    // Its tap went with it.
    _ = window.tap(.{ .x = 10, .y = 10 });
    try std.testing.expectEqual(@as(u32, 0), tapped.count);
    try std.testing.expect(window.tap(.{ .x = 70, .y = 10 }));
    try std.testing.expectEqual(@as(u32, 1), tapped.count);
}

/// Counts the values an `.onReceive` callback got, and the last.
const Received = struct {
    const Self = @This();

    /// How many values arrived.
    count: usize = 0,
    /// The last value.
    last: u32 = 0,

    /// The callback: records `value`.
    ///
    /// - `context`: the counter.
    /// - `value`: the value.
    fn receive(context: ?*anyopaque, value: u32) void {
        const self: *Self = @ptrCast(@alignCast(context.?));
        self.count += 1;
        self.last = value;
    }
};

test "view: onReceive subscribes once while drawn, delivers on the UI thread, and ends when no frame asks" {
    const rx = events.Rx.shared();
    try rx.start(std.testing.allocator, std.testing.io);
    defer rx.stop();
    defer mod.ReceiveTable.shared().clear();
    var subject: events.PassthroughSubject(u32) = .{};
    var received: Received = .{};
    const window = try mod.TestWindow.create(std.testing.allocator);
    defer window.destroy();
    const callback = .{ .context = @as(?*anyopaque, &received), .function = Received.receive };

    for (0..3) |_| {
        window.begin(renderer.MacosTheme.light);
        _ = mod.Empty().onReceive(subject.publisher(), callback);
        window.end();
    }
    // Asked by three frames: one subscription.
    try std.testing.expectEqual(@as(usize, 1), mod.ReceiveTable.shared().count());
    // Sent on the UI thread: at once, inside the send.
    subject.send(5);
    try std.testing.expectEqual(@as(usize, 1), received.count);
    try std.testing.expectEqual(@as(u32, 5), received.last);
    // Sent on another thread: at the next pass.
    const thread = try std.Thread.spawn(.{}, OffThreadSend.run, .{ &subject, 9 });
    thread.join();
    try std.testing.expectEqual(@as(usize, 1), received.count);
    task.Task.drain();
    try std.testing.expectEqual(@as(usize, 2), received.count);
    try std.testing.expectEqual(@as(u32, 9), received.last);

    // A frame that no longer asks: the next frame's start ends it.
    window.begin(renderer.MacosTheme.light);
    window.end();
    window.begin(renderer.MacosTheme.light);
    window.end();
    try std.testing.expectEqual(@as(usize, 0), mod.ReceiveTable.shared().count());
    subject.send(6);
    task.Task.drain();
    try std.testing.expectEqual(@as(usize, 2), received.count);
}

/// Sends from a thread of its own.
const OffThreadSend = struct {
    const Self = @This();

    /// Sends `value` into `subject`.
    ///
    /// - `subject`: the subject.
    /// - `value`: the value.
    fn run(subject: anytype, value: u32) void {
        subject.send(value);
    }
};
