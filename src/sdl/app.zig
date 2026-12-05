//! The ziggui runtime's app: opens an OS window via SDL3, drives an event
//! loop (`EventLoop`), and presents frames. Rendering prefers the SDL_GPU
//! backend (`gpu/gpu.zig`: Metal on macOS, Vulkan on Linux/Windows) and falls
//! back to the pure-Zig software rasterizer (the `DisplayList` command list
//! rasterized on the CPU and uploaded to an SDL streaming texture) when no GPU
//! is available: same command list, same output, so apps never notice which
//! backend ran.
//!
//! The `sdl` module is the only part of ziggui that links SDL/C. It is
//! compiled into application executables, never into the core library or its
//! test suite, so `zig build test` stays headless and works in Docker.
//!
//! An app sets its handlers on `App.shared()` and then calls
//! `App.shared().run(allocator, AppState, state, config, body, popover window)`, which
//! returns when the loop ends.

const std = @import("std");
const log = std.log.scoped(.ziggui_app);
const mod = @import("module.zig");
const renderer = @import("renderer");
const views = @import("views");
const sdl_c = @import("sdl_c");

/// The running app: its window, its loop flag, and the handlers an app
/// installs. One per process (`shared`); `run` fills the window and loop
/// fields for its duration, so tray and menu callbacks can show or hide the
/// window or quit.
pub const App = struct {
    const Self = @This();

    /// Ceiling on the idle wait (ms) when the app has no busy work. A fully
    /// blocking `SDL_WaitEvent` only returns on an SDL event, so state changed by a
    /// context that posts none (most importantly a tray/menu callback) isn't
    /// observed until the next incidental event. When the window is visible that's
    /// the user's next mouse-over; when it's hidden-to-tray there's no window to
    /// receive one, so `quit()` from the tray would hang the process forever.
    /// Capping the wait lets the loop re-check `running` (and re-run the frame hook,
    /// e.g. tray status) ~every 250 ms while idle. Both idle wait sites skip the
    /// redraw on a timeout (nothing changed), so this stays ~free (measured <0.5%
    /// CPU idle) while bounding worst-case tray-action latency to this interval
    /// instead of "until the next incidental event".
    pub const idle_wake_ms: c_int = 1000;

    /// The caret blinks ~530 ms per phase (the macOS default); any key or click
    /// restarts the cycle solid, so the caret never vanishes while typing.
    pub const blink_ms: u64 = 530;

    /// The running window, set for the duration of `run`.
    window: ?*sdl_c.SDL_Window = null,

    /// The running loop's flag, set for the duration of `run`.
    running: ?*bool = null,

    /// Whether a window-close request hides to the tray (true) or quits (false).
    hide_on_close: bool = false,

    /// The running loop's animator, set for the duration of `run`.
    active_animator: ?*renderer.Animator = null,

    /// Bundled faces for weight/italic/mono (see `renderer.FontSet`); set for the run.
    fonts: ?*renderer.FontSet = null,

    /// An optional "busy" predicate (see `setBusyCheck`).
    ///
    /// - Returns: true while the app has work in flight.
    busy_check: ?*const fn () bool = null,

    /// An optional wake-cadence provider (see `setBusyInterval`).
    ///
    /// - Returns: the wake interval while busy, in milliseconds; 0 when idle.
    busy_interval: ?*const fn () u32 = null,

    /// When the caret's blink cycle last restarted (SDL ticks).
    blink_epoch: u64 = 0,

    /// The phase the last frame drew, so idle waits know when a redraw is due.
    caret_drawn: bool = true,

    /// An optional theme provider (see `setThemeProvider`).
    ///
    /// - Returns: the theme to draw with.
    theme_provider: ?*const fn () renderer.Theme = null,

    /// An optional per-frame hook (see `setFrameHook`).
    frame_hook: ?*const fn () void = null,

    /// An optional key-down handler (see `setKeyHandler`).
    ///
    /// - `keycode`: the SDL keycode (`SDLK_*`).
    /// - `modifiers`: the modifier mask (`SDL_KMOD_*`).
    /// - Returns: true when the app consumed the key.
    key_handler: ?*const fn (keycode: u32, modifiers: u16) bool = null,

    /// The key-up and quit handlers (see `views.AppHooks`).
    hooks: views.AppHooks = .{},

    /// An optional focus handler (see `setFocusHandler`).
    ///
    /// - `gained`: true when the window gained focus, false when it lost it.
    focus_handler: ?*const fn (gained: bool) void = null,

    /// An optional display handler (see `setDisplayHandler`).
    display_handler: ?*const fn () void = null,

    /// An optional typed-text handler (see `setTextHandler`).
    ///
    /// - `typed`: the UTF-8 text typed.
    /// - Returns: true when the app consumed the text.
    text_handler: ?*const fn (typed: []const u8) bool = null,

    /// An optional mouse handler (see `setMouseHandler`).
    ///
    /// - `event`: the press, release, motion or wheel.
    /// - Returns: true when the app consumed the event.
    mouse_handler: ?*const fn (event: mod.MouseEvent) bool = null,

    /// Called with the path of each file dropped onto the window.
    ///
    /// - `path`: the dropped file's path.
    drop_handler: ?*const fn (path: []const u8) void = null,

    /// The body `runMain` hands UIKit's launch to run (tvOS), until it runs.
    ///
    /// - `context`: `main_context`.
    main_body: ?*const fn (context: *anyopaque) void = null,

    /// The context `runMain` hands its body.
    main_context: ?*anyopaque = null,

    /// The cursor's last known position in logical points, or null when it has left
    /// the window. Fed into `Context.hover_point` each frame for hover highlights.
    hover_point: ?renderer.Point = null,

    /// Where the primary button went down in the main window, while it is held;
    /// null otherwise. Fed into `Context.press_point` each frame, so a button
    /// draws pressed while the pointer holds it.
    press_point: ?renderer.Point = null,

    /// The main window's `onHover` regions from the last frame (arena-backed, like
    /// the hit regions), compared with each pointer move by `views.PointerInput.hover`.
    hover_regions: std.ArrayList(views.HoverRegion) = .empty,

    /// The main window's focus regions from the last frame (arena-backed, like
    /// the hit regions): what a press focuses, Tab walks, and keys go up.
    focus_regions: std.ArrayList(views.FocusRegion) = .empty,

    /// Scale converting SDL mouse coordinates (logical window points) into the
    /// design-point space that hit/scroll regions live in. The event loop updates
    /// it each frame to `pixel_density / display_scale`: 1.0 on macOS (where the OS
    /// UI scale rides on the backing scale), but <1 on Windows/Linux at a non-100%
    /// OS display-scale setting, where the two diverge.
    event_scale: f32 = 1,

    /// When true, the loop prints rolling frame-time statistics (last/avg/max ms + the
    /// equivalent fps) to stderr ~once per second. Off by default; also enabled at
    /// startup if the `ZIGGUI_FRAME_LOG` environment variable is set. Useful for
    /// profiling the software rasterizer without a GPU profiler.
    frame_log: bool = false,

    /// The system cursors made so far, one per `views.PointerStyle`, by its tag.
    cursors: [@typeInfo(views.PointerStyle).@"enum".field_names.len]?*sdl_c.SDL_Cursor = @splat(null),

    /// The pointer look showing.
    pointer_style: views.PointerStyle = .default,

    /// The main window's frame when it was last neither maximized, minimized
    /// nor full screen (`noteWindowFrame`); what `windowFrame` reports while
    /// it is maximized. Null until the window opens.
    restored_frame: ?mod.WindowFrame = null,

    /// Set from a signal handler when another launch of the app asked this
    /// one to come forward (`AppInstance.activate`); the loop shows the
    /// window on its next wake (`takeActivationRequest`).
    activation_requested: std.atomic.Value(bool) = .init(false),

    /// The windows `openWindow` opened that are still open (or closing until
    /// the loop's next pass), oldest first; empty outside `run`.
    windows: std.ArrayList(*mod.AppWindow) = .empty,

    /// What a window opened at run time draws with, lent by the loop for
    /// the duration of `run`; null outside it.
    window_resources: ?*mod.WindowResources = null,

    /// The window that last took the keyboard (`focusedWindow`).
    focused_window: views.WindowId = .main,

    /// The process's app.
    var shared_app: Self = .{};

    /// The process's app.
    ///
    /// - Returns: the shared app.
    pub fn shared() *Self {
        return &shared_app;
    }

    /// Runs the app until the loop ends. `body` is invoked each frame to
    /// (re)build the view tree from the current application state; state
    /// mutations triggered by events cause the next frame to reflect the change.
    /// When `popover_window` is non-null, a hidden borderless window hosting `popover_window.body`
    /// is created too; `PopoverWindow.show` opens it under the pointer (a status-item
    /// click is the usual trigger).
    ///
    /// - `self`: the app.
    /// - `allocator`: allocator for the loop's resources.
    /// - `AppState`: the app's state type.
    /// - `state`: the app's state, handed to `body`.
    /// - `config`: the window and rendering configuration.
    /// - `body`: builds the main window's view tree.
    /// - `popover_window`: the popover window, or null for none.
    /// - Returns: nothing once the loop ends; propagates SDL start-up and
    ///   allocation failure.
    pub fn run(
        self: *Self,
        allocator: std.mem.Allocator,
        comptime AppState: type,
        state: *AppState,
        config: mod.AppConfig,
        body: *const fn (*AppState) views.View,
        popover_window: ?mod.PopoverWindowSpecification(AppState),
    ) !void {
        log.debug("{s}:{d} :: {s}", .{ @src().file, @src().line, @src().fn_name });
        _ = self;
        const event_loop = try mod.EventLoop(AppState).create(allocator, state, config, body, popover_window);
        defer event_loop.destroy();
        event_loop.run();
    }

    /// Wakes the event loop from any thread (a worker finished something the UI
    /// should show). Safe to call before/after `run`; a no-op while SDL is down.
    ///
    /// - `self`: the app.
    pub fn wake(self: *const Self) void {
        _ = self;
        var event = std.mem.zeroes(sdl_c.SDL_Event);
        event.type = sdl_c.SDL_EVENT_USER;
        _ = sdl_c.SDL_PushEvent(&event);
    }

    /// Runs `body` as the app's main: at once on a desktop OS; on tvOS from
    /// inside UIKit's launch (`SDL_RunApp`), since UIKit owns the main thread
    /// and the window can open only once the app has finished launching. An
    /// app calls it from `main` with everything it does there, `run`
    /// included. On tvOS the process ends when `body` returns.
    ///
    /// - `self`: the app.
    /// - `context`: handed to `body`.
    /// - `body`: the app's main.
    pub fn runMain(self: *Self, context: *anyopaque, body: *const fn (context: *anyopaque) void) void {
        log.debug("{s}:{d} :: {s}", .{ @src().file, @src().line, @src().fn_name });
        if (mod.os_tag != .tvos) return body(context);
        self.main_body = body;
        self.main_context = context;
        // UIApplicationMain reads the process's name from its arguments.
        var name = "ziggui".*;
        var arguments = [_][*c]u8{ &name, null };
        const status = sdl_c.SDL_RunApp(1, &arguments, Self.launched, null);
        if (status != 0) log.err("UIKit's launch ended with status {d}", .{status});
    }

    /// Whether the remote's Menu (Back) button leaves the app for the Home
    /// screen (tvOS): off, the default, it reaches the app as Escape; an app
    /// turns it on where Back has nowhere left to go (its top level), as the
    /// system's apps do. A no-op elsewhere.
    ///
    /// - `self`: the app.
    /// - `exits`: true to hand Menu to the system.
    pub fn setRemoteMenuExits(self: *const Self, exits: bool) void {
        _ = self;
        if (mod.os_tag != .tvos) return;
        _ = sdl_c.SDL_SetHint(sdl_c.SDL_HINT_APPLE_TV_CONTROLLER_UI_EVENTS, if (exits) "1" else "0");
    }

    /// The main window's safe area, as insets in design points: the edge of a
    /// television that may fall outside the picture (tvOS overscan), where
    /// nothing that must be seen belongs; zero on a desktop OS.
    ///
    /// - `self`: the app.
    /// - Returns: the insets, zero without a window.
    pub fn safeAreaInsets(self: *const Self) renderer.EdgeInsets {
        const window = self.window orelse return .zero;
        var safe: sdl_c.SDL_Rect = undefined;
        var width: c_int = 0;
        var height: c_int = 0;
        if (!sdl_c.SDL_GetWindowSafeArea(window, &safe) or !sdl_c.SDL_GetWindowSize(window, &width, &height)) return .zero;
        const right = width - (safe.x + safe.w);
        const below = height - (safe.y + safe.h);
        const scale = self.event_scale;
        return .{
            .top = @as(f32, @floatFromInt(@max(safe.y, 0))) * scale,
            .leading = @as(f32, @floatFromInt(@max(safe.x, 0))) * scale,
            .bottom = @as(f32, @floatFromInt(@max(below, 0))) * scale,
            .trailing = @as(f32, @floatFromInt(@max(right, 0))) * scale,
        };
    }

    /// Asks the run loop to exit (e.g. from a tray "Quit" entry). Only flips the
    /// flag: a tray/menu callback fires inside macOS's Cocoa menu-tracking loop,
    /// which swallows any SDL wakeup event we'd push here, so the loop can't be
    /// woken from this context. Instead the loop caps its idle wait
    /// (`idle_wake_ms`) and re-checks `running` on the timeout.
    ///
    /// - `self`: the app.
    pub fn quit(self: *const Self) void {
        if (self.running) |running| running.* = false;
    }

    /// Takes a request from another launch to come forward
    /// (`activation_requested`), clearing it.
    ///
    /// - `self`: the app.
    /// - Returns: true when one was waiting.
    pub fn takeActivationRequest(self: *Self) bool {
        return self.activation_requested.swap(false, .acq_rel);
    }

    /// Shows and raises the window (e.g. from a tray "Open" entry).
    ///
    /// - `self`: the app.
    pub fn showWindow(self: *const Self) void {
        if (self.window) |window| {
            _ = sdl_c.SDL_ShowWindow(window);
            _ = sdl_c.SDL_RaiseWindow(window);
        }
    }

    /// Hides the window without quitting (the app keeps running in the tray).
    ///
    /// - `self`: the app.
    pub fn hideWindow(self: *const Self) void {
        if (self.window) |window| _ = sdl_c.SDL_HideWindow(window);
    }

    /// Swaps the entries of a native menu-bar submenu built `replaceable`
    /// (`views.CommandItem.replaceable`), as a recent list changes; macOS
    /// only, since the bar elsewhere is the app's own drawn `MenuBar`.
    ///
    /// - `self`: the app.
    /// - `title`: the title of the entry that opens the submenu.
    /// - `items`: the new entries; titles copied, actions kept until the next swap.
    pub fn replaceSubmenu(self: *const Self, title: []const u8, items: []const views.CommandItem) void {
        _ = self;
        if (mod.os_tag == .macos) mod.Cocoa.shared().replaceSubmenu(title, items);
    }

    /// Minimizes the main window (a custom title bar's minimize button).
    ///
    /// - `self`: the app.
    pub fn minimizeWindow(self: *const Self) void {
        if (self.window) |window| _ = sdl_c.SDL_MinimizeWindow(window);
    }

    /// Maximizes the main window, or restores it when it is maximized (a custom
    /// title bar's maximize button).
    ///
    /// - `self`: the app.
    pub fn toggleMaximized(self: *const Self) void {
        const window = self.window orelse return;
        if (self.isMaximized()) _ = sdl_c.SDL_RestoreWindow(window) else _ = sdl_c.SDL_MaximizeWindow(window);
    }

    /// Reports whether the main window is maximized (a custom title bar draws
    /// restore rather than maximize).
    ///
    /// - `self`: the app.
    /// - Returns: true when it is; false with no window.
    pub fn isMaximized(self: *const Self) bool {
        const window = self.window orelse return false;
        return (sdl_c.SDL_GetWindowFlags(window) & sdl_c.SDL_WINDOW_MAXIMIZED) != 0;
    }

    /// Puts the main window in full screen, or takes it out (a video player's
    /// ⌃⌘F). On macOS it is the system's full-screen space, as the green
    /// button gives.
    ///
    /// - `self`: the app.
    pub fn toggleFullScreen(self: *const Self) void {
        self.setFullScreen(!self.isFullScreen());
    }

    /// Puts the main window in full screen or takes it out, whichever state
    /// it is in now: a view that fills the window asks for the state it
    /// wants, so a window the user moved some other way does not go wrong.
    ///
    /// - `self`: the app.
    /// - `full_screen`: true for full screen.
    pub fn setFullScreen(self: *const Self, full_screen: bool) void {
        const window = self.window orelse return;
        if (self.isFullScreen() == full_screen) return;
        _ = sdl_c.SDL_SetWindowFullscreen(window, full_screen);
    }

    /// Reports whether the main window is in full screen.
    ///
    /// - `self`: the app.
    /// - Returns: true when it is; false with no window.
    pub fn isFullScreen(self: *const Self) bool {
        const window = self.window orelse return false;
        return (sdl_c.SDL_GetWindowFlags(window) & sdl_c.SDL_WINDOW_FULLSCREEN) != 0;
    }

    /// The main window's frame to remember, in points: where it is and how
    /// big, or, while it is maximized, minimized or full screen, where it was
    /// and how big before (the frame `AppConfig.x`/`y`/`width`/`height` take
    /// with `maximized`), so a quit from full screen never saves the screen.
    ///
    /// - `self`: the app.
    /// - Returns: the frame; null with no window.
    pub fn windowFrame(self: *const Self) ?mod.WindowFrame {
        const window = self.window orelse return null;
        const flags = sdl_c.SDL_GetWindowFlags(window);
        if ((flags & (sdl_c.SDL_WINDOW_MAXIMIZED | sdl_c.SDL_WINDOW_MINIMIZED | sdl_c.SDL_WINDOW_FULLSCREEN)) != 0) {
            if (self.restored_frame) |restored| return restored;
        }
        return Self.currentFrame(window);
    }

    /// The main window's place to save: `windowFrame` and whether it is
    /// maximized, given back at launch through `AppConfig.restoring`.
    ///
    /// - `self`: the app.
    /// - Returns: the place; null with no window.
    pub fn windowPlace(self: *const Self) ?views.WindowPlace {
        const frame = self.windowFrame() orelse return null;
        return .{ .x = frame.x, .y = frame.y, .width = frame.width, .height = frame.height, .maximized = self.isMaximized() };
    }

    /// Records `window`'s frame as its restored one, unless it is maximized,
    /// minimized or full screen. The event loop calls it as the main window
    /// opens, moves and resizes.
    ///
    /// - `self`: the app.
    /// - `window`: the main window.
    pub fn noteWindowFrame(self: *Self, window: *sdl_c.SDL_Window) void {
        const flags = sdl_c.SDL_GetWindowFlags(window);
        if ((flags & (sdl_c.SDL_WINDOW_MAXIMIZED | sdl_c.SDL_WINDOW_MINIMIZED | sdl_c.SDL_WINDOW_FULLSCREEN)) != 0) return;
        self.restored_frame = Self.currentFrame(window) orelse return;
    }

    /// Asks to close the main window, as its OS close button does: with
    /// `AppConfig.hide_on_close` it hides to the tray, else the quit handler
    /// (`setQuitHandler`) may refuse (a custom title bar's close button).
    ///
    /// - `self`: the app.
    pub fn requestClose(self: *const Self) void {
        if (self.hide_on_close) return self.hideWindow();
        // While windows `openWindow` opened are open, closing the main one hides it: the app runs on.
        if (self.openWindowCount() > 0) return self.hideWindow();
        if (self.running) |running| self.hooks.requestQuit(running);
    }

    /// Opens a window beside the main one, at run time (from a tap, a menu
    /// command, the frame hook; once `run` has started): its own `body` drawn
    /// from its own `state`, with its own sheets, alerts, popovers, focus,
    /// hover, scroll and frames. The app runs while any of its windows is
    /// open; closing the last one quits (`setQuitHandler` asked), unless the
    /// app hides to the tray. The main window's close button only hides it
    /// while others are open (`showWindow` brings it back).
    ///
    /// - `self`: the app.
    /// - `AppState`: the window's state type.
    /// - `state`: its state, app-owned at a stable address until `closed` is told.
    /// - `specification`: its title, size, place, chrome and handlers.
    /// - `body`: builds its view tree, each frame.
    /// - Returns: the window's identifier; `AppError.NotRunning` outside
    ///   `run`, `AppError.SdlInit` when SDL cannot make the window, and
    ///   allocation failure.
    pub fn openWindow(
        self: *Self,
        comptime AppState: type,
        state: *AppState,
        specification: mod.WindowSpecification(AppState),
        body: *const fn (*AppState) views.View,
    ) !views.WindowId {
        log.debug("{s}:{d} :: {s}", .{ @src().file, @src().line, @src().fn_name });
        const resources = self.window_resources orelse return mod.AppError.NotRunning;
        const allocator = resources.allocator;
        try self.windows.ensureUnusedCapacity(allocator, 1);
        const Binding = mod.AppWindowBinding(AppState);
        const binding = try allocator.create(Binding);
        binding.* = .{ .state = state, .body = body, .specification = specification };
        // This runtime decides when the last window's close quits, so SDL must not.
        _ = sdl_c.SDL_SetHint(sdl_c.SDL_HINT_QUIT_ON_LAST_WINDOW_CLOSE, "0");
        // `create` frees the binding when it fails.
        const window = try mod.AppWindow.create(resources, binding.shape(resources.config), binding, &Binding.vtable);
        self.windows.appendAssumeCapacity(window);
        return window.id;
    }

    /// Closes a window without asking (the app's own Close, after its
    /// question): it hides at once, its `closed` handler is told and it is
    /// freed on the loop's next pass. The main window hides instead (its
    /// loop owns it). Closing the last window quits, as its close button does.
    /// A drag under way in it ends at once.
    ///
    /// - `self`: the app.
    /// - `window`: the window; an unknown or closed one is ignored.
    pub fn dismissWindow(self: *Self, window: views.WindowId) void {
        if (window == .main) return self.hideWindow();
        const opened = self.windowOf(window) orelse return;
        if (opened.closing) return;
        // A press under way there (a drag) ends now, its `end` told while the
        // window's state still lives: its release would come after `closed`.
        if (opened.press_point != null) {
            opened.press_point = null;
            views.PointerInput.shared().endDrag();
        }
        opened.closing = true;
        _ = sdl_c.SDL_HideWindow(opened.window);
    }

    /// Asks to close a window, as its close button does: the window's
    /// `should_close` may keep it open; the main window goes through
    /// `requestClose`.
    ///
    /// - `self`: the app.
    /// - `window`: the window.
    pub fn requestWindowClose(self: *Self, window: views.WindowId) void {
        if (window == .main) return self.requestClose();
        const opened = self.windowOf(window) orelse return;
        if (opened.closing) return;
        if (!opened.vtable.should_close(opened.binding, window)) return;
        self.dismissWindow(window);
    }

    /// Shows a window and brings it to the front with the keyboard.
    ///
    /// - `self`: the app.
    /// - `window`: the window.
    pub fn focusWindow(self: *const Self, window: views.WindowId) void {
        const sdl_window = self.sdlWindowOf(window) orelse return;
        _ = sdl_c.SDL_ShowWindow(sdl_window);
        _ = sdl_c.SDL_RaiseWindow(sdl_window);
    }

    /// Changes a window's title.
    ///
    /// - `self`: the app.
    /// - `window`: the window.
    /// - `title`: the title (copied; cut at 1023 bytes for the main window).
    pub fn setWindowTitle(self: *Self, window: views.WindowId, title: []const u8) void {
        if (window != .main) {
            const opened = self.windowOf(window) orelse return;
            return opened.setTitle(title);
        }
        const sdl_window = self.window orelse return;
        var buffer: [1024]u8 = undefined;
        const length = @min(title.len, buffer.len - 1);
        @memcpy(buffer[0..length], title[0..length]);
        buffer[length] = 0;
        _ = sdl_c.SDL_SetWindowTitle(sdl_window, @ptrCast(&buffer));
    }

    /// The window in front: the one that last took the keyboard while it is
    /// still open and shown, else the main window when it shows, else the
    /// newest open window. A macOS menu command acts on it.
    ///
    /// - `self`: the app.
    /// - Returns: the window, or null with none shown.
    pub fn focusedWindow(self: *const Self) ?views.WindowId {
        if (self.focused_window != .main) {
            if (self.windowOf(self.focused_window)) |opened| if (opened.isVisible()) return opened.id;
        }
        if (self.window) |main| if ((sdl_c.SDL_GetWindowFlags(main) & sdl_c.SDL_WINDOW_HIDDEN) == 0) return .main;
        var index = self.windows.items.len;
        while (index > 0) {
            index -= 1;
            if (self.windows.items[index].isVisible()) return self.windows.items[index].id;
        }
        return null;
    }

    /// A window's place to save (`WindowSpecification.place` reopens it
    /// there; for the main window `windowPlace`).
    ///
    /// - `self`: the app.
    /// - `window`: the window.
    /// - Returns: the place; null for an unknown window.
    pub fn windowPlaceOf(self: *const Self, window: views.WindowId) ?views.WindowPlace {
        if (window == .main) return self.windowPlace();
        const opened = self.windowOf(window) orelse return null;
        return opened.place();
    }

    /// Reports whether a window is open: the main window while the loop
    /// runs and it shows, another until it is closed.
    ///
    /// - `self`: the app.
    /// - `window`: the window.
    /// - Returns: true when it is open.
    pub fn isWindowOpen(self: *const Self, window: views.WindowId) bool {
        if (window == .main) {
            const main = self.window orelse return false;
            return (sdl_c.SDL_GetWindowFlags(main) & sdl_c.SDL_WINDOW_HIDDEN) == 0;
        }
        const opened = self.windowOf(window) orelse return false;
        return !opened.closing;
    }

    /// How many windows `openWindow` opened are open (the main window aside).
    ///
    /// - `self`: the app.
    /// - Returns: the count.
    pub fn openWindowCount(self: *const Self) usize {
        var count: usize = 0;
        for (self.windows.items) |opened| {
            if (!opened.closing) count += 1;
        }
        return count;
    }

    /// The windows `openWindow` opened that are open, oldest first.
    ///
    /// - `self`: the app.
    /// - `buffer`: where the identifiers go.
    /// - Returns: the identifiers, a prefix of `buffer` (as many as fit).
    pub fn openWindows(self: *const Self, buffer: []views.WindowId) []views.WindowId {
        var count: usize = 0;
        for (self.windows.items) |opened| {
            if (opened.closing or count == buffer.len) continue;
            buffer[count] = opened.id;
            count += 1;
        }
        return buffer[0..count];
    }

    /// Minimizes a window (a drawn title bar's minimize button).
    ///
    /// - `self`: the app.
    /// - `window`: the window.
    pub fn minimizeWindowOf(self: *const Self, window: views.WindowId) void {
        const sdl_window = self.sdlWindowOf(window) orelse return;
        _ = sdl_c.SDL_MinimizeWindow(sdl_window);
    }

    /// Maximizes a window, or restores it when maximized.
    ///
    /// - `self`: the app.
    /// - `window`: the window.
    pub fn toggleMaximizedOf(self: *const Self, window: views.WindowId) void {
        const sdl_window = self.sdlWindowOf(window) orelse return;
        if (self.isMaximizedOf(window)) _ = sdl_c.SDL_RestoreWindow(sdl_window) else _ = sdl_c.SDL_MaximizeWindow(sdl_window);
    }

    /// Reports whether a window is maximized.
    ///
    /// - `self`: the app.
    /// - `window`: the window.
    /// - Returns: true when it is; false for an unknown window.
    pub fn isMaximizedOf(self: *const Self, window: views.WindowId) bool {
        const sdl_window = self.sdlWindowOf(window) orelse return false;
        return (sdl_c.SDL_GetWindowFlags(sdl_window) & sdl_c.SDL_WINDOW_MAXIMIZED) != 0;
    }

    /// Moves and resizes a window (a refit after the displays changed): moved
    /// first, then sized, so the system fits the new size to the display the
    /// window lands on rather than the one it leaves. Two requests, not one:
    /// a window manager may apply them a frame apart, and this does not wait
    /// for it (a Wayland compositor never applies the move). A maximized,
    /// minimized or full-screen window is left as it is.
    ///
    /// - `self`: the app.
    /// - `window`: the window; an unknown or closed one is ignored.
    /// - `frame`: where it goes and how big, in points (desktop coordinates).
    pub fn setWindowFrameOf(self: *const Self, window: views.WindowId, frame: mod.WindowFrame) void {
        const sdl_window = self.sdlWindowOf(window) orelse return;
        const flags = sdl_c.SDL_GetWindowFlags(sdl_window);
        if ((flags & (sdl_c.SDL_WINDOW_MAXIMIZED | sdl_c.SDL_WINDOW_MINIMIZED | sdl_c.SDL_WINDOW_FULLSCREEN)) != 0) return;
        _ = sdl_c.SDL_SetWindowPosition(sdl_window, frame.x, frame.y);
        _ = sdl_c.SDL_SetWindowSize(sdl_window, @intCast(@min(frame.width, std.math.maxInt(c_int))), @intCast(@min(frame.height, std.math.maxInt(c_int))));
    }

    /// Every display's usable area (its bounds less the menu bar, Dock or
    /// taskbar), in points, in the desktop coordinates windows are placed
    /// in: the primary display first, then the others in SDL's order.
    ///
    /// - `self`: the app.
    /// - `buffer`: where the areas go.
    /// - Returns: the areas, a prefix of `buffer` (as many as fit); empty
    ///   before SDL's video starts or with no display.
    pub fn displayUsableBounds(self: *const Self, buffer: []mod.WindowFrame) []mod.WindowFrame {
        _ = self;
        var count: c_int = 0;
        const displays = sdl_c.SDL_GetDisplays(&count) orelse return buffer[0..0];
        defer sdl_c.SDL_free(displays);
        const primary = sdl_c.SDL_GetPrimaryDisplay();
        var filled: usize = 0;
        // Two passes: the primary display, then the rest.
        for ([_]bool{ true, false }) |primary_pass| {
            for (displays[0..@intCast(@max(count, 0))]) |display| {
                if ((display == primary) != primary_pass or filled == buffer.len) continue;
                var bounds: sdl_c.SDL_Rect = undefined;
                if (!sdl_c.SDL_GetDisplayUsableBounds(display, &bounds)) continue;
                if (bounds.w <= 0 or bounds.h <= 0) continue;
                buffer[filled] = .{ .x = bounds.x, .y = bounds.y, .width = @intCast(bounds.w), .height = @intCast(bounds.h) };
                filled += 1;
            }
        }
        return buffer[0..filled];
    }

    /// The window `openWindow` opened with an identifier, closing or not.
    ///
    /// - `self`: the app.
    /// - `window`: the identifier.
    /// - Returns: the window, or null.
    pub fn windowOf(self: *const Self, window: views.WindowId) ?*mod.AppWindow {
        for (self.windows.items) |opened| {
            if (opened.id == window) return opened;
        }
        return null;
    }

    /// Reports whether an SDL window is one `openWindow` opened (its events
    /// are its own, not the main window's).
    ///
    /// - `self`: the app.
    /// - `window_id`: the SDL window's number.
    /// - Returns: true when it is.
    pub fn ownsWindow(self: *const Self, window_id: sdl_c.SDL_WindowID) bool {
        return window_id != 0 and self.windowOf(views.WindowId.fromNumber(window_id)) != null;
    }

    /// Notes that a window took the keyboard: the focus the window before it
    /// had is kept for it (`Focus.park`) and this one's given back.
    ///
    /// - `self`: the app.
    /// - `window`: the window that took it.
    pub fn noteFocusedWindow(self: *Self, window: views.WindowId) void {
        if (window == self.focused_window) return;
        views.Focus.shared().park(self.focused_window.number());
        views.Focus.shared().unpark(window.number());
        self.focused_window = window;
    }

    /// Frees the windows that closed since the last pass, telling each
    /// `closed` first; when that leaves no window shown, asks to quit, as
    /// closing the last window does (not for an app that hides to the tray),
    /// and shows the main window again when the app refuses (it asks first).
    /// The loop calls it at the top of each pass.
    ///
    /// - `self`: the app.
    /// - `running`: the loop's flag.
    pub fn reapClosedWindows(self: *Self, running: *bool) void {
        var reaped = false;
        var index: usize = 0;
        while (index < self.windows.items.len) {
            const opened = self.windows.items[index];
            if (!opened.closing) {
                index += 1;
                continue;
            }
            // Told while it is still listed, so its place still answers.
            opened.vtable.closed(opened.binding, opened.id);
            // The handler may have opened or closed windows: find it again.
            const at = std.mem.findScalar(*mod.AppWindow, self.windows.items, opened) orelse {
                index += 1;
                continue;
            };
            _ = self.windows.orderedRemove(at);
            // The keyboard was its: the main window's focus is the one in hand
            // until another window takes the keyboard (`noteFocusedWindow`).
            if (self.focused_window == opened.id) {
                views.Focus.shared().unpark(views.WindowId.main.number());
                self.focused_window = .main;
            }
            opened.destroy();
            reaped = true;
        }
        if (reaped and !self.hide_on_close and self.focusedWindow() == null) {
            self.hooks.requestQuit(running);
            // Refused (the app asks first, in the main window): bring that
            // window back, or the app runs on with nothing on screen.
            if (running.*) self.showWindow();
        }
    }

    /// Closes every window `openWindow` opened, telling each `closed` while
    /// its place still answers: the loop calls it as it ends.
    ///
    /// - `self`: the app.
    /// - `allocator`: what holds the list.
    pub fn closeAllWindows(self: *Self, allocator: std.mem.Allocator) void {
        // The loop is ending: a `closed` handler's `openWindow` is refused
        // (`AppError.NotRunning`) rather than opening a window no one frees.
        self.window_resources = null;
        while (self.windows.items.len > 0) {
            const opened = self.windows.items[self.windows.items.len - 1];
            opened.vtable.closed(opened.binding, opened.id);
            // Removed by identity: the handler may have closed others.
            if (std.mem.findScalar(*mod.AppWindow, self.windows.items, opened)) |at| _ = self.windows.orderedRemove(at);
            opened.destroy();
        }
        self.windows.deinit(allocator);
        self.windows = .empty;
        self.focused_window = .main;
    }

    /// Reports whether a window-close request hides to the tray (true) or quits
    /// (false). Mirrors `AppConfig.hide_on_close`, but can be toggled at runtime
    /// from a tray checkbox.
    ///
    /// - `self`: the app.
    /// - Returns: true when closing hides the window.
    pub fn hideOnClose(self: *const Self) bool {
        return self.hide_on_close;
    }

    /// Sets whether a window-close request hides to the tray.
    ///
    /// - `self`: the app.
    /// - `value`: true to hide, false to quit.
    pub fn setHideOnClose(self: *Self, value: bool) void {
        self.hide_on_close = value;
    }

    /// The running app's animator, so view callbacks can start animations
    /// (e.g. `App.shared().animator().?.animateTo(&state, 1, 0.3, .easeInOut)`).
    /// Set for the duration of `run`.
    ///
    /// - `self`: the app.
    /// - Returns: the animator, or null outside `run`.
    pub fn animator(self: *const Self) ?*renderer.Animator {
        return self.active_animator;
    }

    /// Sets an optional "busy" predicate: while it returns true the loop wakes on
    /// a ~60fps timeout (instead of blocking on input) and rebuilds each frame, so
    /// the app's `body` can poll in-flight work (e.g. a streaming socket). Mirrors
    /// the animator-active branch.
    ///
    /// - `self`: the app.
    /// - `check`: the predicate, or null for none.
    pub fn setBusyCheck(self: *Self, check: ?*const fn () bool) void {
        self.busy_check = check;
    }

    /// Sets a cadence-returning generalization of `setBusyCheck`: while the
    /// provider returns a non-zero interval (ms), the loop wakes on that timeout
    /// instead of blocking on input and rebuilds each frame, so a heavy GPU job
    /// can repaint a spinner at 10 fps (not fighting the worker for the GPU at 60)
    /// while video playback keeps its own smooth cadence. 0 means fully idle
    /// (block on input). Takes precedence over the boolean predicate when both
    /// are set.
    ///
    /// - `self`: the app.
    /// - `interval`: the provider, or null for none.
    pub fn setBusyInterval(self: *Self, interval: ?*const fn () u32) void {
        self.busy_interval = interval;
    }

    /// Sets an optional theme provider, queried once per frame so the app can
    /// switch light/dark (or any theme) live without restarting. When null the
    /// loop uses the static `AppConfig.theme`.
    ///
    /// - `self`: the app.
    /// - `provider`: the provider, or null for none.
    pub fn setThemeProvider(self: *Self, provider: ?*const fn () renderer.Theme) void {
        self.theme_provider = provider;
    }

    /// Sets an optional per-frame hook, invoked once each main-loop iteration
    /// (before the frame is drawn). Use it to push app state into retained OS
    /// surfaces that live outside the view tree, e.g. refreshing a system-tray
    /// menu's labels/icon. Runs on the main thread, so it is safe to call SDL
    /// tray setters from here.
    ///
    /// - `self`: the app.
    /// - `hook`: the hook, or null for none.
    pub fn setFrameHook(self: *Self, hook: ?*const fn () void) void {
        self.frame_hook = hook;
    }

    /// Sets an optional application key handler, called first on every key-down
    /// with the SDL keycode (`SDLK_*`) and modifier mask (`SDL_KMOD_*`, both
    /// reachable via `ziggui.sdl.sdl_c`). Returning true marks the key consumed: the
    /// loop then skips its default text-field editing for that event. Use it for
    /// app shortcuts and clipboard (e.g. ⌘S / ⌘O / ⌘C / ⌘V).
    ///
    /// - `self`: the app.
    /// - `handler`: the handler, or null for none.
    pub fn setKeyHandler(self: *Self, handler: ?*const fn (keycode: u32, modifiers: u16) bool) void {
        self.key_handler = handler;
    }

    /// Sets an optional handler called on every main-window key-up with the SDL
    /// keycode and modifier mask, beside `setKeyHandler`'s key-downs (which it
    /// leaves alone). An app tells an Alt tap from the Alt of Alt+Tab or Alt+F4
    /// with it.
    ///
    /// - `self`: the app.
    /// - `handler`: the handler, or null for none.
    pub fn setKeyUpHandler(self: *Self, handler: ?*const fn (keycode: u32, modifiers: u16) void) void {
        self.hooks.key_up = handler;
    }

    /// Sets an optional handler asked before a quit: on `SDL_EVENT_QUIT` (⌘Q,
    /// the app menu's Quit, a logout) and on the main window's close button.
    /// Returning false keeps the loop running (an app with unsaved work asks
    /// first); unset, both quit as before. `quit()` never asks, so the app's own
    /// Quit, after its question, always ends the loop. The tray's hide-on-close
    /// is not a quit and is not asked about. Set it before SDL starts (`run`,
    /// `MenuBarExtra.init` or `StatusItem.create`, whichever comes first): while
    /// one is set, SDL's signal handlers are turned off
    /// (`SDL_HINT_NO_SIGNAL_HANDLERS`), so SIGINT and SIGTERM end the process as
    /// usual rather than becoming a quit the handler could refuse.
    ///
    /// - `self`: the app.
    /// - `handler`: the handler, or null for none.
    pub fn setQuitHandler(self: *Self, handler: ?*const fn () bool) void {
        self.hooks.quit = handler;
    }

    /// Sets an optional handler for the main window gaining (true) or losing
    /// (false) keyboard focus: an app re-reads state that may have changed while
    /// another app was in front.
    ///
    /// - `self`: the app.
    /// - `handler`: the handler, or null for none.
    pub fn setFocusHandler(self: *Self, handler: ?*const fn (gained: bool) void) void {
        self.focus_handler = handler;
    }

    /// Sets an optional handler told when the displays change: one added,
    /// removed, moved, its mode, scale or orientation changed, or its usable
    /// area (a Dock or taskbar moved). The app re-reads
    /// `displayUsableBounds` and refits its windows.
    ///
    /// - `self`: the app.
    /// - `handler`: the handler, or null for none.
    pub fn setDisplayHandler(self: *Self, handler: ?*const fn () void) void {
        self.display_handler = handler;
    }

    /// Tells the display handler the displays changed. The event loop calls
    /// it for each of SDL's display events.
    ///
    /// - `self`: the app.
    pub fn noteDisplaysChanged(self: *const Self) void {
        if (self.display_handler) |handler| handler();
    }

    /// Sets an optional handler for typed text (after IME composition), called
    /// before the focused field gets it. Returning true consumes it: a terminal
    /// view takes typing this way while it has the keyboard.
    ///
    /// - `self`: the app.
    /// - `handler`: the handler, or null for none.
    pub fn setTextHandler(self: *Self, handler: ?*const fn (typed: []const u8) bool) void {
        self.text_handler = handler;
    }

    /// Sets an optional handler that sees main-window mouse events first;
    /// returning true consumes one (the default hit-testing then skips it). A
    /// terminal view uses it for selection, the wheel and the program's own
    /// mouse reporting.
    ///
    /// - `self`: the app.
    /// - `handler`: the handler, or null for none.
    pub fn setMouseHandler(self: *Self, handler: ?*const fn (event: mod.MouseEvent) bool) void {
        self.mouse_handler = handler;
    }

    /// Sets the handler called with the path of each file dropped onto the window.
    ///
    /// - `self`: the app.
    /// - `handler`: the handler, or null for none.
    pub fn setDropHandler(self: *Self, handler: ?*const fn (path: []const u8) void) void {
        self.drop_handler = handler;
    }

    /// Turns the rolling frame-time log on or off (see `frame_log`).
    ///
    /// - `self`: the app.
    /// - `enabled`: true to log.
    pub fn setFrameLog(self: *Self, enabled: bool) void {
        self.frame_log = enabled;
    }

    /// Reads the OS-level light/dark preference.
    ///
    /// - `self`: the app.
    /// - Returns: the preference, `.unknown` when the platform reports none.
    pub fn systemTheme(self: *const Self) mod.SystemTheme {
        _ = self;
        return switch (sdl_c.SDL_GetSystemTheme()) {
            sdl_c.SDL_SYSTEM_THEME_LIGHT => .light,
            sdl_c.SDL_SYSTEM_THEME_DARK => .dark,
            else => .unknown,
        };
    }

    /// The OS color scheme as a `renderer.ColorScheme`, ready to hand to
    /// `family.forScheme(App.shared().colorScheme())`. Falls back to `.light`
    /// when the platform can't report a preference. Re-query it each frame (or
    /// in a theme provider) to follow the OS live.
    ///
    /// - `self`: the app.
    /// - Returns: the color scheme.
    pub fn colorScheme(self: *const Self) renderer.ColorScheme {
        return if (self.systemTheme() == .dark) .dark else .light;
    }

    /// Prepares what every `SDL_Init` here needs first, since SDL reads it only
    /// when it starts (a tray or status item may start it before `run`): with a
    /// quit handler, SDL's signal handlers stay off, as a handler may refuse a
    /// quit (see `setQuitHandler`); on macOS a Ctrl-click is a right click, as
    /// everywhere on the Mac, so it opens context menus (`onSecondaryTap`) and
    /// never reaches a tap with Ctrl held; the Mac's own look, which the macOS
    /// theme family's automatic look follows (`MacosSystemLook`); the
    /// notification center's delegate, which must be set before SDL finishes
    /// launching the app (`SystemNotificationBackend.prepare`); on tvOS the
    /// Siri Remote as keys rather than a joystick; and a UTF-8
    /// locale (see `useUtf8Locale`).
    ///
    /// - `self`: the app.
    pub fn beforeSdlInit(self: *const Self) void {
        if (self.hooks.quit != null) _ = sdl_c.SDL_SetHint(sdl_c.SDL_HINT_NO_SIGNAL_HANDLERS, "1");
        // The Siri Remote as keys (arrows, Return, Escape, Pause), never a joystick.
        if (mod.os_tag == .tvos) _ = sdl_c.SDL_SetHint(sdl_c.SDL_HINT_TV_REMOTE_AS_JOYSTICK, "0");
        if (mod.os_tag == .macos) _ = sdl_c.SDL_SetHint(sdl_c.SDL_HINT_MAC_CTRL_CLICK_EMULATE_RIGHT_CLICK, "1");
        // The macOS family's automatic look follows this Mac's (flat from macOS 27).
        if (mod.os_tag == .macos) if (mod.MacosVersion.major()) |major| renderer.MacosSystemLook.shared().set(renderer.MacosSystemLook.forVersion(major));
        mod.SystemNotificationBackend.prepare();
        Self.useUtf8Locale();
    }

    /// Brings an SDL event coordinate (logical window points) into the design
    /// points hit/scroll regions live in.
    ///
    /// - `self`: the app.
    /// - `x`: the event's x.
    /// - `y`: the event's y.
    /// - Returns: the point in region space.
    pub fn eventPoint(self: *const Self, x: f32, y: f32) renderer.Point {
        return .{ .x = x * self.event_scale, .y = y * self.event_scale };
    }

    /// The app-requested wake cadence: the interval provider when set, else
    /// 16 ms while the boolean busy predicate holds.
    ///
    /// - `self`: the app.
    /// - Returns: milliseconds between wakes, 0 when idle.
    pub fn busyIntervalMs(self: *const Self) u32 {
        if (self.busy_interval) |interval| return interval();
        if (self.busy_check) |check| {
            if (check()) return 16;
        }
        return 0;
    }

    /// The wait slice while idle: up to the next caret flip when a field is
    /// focused.
    ///
    /// - `self`: the app.
    /// - Returns: milliseconds to wait.
    pub fn idleWaitMs(self: *const Self) c_int {
        if (views.Focus.shared().focused() == null) return Self.idle_wake_ms;
        const left = Self.blink_ms - (sdl_c.SDL_GetTicks() -| self.blink_epoch) % Self.blink_ms;
        return @intCast(@min(left + 1, @as(u64, @intCast(Self.idle_wake_ms))));
    }

    /// Reports whether the caret shows at `now`.
    ///
    /// - `self`: the app.
    /// - `now`: SDL ticks.
    /// - Returns: true in the caret's visible phase.
    pub fn caretPhaseOn(self: *const Self, now: u64) bool {
        return ((now -| self.blink_epoch) / Self.blink_ms) % 2 == 0;
    }

    /// Shows the system cursor for a pointer look (`PointerInput.pointerStyleAt`):
    /// the arrow, the I-beam over text, a resize over a divider, or an open or
    /// closed hand over what a drag moves; each made on first need.
    ///
    /// - `self`: the app.
    /// - `style`: the look to show.
    pub fn setPointerStyle(self: *Self, style: views.PointerStyle) void {
        if (style == self.pointer_style) return;
        self.pointer_style = style;
        const index: usize = @backingInt(style);
        if (self.cursors[index] == null) self.cursors[index] = Self.makeCursor(style);
        if (self.cursors[index]) |cursor| _ = sdl_c.SDL_SetCursor(cursor);
    }

    /// Frees the system cursors `setPointerStyle` made, before SDL quits,
    /// and goes back to the arrow, so a later loop makes them again.
    ///
    /// - `self`: the app.
    pub fn releaseCursors(self: *Self) void {
        for (&self.cursors) |*slot| {
            if (slot.*) |cursor| sdl_c.SDL_DestroyCursor(cursor);
            slot.* = null;
        }
        self.pointer_style = .default;
    }

    /// The SDL window behind an identifier.
    ///
    /// - `self`: the app.
    /// - `window`: the identifier.
    /// - Returns: the SDL window, or null for an unknown or closed one.
    fn sdlWindowOf(self: *const Self, window: views.WindowId) ?*sdl_c.SDL_Window {
        if (window == .main) return self.window;
        const opened = self.windowOf(window) orelse return null;
        if (opened.closing) return null;
        return opened.window;
    }

    /// The cursor for a pointer look: SDL's system cursor, or on macOS
    /// AppKit's open and closed hands, which SDL lacks (elsewhere the pointing
    /// hand and the move cursor stand in for them).
    ///
    /// - `style`: the look.
    /// - Returns: the cursor, which `releaseCursors` destroys, or null when none can be made.
    fn makeCursor(style: views.PointerStyle) ?*sdl_c.SDL_Cursor {
        if (mod.os_tag == .macos) switch (style) {
            .grabIdle, .grabActive => if (mod.Cocoa.handCursor(style == .grabActive)) |cursor| return cursor,
            else => {},
        };
        return sdl_c.SDL_CreateSystemCursor(switch (style) {
            .default => sdl_c.SDL_SYSTEM_CURSOR_DEFAULT,
            .horizontalText => sdl_c.SDL_SYSTEM_CURSOR_TEXT,
            .columnResize => sdl_c.SDL_SYSTEM_CURSOR_EW_RESIZE,
            .rowResize => sdl_c.SDL_SYSTEM_CURSOR_NS_RESIZE,
            .grabIdle => sdl_c.SDL_SYSTEM_CURSOR_POINTER,
            .grabActive => sdl_c.SDL_SYSTEM_CURSOR_MOVE,
        });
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

    /// UIKit's launch calls this (`SDL_RunApp`, tvOS) on the main thread
    /// once the app has finished launching: it runs the body `runMain` was
    /// given.
    ///
    /// - `argc`: the argument count, unused.
    /// - `argv`: the arguments, unused.
    /// - Returns: 0, the process's exit status.
    fn launched(argc: c_int, argv: [*c][*c]u8) callconv(.c) c_int {
        _ = argc;
        _ = argv;
        const self = Self.shared();
        const body = self.main_body orelse return 1;
        self.main_body = null;
        body(self.main_context.?);
        return 0;
    }

    /// Gives the C library a UTF-8 character-type locale before SDL talks to the
    /// display. Unix processes start in the "C" locale, and on X11 (which SDL
    /// also picks under GNOME/XWayland) the legacy WM_NAME title goes through
    /// Xlib's locale conversion: in "C" the UTF-8 bytes of a title such as
    /// "Notes — Draft" are stored as Latin-1 and the title bar shows
    /// "Notes â\u{80}\u{94} Draft".
    /// Only LC_CTYPE is touched (as GTK/Qt apps do), so number formatting and
    /// collation stay "C". Uses the user's locale, else C.UTF-8. No-op off
    /// Linux/BSD.
    fn useUtf8Locale() void {
        switch (mod.os_tag) {
            .linux, .freebsd, .openbsd, .netbsd, .dragonfly => {},
            else => return,
        }
        if (std.c.setlocale(.CTYPE, "")) |name| {
            const locale = std.mem.span(name);
            if (std.ascii.findIgnoreCase(locale, "utf-8") != null or std.ascii.findIgnoreCase(locale, "utf8") != null) return;
        }
        _ = std.c.setlocale(.CTYPE, "C.UTF-8");
    }
};

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    std.testing.refAllDecls(App);
}

test "a window opened outside the loop is refused, and an unknown window answers nothing" {
    const Project = struct {
        const Self = @This();

        /// The project's name.
        name: []const u8 = "flow",

        /// The project's name as text.
        ///
        /// - `self`: the project.
        /// - Returns: the window's view.
        fn body(self: *Self) views.View {
            return views.Text(self.name);
        }

        /// Lets the window close.
        ///
        /// - `self`: the project.
        /// - `window`: the window asked about.
        /// - Returns: true.
        fn shouldClose(self: *Self, window: views.WindowId) bool {
            _ = self;
            _ = window;
            return true;
        }
    };
    var project: Project = .{};
    const app = App.shared();
    try std.testing.expectError(mod.AppError.NotRunning, app.openWindow(Project, &project, .{ .title = "Project", .should_close = Project.shouldClose }, Project.body));
    const unknown = views.WindowId.fromNumber(99);
    try std.testing.expect(!app.isWindowOpen(unknown));
    try std.testing.expectEqual(@as(?views.WindowPlace, null), app.windowPlaceOf(unknown));
    try std.testing.expectEqual(@as(usize, 0), app.openWindowCount());
    try std.testing.expect(!app.isMaximizedOf(unknown));
    // Without a loop no window shows.
    try std.testing.expectEqual(@as(?views.WindowId, null), app.focusedWindow());
    app.dismissWindow(unknown);
    app.requestWindowClose(unknown);
    app.setWindowTitle(unknown, "nothing");
    var buffer: [4]views.WindowId = undefined;
    try std.testing.expectEqual(@as(usize, 0), app.openWindows(&buffer).len);
    app.setWindowFrameOf(unknown, .{ .x = 0, .y = 0, .width = 100, .height = 100 });
}
