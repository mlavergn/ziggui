//! A headless window for the unit tests: draws a view tree and replays taps and pointer moves (a test fixture).
//! It also checks that a frame's tap regions keep within a bound, and saves a frame as a BMP to look at.

const std = @import("std");
const log = std.log.scoped(.ziggui_test_window);
const mod = @import("module.zig");
const views = @import("../module.zig");
const renderer = @import("renderer");
const task = @import("task");

/// A headless window for the unit tests: builds a view tree, draws it with
/// ziggui's software rasterizer, and replays taps on what it drew.
///
/// Heap-allocated (`create`), because the glyph caches point into its fonts.
pub const TestWindow = struct {
    const Self = @This();

    /// The allocator the window and its frames come from.
    allocator: std.mem.Allocator,

    /// The build and frame arena, reset by each `begin`.
    arena: std.heap.ArenaAllocator,

    /// The text face.
    font: renderer.FontFile,

    /// The icon face.
    icon_font: renderer.FontFile,

    /// Glyphs of `font`.
    cache: renderer.GlyphCache,

    /// Glyphs of `icon_font`.
    icon_cache: renderer.GlyphCache,

    /// The theme the current frame is built and drawn with.
    theme: renderer.Theme = renderer.MacosTheme.light,

    /// The tap regions the last `render` registered.
    hits: std.ArrayList(views.HitRegion) = .empty,

    /// The `onHover` regions the last `render` registered.
    hovers: std.ArrayList(views.HoverRegion) = .empty,

    /// The scroll regions the last `render` registered.
    scrolls: std.ArrayList(views.ScrollRegion) = .empty,

    /// The focus regions the last `render` registered.
    focuses: std.ArrayList(views.FocusRegion) = .empty,

    /// Where the pointer rests for the next `render`, or null (outside the window).
    hover_point: ?renderer.Point = null,

    /// Where the primary button is held for the next `render`, or null.
    press_point: ?renderer.Point = null,

    /// The overlays (popovers, sheets, alerts) the last `render` drew.
    overlays: std.ArrayList(views.OverlayRequest) = .empty,

    /// How far past an edge `hitOutside` still counts a region inside: layout's float rounding.
    const hit_slack: f32 = 0.01;

    /// Makes a window.
    ///
    /// - `allocator`: allocator for the window, its caches and its frames.
    /// - Returns: the window, owned by the caller (`destroy`); propagates allocation failure.
    pub fn create(allocator: std.mem.Allocator) !*Self {
        // Stateless scroll views start at the top, whatever an earlier test scrolled;
        // and `.focused` bindings start unread, whatever an earlier test's views read.
        views.ScrollMemory.shared().reset();
        views.Focus.shared().forgetWindow(0);
        const self = try allocator.create(Self);
        self.* = .{
            .allocator = allocator,
            .arena = std.heap.ArenaAllocator.init(allocator),
            .font = renderer.FontFile.default(),
            .icon_font = renderer.FontFile.icons(),
            .cache = undefined,
            .icon_cache = undefined,
        };
        self.cache = renderer.GlyphCache.init(allocator, &self.font.face);
        self.icon_cache = renderer.GlyphCache.init(allocator, &self.icon_font.face);
        return self;
    }

    /// Frees the window, its caches and its last frame.
    ///
    /// - `self`: the window; invalid afterwards.
    pub fn destroy(self: *Self) void {
        self.icon_cache.deinit();
        self.cache.deinit();
        self.arena.deinit();
        self.allocator.destroy(self);
    }

    /// Starts building a frame in `theme`, as a pass of the loop does: runs
    /// the work tasks scheduled on the UI thread (`Task.drain`), publishes
    /// the theme's tokens and opens the build arena.
    ///
    /// - `self`: the window.
    /// - `theme`: the theme to build and draw with.
    pub fn begin(self: *Self, theme: renderer.Theme) void {
        task.Task.drain();
        _ = self.arena.reset(.retain_capacity);
        self.hits = .empty;
        self.hovers = .empty;
        self.scrolls = .empty;
        self.focuses = .empty;
        self.overlays = .empty;
        self.theme = theme;
        views.BuildScope.shared().setTheme(theme);
        views.BuildScope.shared().begin(self.arena.allocator());
    }

    /// Closes the build arena, as the app does before it draws.
    ///
    /// - `self`: the window.
    pub fn end(self: *const Self) void {
        _ = self;
        views.BuildScope.shared().end();
    }

    /// Draws `view` at `width` × `height` points on a white background.
    ///
    /// - `self`: the window.
    /// - `view`: the tree built since `begin`.
    /// - `width`: the frame's width.
    /// - `height`: the frame's height.
    /// - Returns: the pixels, owned by the caller (`deinit`); propagates allocation failure.
    pub fn render(self: *Self, view: views.View, width: u32, height: u32) !renderer.Framebuffer {
        const arena = self.arena.allocator();
        var context = views.Context.init(self.theme, &self.cache, arena, &self.hits);
        context.icon_cache = &self.icon_cache;
        context.hover_regions = &self.hovers;
        context.scroll_regions = &self.scrolls;
        context.focus_regions = &self.focuses;
        context.hover_point = self.hover_point;
        context.press_point = self.press_point;
        context.overlays = &self.overlays;
        var display_list = renderer.DisplayList.init(arena);
        const full: renderer.Rect = .{ .x = 0, .y = 0, .width = @floatFromInt(width), .height = @floatFromInt(height) };
        try views.ViewRenderer.render(&context, view, full, &display_list);
        var framebuffer = try renderer.Framebuffer.init(self.allocator, width, height);
        errdefer framebuffer.deinit();
        framebuffer.clear(renderer.Color.white);
        try renderer.Rasterizer.init(self.allocator, &framebuffer).render(display_list.commands.items);
        return framebuffer;
    }

    /// Taps the last frame at `point`, as a click would.
    ///
    /// - `self`: the window.
    /// - `point`: where to tap, in points.
    /// - Returns: whether a region took the tap.
    pub fn tap(self: *const Self, point: renderer.Point) bool {
        return views.PointerInput.shared().tap(self.hits.items, point);
    }

    /// Presses the last frame at `point`, as a left click does in the event
    /// loop: the keyboard focus moves first (`Focus.press`: the view under
    /// it that a press focuses takes it, a field or view elsewhere loses
    /// it), then the tap fires.
    ///
    /// - `self`: the window.
    /// - `point`: where to press, in points.
    /// - Returns: whether a region took the tap.
    pub fn press(self: *const Self, point: renderer.Point) bool {
        views.Focus.shared().press(self.hits.items, self.focuses.items, point);
        return self.tap(point);
    }

    /// Types a key at the last frame, as the event loop gives one without
    /// ⌘: the focused view and the views around it hear it first
    /// (`Focus.dispatchKey`), and a Tab they leave moves the focus
    /// (`Focus.advance`).
    ///
    /// - `self`: the window.
    /// - `typed`: the key.
    /// - Returns: whether a view took it, or Tab moved the focus.
    pub fn key(self: *const Self, typed: views.Key) bool {
        const focus = views.Focus.shared();
        if (focus.dispatchKey(self.hits.items, self.focuses.items, typed)) return true;
        if (typed.name == .tab and !typed.command and !typed.alt) return focus.advance(self.hits.items, self.focuses.items, typed.shift);
        return false;
    }

    /// Turns the wheel over the last frame at `point`, as a mouse wheel or a
    /// trackpad would: the scroll view under it moves (`PointerInput.scrollBoth`).
    ///
    /// - `self`: the window.
    /// - `point`: the pointer, in points.
    /// - `delta_x`: the sideways delta, positive to the right.
    /// - `delta_y`: the vertical delta, positive away from the user.
    /// - Returns: whether a region took the event.
    pub fn scroll(self: *const Self, point: renderer.Point, delta_x: f32, delta_y: f32) bool {
        return views.PointerInput.shared().scrollBoth(self.scrolls.items, point, delta_x, delta_y);
    }

    /// Moves the pointer over the last frame from `from` to `to`, as a mouse
    /// motion would: views whose frame it entered or left hear of it (`onHover`).
    ///
    /// - `self`: the window.
    /// - `from`: where the pointer was, or null outside the window.
    /// - `to`: where it is now, or null outside the window.
    /// - Returns: whether any `onHover` callback fired.
    pub fn hover(self: *const Self, from: ?renderer.Point, to: ?renderer.Point) bool {
        return views.PointerInput.shared().hover(self.hovers.items, from, to);
    }

    /// The first tap region the last `render` registered that reaches past
    /// `bounds`, for a test that asserts nothing spills out of a sheet or a
    /// pane. A region within a hundredth of a point of an edge counts as inside.
    ///
    /// - `self`: the window.
    /// - `bounds`: the rect every region should lie in, in points.
    /// - Returns: the first region past it, or null when every region lies within.
    pub fn hitOutside(self: *const Self, bounds: renderer.Rect) ?views.HitRegion {
        for (self.hits.items) |hit| {
            if (!bounds.containsRect(hit.rect, hit_slack)) return hit;
        }
        return null;
    }

    /// Fails when a tap region of the last `render` reaches past `bounds`,
    /// naming the region in a warning: "nothing spills past the sheet" in one line.
    ///
    /// - `self`: the window.
    /// - `bounds`: the rect every region should lie in, in points.
    /// - Returns: `error.HitOutsideBounds` when a region reaches past it.
    pub fn expectHitsWithin(self: *const Self, bounds: renderer.Rect) error{HitOutsideBounds}!void {
        const hit = self.hitOutside(bounds) orelse return;
        log.warn("tap region {t} at x {d}..{d}, y {d}..{d} lies outside x {d}..{d}, y {d}..{d}", .{
            hit.action,    hit.rect.minX(), hit.rect.maxX(), hit.rect.minY(), hit.rect.maxY(),
            bounds.minX(), bounds.maxX(),   bounds.minY(),   bounds.maxY(),
        });
        return error.HitOutsideBounds;
    }

    /// Writes `framebuffer` to `path` as a BMP, to look at a headless render
    /// while working on a layout (`sips -s format png` turns it into a PNG).
    /// For local inspection only, never a committed golden image: no test
    /// should compare against a file it wrote.
    ///
    /// - `self`: the window.
    /// - `io`: the I/O the file is written through.
    /// - `framebuffer`: a frame `render` returned.
    /// - `path`: the file, absolute or relative to the working directory; replaced if it exists.
    /// - Returns: nothing; propagates allocation, encoding and file failures.
    pub fn saveBmp(self: *const Self, io: std.Io, framebuffer: *const renderer.Framebuffer, path: []const u8) !void {
        log.debug("{s}:{d} :: {s}", .{ @src().file, @src().line, @src().fn_name });

        const rgba = try framebuffer.toRgba8Alloc(self.allocator);
        defer self.allocator.free(rgba);
        const image = try mod.Screenshot.bmp(self.allocator, rgba, framebuffer.width, framebuffer.height);
        defer self.allocator.free(image);
        try std.Io.Dir.cwd().writeFile(io, .{ .sub_path = path, .data = image });
    }
};

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
}

test "a test window draws a view and replays a tap on it" {
    const window = try TestWindow.create(std.testing.allocator);
    defer window.destroy();
    const Probe = struct {
        const Self = @This();
        /// Whether the button was tapped.
        tapped: bool = false,
        /// Notes the tap.
        ///
        /// - `self`: the probe.
        fn onTap(self: *Self) void {
            self.tapped = true;
        }
    };
    var probe: Probe = .{};
    window.begin(renderer.MacosTheme.light);
    const view = views.Rectangle(renderer.Color.red).onTapGesture(views.Callback.init(Probe, &probe, Probe.onTap));
    window.end();
    var frame = try window.render(view, 20, 20);
    defer frame.deinit();
    try std.testing.expect(frame.at(10, 10).r > 0.9);
    try std.testing.expect(window.tap(.{ .x = 10, .y = 10 }));
    try std.testing.expect(probe.tapped);
}

/// The frame the bounds and image tests draw.
const TestSupport = struct {
    const Self = @This();

    /// A 20×10 tappable box at the top-left of a 40×20 window.
    ///
    /// - `window`: the window, between `begin` and `end`.
    /// - Returns: the tree.
    fn tappableBox(window: *TestWindow) views.View {
        _ = window;
        return views.VStack(.{
            views.HStack(.{ views.Rectangle(renderer.Color.red).frame(20, 10).onTapGesture(views.Callback.action(Self.ignore)), views.Spacer() }),
            views.Spacer(),
        }).spacing(0);
    }

    /// A tap that does nothing.
    fn ignore() void {}
};

test "a test window names a tap region past the bounds given" {
    const window = try TestWindow.create(std.testing.allocator);
    defer window.destroy();
    window.begin(renderer.MacosTheme.light);
    const view = TestSupport.tappableBox(window);
    window.end();
    var frame = try window.render(view, 40, 20);
    defer frame.deinit();
    // Within the window: nothing to name.
    try std.testing.expectEqual(@as(?views.HitRegion, null), window.hitOutside(.{ .x = 0, .y = 0, .width = 40, .height = 20 }));
    try window.expectHitsWithin(.{ .x = 0, .y = 0, .width = 40, .height = 20 });
    // A bound narrower than the box: the box is named.
    const outside = window.hitOutside(.{ .x = 0, .y = 0, .width = 15, .height = 20 }) orelse return error.TestExpectedRegion;
    try std.testing.expectEqual(@as(f32, 20), outside.rect.width);
    // Rounding past an edge still counts as inside.
    try std.testing.expectEqual(@as(?views.HitRegion, null), window.hitOutside(.{ .x = 0.005, .y = 0, .width = 19.99, .height = 10 }));
}

test "a test window saves a frame as a BMP" {
    const allocator = std.testing.allocator;
    const io = std.testing.io;
    var temporary = std.testing.tmpDir(.{});
    defer temporary.cleanup();
    const directory = try temporary.dir.realPathFileAlloc(io, ".", allocator);
    defer allocator.free(directory);
    const path = try std.Io.Dir.path.join(allocator, &.{ directory, "frame.bmp" });
    defer allocator.free(path);

    const window = try TestWindow.create(allocator);
    defer window.destroy();
    window.begin(renderer.MacosTheme.light);
    const view = TestSupport.tappableBox(window);
    window.end();
    var frame = try window.render(view, 40, 20);
    defer frame.deinit();
    try window.saveBmp(io, &frame, path);

    const image = try temporary.dir.readFileAlloc(io, "frame.bmp", allocator, std.Io.Limit.limited(1 << 20));
    defer allocator.free(image);
    // A 40×20 24-bit BMP: 120-byte rows, bottom-up, BGR.
    try std.testing.expectEqualStrings("BM", image[0..2]);
    try std.testing.expectEqual(@as(usize, 54 + 120 * 20), image.len);
    try std.testing.expectEqual(@as(i32, 40), std.mem.readInt(i32, image[18..22], .little));
    try std.testing.expectEqual(@as(i32, 20), std.mem.readInt(i32, image[22..26], .little));
    // The top-left pixel (the last row in the file) is the red box's.
    const top_left = image[54 + 120 * 19 ..][0..3];
    try std.testing.expectEqualSlices(u8, &.{ 0, 0, 255 }, top_left);
}
