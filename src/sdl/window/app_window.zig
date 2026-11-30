//! One window `App.openWindow` opened: its SDL window, its renderer, its
//! frames and the regions they drew, and the app's state and handlers behind
//! it, type-erased.

const std = @import("std");
const log = std.log.scoped(.ziggui_app_window);
const mod = @import("module.zig");
const renderer = @import("renderer");
const views = @import("views");
const sdl_c = @import("sdl_c");

/// The calls an `AppWindow` makes on its app-typed side (`AppWindowBinding`).
pub const AppWindowVtable = struct {
    const Self = @This();

    /// Builds the window's view tree.
    ///
    /// - `binding`: the window's binding.
    /// - Returns: the tree.
    build: *const fn (binding: *anyopaque) views.View,

    /// Asks whether the window may close.
    ///
    /// - `binding`: the window's binding.
    /// - `window`: the window.
    /// - Returns: true to close it.
    should_close: *const fn (binding: *anyopaque, window: views.WindowId) bool,

    /// Tells the app the window is closing.
    ///
    /// - `binding`: the window's binding.
    /// - `window`: the window.
    closed: *const fn (binding: *anyopaque, window: views.WindowId) void,

    /// Tells the app the window took or lost the keyboard.
    ///
    /// - `binding`: the window's binding.
    /// - `window`: the window.
    /// - `gained`: whether it took it.
    focus_changed: *const fn (binding: *anyopaque, window: views.WindowId, gained: bool) void,

    /// Hands the app a file dropped on the window.
    ///
    /// - `binding`: the window's binding.
    /// - `window`: the window.
    /// - `path`: the file's path.
    /// - Returns: true when the window's handler took it, false to hand it to the app's.
    dropped: *const fn (binding: *anyopaque, window: views.WindowId, path: []const u8) bool,

    /// Frees the binding.
    ///
    /// - `binding`: the window's binding.
    /// - `allocator`: what made it.
    destroy: *const fn (binding: *anyopaque, allocator: std.mem.Allocator) void,
};

/// The app-typed side of a window: its state, body and specification,
/// behind `vtable` for the untyped `AppWindow`.
///
/// - `AppState`: the window's state type.
/// - Returns: the binding type.
pub fn AppWindowBinding(comptime AppState: type) type {
    return struct {
        const Self = @This();

        /// The window's state, app-owned.
        state: *AppState,
        /// Builds its view tree.
        ///
        /// - Returns: the tree.
        body: *const fn (*AppState) views.View,
        /// How it was opened, and its handlers.
        specification: mod.WindowSpecification(AppState),

        /// The calls over this binding.
        pub const vtable: AppWindowVtable = .{
            .build = Self.build,
            .should_close = Self.shouldClose,
            .closed = Self.closed,
            .focus_changed = Self.focusChanged,
            .dropped = Self.dropped,
            .destroy = Self.destroy,
        };

        /// The untyped part of the specification, with what it leaves to the
        /// app's configuration filled in.
        ///
        /// - `self`: the binding.
        /// - `config`: the app's configuration.
        /// - Returns: the shape.
        pub fn shape(self: *const Self, config: mod.AppConfig) AppWindowShape {
            const specification = self.specification;
            return .{
                .title = specification.title,
                .width = specification.width,
                .height = specification.height,
                .min_width = specification.min_width,
                .min_height = specification.min_height,
                .place = specification.place,
                .resizable = specification.resizable,
                .unified_titlebar = specification.unified_titlebar orelse config.unified_titlebar,
                .custom_titlebar = specification.custom_titlebar orelse config.custom_titlebar,
                .drag_band = specification.drag_band orelse config.drag_band,
            };
        }

        /// Calls `body` with the state.
        ///
        /// - `binding`: the binding.
        /// - Returns: the tree.
        fn build(binding: *anyopaque) views.View {
            const self: *Self = @ptrCast(@alignCast(binding));
            return self.body(self.state);
        }

        /// Calls `should_close`, true without one.
        ///
        /// - `binding`: the binding.
        /// - `window`: the window.
        /// - Returns: true to close.
        fn shouldClose(binding: *anyopaque, window: views.WindowId) bool {
            const self: *Self = @ptrCast(@alignCast(binding));
            const handler = self.specification.should_close orelse return true;
            return handler(self.state, window);
        }

        /// Calls `closed`.
        ///
        /// - `binding`: the binding.
        /// - `window`: the window.
        fn closed(binding: *anyopaque, window: views.WindowId) void {
            const self: *Self = @ptrCast(@alignCast(binding));
            if (self.specification.closed) |handler| handler(self.state, window);
        }

        /// Calls `focus_changed`.
        ///
        /// - `binding`: the binding.
        /// - `window`: the window.
        /// - `gained`: whether it took the keyboard.
        fn focusChanged(binding: *anyopaque, window: views.WindowId, gained: bool) void {
            const self: *Self = @ptrCast(@alignCast(binding));
            if (self.specification.focus_changed) |handler| handler(self.state, window, gained);
        }

        /// Calls `dropped`.
        ///
        /// - `binding`: the binding.
        /// - `window`: the window.
        /// - `path`: the file.
        /// - Returns: true when there was a handler.
        fn dropped(binding: *anyopaque, window: views.WindowId, path: []const u8) bool {
            const self: *Self = @ptrCast(@alignCast(binding));
            const handler = self.specification.dropped orelse return false;
            handler(self.state, window, path);
            return true;
        }

        /// Frees the binding.
        ///
        /// - `binding`: the binding.
        /// - `allocator`: what made it.
        fn destroy(binding: *anyopaque, allocator: std.mem.Allocator) void {
            const self: *Self = @ptrCast(@alignCast(binding));
            allocator.destroy(self);
        }
    };
}

/// The parts of a window's specification that do not depend on the app's
/// state type, as `AppWindow.create` takes them.
pub const AppWindowShape = struct {
    const Self = @This();

    /// The title.
    title: []const u8,
    /// The width in points, without a place.
    width: u32,
    /// The height in points, without a place.
    height: u32,
    /// The narrowest (0 for none).
    min_width: u32,
    /// The shortest (0 for none).
    min_height: u32,
    /// Where it reopens, or null.
    place: ?views.WindowPlace,
    /// Whether it resizes.
    resizable: bool,
    /// macOS: a unified title bar.
    unified_titlebar: bool,
    /// Off macOS: a drawn title bar (borderless, with resize edges).
    custom_titlebar: bool,
    /// The drag strip's height.
    drag_band: f32,
};

/// A window opened at run time, heap-allocated (its painter points into it).
/// The loop draws it each pass and routes its events to its own regions,
/// hover, press and focus; `App` opens, closes and finds them.
pub const AppWindow = struct {
    const Self = @This();

    /// Owns the window, its buffers and its binding.
    allocator: std.mem.Allocator,
    /// The window's identifier (its SDL window number).
    id: views.WindowId,
    /// The SDL window.
    window: *sdl_c.SDL_Window,
    /// The window's GPU backend, or null for the software path.
    gpu_backend: ?mod.Gpu = null,
    /// The software path's renderer, or null on the GPU path.
    sdl_renderer: ?*sdl_c.SDL_Renderer = null,
    /// The app-typed side (`AppWindowBinding`).
    binding: *anyopaque,
    /// The calls on it.
    vtable: *const AppWindowVtable,
    /// The title, NUL-terminated for SDL.
    title: [:0]u8,
    /// Draws its frames.
    painter: mod.WindowPainter(anyopaque) = undefined,
    /// Each frame's arena.
    frame_arena: std.heap.ArenaAllocator,
    /// The arena of frames drawn from the live-resize watch.
    resize_arena: std.heap.ArenaAllocator,
    /// The tap regions of a frame drawn from the live-resize watch.
    resize_hits: std.ArrayList(views.HitRegion) = .empty,
    /// The scroll regions of a frame drawn from the live-resize watch.
    resize_scrolls: std.ArrayList(views.ScrollRegion) = .empty,
    /// The software path's streaming texture.
    texture: ?*sdl_c.SDL_Texture = null,
    /// The texture's width, in pixels.
    texture_width: c_int = 0,
    /// The texture's height, in pixels.
    texture_height: c_int = 0,
    /// The software path's framebuffer.
    framebuffer: renderer.Framebuffer = .empty,
    /// The software path's RGBA pixels.
    rgba: []u8 = &.{},
    /// The tap regions of its last frame (arena-backed).
    hits: std.ArrayList(views.HitRegion) = .empty,
    /// The scroll regions of its last frame (arena-backed).
    scrolls: std.ArrayList(views.ScrollRegion) = .empty,
    /// The `onHover` regions of its last frame (arena-backed).
    hover_regions: std.ArrayList(views.HoverRegion) = .empty,
    /// The focus regions of its last frame (arena-backed).
    focus_regions: std.ArrayList(views.FocusRegion) = .empty,
    /// The pointer over it, in points, or null when it is elsewhere.
    hover_point: ?renderer.Point = null,
    /// Where the primary button went down in it, while held.
    press_point: ?renderer.Point = null,
    /// Logical points to design points, as its frames draw (`App.event_scale` for the main window).
    event_scale: f32 = 1,
    /// Its frame when last neither maximized, minimized nor full screen.
    restored_frame: ?mod.WindowFrame = null,
    /// Closed (`App.dismissWindow`): hidden, drawn no more, freed by the loop's next pass.
    closing: bool = false,
    /// The drag strip's height (its hit test).
    drag_band: f32 = 0,
    /// The resize edges' width with a drawn title bar (its hit test).
    resize_edge: f32 = 0,

    /// Opens the window: creates it at its place or size, decorates it,
    /// gives it a GPU backend (else a software renderer) and starts its text
    /// input and live-resize redraw. On failure nothing is left open and the
    /// binding is freed.
    ///
    /// - `resources`: the loop's resources.
    /// - `shape`: its size, place and chrome.
    /// - `binding`: the app-typed side, which the window then owns.
    /// - `vtable`: the calls on `binding`.
    /// - Returns: the window, which `destroy` frees; propagates SDL and allocation failure.
    pub fn create(resources: *const mod.WindowResources, shape: AppWindowShape, binding: *anyopaque, vtable: *const AppWindowVtable) !*Self {
        log.debug("{s}:{d} :: {s}", .{ @src().file, @src().line, @src().fn_name });
        const allocator = resources.allocator;
        errdefer vtable.destroy(binding, allocator);
        const title = try allocator.dupeSentinel(u8, shape.title, 0);
        errdefer allocator.free(title);
        const self = try allocator.create(Self);
        errdefer allocator.destroy(self);

        const custom = shape.custom_titlebar and mod.os_tag != .macos;
        const size = Self.openingSize(shape);
        const flags = sdl_c.SDL_WINDOW_HIGH_PIXEL_DENSITY | (if (shape.resizable) sdl_c.SDL_WINDOW_RESIZABLE else 0) | (if (custom) sdl_c.SDL_WINDOW_BORDERLESS else 0);
        const window = sdl_c.SDL_CreateWindow(title.ptr, @intCast(size[0]), @intCast(size[1]), flags) orelse {
            std.log.err("SDL_CreateWindow failed: {s}", .{sdl_c.SDL_GetError()});
            return mod.AppError.SdlInit;
        };
        errdefer sdl_c.SDL_DestroyWindow(window);
        self.* = .{
            .allocator = allocator,
            .id = views.WindowId.fromNumber(sdl_c.SDL_GetWindowID(window)),
            .window = window,
            .binding = binding,
            .vtable = vtable,
            .title = title,
            .frame_arena = std.heap.ArenaAllocator.init(allocator),
            .resize_arena = std.heap.ArenaAllocator.init(allocator),
            .drag_band = shape.drag_band,
            .resize_edge = if (custom) mod.WindowHitTest.custom_resize_edge else 0,
        };
        errdefer self.resize_arena.deinit();
        errdefer self.frame_arena.deinit();

        self.gpu_backend = if (resources.gpu) mod.Gpu.init(allocator, window) else null;
        errdefer if (self.gpu_backend) |*gpu| gpu.deinit();
        if (self.gpu_backend == null) {
            self.sdl_renderer = sdl_c.SDL_CreateRenderer(window, null) orelse {
                std.log.err("SDL_CreateRenderer failed: {s}", .{sdl_c.SDL_GetError()});
                return mod.AppError.SdlInit;
            };
        }
        // Nothing below fails.
        self.decorate(shape, resources.config);
        _ = sdl_c.SDL_StartTextInput(window);
        self.painter = .{
            .allocator = allocator,
            .window = window,
            .sdl_renderer = self.sdl_renderer,
            .gpu_backend = if (self.gpu_backend) |*gpu| gpu else null,
            .cache = resources.cache,
            .icon_cache = resources.icon_cache,
            .config = resources.config,
            .state = binding,
            .body = vtable.build,
            .hover = &self.hover_point,
            .event_scale = &self.event_scale,
            .press = &self.press_point,
            .hover_regions = &self.hover_regions,
            .focus_regions = &self.focus_regions,
            .texture = &self.texture,
            .texture_width = &self.texture_width,
            .texture_height = &self.texture_height,
            .framebuffer = &self.framebuffer,
            .rgba = &self.rgba,
            .raster_pool = resources.raster_pool,
            .perf_frequency = resources.perf_frequency,
            .statistics = resources.statistics,
            .resize_arena = &self.resize_arena,
            .resize_hits = &self.resize_hits,
            .resize_scrolls = &self.resize_scrolls,
            .window_number = self.id.number(),
            .minimum_width = shape.min_width,
            .minimum_height = shape.min_height,
        };
        _ = sdl_c.SDL_AddEventWatch(mod.WindowPainter(anyopaque).resizeWatch, &self.painter);
        _ = sdl_c.SDL_RaiseWindow(window);
        return self;
    }

    /// Closes the window for good: its redraw, frames, renderer, SDL window
    /// and binding go, and what the focus and build scope kept of it.
    ///
    /// - `self`: the window.
    pub fn destroy(self: *Self) void {
        log.debug("{s}:{d} :: {s}", .{ @src().file, @src().line, @src().fn_name });
        const allocator = self.allocator;
        sdl_c.SDL_RemoveEventWatch(mod.WindowPainter(anyopaque).resizeWatch, &self.painter);
        views.BuildScope.shared().forgetWindow(self.id.number());
        views.Focus.shared().forgetWindow(self.id.number());
        views.PickerMenu.shared().forgetWindow(self.id.number());
        views.TextContextMenu.shared().forgetWindow(self.id.number());
        _ = sdl_c.SDL_StopTextInput(self.window);
        self.resize_arena.deinit();
        self.frame_arena.deinit();
        if (self.rgba.len > 0) allocator.free(self.rgba);
        self.framebuffer.deinit();
        if (self.texture) |texture| sdl_c.SDL_DestroyTexture(texture);
        if (self.sdl_renderer) |sdl_renderer| sdl_c.SDL_DestroyRenderer(sdl_renderer);
        if (self.gpu_backend) |*gpu| gpu.deinit();
        sdl_c.SDL_DestroyWindow(self.window);
        self.vtable.destroy(self.binding, allocator);
        allocator.free(self.title);
        allocator.destroy(self);
    }

    /// Draws one frame, unless the window is closing, hidden, minimized or
    /// covered: its regions are this frame's afterwards.
    ///
    /// - `self`: the window.
    /// - Returns: true when a frame was presented.
    pub fn draw(self: *Self) bool {
        if (self.closing) return false;
        const flags = sdl_c.SDL_GetWindowFlags(self.window);
        if ((flags & (sdl_c.SDL_WINDOW_HIDDEN | sdl_c.SDL_WINDOW_MINIMIZED | sdl_c.SDL_WINDOW_OCCLUDED)) != 0) return false;
        self.hits = .empty;
        self.scrolls = .empty;
        return self.painter.draw(&self.frame_arena, &self.hits, &self.scrolls);
    }

    /// Brings an SDL event coordinate (logical points) into the design points
    /// the window's regions live in.
    ///
    /// - `self`: the window.
    /// - `x`: the event's x.
    /// - `y`: the event's y.
    /// - Returns: the point.
    pub fn eventPoint(self: *const Self, x: f32, y: f32) renderer.Point {
        return .{ .x = x * self.event_scale, .y = y * self.event_scale };
    }

    /// Records the window's frame as its restored one, unless it is
    /// maximized, minimized or full screen (as it opens, moves and resizes).
    ///
    /// - `self`: the window.
    pub fn noteFrame(self: *Self) void {
        const flags = sdl_c.SDL_GetWindowFlags(self.window);
        if ((flags & (sdl_c.SDL_WINDOW_MAXIMIZED | sdl_c.SDL_WINDOW_MINIMIZED | sdl_c.SDL_WINDOW_FULLSCREEN)) != 0) return;
        self.restored_frame = Self.currentFrame(self.window) orelse return;
    }

    /// The window's place to save: where it is and how big (where it was,
    /// while maximized, minimized or full screen) and whether it is maximized.
    ///
    /// - `self`: the window.
    /// - Returns: the place; null when SDL cannot say.
    pub fn place(self: *const Self) ?views.WindowPlace {
        const flags = sdl_c.SDL_GetWindowFlags(self.window);
        const frame = blk: {
            if ((flags & (sdl_c.SDL_WINDOW_MAXIMIZED | sdl_c.SDL_WINDOW_MINIMIZED | sdl_c.SDL_WINDOW_FULLSCREEN)) != 0) {
                if (self.restored_frame) |restored| break :blk restored;
            }
            break :blk Self.currentFrame(self.window) orelse return null;
        };
        return .{ .x = frame.x, .y = frame.y, .width = frame.width, .height = frame.height, .maximized = (flags & sdl_c.SDL_WINDOW_MAXIMIZED) != 0 };
    }

    /// Changes the window's title.
    ///
    /// - `self`: the window.
    /// - `title`: the new title (copied); kept as it was when it cannot be copied.
    pub fn setTitle(self: *Self, title: []const u8) void {
        const copy = self.allocator.dupeSentinel(u8, title, 0) catch |err| {
            log.warn("window title not changed: {s}", .{@errorName(err)});
            return;
        };
        self.allocator.free(self.title);
        self.title = copy;
        _ = sdl_c.SDL_SetWindowTitle(self.window, copy.ptr);
    }

    /// Reports whether the window shows: open, not closing, not hidden.
    ///
    /// - `self`: the window.
    /// - Returns: true when it shows.
    pub fn isVisible(self: *const Self) bool {
        return !self.closing and (sdl_c.SDL_GetWindowFlags(self.window) & sdl_c.SDL_WINDOW_HIDDEN) == 0;
    }

    /// The width and height a window opens at: its place's size (no smaller
    /// than the minimums, no larger than `AppConfig.max_restored_size`), else
    /// its own, each at least 1.
    ///
    /// - `shape`: the window's shape.
    /// - Returns: the width and height, in points.
    pub fn openingSize(shape: AppWindowShape) [2]u32 {
        const wanted_width = if (shape.place) |saved| saved.width else shape.width;
        const wanted_height = if (shape.place) |saved| saved.height else shape.height;
        return .{
            std.math.clamp(wanted_width, std.math.clamp(shape.min_width, 1, mod.AppConfig.max_restored_size), mod.AppConfig.max_restored_size),
            std.math.clamp(wanted_height, std.math.clamp(shape.min_height, 1, mod.AppConfig.max_restored_size), mod.AppConfig.max_restored_size),
        };
    }

    /// Applies the minimum size, the remembered place (while a display shows
    /// it), maximized, the macOS unified title bar, the drag strip and
    /// resize edges, and the app's icon.
    ///
    /// - `self`: the window.
    /// - `shape`: its chrome.
    /// - `config`: the app's configuration, for the icon.
    fn decorate(self: *Self, shape: AppWindowShape, config: mod.AppConfig) void {
        const window = self.window;
        if (shape.min_width > 0 and shape.min_height > 0) _ = sdl_c.SDL_SetWindowMinimumSize(window, @intCast(@min(shape.min_width, std.math.maxInt(c_int))), @intCast(@min(shape.min_height, std.math.maxInt(c_int))));
        if (shape.place) |saved| {
            const size = Self.openingSize(shape);
            const frame: mod.WindowFrame = .{ .x = saved.x, .y = saved.y, .width = size[0], .height = size[1] };
            if (Self.onSomeDisplay(frame)) _ = sdl_c.SDL_SetWindowPosition(window, saved.x, saved.y);
        }
        // Before maximizing: the frame it returns to when restored.
        self.noteFrame();
        if (shape.place) |saved| if (saved.maximized) {
            _ = sdl_c.SDL_MaximizeWindow(window);
        };
        if (shape.unified_titlebar and mod.os_tag == .macos) mod.Cocoa.unifyTitlebar(window);
        if (self.drag_band > 0 or self.resize_edge > 0) _ = sdl_c.SDL_SetWindowHitTest(window, Self.hitTest, self);
        if (config.icon) |icon| {
            if (icon.surface()) |surface| {
                _ = sdl_c.SDL_SetWindowIcon(window, surface);
                sdl_c.SDL_DestroySurface(surface);
            }
        } else if (config.icon_png) |bytes| {
            if (!mod.Win32.hasIconResource()) {
                const io = sdl_c.SDL_IOFromConstMem(bytes.ptr, bytes.len);
                if (sdl_c.SDL_LoadPNG_IO(io, true)) |surface| {
                    _ = sdl_c.SDL_SetWindowIcon(window, surface);
                    sdl_c.SDL_DestroySurface(surface);
                } else log.info("icon_png not loaded ({s})", .{sdl_c.SDL_GetError()});
            }
        }
    }

    /// The window's SDL hit test: its drag strip and, with a drawn title
    /// bar, its resize edges, decided by `views.WindowHitArea` over its own
    /// last frame's regions (as `WindowHitTest` does for the main window).
    ///
    /// - `window`: the SDL window.
    /// - `area`: the point, in logical window points.
    /// - `userdata`: the `AppWindow`.
    /// - Returns: what a press there does.
    fn hitTest(window: ?*sdl_c.SDL_Window, area: [*c]const sdl_c.SDL_Point, userdata: ?*anyopaque) callconv(.c) sdl_c.SDL_HitTestResult {
        const self: *Self = @ptrCast(@alignCast(userdata.?));
        const point = self.eventPoint(@floatFromInt(area.*.x), @floatFromInt(area.*.y));
        var width: c_int = 0;
        var height: c_int = 0;
        if (window) |pressed| _ = sdl_c.SDL_GetWindowSize(pressed, &width, &height);
        const flags: sdl_c.SDL_WindowFlags = if (window) |pressed| sdl_c.SDL_GetWindowFlags(pressed) else 0;
        const maximized = (flags & sdl_c.SDL_WINDOW_MAXIMIZED) != 0;
        const size = self.eventPoint(@floatFromInt(width), @floatFromInt(height));
        const hit_area: views.WindowHitArea = .{
            .size = .{ .width = size.x, .height = size.y },
            .drag_band = self.drag_band,
            .resize_edge = if (maximized) 0 else self.resize_edge,
            .hits = self.hits.items,
            .menu_open = views.TextContextMenu.shared().isOpenIn(self.id.number()),
            .fullscreen = (flags & sdl_c.SDL_WINDOW_FULLSCREEN) != 0,
        };
        return switch (hit_area.at(point)) {
            .normal => sdl_c.SDL_HITTEST_NORMAL,
            .draggable => sdl_c.SDL_HITTEST_DRAGGABLE,
            .resizeTopLeft => sdl_c.SDL_HITTEST_RESIZE_TOPLEFT,
            .resizeTop => sdl_c.SDL_HITTEST_RESIZE_TOP,
            .resizeTopRight => sdl_c.SDL_HITTEST_RESIZE_TOPRIGHT,
            .resizeRight => sdl_c.SDL_HITTEST_RESIZE_RIGHT,
            .resizeBottomRight => sdl_c.SDL_HITTEST_RESIZE_BOTTOMRIGHT,
            .resizeBottom => sdl_c.SDL_HITTEST_RESIZE_BOTTOM,
            .resizeBottomLeft => sdl_c.SDL_HITTEST_RESIZE_BOTTOMLEFT,
            .resizeLeft => sdl_c.SDL_HITTEST_RESIZE_LEFT,
        };
    }

    /// `window`'s frame as it is now, in points.
    ///
    /// - `window`: the window.
    /// - Returns: the frame; null when SDL cannot say.
    fn currentFrame(window: *sdl_c.SDL_Window) ?mod.WindowFrame {
        var x: c_int = 0;
        var y: c_int = 0;
        var width: c_int = 0;
        var height: c_int = 0;
        if (!sdl_c.SDL_GetWindowPosition(window, &x, &y)) return null;
        if (!sdl_c.SDL_GetWindowSize(window, &width, &height)) return null;
        return .{ .x = x, .y = y, .width = @intCast(@max(width, 0)), .height = @intCast(@max(height, 0)) };
    }

    /// Whether enough of `frame` falls inside some display's usable area to grab.
    ///
    /// - `frame`: the window's frame, in points.
    /// - Returns: true when a display shows it.
    fn onSomeDisplay(frame: mod.WindowFrame) bool {
        var count: c_int = 0;
        const displays = sdl_c.SDL_GetDisplays(&count) orelse return false;
        defer sdl_c.SDL_free(displays);
        for (displays[0..@intCast(count)]) |display| {
            var bounds: sdl_c.SDL_Rect = undefined;
            if (!sdl_c.SDL_GetDisplayUsableBounds(display, &bounds)) continue;
            const usable: mod.WindowFrame = .{ .x = bounds.x, .y = bounds.y, .width = @intCast(@max(bounds.w, 0)), .height = @intCast(@max(bounds.h, 0)) };
            if (frame.overlaps(usable, 100)) return true;
        }
        return false;
    }
};

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    std.testing.refAllDecls(AppWindow);
}

test "a window opens at its place's size, never below its minimums or past the cap" {
    const base: AppWindowShape = .{ .title = "Project", .width = 1280, .height = 800, .min_width = 900, .min_height = 560, .place = null, .resizable = true, .unified_titlebar = false, .custom_titlebar = false, .drag_band = 0 };
    try std.testing.expectEqual([2]u32{ 1280, 800 }, AppWindow.openingSize(base));
    var placed = base;
    placed.place = .{ .x = 10, .y = 20, .width = 600, .height = 9000 };
    try std.testing.expectEqual([2]u32{ 900, 9000 }, AppWindow.openingSize(placed));
    placed.place = .{ .x = 0, .y = 0, .width = std.math.maxInt(u32), .height = 0 };
    try std.testing.expectEqual([2]u32{ mod.AppConfig.max_restored_size, 560 }, AppWindow.openingSize(placed));
}

test "a binding calls its specification's handlers, and closes without one" {
    const Project = struct {
        const Self = @This();

        /// Whether a close request is let through.
        closes: bool = false,
        /// How many times the window was told it closed.
        closed: u32 = 0,
        /// How many path bytes were dropped on it.
        dropped: usize = 0,

        /// Nothing to show.
        ///
        /// - `self`: the project.
        /// - Returns: the window's view.
        fn body(self: *Self) views.View {
            _ = self;
            return views.Empty();
        }

        /// Answers a close request as `closes` says.
        ///
        /// - `self`: the project.
        /// - `window`: the window asked about.
        /// - Returns: whether it may close.
        fn shouldClose(self: *Self, window: views.WindowId) bool {
            _ = window;
            return self.closes;
        }

        /// Counts the window's closing.
        ///
        /// - `self`: the project.
        /// - `window`: the window that closed.
        fn wasClosed(self: *Self, window: views.WindowId) void {
            _ = window;
            self.closed += 1;
        }

        /// Counts a dropped file's path.
        ///
        /// - `self`: the project.
        /// - `window`: the window it was dropped on.
        /// - `path`: the file's path.
        fn drop(self: *Self, window: views.WindowId, path: []const u8) void {
            _ = window;
            self.dropped += path.len;
        }
    };
    var project: Project = .{};
    const Binding = AppWindowBinding(Project);
    var binding: Binding = .{ .state = &project, .body = Project.body, .specification = .{ .should_close = Project.shouldClose, .closed = Project.wasClosed, .dropped = Project.drop } };
    const window = views.WindowId.fromNumber(3);
    try std.testing.expect(!Binding.vtable.should_close(&binding, window));
    project.closes = true;
    try std.testing.expect(Binding.vtable.should_close(&binding, window));
    Binding.vtable.closed(&binding, window);
    try std.testing.expectEqual(@as(u32, 1), project.closed);
    try std.testing.expect(Binding.vtable.dropped(&binding, window, "/tmp/a"));
    try std.testing.expectEqual(@as(usize, 6), project.dropped);
    Binding.vtable.focus_changed(&binding, window, true);

    var plain: Binding = .{ .state = &project, .body = Project.body, .specification = .{} };
    try std.testing.expect(Binding.vtable.should_close(&plain, window));
    try std.testing.expect(!Binding.vtable.dropped(&plain, window, "/tmp/a"));
    const shape = plain.shape(.{ .unified_titlebar = true, .drag_band = 12 });
    try std.testing.expect(shape.unified_titlebar);
    try std.testing.expectEqual(@as(f32, 12), shape.drag_band);
}
