//! The event loop `App.run` drives: SDL's start-up, the main window (and the
//! optional popover window), the per-frame build, raster and present, the
//! event dispatch, and the idle and busy waits between frames.

const std = @import("std");
const log = std.log.scoped(.ziggui_event_loop);
const mod = @import("module.zig");
const renderer = @import("renderer");
const views = @import("views");
const sdl_c = @import("sdl_c");

/// Rolling per-second render-time accumulator (see `App.setFrameLog`).
const FrameStatistics = struct {
    const Self = @This();

    /// Frames since the last report.
    count: u32 = 0,
    /// Their summed render time.
    sum_ns: u64 = 0,
    /// The longest of them.
    max_ns: u64 = 0,
    /// When the last report printed (SDL ticks).
    last_report_ms: u64 = 0,

    /// Adds one frame's render time, printing a report about once a second.
    ///
    /// - `self`: the log.
    /// - `elapsed_ns`: the frame's render time, in nanoseconds.
    /// - `now_ms`: the time now, in milliseconds.
    fn record(self: *Self, elapsed_ns: u64, now_ms: u64) void {
        self.count += 1;
        self.sum_ns += elapsed_ns;
        if (elapsed_ns > self.max_ns) self.max_ns = elapsed_ns;
        if (self.last_report_ms == 0) self.last_report_ms = now_ms;
        if (now_ms - self.last_report_ms >= 1000 and self.count > 0) {
            const last_ms = @as(f64, @floatFromInt(elapsed_ns)) / 1.0e6;
            const average_ms = @as(f64, @floatFromInt(self.sum_ns)) / @as(f64, @floatFromInt(self.count)) / 1.0e6;
            const max_ms = @as(f64, @floatFromInt(self.max_ns)) / 1.0e6;
            Self.print("[ziggui] render: last {d:.2}ms  avg {d:.2}ms  max {d:.2}ms  ({d} frames, {d:.0} fps-equiv)\n", .{
                last_ms, average_ms, max_ms, self.count, if (average_ms > 0) 1000.0 / average_ms else 0,
            });
            self.count = 0;
            self.sum_ns = 0;
            self.max_ns = 0;
            self.last_report_ms = now_ms;
        }
    }

    /// Writes a line of the frame log (`ZIGGUI_FRAME_LOG`) to standard error,
    /// whatever the build's log level, since the log is asked for.
    ///
    /// - `format`: the line's format string.
    /// - `args`: the values it formats.
    fn print(comptime format: []const u8, args: anytype) void {
        var buffer: [256]u8 = undefined;
        var stderr = std.Io.File.stderr().writerStreaming(std.Io.Threaded.global_single_threaded.io(), &buffer);
        stderr.interface.print(format, args) catch |err| return log.warn("frame log not written: {s}", .{@errorName(err)});
        stderr.interface.flush() catch |err| log.warn("frame log not written: {s}", .{@errorName(err)});
    }
};

/// A wheel event's sideways and vertical deltas.
const WheelDelta = struct {
    const Self = @This();

    /// Sideways lines, positive = to the right.
    x: f32,
    /// Vertical lines, positive = away from the user.
    y: f32,
};

/// Everything one `draw` needs for one window (the main window or the popover window),
/// shared by the main loop and the resize watch (which run on the same
/// thread, never concurrently).
///
/// - `AppState`: the app's state type.
/// - Returns: the frame type.
fn WindowFrame(comptime AppState: type) type {
    return struct {
        const Self = @This();

        /// Owns the pixel buffers.
        allocator: std.mem.Allocator,
        /// The window drawn into.
        window: *sdl_c.SDL_Window,
        /// The window's SDL renderer, or null when it draws through `gpu_backend`.
        sdl_renderer: ?*sdl_c.SDL_Renderer,
        /// The window's GPU backend, or null for the software path.
        gpu_backend: ?*mod.Gpu,
        /// The text glyphs, shared by the windows.
        cache: *renderer.GlyphCache,
        /// The icon glyphs, shared by the windows.
        icon_cache: *renderer.GlyphCache,
        /// The window and rendering configuration.
        config: mod.AppConfig,
        /// The app's state, handed to the bodies.
        state: *AppState,
        /// Builds the main window's tree.
        ///
        /// - Returns: the view tree.
        body: *const fn (*AppState) views.View,
        /// Non-null for a popover window frame: that body replaces the main window's.
        ///
        /// - Returns: the popover window's view tree.
        popover_body: ?*const fn (*AppState) views.View = null,
        /// Where this frame's hover point lives (main window or popover window).
        hover: ?*?renderer.Point = null,
        /// Where this window's event scale goes as it draws (`App.event_scale`,
        /// `PopoverWindow.event_scale`): each window converts its own events.
        event_scale: *f32,
        /// Where this frame's press point lives (the main window only).
        press: ?*?renderer.Point = null,
        /// Where this frame's `onHover` regions go (the main window only).
        hover_regions: ?*std.ArrayList(views.HoverRegion) = null,
        /// Resize the window to the view tree's content height each frame
        /// (the popover window: no scrollbars, like Swift's auto-sizing popover window).
        auto_height: bool = false,
        /// Transparent popover window frame: clear to alpha 0 and paint a translucent
        /// rounded background, so corners reveal the desktop behind it.
        transparent: bool = false,
        /// Collect this frame's `VideoPlayer` regions and put the platform
        /// players' pictures behind them (the main window, where the OS can).
        presents_video: bool = false,
        /// Collect this frame's `NativeView` regions and place the app's
        /// platform views over them (the main window, where the OS can).
        presents_native: bool = false,
        /// The software path's streaming texture, made again when the size changes.
        texture: *?*sdl_c.SDL_Texture,
        /// The width `texture` was made at.
        texture_width: *c_int,
        /// The height `texture` was made at.
        texture_height: *c_int,
        // Persistent pixel buffers reused across frames (realloc only on resize),
        // so steady-state frames allocate no per-frame framebuffer/RGBA scratch.
        /// The software path's framebuffer.
        framebuffer: *renderer.Framebuffer,
        /// The software path's RGBA pixels, uploaded to `texture`.
        rgba: *[]u8,
        /// The workers the software path rasterizes with, or null for the UI thread alone.
        raster_pool: ?*renderer.WorkerPool,
        /// SDL's performance counter ticks a second, for timing frames.
        perf_frequency: u64,
        /// Where each frame's render time is recorded (`App.setFrameLog`).
        statistics: *FrameStatistics,
        /// The arena frames drawn during a live resize use.
        resize_arena: *std.heap.ArenaAllocator,
        /// Receives the hit regions of frames drawn during a live resize.
        resize_hits: *std.ArrayList(views.HitRegion),
        /// Receives the scroll regions of frames drawn during a live resize.
        resize_scrolls: *std.ArrayList(views.ScrollRegion),

        /// Build, rasterize and present one frame into `frame_arena`, recording
        /// hit/scroll regions into the given lists. Returns false (no present) if
        /// the window is hidden or has a degenerate size.
        ///
        /// - `self`: the window's frame.
        /// - `frame_arena`: the frame's arena, reset here.
        /// - `hits`: receives the frame's hit regions.
        /// - `scrolls`: receives the frame's scroll regions.
        /// - Returns: true when a frame was presented.
        fn draw(
            self: *Self,
            frame_arena: *std.heap.ArenaAllocator,
            hits: *std.ArrayList(views.HitRegion),
            scrolls: *std.ArrayList(views.ScrollRegion),
        ) bool {
            const app = mod.App.shared();
            if ((sdl_c.SDL_GetWindowFlags(self.window) & sdl_c.SDL_WINDOW_HIDDEN) != 0) return false;
            // Logical size (points) drives layout; pixel size drives the
            // framebuffer so output is crisp on Retina. Their ratio is the scale.
            var logical_width: c_int = 0;
            var logical_height: c_int = 0;
            _ = sdl_c.SDL_GetWindowSize(self.window, &logical_width, &logical_height);
            var pixel_width: c_int = 0;
            var pixel_height: c_int = 0;
            _ = sdl_c.SDL_GetWindowSizeInPixels(self.window, &pixel_width, &pixel_height);
            if (logical_width <= 0 or logical_height <= 0 or pixel_width <= 0 or pixel_height <= 0) return false;
            const start_counter = sdl_c.SDL_GetPerformanceCounter();
            const float_pixel_width: f32 = @floatFromInt(pixel_width);
            const float_pixel_height: f32 = @floatFromInt(pixel_height);
            // `display_scale` is the OS-honored content scale: it folds the HiDPI
            // backing density AND the user's display-scale setting (Windows
            // 125/150/200%, fractional scaling on Linux). The earlier `pw/lw`
            // captured only the backing density, so non-100% OS scaling was
            // ignored everywhere except macOS (where the two coincide). We lay the
            // UI out in `device_pixels / display_scale` design points and scale
            // each ×display_scale, so a control keeps its physical size on any
            // display. A 0.0 return means SDL couldn't query it: fall back to 1.
            const display_scale = sdl_c.SDL_GetWindowDisplayScale(self.window);
            const base_scale: f32 = if (display_scale > 0) display_scale else 1;
            // Supersampling (SSAA): render into a framebuffer `supersample`×
            // larger per axis, then downscale on present. This is the lever that
            // makes text crisp on a low-DPI (100%) display. Capped so the *total*
            // device scale stays ≤ 2: a Retina/HiDPI panel already has the
            // pixels, so we never render it at 4×.
            const supersample: f32 = @max(1, @min(@max(1, self.config.supersample), 2 / base_scale));
            // `scale` is device-pixels-per-design-point (backing × supersample);
            // layout still happens in design points (`base_scale` only), so hit
            // regions and event mapping are unaffected by `supersample`.
            const scale: f32 = base_scale * supersample;
            const point_width = float_pixel_width / base_scale;
            const point_height_in = float_pixel_height / base_scale;
            var point_height = point_height_in;
            // SDL mouse events arrive in logical window points; hit regions live
            // in design points. Convert by pixel_density / display_scale (== 1 on
            // macOS); `supersample` cancels out since it doesn't change the
            // design space.
            const pixel_density = float_pixel_width / @as(f32, @floatFromInt(logical_width));
            self.event_scale.* = pixel_density / base_scale;
            // The framebuffer/scene is the oversampled device size; present
            // downscales it to the window's actual pixel size.
            var scaled_width: u32 = @intFromFloat(@round(float_pixel_width * supersample));
            var scaled_height: u32 = @intFromFloat(@round(float_pixel_height * supersample));

            // Frame clock for time-based UI (auto-hiding scrollbars, etc.), and
            // the display's refresh, which animating views keep pace with. The
            // loop began the frame (`beginFrame`, once a pass, so a second
            // window's draw never clears a request the first made).
            views.FrameClock.shared().setTime(sdl_c.SDL_GetTicks());
            if (sdl_c.SDL_GetCurrentDisplayMode(sdl_c.SDL_GetDisplayForWindow(self.window))) |mode| {
                if (mode.*.refresh_rate > 1) views.FrameClock.shared().setFrameInterval(@intFromFloat(@floor(1000.0 / mode.*.refresh_rate)));
            }

            // Live theme: query the provider (if any) so light/dark switches take
            // effect without a restart. Read it after `body` builds the tree so the
            // framebuffer clear and Context agree with whatever the body painted.
            _ = frame_arena.reset(.retain_capacity);
            const arena = frame_arena.allocator();
            const theme = if (app.theme_provider) |provider| provider() else self.config.theme;
            // Publish the active theme's selection tints so composed constructors
            // (Sidebar/Table/RadioGroup) pick up dark mode and custom accents.
            views.BuildScope.shared().setTheme(theme);
            views.BuildScope.shared().setViewport(point_width, point_height);
            app.caret_drawn = app.caretPhaseOn(sdl_c.SDL_GetTicks());
            views.Focus.shared().setCaretVisible(app.caret_drawn);
            // The popover window's build leaves the frame count the main window's, so a
            // view it drew still takes the events that follow (`ZoomState.contains`).
            if (self.popover_body != null) views.BuildScope.shared().beginPopoverWindow(arena) else views.BuildScope.shared().begin(arena);
            const root = if (self.popover_body) |popover_body| popover_body(self.state) else self.body(self.state);
            views.BuildScope.shared().end();

            // Reset to empty (not clearRetainingCapacity): the previous buffer was
            // arena-allocated and the reset above reclaimed it, so keeping the old
            // pointer would alias freshly handed-out arena memory.
            hits.* = .empty;
            scrolls.* = .empty;
            var overlays: std.ArrayList(views.OverlayRequest) = .empty;
            var context = views.Context.initFull(theme, self.cache, arena, hits, &overlays, null);
            context.scroll_regions = scrolls;
            context.icon_cache = self.icon_cache;
            context.fonts = app.fonts;
            context.hover_point = if (self.hover) |hover| hover.* else null;
            context.press_point = if (self.press) |press| press.* else null;
            if (self.hover_regions) |list| {
                list.* = .empty; // arena-backed, like `hits`
                context.hover_regions = list;
            }
            // Arena-backed like `hits`; a `VideoPlayer` erases its frame and
            // registers it here only when the OS can show a picture behind it.
            var video_regions: std.ArrayList(views.VideoRegion) = .empty;
            if (self.presents_video) context.video_regions = &video_regions;
            // Arena-backed too; a `NativeView` registers its frame here only
            // when the OS can place a platform view over the surface.
            var native_regions: std.ArrayList(views.NativeRegion) = .empty;
            if (self.presents_native) context.native_regions = &native_regions;

            // Auto-height popover window: measure the tree and resize the window to it,
            // clamped to the screen's usable height. Swift's MenuBarExtra popover window
            // sizes itself to its content; matching that keeps the footer
            // visible instead of scrolling inside a fixed frame.
            if (self.auto_height) autoHeight: {
                const measured = views.ViewRenderer.measure(&context, root, .{ .width = point_width, .height = null }) catch break :autoHeight;
                var wanted: f32 = @max(measured.height, 60);
                var bounds: sdl_c.SDL_Rect = undefined;
                const display = sdl_c.SDL_GetDisplayForWindow(self.window);
                if (sdl_c.SDL_GetDisplayUsableBounds(display, &bounds)) wanted = @min(wanted, @as(f32, @floatFromInt(bounds.h)));
                const wanted_points: c_int = @intFromFloat(@round(wanted));
                if (wanted_points == logical_height) break :autoHeight;
                _ = sdl_c.SDL_SetWindowSize(self.window, logical_width, wanted_points);
                var grown_pixel_width: c_int = 0;
                var grown_pixel_height: c_int = 0;
                _ = sdl_c.SDL_GetWindowSizeInPixels(self.window, &grown_pixel_width, &grown_pixel_height);
                if (grown_pixel_width <= 0 or grown_pixel_height <= 0) break :autoHeight;
                point_height = @as(f32, @floatFromInt(grown_pixel_height)) / base_scale;
                scaled_width = @intFromFloat(@round(@as(f32, @floatFromInt(grown_pixel_width)) * supersample));
                scaled_height = @intFromFloat(@round(@as(f32, @floatFromInt(grown_pixel_height)) * supersample));
                // Keep the bottom edge on screen when the popover window grew.
                if (sdl_c.SDL_GetDisplayUsableBounds(display, &bounds)) {
                    var window_x: c_int = 0;
                    var window_y: c_int = 0;
                    if (sdl_c.SDL_GetWindowPosition(self.window, &window_x, &window_y)) {
                        const max_y = bounds.y + bounds.h - wanted_points;
                        if (window_y > max_y) _ = sdl_c.SDL_SetWindowPosition(self.window, window_x, if (max_y < bounds.y) bounds.y else max_y);
                    }
                }
            }

            // Coverage gamma for text: a straight sRGB alpha-blend renders the
            // anti-aliased edge of light glyphs on a dark background too thin
            // (the classic "soft" custom-UI text). Gamma-correcting the coverage
            // restores weight. Dark themes lighten the edge (~0.6 ≈ the
            // gamma-correct result); light themes are left untouched (1.0) since
            // dark-on-light doesn't suffer the same thinning. Both backends apply
            // the same exponent, so software/GPU output stays pixel-matched.
            const dark_ui = theme.colors.window_background.luminance() < 0.5;
            renderer.TextPainter.shared().setGamma(if (dark_ui) 0.6 else 1.0);

            var display_list = renderer.DisplayList.init(arena);
            if (self.transparent) {
                // The frosted NSVisualEffectView behind the SDL content view is
                // the popover window's own chrome (Swift's MenuBarExtra popover). Painting
                // an opaque-ish window-background fill here would cover that
                // frost with a flat gray rectangle, so only the hairline rim is
                // drawn: every other pixel stays transparent and lets the
                // material show through.
                // Appended before renderScaled, which scales only the view's commands, so scale it here.
                // Only macOS has glass behind the window; elsewhere the popover window is a solid card.
                if (mod.os_tag != .macos) display_list.fillRoundedRect(.{ .x = 0, .y = 0, .width = point_width * scale, .height = point_height * scale }, 12 * scale, theme.colors.window_background) catch |err| log.debug("popover window card not drawn [{t}]", .{err});
                display_list.strokeRoundedRect(.{ .x = 0.5 * scale, .y = 0.5 * scale, .width = (point_width - 1) * scale, .height = (point_height - 1) * scale }, 12 * scale, scale, theme.colors.separator) catch |err| log.debug("popover window rim not drawn [{t}]", .{err});
            } else {
                // No background fill command here: the framebuffer's `clear` below paints
                // the window background with a fast @memset, so emitting a full-window
                // fillRoundedRect would just re-rasterize every pixel through the SDF path.
            }
            views.ViewRenderer.renderScaled(&context, root, .{ .x = 0, .y = 0, .width = point_width, .height = point_height }, scale, &display_list) catch |err| log.debug("view tree not drawn [{t}]", .{err});
            // The pictures move with the frame that erased their holes.
            if (self.presents_video) mod.VideoBackend.present(self.window, video_regions.items);
            // Frames the renderer draws under those holes (Windows), where the
            // player cannot show its picture behind the window.
            const underlays: []const mod.VideoUnderlay = if (self.presents_video) mod.VideoBackend.underlays() else &.{};
            // The platform views sit over the surface, so nothing ziggui draws
            // can cover them: an overlay (or the text menu) hides them instead.
            if (self.presents_native) mod.NativeBackend.present(self.window, native_regions.items, overlays.items.len > 0 or views.TextContextMenu.shared().isOpen());
            // Holes must reach the window's compositor as transparency.
            const see_through = self.transparent or video_regions.items.len > 0;

            if (self.gpu_backend) |gpu| {
                // GPU backend: translate + replay the command list on the GPU.
                // `supersample` makes it render the scene oversampled and
                // downscale on the final blit (SSAA), mirroring the software
                // texture path below.
                const clear = if (self.transparent) renderer.Color.transparent else theme.colors.window_background;
                if (!gpu.frame(arena, display_list.commands.items, clear, supersample, underlays, scale)) return false;
            } else {
                // Software backend. Persistent framebuffer + RGBA buffer:
                // reallocated only when the pixel size changes, so a
                // steady-state frame does zero pixel-buffer allocation.
                const sdl_renderer = self.sdl_renderer.?;
                self.framebuffer.ensureSize(self.allocator, scaled_width, scaled_height) catch return false;
                const byte_count: usize = @as(usize, scaled_width) * @as(usize, scaled_height) * 4;
                if (self.rgba.*.len != byte_count) {
                    if (self.rgba.*.len > 0) self.allocator.free(self.rgba.*);
                    self.rgba.* = &.{};
                    self.rgba.* = self.allocator.alloc(u8, byte_count) catch return false;
                }
                // Bands of rows on the pool's workers, each cleared, drawn and
                // converted while in its core's cache: the same image as one thread draws.
                const background = if (self.transparent) renderer.Color.transparent else theme.colors.window_background;
                renderer.ParallelRasterizer.init(arena, self.framebuffer, self.raster_pool).drawFrame(background, display_list.commands.items, self.rgba.*) catch return false;
                for (underlays) |underlay| underlay.composite(self.rgba.*, scaled_width, scaled_height, scale);

                // Debug: ZIGGUI_POPOVER_WINDOW_DUMP=<absolute path> writes the transparent (popover window)
                // frame's RGBA buffer once per size: u32 w, u32 h, then w*h*4
                // bytes. For offline analysis of what the app actually drew.
                if (self.transparent) {
                    if (sdl_c.SDL_getenv("ZIGGUI_POPOVER_WINDOW_DUMP")) |path_sentinel| {
                        const size_key: u64 = @as(u64, @intCast(scaled_width)) << 32 | @as(u64, @intCast(scaled_height));
                        const popover_window = mod.PopoverWindow.shared();
                        if (popover_window.dump_written != size_key) {
                            popover_window.dump_written = size_key;
                            const path = std.mem.span(@as([*:0]const u8, @ptrCast(path_sentinel)));
                            var threaded = std.Io.Threaded.init(self.allocator, .{});
                            defer threaded.deinit();
                            const io = threaded.io();
                            if (std.Io.Dir.createFileAbsolute(io, path, .{})) |file| {
                                var header: [8]u8 = undefined;
                                std.mem.writeInt(u32, header[0..4], @intCast(scaled_width), .little);
                                std.mem.writeInt(u32, header[4..8], @intCast(scaled_height), .little);
                                file.writeStreamingAll(io, header[0..]) catch |err| log.debug("popover window dump header not written [{t}]", .{err});
                                file.writeStreamingAll(io, self.rgba.*) catch |err| log.debug("popover window dump pixels not written [{t}]", .{err});
                                file.close(io);
                            } else |err| log.warn("popover window dump not written to {s}: {s}", .{ path, @errorName(err) });
                        }
                    }
                }

                // The texture is the oversampled size; `SDL_RenderTexture` with a
                // null dst stretches it to the window's pixel size, and the
                // LINEAR scale mode makes that a clean SSAA downsample.
                const texture_width: c_int = @intCast(scaled_width);
                const texture_height: c_int = @intCast(scaled_height);
                if (self.texture.* == null or self.texture_width.* != texture_width or self.texture_height.* != texture_height) {
                    if (self.texture.*) |texture| sdl_c.SDL_DestroyTexture(texture);
                    self.texture.* = sdl_c.SDL_CreateTexture(sdl_renderer, sdl_c.SDL_PIXELFORMAT_ABGR8888, sdl_c.SDL_TEXTUREACCESS_STREAMING, texture_width, texture_height);
                    if (self.texture.*) |texture| _ = sdl_c.SDL_SetTextureScaleMode(texture, sdl_c.SDL_SCALEMODE_LINEAR);
                    self.texture_width.* = texture_width;
                    self.texture_height.* = texture_height;
                }
                if (see_through) {
                    if (self.texture.*) |texture| _ = sdl_c.SDL_SetTextureBlendMode(texture, sdl_c.SDL_BLENDMODE_BLEND);
                    _ = sdl_c.SDL_SetRenderDrawColor(sdl_renderer, 0, 0, 0, 0);
                }
                _ = sdl_c.SDL_UpdateTexture(self.texture.*, null, self.rgba.*.ptr, @intCast(scaled_width * 4));
                _ = sdl_c.SDL_RenderClear(sdl_renderer);
                _ = sdl_c.SDL_RenderTexture(sdl_renderer, self.texture.*, null, null);
                _ = sdl_c.SDL_RenderPresent(sdl_renderer);
            }

            if (app.frame_log) {
                const end_counter = sdl_c.SDL_GetPerformanceCounter();
                const elapsed_ns = (end_counter -% start_counter) *% 1_000_000_000 / self.perf_frequency;
                self.statistics.record(elapsed_ns, sdl_c.SDL_GetTicks());
            }
            return true;
        }

        /// SDL event watch: fires synchronously while events are pumped, INCLUDING
        /// during the macOS modal live-resize loop (when the main loop is blocked
        /// in SDL_WaitEvent). Redraw on resize/expose so content reflows live
        /// instead of the old texture being stretched until the mouse is released.
        ///
        /// - `userdata`: the window's frame.
        /// - `event`: the event.
        /// - Returns: true, so SDL keeps the event.
        fn resizeWatch(userdata: ?*anyopaque, event: [*c]sdl_c.SDL_Event) callconv(.c) bool {
            const frame: *Self = @ptrCast(@alignCast(userdata.?));
            switch (event.*.type) {
                sdl_c.SDL_EVENT_WINDOW_RESIZED,
                sdl_c.SDL_EVENT_WINDOW_PIXEL_SIZE_CHANGED,
                sdl_c.SDL_EVENT_WINDOW_EXPOSED,
                => _ = frame.draw(frame.resize_arena, frame.resize_hits, frame.resize_scrolls),
                else => {},
            }
            return true;
        }
    };
}

/// The popover window's mouse handler, type-erased for the event router:
/// the loop's trampoline, which calls the specification's `mouse` with the
/// app's state.
const PopoverMouse = struct {
    const Self = @This();

    /// The event loop.
    context: *anyopaque,

    /// Calls the popover window's handler.
    ///
    /// - `context`: the event loop.
    /// - `event`: the mouse event, in the popover window's points.
    /// - Returns: true when the handler took it.
    function: *const fn (context: *anyopaque, event: mod.MouseEvent) bool,
};

/// Dispatches SDL events against one frame's regions: to the popover window or the
/// main window, the app's handlers first, then focus, taps, drags, hovers,
/// wheels, typing and key editing.
const EventRouter = struct {
    const Self = @This();

    /// The loop's run flag, cleared by a quit.
    running: *bool,
    /// Set when a wait stopped at a press (`endsBatch`), which wants its frame at once.
    pressed: *bool,
    /// The main window's hit regions from the last frame.
    hits: []const views.HitRegion,
    /// The main window's scroll regions from the last frame.
    scrolls: []const views.ScrollRegion,
    /// The popover window's mouse handler (`PopoverWindowSpecification.mouse`),
    /// type-erased, or null for none.
    popover_mouse: ?PopoverMouse = null,

    /// Waits up to `timeout_ms` for an event, then handles it and every event
    /// already queued (draining the queue even after a timeout).
    ///
    /// - `self`: the router.
    /// - `timeout_ms`: how long to wait, in milliseconds.
    /// - Returns: true when it stopped at a press, which wants a frame before the rest (`endsBatch`).
    fn waitThenDrain(self: *const Self, timeout_ms: c_int) bool {
        var event: sdl_c.SDL_Event = undefined;
        if (Self.wait(&event, timeout_ms)) {
            self.handle(&event);
            if (Self.endsBatch(&event)) return self.stopAtPress();
        }
        while (sdl_c.SDL_PollEvent(&event)) {
            self.handle(&event);
            if (Self.endsBatch(&event)) return self.stopAtPress();
        }
        return false;
    }

    /// Notes that a wait stopped at a press.
    ///
    /// - `self`: the router.
    /// - Returns: true, for the wait to return.
    fn stopAtPress(self: *const Self) bool {
        self.pressed.* = true;
        return true;
    }

    /// Whether the rest of the queue waits for the next frame after `event`:
    /// a press may have removed what this frame's regions point at (a row and
    /// its fields), so a second click queued behind it must see new regions.
    ///
    /// - `event`: the event just handled.
    /// - Returns: true for a mouse press.
    fn endsBatch(event: *const sdl_c.SDL_Event) bool {
        return event.type == sdl_c.SDL_EVENT_MOUSE_BUTTON_DOWN;
    }

    /// Waits up to `timeout_ms` for an event; when one comes, handles it and
    /// every event already queued. Returns whether one came that can change
    /// what is drawn (not only keys a focused platform view takes alone).
    ///
    /// - `self`: the router.
    /// - `timeout_ms`: how long to wait, in milliseconds.
    /// - Returns: true when an event came that wants a frame.
    fn waitForEvent(self: *const Self, timeout_ms: c_int) bool {
        var event: sdl_c.SDL_Event = undefined;
        if (Self.wait(&event, timeout_ms)) {
            // Keys a focused platform view takes alone, and the toolkit's
            // wakes, change nothing ziggui draws: a batch of only those wakes
            // no frame.
            var drawn = !Self.drawsNothing(&event);
            self.handle(&event);
            if (Self.endsBatch(&event)) return self.stopAtPress();
            while (sdl_c.SDL_PollEvent(&event)) {
                if (!Self.drawsNothing(&event)) drawn = true;
                self.handle(&event);
                if (Self.endsBatch(&event)) return self.stopAtPress();
            }
            return drawn;
        }
        return false;
    }

    /// Waits up to `timeout_ms` for an SDL event, running the platform
    /// toolkit's loop (GTK's on Linux) around the wait, so its work lands
    /// while SDL sleeps.
    ///
    /// - `event`: receives the event.
    /// - `timeout_ms`: how long to wait, in milliseconds.
    /// - Returns: true when an event came.
    fn wait(event: *sdl_c.SDL_Event, timeout_ms: c_int) bool {
        const limit = mod.NativeBackend.beforeWait();
        defer mod.NativeBackend.afterWait();
        // A negative timeout waits for ever; the toolkit's limit caps it.
        const capped: c_int = if (limit) |cap| blk: {
            const cap_ms: c_int = @intCast(@min(cap, std.math.maxInt(c_int)));
            break :blk if (timeout_ms < 0) cap_ms else @min(timeout_ms, cap_ms);
        } else timeout_ms;
        return sdl_c.SDL_WaitEventTimeout(event, capped);
    }

    /// Reports whether `event` changes nothing ziggui draws: a key only a
    /// placed platform view takes (`nativeKeyOnly`), or the toolkit's wake.
    ///
    /// - `event`: the event, before it is handled.
    /// - Returns: true when it wants no frame.
    fn drawsNothing(event: *const sdl_c.SDL_Event) bool {
        return Self.nativeKeyOnly(event) or mod.NativeBackend.isWake(event.type);
    }

    /// Reports whether `event` is a key only the placed platform view holding
    /// the keyboard acts on (a key-up, typed text, or a key-down without ⌘ or
    /// Ctrl, in the main window): `nativeOwns` drops it, and nothing ziggui
    /// draws changes, so typing in a web view redraws nothing.
    ///
    /// - `event`: the event, before it is handled.
    /// - Returns: true for a key the view takes alone.
    fn nativeKeyOnly(event: *const sdl_c.SDL_Event) bool {
        if (!mod.NativeBackend.presents) return false;
        const window_id = switch (event.type) {
            sdl_c.SDL_EVENT_KEY_UP => event.key.windowID,
            sdl_c.SDL_EVENT_KEY_DOWN => if ((event.key.mod & (sdl_c.SDL_KMOD_GUI | sdl_c.SDL_KMOD_CTRL)) != 0) return false else event.key.windowID,
            sdl_c.SDL_EVENT_TEXT_INPUT => event.text.windowID,
            else => return false,
        };
        const popover_window = mod.PopoverWindow.shared();
        if (popover_window.id != 0 and window_id == popover_window.id) return false;
        return mod.NativeBackend.hasFocus();
    }

    /// Reports whether a main-window event belongs to a placed platform view
    /// (see `NativeView`) rather than to ziggui. A press on one is its own; a
    /// press elsewhere takes the keyboard back for ziggui. While one holds the
    /// keyboard, a key with ⌘ (or Ctrl) is offered to the app's key handler,
    /// ⌘C/⌘X/⌘V/⌘A it leaves go to the view (`NativeBackend.performEdit`),
    /// since AppKit gives the view no Edit menu, and a native menu's shortcut
    /// (⌘Q) to that menu (`NativeBackend.performMenuKey`); every other key and
    /// typed text is the view's alone.
    ///
    /// - `event`: the event.
    /// - Returns: true when ziggui must not handle it.
    fn nativeOwns(event: *sdl_c.SDL_Event) bool {
        const app = mod.App.shared();
        switch (event.type) {
            sdl_c.SDL_EVENT_MOUSE_BUTTON_DOWN => {
                if (mod.NativeBackend.contains(app.eventPoint(event.button.x, event.button.y))) return true;
                mod.NativeBackend.release();
                return false;
            },
            sdl_c.SDL_EVENT_KEY_DOWN => {
                if (!mod.NativeBackend.hasFocus()) return false;
                if ((event.key.mod & (sdl_c.SDL_KMOD_GUI | sdl_c.SDL_KMOD_CTRL)) != 0) {
                    // The app's handler first; an editing key it leaves goes
                    // to the view, which has no Edit menu to take it from;
                    // any other a native menu has (⌘Q) goes to that menu,
                    // which the view would otherwise keep it from.
                    const consumed = if (app.key_handler) |handler| handler(event.key.key, @intCast(event.key.mod)) else false;
                    if (!consumed and !mod.NativeBackend.performEdit(event.key.key, @intCast(event.key.mod))) {
                        _ = mod.NativeBackend.performMenuKey(event.key.key, @intCast(event.key.mod));
                    }
                }
                return true;
            },
            sdl_c.SDL_EVENT_KEY_UP, sdl_c.SDL_EVENT_TEXT_INPUT => return mod.NativeBackend.hasFocus(),
            else => return false,
        }
    }

    /// Whether an event happened in the popover window: a press or release,
    /// motion, wheel, pinch, key or text there, or its own window event.
    ///
    /// - `event`: the event.
    /// - `popover_window_id`: the popover window's SDL id, 0 with none.
    /// - Returns: true when it is the popover window's.
    fn isPopoverWindowEvent(event: *const sdl_c.SDL_Event, popover_window_id: sdl_c.SDL_WindowID) bool {
        return popover_window_id != 0 and switch (event.type) {
            sdl_c.SDL_EVENT_MOUSE_BUTTON_DOWN, sdl_c.SDL_EVENT_MOUSE_BUTTON_UP => event.button.windowID == popover_window_id,
            sdl_c.SDL_EVENT_MOUSE_MOTION => event.motion.windowID == popover_window_id,
            sdl_c.SDL_EVENT_MOUSE_WHEEL => event.wheel.windowID == popover_window_id,
            sdl_c.SDL_EVENT_KEY_DOWN, sdl_c.SDL_EVENT_KEY_UP => event.key.windowID == popover_window_id,
            sdl_c.SDL_EVENT_TEXT_INPUT => event.text.windowID == popover_window_id,
            sdl_c.SDL_EVENT_PINCH_BEGIN, sdl_c.SDL_EVENT_PINCH_UPDATE, sdl_c.SDL_EVENT_PINCH_END => event.pinch.windowID == popover_window_id,
            sdl_c.SDL_EVENT_WINDOW_FOCUS_LOST, sdl_c.SDL_EVENT_WINDOW_CLOSE_REQUESTED, sdl_c.SDL_EVENT_WINDOW_MOUSE_LEAVE => event.window.windowID == popover_window_id,
            else => false,
        };
    }

    /// A position SDL reported, in the points of the window it came from.
    ///
    /// - `on_popover_window`: whether it came from the popover window.
    /// - `x`: SDL's x, in that window's coordinates.
    /// - `y`: SDL's y.
    /// - Returns: the point.
    fn pointIn(on_popover_window: bool, x: f32, y: f32) renderer.Point {
        return if (on_popover_window) mod.PopoverWindow.shared().eventPoint(x, y) else mod.App.shared().eventPoint(x, y);
    }

    /// Handles one event.
    ///
    /// - `self`: the router.
    /// - `event`: the event.
    fn handle(self: *const Self, event: *sdl_c.SDL_Event) void {
        // The toolkit's wake only cut the wait short; `wait` runs its work.
        if (mod.NativeBackend.isWake(event.type)) return;
        const app = mod.App.shared();
        const popover_window = mod.PopoverWindow.shared();
        // With frame logging on, also log which events wake the loop (each wake
        // costs a full rebuild+raster) so redraw storms can be attributed.
        if (app.frame_log) FrameStatistics.print("[ziggui] event 0x{x}\n", .{event.type});
        const on_popover_window = Self.isPopoverWindowEvent(event, popover_window.id);
        // A release ends the press and any drag whoever takes it: an app's
        // handler that consumes it must not leave a button drawn pressed.
        if (event.type == sdl_c.SDL_EVENT_MOUSE_BUTTON_UP) {
            if (event.button.button == sdl_c.SDL_BUTTON_LEFT) app.press_point = null;
            views.PointerInput.shared().endDrag();
        }
        // Each window's mouse handler hears only its own window's events, in its points.
        if (!views.TextContextMenu.shared().isOpen()) {
            if (on_popover_window) {
                if (self.popover_mouse) |handler| if (mod.MouseEvent.fromSdl(event, popover_window.event_scale, popover_window.hover)) |mouse| if (handler.function(handler.context, mouse)) return;
            } else if (app.mouse_handler) |handler| if (mod.MouseEvent.fromSdl(event, app.event_scale, app.hover_point)) |mouse| if (handler(mouse)) return;
        }
        // A platform view holding the keyboard, or under the pointer, owns the event.
        if (!on_popover_window and Self.nativeOwns(event)) return;
        const target_hits: []const views.HitRegion = if (on_popover_window) popover_window.hits else self.hits;
        const target_scrolls: []const views.ScrollRegion = if (on_popover_window) popover_window.scrolls else self.scrolls;
        switch (event.type) {
            sdl_c.SDL_EVENT_KEY_DOWN, sdl_c.SDL_EVENT_TEXT_INPUT, sdl_c.SDL_EVENT_MOUSE_BUTTON_DOWN => app.blink_epoch = sdl_c.SDL_GetTicks(),
            else => {},
        }
        switch (event.type) {
            // A quit handler may refuse (see `App.setQuitHandler`).
            sdl_c.SDL_EVENT_QUIT => app.hooks.requestQuit(self.running),
            // Clicking anywhere else dismisses the popover, like a native popover window.
            sdl_c.SDL_EVENT_WINDOW_FOCUS_LOST => if (on_popover_window) popover_window.hide() else {
                // A release outside a window that lost focus may never arrive:
                // end what the press armed (a drag, a slider's edit) as one would.
                app.press_point = null;
                views.PointerInput.shared().endDrag();
                if (app.focus_handler) |handler| handler(false);
            },
            sdl_c.SDL_EVENT_WINDOW_FOCUS_GAINED => if (event.window.windowID != popover_window.id) if (app.focus_handler) |handler| handler(true),
            // The flags are read as the event is handled, after a maximize's
            // own resize has set them, so only a restored frame is kept.
            sdl_c.SDL_EVENT_WINDOW_MOVED, sdl_c.SDL_EVENT_WINDOW_RESIZED => if (event.window.windowID != popover_window.id) if (app.window) |window| app.noteWindowFrame(window),
            // The close button: hide-to-tray when configured, else quit. (⌘Q still
            // sends SDL_EVENT_QUIT.)
            sdl_c.SDL_EVENT_WINDOW_CLOSE_REQUESTED => if (on_popover_window) popover_window.hide() else if (app.hide_on_close) app.hideWindow() else {
                app.hooks.requestQuit(self.running);
            },
            sdl_c.SDL_EVENT_MOUSE_BUTTON_DOWN => {
                // A press hides the hover hint until the pointer rests on another view.
                views.HelpTip.shared().press();
                const point = Self.pointIn(on_popover_window, event.button.x, event.button.y);
                // The button under it draws pressed until the release.
                if (!on_popover_window and event.button.button == sdl_c.SDL_BUTTON_LEFT) app.press_point = point;
                if (event.button.button == sdl_c.SDL_BUTTON_RIGHT) {
                    // Right-click pops the text context menu when over an editable
                    // field; elsewhere it just dismisses any open menu.
                    if (views.TextContextMenu.shared().fieldAt(target_hits, point)) |field| {
                        views.TextContextMenu.shared().open(field, point);
                    } else if (!views.PointerInput.shared().secondaryTap(target_hits, point)) {
                        views.TextContextMenu.shared().close();
                    }
                } else if (blk: {
                    const modifiers = sdl_c.SDL_GetModState();
                    views.PointerInput.shared().setClickModifiers((modifiers & sdl_c.SDL_KMOD_SHIFT) != 0, (modifiers & (sdl_c.SDL_KMOD_GUI | sdl_c.SDL_KMOD_CTRL)) != 0);
                    break :blk views.TextContextMenu.shared().isOpen();
                }) {
                    // A left-click while the menu is open routes to the menu (an item
                    // or the dismiss region) without disturbing focus.
                    _ = views.PointerInput.shared().tap(target_hits, point);
                } else {
                    views.Focus.shared().clear(); // a click defocuses; dispatch may refocus a field
                    views.PointerInput.shared().endDrag(); // reset any stale drag; dispatchTap re-arms over an editor
                    // In a text field, double-click selects the word and triple-click
                    // selects all; any other target falls back to a normal tap.
                    if (event.button.clicks >= 3 and views.PointerInput.shared().tripleClick(target_hits, point)) {} else if (event.button.clicks == 2 and views.PointerInput.shared().doubleClick(target_hits, point)) {} else {
                        views.PointerInput.shared().setTapCount(event.button.clicks);
                        defer views.PointerInput.shared().setTapCount(1);
                        _ = views.PointerInput.shared().tap(target_hits, point);
                    }
                }
            },
            // Drag the mouse with the left button held to extend a text selection.
            sdl_c.SDL_EVENT_MOUSE_MOTION => {
                const motion_point = Self.pointIn(on_popover_window, event.motion.x, event.motion.y);
                if (on_popover_window) popover_window.hover = motion_point else {
                    // `onHover` callbacks fire on crossing a region's edge.
                    _ = views.PointerInput.shared().hover(app.hover_regions.items, app.hover_point, motion_point);
                    app.hover_point = motion_point; // drives Modifiers.hover_fill highlights
                }
                // Track the hovered context-menu item (the loop redraws after this
                // event, so the highlight follows the cursor).
                if (views.TextContextMenu.shared().isOpen()) views.TextContextMenu.shared().hover(target_hits, motion_point);
                if ((event.motion.state & sdl_c.SDL_BUTTON_LMASK) != 0) {
                    views.PointerInput.shared().drag(target_hits, motion_point);
                }
                app.setPointerStyle(views.PointerInput.shared().pointerStyleAt(target_hits, motion_point));
            },
            sdl_c.SDL_EVENT_WINDOW_MOUSE_LEAVE => if (on_popover_window) {
                popover_window.hover = null;
            } else {
                _ = views.PointerInput.shared().hover(app.hover_regions.items, app.hover_point, null);
                app.hover_point = null;
            },
            sdl_c.SDL_EVENT_KEY_UP => if (!on_popover_window) app.hooks.keyUp(event.key.key, @intCast(event.key.mod)),
            sdl_c.SDL_EVENT_DROP_FILE => {
                if (app.drop_handler) |handler| if (event.drop.data != null) handler(std.mem.span(event.drop.data));
            },
            sdl_c.SDL_EVENT_MOUSE_WHEEL => {
                const delta = Self.wheelDeltas(event.wheel.x, event.wheel.y, @intCast(sdl_c.SDL_GetModState()));
                _ = views.PointerInput.shared().scrollBoth(target_scrolls, Self.pointIn(on_popover_window, event.wheel.mouse_x, event.wheel.mouse_y), delta.x, delta.y);
            },
            sdl_c.SDL_EVENT_TEXT_INPUT => {
                // Text a key the picker menu took would type goes nowhere.
                if (views.PickerMenu.shared().takesText()) return;
                const typed = std.mem.span(event.text.text);
                if (app.text_handler) |handler| if (handler(typed)) return;
                if (views.Focus.shared().focused()) |field| {
                    field.insert(typed) catch |err| log.debug("typed text not inserted [{t}]", .{err});
                }
            },
            sdl_c.SDL_EVENT_KEY_DOWN => {
                // A text event follows its key-down: the menu notes each key it takes.
                views.PickerMenu.shared().noteKey(false);
                // Escape dismisses the popover before anything else sees the key.
                if (on_popover_window and event.key.key == sdl_c.SDLK_ESCAPE) {
                    popover_window.hide();
                    return;
                }
                // An open picker menu takes the keys, as a platform menu does while
                // it is up: arrows move its highlight, a letter or digit moves it
                // to the next option starting with it, Return or Space chooses,
                // Escape closes it, and any other key closes it unused; a
                // modifier pressed alone leaves it up. The text a taken key
                // types is dropped.
                if (views.PickerMenu.shared().isOpen()) {
                    const menu = views.PickerMenu.shared();
                    if (event.key.key >= sdl_c.SDLK_LCTRL and event.key.key <= sdl_c.SDLK_RGUI) return;
                    menu.noteKey(true);
                    switch (event.key.key) {
                        sdl_c.SDLK_UP => menu.moveHighlight(-1),
                        sdl_c.SDLK_DOWN => menu.moveHighlight(1),
                        sdl_c.SDLK_RETURN, sdl_c.SDLK_KP_ENTER, sdl_c.SDLK_SPACE => menu.chooseHighlighted(),
                        // A letter key's keycode is its lowercase character.
                        'a'...'z', '0'...'9' => menu.typeSelect(@intCast(event.key.key)),
                        else => menu.close(),
                    }
                    return;
                }
                // App shortcuts/clipboard get first refusal; a true return consumes
                // the key so default editing below is skipped.
                if (app.key_handler) |handler| {
                    if (handler(event.key.key, @intCast(event.key.mod))) return;
                }
                // Escape closes an open context menu before anything else sees the key.
                if (views.TextContextMenu.shared().isOpen() and event.key.key == sdl_c.SDLK_ESCAPE) {
                    views.TextContextMenu.shared().close();
                    return;
                }
                // A text editor's find navigator takes its keys (⌘F, ⌘G, Esc, …)
                // while the editor or the find's fields hold the keyboard.
                if (views.Key.fromSdl(event.key.key, @intCast(event.key.mod), mod.os_tag == .macos)) |key| {
                    if (views.TextFindState.keyDown(key, mod.os_tag == .macos)) return;
                }
                // ⌘C with no field focused copies selected text (chat, code).
                if (views.Focus.shared().focused() == null and event.key.key == sdl_c.SDLK_C and (event.key.mod & (sdl_c.SDL_KMOD_GUI | sdl_c.SDL_KMOD_CTRL)) != 0) {
                    if (views.TextSelection.shared().selectedText()) |selected| mod.Clipboard.setText(std.heap.page_allocator, selected);
                    return;
                }
                if (views.Focus.shared().focused()) |field| {
                    // Clipboard shortcuts (⌘ on macOS, Ctrl elsewhere) take priority
                    // over plain editing. With the command/ctrl modifier held SDL does
                    // not emit a matching TEXT_INPUT, so consuming the key here is safe.
                    if ((event.key.mod & (sdl_c.SDL_KMOD_GUI | sdl_c.SDL_KMOD_CTRL)) != 0) {
                        switch (event.key.key) {
                            // A secure field's text never reaches the clipboard.
                            sdl_c.SDLK_C => {
                                if (!field.secure) mod.Clipboard.copySelection(field);
                                return;
                            },
                            sdl_c.SDLK_X => {
                                if (field.secure) return;
                                mod.Clipboard.copySelection(field);
                                _ = field.deleteSelection();
                                return;
                            },
                            sdl_c.SDLK_V => {
                                mod.Clipboard.paste(field);
                                return;
                            },
                            sdl_c.SDLK_A => {
                                field.selectAll();
                                return;
                            },
                            // ⌘Z undoes and ⇧⌘Z redoes; off macOS Ctrl+Y redoes too.
                            sdl_c.SDLK_Z => {
                                const redoing = (event.key.mod & sdl_c.SDL_KMOD_SHIFT) != 0;
                                _ = (if (redoing) field.redo() else field.undo()) catch |err| log.warn("undo failed: {s}", .{@errorName(err)});
                                return;
                            },
                            sdl_c.SDLK_Y => if (mod.os_tag != .macos) {
                                _ = field.redo() catch |err| log.warn("redo failed: {s}", .{@errorName(err)});
                                return;
                            },
                            else => {},
                        }
                    }
                    const shift = (event.key.mod & sdl_c.SDL_KMOD_SHIFT) != 0;
                    // macOS: ⌘←/⌘→ go to the line's start and end (a one-line
                    // field's head and tail), ⌘↑/⌘↓ to the text's.
                    const command = mod.os_tag == .macos and (event.key.mod & sdl_c.SDL_KMOD_GUI) != 0;
                    // A word at a time: ⌥←/⌥→ and ⌥⌫/⌥⌦ on macOS, Ctrl with them elsewhere.
                    const word = (event.key.mod & (if (mod.os_tag == .macos) sdl_c.SDL_KMOD_ALT else sdl_c.SDL_KMOD_CTRL)) != 0;
                    switch (event.key.key) {
                        sdl_c.SDLK_BACKSPACE => if (word) field.deleteWordBackward() else field.backspace(),
                        sdl_c.SDLK_DELETE => if (word) field.deleteWordForward() else field.deleteForward(),
                        sdl_c.SDLK_LEFT => if (command) field.home(shift) else if (word) field.moveWordLeft(shift) else field.moveLeft(shift),
                        sdl_c.SDLK_RIGHT => if (command) field.end(shift) else if (word) field.moveWordRight(shift) else field.moveRight(shift),
                        sdl_c.SDLK_UP => if (command) field.moveToStart(shift) else field.moveUp(shift),
                        sdl_c.SDLK_DOWN => if (command) field.moveToEnd(shift) else field.moveDown(shift),
                        sdl_c.SDLK_HOME => field.home(shift),
                        sdl_c.SDLK_END => field.end(shift),
                        // Multi-line editors insert a newline; single-line fields submit.
                        sdl_c.SDLK_RETURN, sdl_c.SDLK_KP_ENTER => if (field.multiline) field.insert("\n") catch |err| log.debug("newline not inserted [{t}]", .{err}) else views.Focus.shared().submit(),
                        // Tab indents a multi-line editor (⇧Tab outdents); in a
                        // one-line field it moves to the next field (⇧Tab the previous).
                        sdl_c.SDLK_TAB => if (field.multiline) (if (shift) field.outdent() else field.indent()) catch |err| log.debug("indent not changed [{t}]", .{err}) else {
                            _ = views.Focus.shared().advance(self.hits, shift);
                        },
                        sdl_c.SDLK_ESCAPE => views.Focus.shared().clear(),
                        else => {},
                    }
                }
            },
            else => {},
        }
    }

    /// A wheel event's deltas for `PointerInput.scrollBoth`. Off macOS, Shift
    /// turns the vertical wheel sideways (wheel away from the user scrolls
    /// left); macOS already does that itself, sending `wheel.x`, so it is not
    /// done twice.
    ///
    /// - `x`: the wheel's horizontal delta.
    /// - `y`: the wheel's vertical delta.
    /// - `modifiers`: the `SDL_Keymod` mask held.
    /// - Returns: the deltas to scroll by.
    fn wheelDeltas(x: f32, y: f32, modifiers: u16) WheelDelta {
        if (mod.os_tag != .macos and x == 0 and (modifiers & sdl_c.SDL_KMOD_SHIFT) != 0) return .{ .x = -y, .y = 0 };
        return .{ .x = x, .y = y };
    }
};

/// The event loop for one app state type: SDL, the main window and its
/// renderer (GPU, else software), the optional popover window, the fonts,
/// arenas and pixel buffers its frames reuse. `create` starts SDL and opens
/// the windows, `run` loops until a quit, and `destroy` tears everything down
/// in reverse.
///
/// - `AppState`: the app's state type, which the bodies build from.
/// - Returns: the event loop type.
pub fn EventLoop(comptime AppState: type) type {
    return struct {
        const Self = @This();

        /// The most workers the default count gives the popover window when
        /// it is the only window drawing in software.
        const popover_raster_workers: usize = 4;

        /// Owns the loop and its resources.
        allocator: std.mem.Allocator,
        /// The app's state, handed to the bodies.
        state: *AppState,
        /// The window and rendering configuration.
        config: mod.AppConfig,
        /// Builds the main window's tree.
        ///
        /// - Returns: the view tree.
        body: *const fn (*AppState) views.View,
        /// The popover window, or null for none.
        popover_window: ?mod.PopoverWindowSpecification(AppState),

        /// The main window.
        window: *sdl_c.SDL_Window = undefined,
        /// The GPU backend, or null for the software path.
        gpu_backend: ?mod.Gpu = null,
        /// The software path's renderer, or null on the GPU path.
        sdl_renderer: ?*sdl_c.SDL_Renderer = null,

        // The popover window (a second, hidden window). It uses its own
        // SDL_Renderer + CPU raster path, so the main window's GPU backend and
        // swapchain stay untouched.
        /// The popover window's window, or null without a popover window.
        popover_sdl_window: ?*sdl_c.SDL_Window = null,
        /// The popover window's renderer.
        popover_renderer: ?*sdl_c.SDL_Renderer = null,
        /// The texture the popover window's frame is uploaded to.
        popover_texture: ?*sdl_c.SDL_Texture = null,
        /// The popover window texture's width, in pixels.
        popover_texture_width: c_int = 0,
        /// The popover window texture's height, in pixels.
        popover_texture_height: c_int = 0,
        /// The popover window's rasterized frame, reused across frames.
        popover_framebuffer: renderer.Framebuffer = .empty,
        /// The popover window frame's RGBA8 pixels, reused across frames.
        popover_rgba: []u8 = &.{},
        /// The popover window's per-frame arena.
        popover_arena: std.heap.ArenaAllocator = undefined,

        // Fonts. The bundled monochrome emoji font is wired as a fallback so
        // codepoints Inter lacks (emoji, etc.) still render; it lives for the
        // whole loop, so the `&emoji_font.face` pointer stays valid.
        /// The bundled text face (Inter).
        font: renderer.FontFile = undefined,
        /// The bundled emoji face, the text face's fallback.
        emoji_font: renderer.FontFile = undefined,
        /// Glyphs of `font`.
        cache: renderer.GlyphCache = undefined,
        /// The bundled icon face (Lucide).
        icon_font: renderer.FontFile = undefined,
        /// Glyphs of `icon_font`.
        icon_cache: renderer.GlyphCache = undefined,
        /// The faces by weight, italic and mono.
        fonts: *renderer.FontSet = undefined,

        /// The main window's per-frame arena.
        frame_arena: std.heap.ArenaAllocator = undefined,

        /// Animations are driven here: the loop ticks the animator each frame
        /// while it is active, and view callbacks reach it via `App.animator`.
        animator: renderer.Animator = undefined,
        /// When the animator last ticked (SDL ticks).
        last_ms: u64 = 0,

        // The main window's software-path texture and pixel buffers (reused
        // across frames; freed at shutdown).
        /// The texture the software path's frame is uploaded to.
        texture: ?*sdl_c.SDL_Texture = null,
        /// The texture's width, in pixels.
        texture_width: c_int = 0,
        /// The texture's height, in pixels.
        texture_height: c_int = 0,
        /// The software path's rasterized frame.
        framebuffer: renderer.Framebuffer = .empty,
        /// The software path's frame as RGBA8 pixels.
        rgba: []u8 = &.{},
        /// The workers the software-drawn windows rasterize with (the main
        /// window on the software path, the popover window), or null when
        /// every window draws on the GPU or one worker was asked for.
        raster_pool: ?*renderer.WorkerPool = null,
        /// The performance counter's ticks per second, for frame timing.
        perf_frequency: u64 = 0,
        /// Frame timings, logged with `ZIGGUI_FRAME_LOG`.
        statistics: FrameStatistics = .{},

        /// Caches wrapped-text layout across frames so a long, static
        /// transcript isn't re-wrapped on every redraw.
        wrap_cache: views.WrapCache = undefined,

        // A dedicated arena + scratch region lists for redraws issued from the
        // macOS live-resize event watch, so a watch-triggered frame never
        // aliases the main loop's arena (which is mid-use when the watch
        // fires). The lists are backed by `resize_arena` (their items hold
        // arena-allocated callbacks), so they are never deinit'd with the
        // allocator: `resize_arena.deinit()` reclaims everything.
        /// The arena of frames drawn from the live-resize watch.
        resize_arena: std.heap.ArenaAllocator = undefined,
        /// The tap regions of a frame drawn from the live-resize watch.
        resize_hits: std.ArrayList(views.HitRegion) = .empty,
        /// The scroll regions of a frame drawn from the live-resize watch.
        resize_scrolls: std.ArrayList(views.ScrollRegion) = .empty,

        /// The loop runs while this holds.
        running: bool = true,
        /// Whether a wait in this pass stopped at a press (`EventRouter.pressed`).
        pressed: bool = false,

        /// The main window's frame.
        frame: WindowFrame(AppState) = undefined,
        /// The popover window's frame, when there is a popover window.
        popover_frame: ?WindowFrame(AppState) = null,
        /// The popover window's hit regions from its last frame.
        popover_hits: std.ArrayList(views.HitRegion) = .empty,
        /// The popover window's scroll regions from its last frame.
        popover_scrolls: std.ArrayList(views.ScrollRegion) = .empty,

        /// Starts SDL, opens the main window (and the hidden popover window when
        /// `popover_window` is set), and readies the renderer, fonts and buffers. On
        /// failure everything started so far is torn down again.
        ///
        /// - `allocator`: owns the loop and its resources.
        /// - `state`: the app's state, handed to the bodies.
        /// - `config`: the window and rendering configuration.
        /// - `body`: builds the main window's tree.
        /// - `popover_window`: the popover window, or null for none.
        /// - Returns: the loop, which `destroy` frees; propagates SDL start-up
        ///   and allocation failure.
        pub fn create(
            allocator: std.mem.Allocator,
            state: *AppState,
            config: mod.AppConfig,
            body: *const fn (*AppState) views.View,
            popover_window: ?mod.PopoverWindowSpecification(AppState),
        ) !*Self {
            log.debug("{s}:{d} :: {s}", .{ @src().file, @src().line, @src().fn_name });
            const self = try allocator.create(Self);
            errdefer allocator.destroy(self);
            self.* = .{ .allocator = allocator, .state = state, .config = config, .body = body, .popover_window = popover_window };
            const app = mod.App.shared();

            // A hide-to-tray app must not quit when its last visible window is closed:
            // SDL would send SDL_EVENT_QUIT itself, before our close handler hides it.
            if (config.hide_on_close) _ = sdl_c.SDL_SetHint(sdl_c.SDL_HINT_QUIT_ON_LAST_WINDOW_CLOSE, "0");
            app.beforeSdlInit();
            if (!sdl_c.SDL_Init(sdl_c.SDL_INIT_VIDEO)) {
                std.log.err("SDL_Init failed: {s}", .{sdl_c.SDL_GetError()});
                return mod.AppError.SdlInit;
            }
            errdefer sdl_c.SDL_Quit();

            try self.openWindow();
            errdefer sdl_c.SDL_DestroyWindow(self.window);
            self.decorateWindow();

            // Prefer the GPU backend; when device/swapchain creation fails (no Vulkan
            // driver, headless CI, ZIGGUI_SOFTWARE set) fall back to the software
            // rasterizer presented through an SDL streaming texture.
            const want_gpu = config.gpu and sdl_c.SDL_getenv("ZIGGUI_SOFTWARE") == null;
            self.gpu_backend = if (want_gpu) (mod.Gpu.init(allocator, self.window) orelse if (config.warp_fallback) mod.Gpu.initOnWarp(allocator, self.window) else null) else null;
            errdefer if (self.gpu_backend) |*gpu| gpu.deinit();
            if (self.gpu_backend) |*gpu| std.log.info("ziggui: rendering via SDL_GPU ({s})", .{gpu.driverName()});

            self.sdl_renderer = if (self.gpu_backend != null) null else sdl_c.SDL_CreateRenderer(self.window, null) orelse {
                std.log.err("SDL_CreateRenderer failed: {s}", .{sdl_c.SDL_GetError()});
                return mod.AppError.SdlInit;
            };
            errdefer if (self.sdl_renderer) |sdl_renderer| sdl_c.SDL_DestroyRenderer(sdl_renderer);
            // What a system report says about drawing.
            if (self.gpu_backend) |*gpu| gpu.noteSystem() else if (self.sdl_renderer) |sdl_renderer| {
                const presenter: [*:0]const u8 = sdl_c.SDL_GetRendererName(sdl_renderer) orelse "";
                views.SystemInfo.shared().noteGraphics(.software, std.mem.span(presenter), "", "");
            }

            self.popover_arena = std.heap.ArenaAllocator.init(allocator);
            errdefer self.closePopoverWindow();
            self.openPopoverWindow();

            // The software path's workers, for whichever window draws in software.
            if (self.sdl_renderer != null or self.popover_renderer != null) self.raster_pool = Self.startRasterPool(allocator, config, self.sdl_renderer == null);
            errdefer if (self.raster_pool) |pool| pool.destroy();

            _ = sdl_c.SDL_StartTextInput(self.window);

            self.font = renderer.FontFile.default();
            self.emoji_font = renderer.FontFile.emoji();
            self.emoji_font.face.fallback = config.fallback_font;
            self.font.face.fallback = &self.emoji_font.face;
            self.cache = renderer.GlyphCache.init(allocator, &self.font.face);
            errdefer self.cache.deinit();

            self.icon_font = renderer.FontFile.icons();
            self.icon_cache = renderer.GlyphCache.init(allocator, &self.icon_font.face);
            errdefer self.icon_cache.deinit();

            self.fonts = try renderer.FontSet.create(allocator);
            // Nothing below fails.
            if (config.fallback_font) |fallback| self.fonts.setFallback(fallback);
            app.fonts = self.fonts;

            self.frame_arena = std.heap.ArenaAllocator.init(allocator);

            self.animator = renderer.Animator.init(allocator);
            app.active_animator = &self.animator;
            self.last_ms = sdl_c.SDL_GetTicks();

            self.perf_frequency = sdl_c.SDL_GetPerformanceFrequency();
            // Opt-in frame profiling via an environment variable (in addition to `App.setFrameLog`).
            if (sdl_c.SDL_getenv("ZIGGUI_FRAME_LOG") != null) app.frame_log = true;

            // Let the (platform-free) context menu copy/paste via the SDL clipboard.
            views.TextContextMenu.shared().setClipboardOperations(.{ .copy = mod.Clipboard.copySelection, .paste = mod.Clipboard.paste });

            self.wrap_cache = views.WrapCache.init(allocator);
            views.BuildScope.shared().setWrapCache(&self.wrap_cache);

            self.resize_arena = std.heap.ArenaAllocator.init(allocator);

            self.running = true;
            // Expose the window/loop to tray callbacks and the close handler.
            app.window = self.window;
            app.running = &self.running;
            // A view's worker (a folder listing) wakes the loop when it is done.
            views.FrameClock.shared().setWakeHandler(Self.wakeApp);
            // `Player`s are made with this OS's media player from here on.
            mod.VideoBackend.install();
            // `AudioOutputs` lists its sound outputs.
            mod.AudioBackend.install();
            mod.SdlAudioDevices.install();
            // And `WebPage`s with its web view.
            mod.WebBackend.install();
            // `AuthenticationContext`s ask its Touch ID.
            mod.LocalAuthenticationBackend.install();
            // `Keychain`s keep their items in its keychain; left installed as
            // the loop ends, so an app's shutdown can still write one.
            mod.SystemKeychainBackend.install();
            // `Clipboard` and `FileDialog` go through SDL's clipboard and panels.
            mod.SdlClipboard.install();
            mod.SdlFileDialog.install();
            app.hide_on_close = config.hide_on_close;

            self.frame = .{
                .allocator = allocator,
                .window = self.window,
                .sdl_renderer = self.sdl_renderer,
                .gpu_backend = if (self.gpu_backend) |*gpu| gpu else null,
                .cache = &self.cache,
                .icon_cache = &self.icon_cache,
                .config = config,
                .state = state,
                .body = body,
                .hover = &app.hover_point,
                .event_scale = &app.event_scale,
                .press = &app.press_point,
                .hover_regions = &app.hover_regions,
                .presents_video = mod.VideoBackend.presents,
                .presents_native = mod.NativeBackend.presents,
                .texture = &self.texture,
                .texture_width = &self.texture_width,
                .texture_height = &self.texture_height,
                .framebuffer = &self.framebuffer,
                .rgba = &self.rgba,
                .raster_pool = self.raster_pool,
                .perf_frequency = self.perf_frequency,
                .statistics = &self.statistics,
                .resize_arena = &self.resize_arena,
                .resize_hits = &self.resize_hits,
                .resize_scrolls = &self.resize_scrolls,
            };
            _ = sdl_c.SDL_AddEventWatch(WindowFrame(AppState).resizeWatch, &self.frame);

            if (popover_window) |specification| {
                if (self.popover_sdl_window) |popover_sdl_window| self.popover_frame = .{
                    .allocator = allocator,
                    .window = popover_sdl_window,
                    .sdl_renderer = self.popover_renderer,
                    .gpu_backend = null,
                    .cache = &self.cache,
                    .icon_cache = &self.icon_cache,
                    .config = config,
                    .state = state,
                    .body = body,
                    .popover_body = specification.body,
                    .hover = &mod.PopoverWindow.shared().hover,
                    .event_scale = &mod.PopoverWindow.shared().event_scale,
                    .auto_height = true,
                    .transparent = true,
                    .texture = &self.popover_texture,
                    .texture_width = &self.popover_texture_width,
                    .texture_height = &self.popover_texture_height,
                    .framebuffer = &self.popover_framebuffer,
                    .rgba = &self.popover_rgba,
                    .raster_pool = self.raster_pool,
                    .perf_frequency = self.perf_frequency,
                    .statistics = &self.statistics,
                    .resize_arena = &self.resize_arena,
                    .resize_hits = &self.resize_hits,
                    .resize_scrolls = &self.resize_scrolls,
                };
            }
            return self;
        }

        /// Tears down everything `create` started, in reverse, and frees the loop.
        ///
        /// - `self`: the loop.
        pub fn destroy(self: *Self) void {
            const app = mod.App.shared();
            sdl_c.SDL_RemoveEventWatch(WindowFrame(AppState).resizeWatch, &self.frame);
            // Before the window goes: the pictures leave it, players live on.
            mod.VideoBackend.uninstall();
            mod.AudioBackend.uninstall();
            mod.SdlAudioDevices.uninstall();
            mod.WebBackend.uninstall();
            mod.LocalAuthenticationBackend.uninstall();
            mod.SdlClipboard.uninstall();
            mod.SdlFileDialog.uninstall();
            // And the app's platform views leave it; the app still owns them.
            mod.NativeBackend.detachAll();
            app.window = null;
            app.running = null;
            self.resize_arena.deinit();
            views.BuildScope.shared().setWrapCache(null);
            self.wrap_cache.deinit();
            if (self.rgba.len > 0) self.allocator.free(self.rgba);
            self.framebuffer.deinit();
            if (self.texture) |texture| sdl_c.SDL_DestroyTexture(texture);
            app.active_animator = null;
            self.animator.deinit();
            self.frame_arena.deinit();
            app.fonts = null;
            self.fonts.destroy();
            self.icon_cache.deinit();
            self.cache.deinit();
            self.closePopoverWindow();
            if (self.raster_pool) |pool| pool.destroy();
            if (self.sdl_renderer) |sdl_renderer| sdl_c.SDL_DestroyRenderer(sdl_renderer);
            if (self.gpu_backend) |*gpu| gpu.deinit();
            views.FrameClock.shared().setWakeHandler(null);
            app.releaseCursors();
            sdl_c.SDL_DestroyWindow(self.window);
            sdl_c.SDL_Quit();
            self.allocator.destroy(self);
        }

        /// Draws, waits and dispatches until a quit clears `running`.
        ///
        /// - `self`: the loop.
        pub fn run(self: *Self) void {
            const app = mod.App.shared();
            const popover_window = mod.PopoverWindow.shared();
            while (self.running) {
                // Per-frame hook (e.g. refresh the system-tray menu). Runs whether or not
                // the window is visible, so the tray tracks status even when hidden.
                if (app.frame_hook) |hook| hook();
                mod.StatusItem.shared().takeLinuxClick();
                // Another launch of the app asked this one to come forward (`AppInstance`).
                if (app.takeActivationRequest()) app.showWindow();
                // One frame for every window drawn in this pass: the requests it meets are cleared once.
                views.FrameClock.shared().beginFrame(sdl_c.SDL_GetTicks());
                self.pressed = false;

                // Fresh per-frame region lists (arena-backed via `draw`); discarded at
                // the next arena reset. The main window is skipped while
                // hidden-to-tray; the popover window draws on its own arena/renderer whenever
                // it is shown.
                var hits: std.ArrayList(views.HitRegion) = .empty;
                var scrolls: std.ArrayList(views.ScrollRegion) = .empty;
                const main_hidden = (sdl_c.SDL_GetWindowFlags(self.window) & sdl_c.SDL_WINDOW_HIDDEN) != 0;
                const drew_main = if (main_hidden) false else self.frame.draw(&self.frame_arena, &hits, &scrolls);
                mod.WindowHitTest.shared().hits = if (drew_main) hits.items else &.{};

                self.popover_hits = .empty;
                self.popover_scrolls = .empty;
                const drew_popover_window = if (self.popover_frame != null and popover_window.shown)
                    self.popover_frame.?.draw(&self.popover_arena, &self.popover_hits, &self.popover_scrolls)
                else
                    false;
                popover_window.hits = if (drew_popover_window) self.popover_hits.items else &.{};
                popover_window.scrolls = if (drew_popover_window) self.popover_scrolls.items else &.{};

                // Event handling. Hit/scroll regions stay in design points
                // (renderScaled leaves them unscaled); SDL reports mouse coordinates
                // in logical window points, so the router converts via
                // `App.eventPoint` before dispatch (a no-op on macOS).
                const router = EventRouter{
                    .running = &self.running,
                    .pressed = &self.pressed,
                    .hits = hits.items,
                    .scrolls = scrolls.items,
                    .popover_mouse = if (self.popover_window) |specification| (if (specification.mouse != null) .{ .context = self, .function = Self.popoverMouse } else null) else null,
                };
                if (!drew_main and !drew_popover_window) {
                    // Nothing drew: pump events and block efficiently. While a busy
                    // predicate is set (e.g. a generation in flight), wake on a ~60fps
                    // timeout so the frame hook keeps the tray status live. Cap the
                    // idle wait (`idle_wake_ms`): a hidden-to-tray window can't
                    // receive an event to observe a tray callback's `running = false`,
                    // so a blocking wait here hangs Quit forever. A frame a view
                    // asked for still caps it: a frame the GPU skipped (no
                    // swapchain image free yet, `Gpu.frame`) was built, and its
                    // views' requests (an animating `SceneView`'s) bring the retry
                    // at the next frame's time, not the idle wake's.
                    const busy_ms = app.busyIntervalMs();
                    _ = router.waitThenDrain(@intCast(Self.requestedWait(if (busy_ms != 0) busy_ms else @intCast(mod.App.idle_wake_ms))));
                    continue;
                }
                self.waitAfterFrame(&router);
            }
        }

        /// Waits for the next frame after one drew. While animating *or* while
        /// a busy predicate is set (e.g. a streaming request in flight), wakes
        /// on a ~60fps timeout and ticks the animator; otherwise blocks for
        /// input in idle slices.
        ///
        /// - `self`: the loop.
        /// - `router`: handles the events that come.
        fn waitAfterFrame(self: *Self, router: *const EventRouter) void {
            const app = mod.App.shared();
            // UI animations keep their own ~60fps cadence; the app's requested
            // interval (e.g. a slow spinner repaint during a heavy GPU job) paces
            // the loop only when nothing is animating.
            const app_ms = app.busyIntervalMs();
            const animating = self.animator.active() or views.FrameClock.shared().scrollbarsAnimating(sdl_c.SDL_GetTicks());
            var busy_ms: u32 = if (animating) (if (app_ms == 0) 16 else @min(app_ms, 16)) else app_ms;
            // A frame a view asked for (a hover hint's delay) caps the wait.
            busy_ms = Self.requestedWait(busy_ms);
            if (busy_ms != 0) {
                _ = router.waitThenDrain(@intCast(busy_ms));
                const now = sdl_c.SDL_GetTicks();
                const delta_seconds: f32 = @as(f32, @floatFromInt(now - self.last_ms)) / 1000.0;
                self.last_ms = now;
                self.animator.tick(delta_seconds);
            } else {
                self.waitIdle(router);
            }
            self.holdForCap(router);
        }

        /// Under a frame-rate cap (`FrameClock.earliestFrame`), holds the next
        /// frame until its turn though events come sooner (a pointer moving
        /// over an animating scene would otherwise draw it at the pointer's
        /// rate): they're handled as they come, and drawn at the cap. A press
        /// doesn't wait, so a second click meets the regions its first made.
        ///
        /// - `self`: the loop.
        /// - `router`: handles the events that come.
        fn holdForCap(self: *Self, router: *const EventRouter) void {
            if (self.pressed) return;
            const earliest = views.FrameClock.shared().earliestFrame() orelse return;
            while (self.running) {
                const now = sdl_c.SDL_GetTicks();
                if (now >= earliest) return;
                if (router.waitThenDrain(@intCast(earliest - now))) return;
            }
        }

        /// A wait capped by the frame a view asked for (`FrameClock.requestFrameAt`:
        /// an animating `SceneView`, a hover hint's delay), at least 1 ms and at
        /// most a second; a request that is due is cleared.
        ///
        /// - `wait_ms`: the wait otherwise, 0 for none (wait for input).
        /// - Returns: the wait in ms, 0 when there is none and no frame was asked for.
        fn requestedWait(wait_ms: u32) u32 {
            const due = views.FrameClock.shared().frameDueIn(sdl_c.SDL_GetTicks()) orelse return wait_ms;
            const requested: u32 = @intCast(@max(@min(due, 1000), 1));
            return if (wait_ms == 0) requested else @min(wait_ms, requested);
        }

        /// Fully idle: waits for input. A blocking SDL_WaitEvent would only
        /// return on an SDL event, but a tray/menu callback flips `running`
        /// (tray Quit) or updates tray state while posting none, so a bare
        /// block leaves the app parked until the user's next mouse-over, and
        /// hangs forever when the window is hidden. Instead it waits in
        /// `idle_wake_ms` slices: on a timeout it re-runs the frame hook (keeps
        /// the tray live) and re-checks `running`, WITHOUT redrawing: nothing
        /// changed, so idle stays ~free (no 4 Hz repaint). Only a real event
        /// breaks out to the redraw at the top of the outer loop; it dispatches
        /// against the last frame's hit regions, still valid since no draw has
        /// reset the arena.
        ///
        /// - `self`: the loop.
        /// - `router`: handles the events that come.
        fn waitIdle(self: *Self, router: *const EventRouter) void {
            const app = mod.App.shared();
            while (self.running) {
                if (router.waitForEvent(app.idleWaitMs())) break;
                if (app.frame_hook) |hook| hook();
                // Another launch asked this one to come forward: the outer loop shows the window.
                if (app.activation_requested.load(.acquire)) break;
                // Background work (a generation, playback) may have flipped the
                // busy cadence on: leave idle so the outer loop redraws at it.
                if (app.busyIntervalMs() != 0) break;
                // The caret's blink phase flipped: redraw just for it.
                if (views.Focus.shared().focused() != null and app.caretPhaseOn(sdl_c.SDL_GetTicks()) != app.caret_drawn) break;
            }
            self.last_ms = sdl_c.SDL_GetTicks();
        }

        /// Whether the window draws its own title bar (never on macOS).
        ///
        /// - `self`: the loop.
        /// - Returns: true when it draws its own.
        fn customTitlebar(self: *const Self) bool {
            return self.config.custom_titlebar and mod.os_tag != .macos;
        }

        /// Creates the main window.
        ///
        /// - `self`: the loop.
        /// - Returns: nothing; propagates a window SDL could not create.
        fn openWindow(self: *Self) !void {
            self.window = sdl_c.SDL_CreateWindow(
                self.config.title.ptr,
                // Clamped: a size read from a file may not fit a c_int.
                @intCast(@min(self.config.width, std.math.maxInt(c_int))),
                @intCast(@min(self.config.height, std.math.maxInt(c_int))),
                sdl_c.SDL_WINDOW_RESIZABLE | sdl_c.SDL_WINDOW_HIGH_PIXEL_DENSITY | (if (self.customTitlebar()) sdl_c.SDL_WINDOW_BORDERLESS else 0),
            ) orelse {
                std.log.err("SDL_CreateWindow failed: {s}", .{sdl_c.SDL_GetError()});
                return mod.AppError.SdlInit;
            };
        }

        /// Applies the minimum size, title bar, menu bar, hit test and icon.
        ///
        /// - `self`: the loop.
        fn decorateWindow(self: *Self) void {
            const config = self.config;
            const window = self.window;
            const custom_titlebar = self.customTitlebar();
            if (config.min_width > 0 and config.min_height > 0)
                _ = sdl_c.SDL_SetWindowMinimumSize(window, @intCast(config.min_width), @intCast(config.min_height));
            // A remembered place, kept only while some display still shows the window.
            if (config.x) |x| if (config.y) |y| {
                const frame: mod.WindowFrame = .{ .x = x, .y = y, .width = config.width, .height = config.height };
                if (Self.onSomeDisplay(frame)) _ = sdl_c.SDL_SetWindowPosition(window, x, y);
            };
            // Before maximizing: the frame the window returns to when restored.
            mod.App.shared().noteWindowFrame(window);
            if (config.maximized) _ = sdl_c.SDL_MaximizeWindow(window);
            if (config.unified_titlebar and mod.os_tag == .macos) mod.Cocoa.unifyTitlebar(window);
            if ((config.menus.len > 0 or config.settings != null) and mod.os_tag == .macos) mod.Cocoa.shared().setMenuBar(config.menus, config.settings);
            if (config.drag_band > 0 or custom_titlebar) mod.WindowHitTest.shared().install(window, config.drag_band, custom_titlebar);

            // Window/taskbar icon (SDL copies the surface, so we free it immediately).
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
                    } else std.log.info("ziggui: icon_png not loaded ({s})", .{sdl_c.SDL_GetError()});
                }
            }
        }

        /// `FrameClock.wake`'s handler: wakes the loop from any thread.
        fn wakeApp() void {
            mod.App.shared().wake();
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

        /// Creates the hidden popover window and its renderer, when there is a
        /// popover window; a failure is logged and leaves the app without one.
        ///
        /// - `self`: the loop.
        fn openPopoverWindow(self: *Self) void {
            const specification = self.popover_window orelse return;
            const popover_window = mod.PopoverWindow.shared();
            // X11: compositors such as COSMIC place managed windows themselves and
            // ignore the position asked for; an override-redirect window goes
            // where `PopoverWindow.show` puts it. The window manager then never focuses
            // it, so `PopoverWindow.show` does.
            if (mod.os_tag == .linux) _ = sdl_c.SDL_SetHint(sdl_c.SDL_HINT_X11_FORCE_OVERRIDE_REDIRECT, "1");
            defer if (mod.os_tag == .linux) {
                _ = sdl_c.SDL_ResetHint(sdl_c.SDL_HINT_X11_FORCE_OVERRIDE_REDIRECT);
            };
            const window = sdl_c.SDL_CreateWindow(
                self.config.title.ptr,
                @intCast(specification.width),
                @intCast(specification.height),
                sdl_c.SDL_WINDOW_BORDERLESS | sdl_c.SDL_WINDOW_UTILITY | sdl_c.SDL_WINDOW_ALWAYS_ON_TOP | sdl_c.SDL_WINDOW_HIGH_PIXEL_DENSITY | sdl_c.SDL_WINDOW_TRANSPARENT,
            ) orelse {
                std.log.warn("ziggui: popover window failed: {s}", .{sdl_c.SDL_GetError()});
                return;
            };
            self.popover_sdl_window = window;
            popover_window.window = window;
            popover_window.id = sdl_c.SDL_GetWindowID(window);
            self.popover_renderer = sdl_c.SDL_CreateRenderer(window, null) orelse sdl_c.SDL_CreateRenderer(window, "software") orelse {
                std.log.warn("ziggui: popover window renderer failed: {s}", .{sdl_c.SDL_GetError()});
                sdl_c.SDL_DestroyWindow(window);
                self.popover_sdl_window = null;
                popover_window.window = null;
                popover_window.id = 0;
                return;
            };
            // Debug: ZIGGUI_NO_FROST=1 leaves the glass off (for bisecting compositing artifacts).
            if (mod.os_tag == .macos and sdl_c.SDL_getenv("ZIGGUI_NO_FROST") == null) mod.Cocoa.frostWindow(window, 12);
            _ = sdl_c.SDL_HideWindow(window);
        }

        /// Starts the software path's workers: `ZIGGUI_RASTER_WORKERS`, else
        /// `AppConfig.raster_workers`, else `WorkerPool.defaultWorkerCount`,
        /// which 0 also picks (as the gallery's `--workers 0` does); at most
        /// `WorkerPool.max_workers`. While only the popover window draws in
        /// software (the main window on the GPU), the default is at most
        /// `popover_raster_workers`: a small panel gains nothing from more
        /// threads, each woken for every frame. One worker (or a pool that
        /// cannot be made, logged) draws on the UI thread alone.
        ///
        /// - `allocator`: allocator for the pool.
        /// - `config`: the configuration naming the count.
        /// - `main_on_gpu`: whether the main window draws on the GPU, so only the popover window rasterizes.
        /// - Returns: the pool, or null for the UI thread alone.
        fn startRasterPool(allocator: std.mem.Allocator, config: mod.AppConfig, main_on_gpu: bool) ?*renderer.WorkerPool {
            const default_count = if (main_on_gpu) @min(renderer.WorkerPool.defaultWorkerCount(), Self.popover_raster_workers) else renderer.WorkerPool.defaultWorkerCount();
            var count: usize = if (config.raster_workers) |workers| workers else default_count;
            if (sdl_c.SDL_getenv("ZIGGUI_RASTER_WORKERS")) |text| {
                const value = std.mem.span(@as([*:0]const u8, @ptrCast(text)));
                if (std.fmt.parseInt(u32, value, 10)) |workers| {
                    count = workers;
                } else |err| log.warn("ignoring ZIGGUI_RASTER_WORKERS={s} [{t}]", .{ value, err });
            }
            if (count == 0) count = default_count;
            if (count <= 1) return null;
            // Only the futex of an `Io` is used, which every `Io.Threaded` shares.
            const pool = renderer.WorkerPool.create(allocator, std.Io.Threaded.global_single_threaded.io(), count) catch |err| {
                log.warn("rasterizing on the UI thread alone: no worker pool: {s}", .{@errorName(err)});
                return null;
            };
            std.log.info("ziggui: software rasterizer on {d} workers", .{pool.workerCount()});
            return pool;
        }

        /// The popover window's mouse handler as the router calls it: the
        /// specification's `mouse`, with the app's state.
        ///
        /// - `context`: the event loop.
        /// - `event`: the mouse event, in the popover window's points.
        /// - Returns: true when the handler took it; false with none.
        fn popoverMouse(context: *anyopaque, event: mod.MouseEvent) bool {
            const self: *Self = @ptrCast(@alignCast(context));
            const specification = self.popover_window orelse return false;
            const handler = specification.mouse orelse return false;
            return handler(self.state, event);
        }

        /// Popover window teardown in dependency order: texture, renderer, window, then
        /// its buffers and arena.
        ///
        /// - `self`: the loop.
        fn closePopoverWindow(self: *Self) void {
            if (self.popover_texture) |texture| sdl_c.SDL_DestroyTexture(texture);
            if (self.popover_renderer) |popover_renderer| sdl_c.SDL_DestroyRenderer(popover_renderer);
            if (self.popover_sdl_window) |window| {
                const popover_window = mod.PopoverWindow.shared();
                popover_window.window = null;
                popover_window.id = 0;
                popover_window.shown = false;
                sdl_c.SDL_DestroyWindow(window);
            }
            if (self.popover_rgba.len > 0) self.allocator.free(self.popover_rgba);
            self.popover_framebuffer.deinit();
            self.popover_arena.deinit();
        }
    };
}

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
}

test "a press, its release and a pinch belong to the window they happened in" {
    var event = std.mem.zeroes(sdl_c.SDL_Event);
    event.type = sdl_c.SDL_EVENT_MOUSE_BUTTON_UP;
    event.button.windowID = 7;
    try std.testing.expect(EventRouter.isPopoverWindowEvent(&event, 7));
    try std.testing.expect(!EventRouter.isPopoverWindowEvent(&event, 8));
    // With no popover window, nothing is its.
    try std.testing.expect(!EventRouter.isPopoverWindowEvent(&event, 0));
    event.type = sdl_c.SDL_EVENT_MOUSE_BUTTON_DOWN;
    try std.testing.expect(EventRouter.isPopoverWindowEvent(&event, 7));
    event = std.mem.zeroes(sdl_c.SDL_Event);
    event.type = sdl_c.SDL_EVENT_PINCH_UPDATE;
    event.pinch.windowID = 7;
    try std.testing.expect(EventRouter.isPopoverWindowEvent(&event, 7));
}
