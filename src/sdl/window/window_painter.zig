//! Draws one window's frame: builds its view tree, lays it out, paints it,
//! and presents it through the GPU or the software rasterizer.

const std = @import("std");
const log = std.log.scoped(.ziggui_window_painter);
const mod = @import("module.zig");
const sdl = @import("../module.zig");
const renderer = @import("renderer");
const views = @import("views");
const sdl_c = @import("sdl_c");

/// What `applyWidthRequest` last decided on: while none of it changes, the
/// window has what its views asked already.
const WidthRequestInputs = struct {
    const Self = @This();

    /// What the frame's views asked of the window's width.
    request: views.WindowWidthRequest,
    /// SDL window units to a layout point.
    units_per_point: f32,
    /// The window's width, in window units.
    logical_width: c_int,
    /// The window's height, in window units.
    logical_height: c_int,
    /// The window's own minimum width, in points.
    minimum_width: u32,
    /// The window's own minimum height, in points.
    minimum_height: u32,
};

/// Everything one `draw` needs for one window (the main window, the popover
/// window, or a window `App.openWindow` opened), shared by the main loop and
/// the resize watch (which run on the same thread, never concurrently).
///
/// - `AppState`: the app's state type.
/// - Returns: the frame type.
pub fn WindowPainter(comptime AppState: type) type {
    return struct {
        const Self = @This();

        /// Owns the pixel buffers.
        allocator: std.mem.Allocator,
        /// The window drawn into.
        window: *sdl_c.SDL_Window,
        /// The window's SDL renderer, or null when it draws through `gpu_backend`.
        sdl_renderer: ?*sdl_c.SDL_Renderer,
        /// The window's GPU backend, or null for the software path.
        gpu_backend: ?*sdl.gpu.Gpu,
        /// The text glyphs, shared by the windows.
        cache: *renderer.GlyphCache,
        /// The icon glyphs, shared by the windows.
        icon_cache: *renderer.GlyphCache,
        /// The window and rendering configuration.
        config: sdl.AppConfig,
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
        /// Where this frame's focus regions go (not the popover window).
        focus_regions: ?*std.ArrayList(views.FocusRegion) = null,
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
        statistics: *sdl.FrameStatistics,
        /// The arena frames drawn during a live resize use.
        resize_arena: *std.heap.ArenaAllocator,
        /// Receives the hit regions of frames drawn during a live resize.
        resize_hits: *std.ArrayList(views.HitRegion),
        /// Receives the scroll regions of frames drawn during a live resize.
        resize_scrolls: *std.ArrayList(views.ScrollRegion),
        /// Receives the focus regions of frames drawn during a live resize,
        /// in their arena: the keys keep pairing the last loop frame's focus
        /// regions with its own hit regions.
        resize_focus_regions: std.ArrayList(views.FocusRegion) = .empty,
        /// How many hit, scroll, hover and focus regions the last frame
        /// registered: each new frame's lists start with room for as many,
        /// so a frame like the last grows none of them as it paints.
        region_counts: [4]usize = .{ 0, 0, 0, 0 },
        /// A window `App.openWindow` opened: its number (`views.WindowId`),
        /// which its frames are built under (`BuildScope.beginWindow`); 0 for
        /// the main window and the popover window.
        window_number: u32 = 0,
        /// Whether the last frame ended with a pop-up over it
        /// (`ClickThrough.popsUp`), which a press on the window reaches even
        /// when it also brings the window forward.
        pops_up: bool = false,
        /// The window's own minimum width, in points (`AppConfig.min_width`,
        /// `WindowSpecification.min_width`), which a drawer's request only raises.
        minimum_width: u32 = 0,
        /// The window's own minimum height, in points.
        minimum_height: u32 = 0,
        /// The minimum width last given SDL, so an unchanged one is not set again.
        applied_minimum_width: c_int = 0,
        /// What the width request was last decided on, so an unchanged one
        /// asks nothing of SDL (or AppKit) again; null before the first.
        width_request_inputs: ?WidthRequestInputs = null,

        /// Build, rasterize and present one frame into `frame_arena`, recording
        /// hit/scroll regions into the given lists. Returns false (no present) if
        /// the window is hidden, minimized, wholly covered or has a degenerate size.
        ///
        /// - `self`: the window's frame.
        /// - `frame_arena`: the frame's arena, reset here.
        /// - `hits`: receives the frame's hit regions.
        /// - `scrolls`: receives the frame's scroll regions.
        /// - Returns: true when a frame was presented.
        pub fn draw(
            self: *Self,
            frame_arena: *std.heap.ArenaAllocator,
            hits: *std.ArrayList(views.HitRegion),
            scrolls: *std.ArrayList(views.ScrollRegion),
        ) bool {
            const app = sdl.App.shared();
            // Hidden, minimized or wholly covered (another window over it,
            // another Space), nothing shows: no frame is built, as an opened
            // window's (`AppWindow.draw`), so views that ask for their next
            // frame as they build (`Spinner`, `TimelineView`) ask nothing
            // until the window shows again, which its restore or expose event
            // draws (video and native views placed again with it).
            if ((sdl_c.SDL_GetWindowFlags(self.window) & (sdl_c.SDL_WINDOW_HIDDEN | sdl_c.SDL_WINDOW_MINIMIZED | sdl_c.SDL_WINDOW_OCCLUDED)) != 0) return false;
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
            // window's draw never clears a request the first made), maybe
            // moving its time up to a request met early: this only moves it
            // on (a frame from the live-resize watch, between passes), never
            // back, or the views would draw the moment before the one asked for.
            const frame_clock = views.FrameClock.shared();
            frame_clock.setTime(@max(frame_clock.time(), sdl_c.SDL_GetTicks()));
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
            // (List/Table/RadioGroup) pick up dark mode and custom accents.
            views.BuildScope.shared().setTheme(theme);
            views.BuildScope.shared().setViewport(point_width, point_height);
            app.caret_drawn = app.caretShown(sdl_c.SDL_GetTicks());
            views.Focus.shared().setCaretVisible(app.caret_drawn);
            // The popover window's build leaves the frame count the main window's, so a
            // view it drew still takes the events that follow (`ZoomState.contains`).
            if (self.popover_body != null) {
                views.BuildScope.shared().beginPopoverWindow(arena);
            } else if (self.window_number != 0) {
                views.BuildScope.shared().beginWindow(arena, self.window_number);
            } else views.BuildScope.shared().begin(arena);
            // An inactive window draws its toolbar dimmed, as macOS does.
            views.BuildScope.shared().setKeyWindow((sdl_c.SDL_GetWindowFlags(self.window) & sdl_c.SDL_WINDOW_INPUT_FOCUS) != 0);
            const root = if (self.popover_body) |popover_body| popover_body(self.state) else self.body(self.state);
            views.BuildScope.shared().end();

            // Reset to empty (not clearRetainingCapacity): the previous buffer was
            // arena-allocated and the reset above reclaimed it, so keeping the old
            // pointer would alias freshly handed-out arena memory.
            hits.* = .empty;
            scrolls.* = .empty;
            Self.reserve(views.HitRegion, hits, arena, self.region_counts[0]);
            Self.reserve(views.ScrollRegion, scrolls, arena, self.region_counts[1]);
            var overlays: std.ArrayList(views.OverlayRequest) = .empty;
            var context = views.Context.initFull(theme, self.cache, arena, hits, &overlays, null);
            context.scroll_regions = scrolls;
            context.icon_cache = self.icon_cache;
            context.fonts = app.fonts;
            context.hover_point = if (self.hover) |hover| hover.* else null;
            context.press_point = if (self.press) |press| press.* else null;
            if (self.hover_regions) |list| {
                list.* = .empty; // arena-backed, like `hits`
                Self.reserve(views.HoverRegion, list, arena, self.region_counts[2]);
                context.hover_regions = list;
            }
            if (self.focus_regions) |loop_list| {
                // A live-resize frame keeps its own, as it keeps its own hits.
                const list = if (frame_arena == self.resize_arena) &self.resize_focus_regions else loop_list;
                list.* = .empty; // arena-backed, like `hits`
                Self.reserve(views.FocusRegion, list, arena, self.region_counts[3]);
                context.focus_regions = list;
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
                if (sdl.os_tag != .macos) display_list.fillRoundedRect(.{ .x = 0, .y = 0, .width = point_width * scale, .height = point_height * scale }, 12 * scale, theme.colors.window_background) catch |err| log.debug("popover window card not drawn [{t}]", .{err});
                display_list.strokeRoundedRect(.{ .x = 0.5 * scale, .y = 0.5 * scale, .width = (point_width - 1) * scale, .height = (point_height - 1) * scale }, 12 * scale, scale, theme.colors.separator) catch |err| log.debug("popover window rim not drawn [{t}]", .{err});
            } else {
                // No background fill command here: the framebuffer's `clear` below paints
                // the window background with a fast @memset, so emitting a full-window
                // fillRoundedRect would just re-rasterize every pixel through the SDF path.
            }
            views.ViewRenderer.renderScaled(&context, root, .{ .x = 0, .y = 0, .width = point_width, .height = point_height }, scale, &display_list) catch |err| log.debug("view tree not drawn [{t}]", .{err});
            // What this frame no longer asked `.onReceive` for ends now, so a
            // view gone from it hears nothing at the next pass.
            views.ReceiveTable.shared().sweep(views.BuildScope.shared(), self.window_number, self.popover_body != null);
            self.pops_up = mod.ClickThrough.popsUp(overlays.items, views.TextContextMenu.shared().isOpenIn(self.window_number));
            self.region_counts = .{
                hits.items.len,
                scrolls.items.len,
                if (context.hover_regions) |list| list.items.len else 0,
                if (context.focus_regions) |list| list.items.len else 0,
            };
            // What a drawer laid out just now asks of the window, applied once
            // the frame is presented: resizing fires the resize watch, which
            // draws this window again at once.
            const width_request = views.BuildScope.shared().windowWidthRequest();
            // The pictures move with the frame that erased their holes.
            if (self.presents_video) sdl.backends.VideoBackend.present(self.window, video_regions.items);
            // Frames the renderer draws under those holes (Windows), where the
            // player cannot show its picture behind the window.
            const underlays: []const sdl.backends.VideoUnderlay = if (self.presents_video) sdl.backends.VideoBackend.underlays() else &.{};
            // The platform views sit over the surface, so nothing ziggui draws
            // can cover them: an overlay (or the text menu) hides them instead.
            if (self.presents_native) sdl.backends.NativeBackend.present(self.window, native_regions.items, overlays.items.len > 0 or views.TextContextMenu.shared().isOpenIn(self.window_number));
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
            // Layout points to SDL's window units (the same on macOS; pixels elsewhere).
            if (self.popover_body == null) self.applyWidthRequest(width_request, base_scale / pixel_density, logical_width, logical_height);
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
        pub fn resizeWatch(userdata: ?*anyopaque, event: [*c]sdl_c.SDL_Event) callconv(.c) bool {
            const frame: *Self = @ptrCast(@alignCast(userdata.?));
            switch (event.*.type) {
                // Each window `App.openWindow` opened redraws only for its own events, and
                // the main window's watch leaves theirs to them.
                sdl_c.SDL_EVENT_WINDOW_RESIZED,
                sdl_c.SDL_EVENT_WINDOW_PIXEL_SIZE_CHANGED,
                sdl_c.SDL_EVENT_WINDOW_EXPOSED,
                => if (!frame.drawsFor(event.*.window.windowID)) return true,
                else => {},
            }
            switch (event.*.type) {
                sdl_c.SDL_EVENT_WINDOW_RESIZED,
                sdl_c.SDL_EVENT_WINDOW_PIXEL_SIZE_CHANGED,
                sdl_c.SDL_EVENT_WINDOW_EXPOSED,
                => _ = frame.draw(frame.resize_arena, frame.resize_hits, frame.resize_scrolls),
                else => {},
            }
            return true;
        }

        /// Gives a frame's region list room for `count` items in the frame's
        /// arena (the last frame's count), so painting appends without
        /// growing it; without the room it grows as it paints.
        ///
        /// - `T`: the region type.
        /// - `list`: the list, empty.
        /// - `arena`: the frame's arena.
        /// - `count`: how many to make room for.
        fn reserve(comptime T: type, list: *std.ArrayList(T), arena: std.mem.Allocator, count: usize) void {
            if (count == 0) return;
            list.ensureTotalCapacity(arena, count) catch |err| log.debug("a region list grows as it paints [{t}]", .{err});
        }

        /// Gives the window what the frame's views asked of its width
        /// (`BuildScope.requestWindowWidth`, as a drawer asks): its minimum
        /// width becomes the larger of its own and theirs, no wider than the
        /// display; and a window narrower than they want widens, as far as
        /// the display's edge allows. Neither while maximized or full screen.
        /// The next frame lays out at the new size.
        ///
        /// Called after the frame is presented: a resize draws the window
        /// again at once, from the resize watch. A frame that asks what the
        /// last one asked, of a window the same size, asks nothing of the
        /// system (a window moved to a narrower display is held to it once
        /// its size or the request changes).
        ///
        /// - `self`: the window's frame.
        /// - `request`: what the frame's views asked (`BuildScope.windowWidthRequest`), in points.
        /// - `units_per_point`: SDL window units to a layout point.
        /// - `logical_width`: the window's width now, in window units.
        /// - `logical_height`: its height now, in window units.
        fn applyWidthRequest(self: *Self, request: views.WindowWidthRequest, units_per_point: f32, logical_width: c_int, logical_height: c_int) void {
            const inputs: WidthRequestInputs = .{
                .request = request,
                .units_per_point = units_per_point,
                .logical_width = logical_width,
                .logical_height = logical_height,
                .minimum_width = self.minimum_width,
                .minimum_height = self.minimum_height,
            };
            if (self.width_request_inputs) |last| if (std.meta.eql(last, inputs)) return;
            self.width_request_inputs = inputs;
            if ((sdl_c.SDL_GetWindowFlags(self.window) & (sdl_c.SDL_WINDOW_MAXIMIZED | sdl_c.SDL_WINDOW_FULLSCREEN)) != 0) return;
            var bounds: sdl_c.SDL_Rect = undefined;
            const has_bounds = sdl_c.SDL_GetDisplayUsableBounds(sdl_c.SDL_GetDisplayForWindow(self.window), &bounds);
            // Held to a sane range before converting: a request is a float from layout.
            var minimum: c_int = @intFromFloat(@ceil(std.math.clamp(request.minimum * units_per_point, 0, 100_000)));
            minimum = @max(minimum, @as(c_int, @intCast(@min(self.minimum_width, 100_000))));
            if (has_bounds) minimum = @min(minimum, bounds.w);
            if (minimum != self.applied_minimum_width) {
                self.applied_minimum_width = minimum;
                if (!sdl_c.SDL_SetWindowMinimumSize(self.window, minimum, @intCast(@min(self.minimum_height, 100_000))))
                    log.warn("window minimum not set: {s}", .{sdl_c.SDL_GetError()});
            }
            var wanted: c_int = @intFromFloat(@ceil(std.math.clamp(request.wanted * units_per_point, 0, 100_000)));
            if (has_bounds) {
                var window_x: c_int = 0;
                var window_y: c_int = 0;
                // Only as far as the display's edge: a window there keeps its size.
                if (sdl_c.SDL_GetWindowPosition(self.window, &window_x, &window_y)) wanted = @min(wanted, bounds.x + bounds.w - window_x);
            }
            if (wanted <= logical_width) return;
            if (!sdl_c.SDL_SetWindowSize(self.window, wanted, logical_height)) log.warn("window not widened: {s}", .{sdl_c.SDL_GetError()});
        }

        /// Whether a window event's window is this painter's to redraw from
        /// the watch: its own only. A window being opened (not yet listed in
        /// `App.windows`) or the popover window resizing never redraws the
        /// main window from inside the call that moved it.
        ///
        /// - `self`: the window's painter.
        /// - `window_id`: the event's window.
        /// - Returns: true when this painter redraws for it.
        fn drawsFor(self: *const Self, window_id: sdl_c.SDL_WindowID) bool {
            if (self.window_number != 0) return window_id == self.window_number;
            return window_id == sdl_c.SDL_GetWindowID(self.window);
        }
    };
}

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
}
