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
//! `App.shared().run(allocator, io, AppState, state, config, body, popover window)`, which
//! returns when the loop ends.

const std = @import("std");
const log = std.log.scoped(.ziggui_app);
const mod = @import("module.zig");
const events = @import("events");
const task = @import("task");
const renderer = @import("renderer");
const views = @import("views");
const sdl_c = @import("sdl_c");

/// The running app: its window, its loop flag, and the handlers an app
/// installs. One per process (`shared`); `run` fills the window and loop
/// fields for its duration, so tray and menu callbacks can show or hide the
/// window or quit.
pub const App = struct {
    const Self = @This();

    /// The caret blinks ~530 ms per phase (the macOS default); any key or
    /// click, and a window taking the keyboard (`noteFocusedWindow`), restarts
    /// the cycle visible, so the caret never vanishes while typing and shows
    /// at once on coming back to the window.
    pub const blink_ms: u64 = 530;

    /// The running window, set for the duration of `run`.
    window: ?*sdl_c.SDL_Window = null,

    /// Whether the loop runs: set as `run`'s loop starts, cleared by a quit
    /// (`quit`, a quit request the quit handler accepts) and as the loop ends.
    /// Atomic, so a quit from any thread is safe; apps read it with `isRunning`.
    running: std.atomic.Value(bool) = std.atomic.Value(bool).init(false),

    /// Whether a window-close request hides to the tray (true) or quits (false).
    hide_on_close: bool = false,

    /// The running loop's animator, set for the duration of `run`.
    active_animator: ?*renderer.Animator = null,

    /// Bundled faces for weight/italic/mono (see `renderer.FontSet`); set for the run.
    fonts: ?*renderer.FontSet = null,

    /// When the caret's blink cycle last restarted (SDL ticks).
    blink_epoch: u64 = 0,

    /// The phase the last frame drew, so idle waits know when a redraw is due.
    caret_drawn: bool = true,

    /// An optional theme provider (see `setThemeProvider`).
    ///
    /// - Returns: the theme to draw with.
    theme_provider: ?*const fn () renderer.Theme = null,

    /// Each pass, before its frames are drawn (`framePublisher`).
    frames: events.PassthroughSubject(void) = .{},

    /// Each main-window key-down, asking whether it was consumed (`keyPublisher`).
    key_downs: events.ReplySubject(mod.KeyDownEvent) = .{},

    /// Each main-window key-up (`keyUpPublisher`).
    key_ups: events.PassthroughSubject(mod.KeyUpEvent) = .{},

    /// Each quit asked for, asking whether it is refused (`quitPublisher`).
    quit_requests: events.ReplySubject(mod.QuitRequest) = .{},

    /// Each time the main window gains (true) or loses (false) the keyboard (`focusPublisher`).
    focus_changes: events.PassthroughSubject(bool) = .{},

    /// Each change of the displays (`displaysPublisher`).
    display_changes: events.PassthroughSubject(void) = .{},

    /// Each piece of typed text, asking whether it was consumed (`textPublisher`).
    text_inputs: events.ReplySubject(mod.TextInputEvent) = .{},

    /// Each main-window mouse event, asking whether it was consumed (`mousePublisher`).
    mouse_inputs: events.ReplySubject(mod.MouseInputEvent) = .{},

    /// Each file dropped onto a window, or handed to the app to open (`dropsPublisher`).
    drops: events.PassthroughSubject([]const u8) = .{},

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
    /// nor full screen (`noteWindowFrame`); what `Window.frame` reports while
    /// it is maximized. Null until the window opens.
    restored_frame: ?mod.window.WindowFrame = null,

    /// Set when another launch of the app asked this one to come forward
    /// (`AppInstance.activateRunning`): on POSIX from the handler of the
    /// signal `AppInstance.activate` sends, on Windows from the thread
    /// waiting on the activation event (`ActivationEvent`); the loop shows
    /// the main window on its next wake (`takeActivationRequest`).
    activation_requested: std.atomic.Value(bool) = std.atomic.Value(bool).init(false),

    /// Set from a signal handler when SIGINT or SIGTERM came, with
    /// `quitOnSignals` on; the loop quits on its next wake (`takeQuitSignal`).
    quit_signalled: std.atomic.Value(bool) = std.atomic.Value(bool).init(false),

    /// The SDL event type `postWakeEvent` pushes (`SDL_RegisterEvents`), so
    /// a wake is never taken for an app's own `SDL_EVENT_USER`; 0 before the
    /// loop registers it, when a wake pushes nothing.
    wake_event_type: std.atomic.Value(u32) = std.atomic.Value(u32).init(0),

    /// The windows `openWindow` opened that are still open (or closing until
    /// the loop's next pass), oldest first; empty outside `run`.
    opened_windows: std.ArrayList(*mod.window.AppWindow) = .empty,

    /// What a window opened at run time draws with, lent by the loop for
    /// the duration of `run`; null outside it.
    window_resources: ?*mod.window.WindowResources = null,

    /// The window that last took the keyboard (`keyWindow`).
    focused_window: views.WindowId = .main,

    /// The process's app.
    var shared_app: Self = .{};

    /// The process's app.
    ///
    /// - Returns: the shared app.
    pub fn shared() *Self {
        return &shared_app;
    }

    /// The frame's time in milliseconds, as the pass began (`AppRuntime.timestamp`).
    ///
    /// - Returns: the time.
    pub fn timestamp() u64 {
        return mod.AppRuntime.timestamp();
    }

    /// Sets the frame's time and the timers' clock, for a test
    /// (`AppRuntime.setTimestamp`).
    ///
    /// - `milliseconds`: the time.
    pub fn setTimestamp(milliseconds: u64) void {
        mod.AppRuntime.setTimestamp(milliseconds);
    }

    /// Asks for a frame at a time, however far ahead (`AppRuntime.setWindowsNeedUpdate`).
    ///
    /// - `milliseconds`: when, on the frame's clock (`timestamp`).
    pub fn setWindowsNeedUpdate(milliseconds: u64) void {
        mod.AppRuntime.setWindowsNeedUpdate(milliseconds);
    }

    /// How long until the frame asked for, clearing one that is due, for a
    /// test (`AppRuntime.frameDueIn`).
    ///
    /// - `now_ms`: the time now, on the frame's clock.
    /// - Returns: the wait in milliseconds (0 when due), or null for none.
    pub fn frameDueIn(now_ms: u64) ?u64 {
        return mod.AppRuntime.frameDueIn(now_ms);
    }

    /// Caps how many frames a second the loop draws; 0 for no cap
    /// (`AppRuntime.setFrameRateLimit`).
    ///
    /// - `frames_per_second`: the cap.
    pub fn setFrameRateLimit(frames_per_second: u32) void {
        mod.AppRuntime.setFrameRateLimit(frames_per_second);
    }

    /// The frame-rate cap set; 0 for none (`AppRuntime.frameRateLimit`).
    ///
    /// - Returns: frames a second.
    pub fn frameRateLimit() u32 {
        return mod.AppRuntime.frameRateLimit();
    }

    /// Wakes the loop from any thread: something the app keeps changed
    /// (`AppRuntime.postEvent`).
    pub fn postEvent() void {
        mod.AppRuntime.postEvent();
    }

    /// A library's change hook that wakes the loop (`AppRuntime.waker`).
    ///
    /// - `Hook`: the library's hook type, with `context` and `function`.
    /// - Returns: the hook, its function waking the loop.
    pub fn waker(comptime Hook: type) Hook {
        return mod.AppRuntime.waker(Hook);
    }

    /// Takes the loop's wakes since the last take, for a test (`AppRuntime.nextEvent`).
    ///
    /// - Returns: whether anything woke it.
    pub fn nextEvent() bool {
        return mod.AppRuntime.nextEvent();
    }

    /// Whether the person asked the system to reduce motion (SwiftUI's
    /// `accessibilityReduceMotion`; `AppRuntime.accessibilityReduceMotion`):
    /// read from the system as the loop starts (`AccessibilityReduceMotion`:
    /// NSWorkspace's `accessibilityDisplayShouldReduceMotion` on macOS,
    /// Windows' client-area animations turned off, GNOME's
    /// `enable-animations` turned off through the settings portal on Linux)
    /// and kept current, the loop woken as it changes. An atomic read, cheap
    /// every frame; false before the loop starts and where the system says
    /// nothing.
    ///
    /// - Returns: true while motion should be reduced.
    pub fn accessibilityReduceMotion() bool {
        return mod.AppRuntime.accessibilityReduceMotion();
    }

    /// Sets what `accessibilityReduceMotion` answers, waking the loop on a
    /// change: the runtime as the system's setting changes, or a test
    /// (`AppRuntime.setAccessibilityReduceMotion`).
    ///
    /// - `reduce`: true when motion should be reduced.
    pub fn setAccessibilityReduceMotion(reduce: bool) void {
        mod.AppRuntime.setAccessibilityReduceMotion(reduce);
    }

    /// The system's Reduce Motion setting, then each change of it
    /// (`AppRuntime.reduceMotionPublisher`).
    ///
    /// - Returns: the stream; `error.RuntimeClosed` with no runtime;
    ///   `error.OutOfMemory`.
    pub fn reduceMotionPublisher() error{ RuntimeClosed, OutOfMemory }!events.CurrentValueSubject(bool).Publisher {
        return mod.AppRuntime.reduceMotionPublisher();
    }

    /// Runs the app until the loop ends. `body` is invoked each frame to
    /// (re)build the view tree from the current application state; state
    /// mutations triggered by events cause the next frame to reflect the change.
    /// When `popover_window` is non-null, a hidden borderless window hosting `popover_window.body`
    /// is created too; `PopoverWindow.show` opens it under the pointer (a status-item
    /// click is the usual trigger).
    ///
    /// - `self`: the app.
    /// - `allocator`: allocator for the loop's resources and the shared zigrx
    ///   runtime (`Rx`); thread-safe, as streams allocate on any thread.
    /// - `io`: the app's `std.Io`, which the shared zigrx runtime (`Rx`) and
    ///   ziggui's own tasks run on; it must support concurrency
    ///   (`std.Io.Threaded`).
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
        io: std.Io,
        comptime AppState: type,
        state: *AppState,
        config: mod.AppConfig,
        body: *const fn (*AppState) views.View,
        popover_window: ?mod.window.PopoverWindowSpecification(AppState),
    ) !void {
        log.debug("{s}:{d} :: {s}", .{ @src().file, @src().line, @src().fn_name });
        _ = self;
        const event_loop = try mod.EventLoop(AppState).create(allocator, io, state, config, body, popover_window);
        defer event_loop.destroy();
        event_loop.run();
    }

    /// `RunLoop`'s poster while the loop runs: pushes the wake event
    /// (`wake_event_type`), which ends the loop's wait. From any thread.
    pub fn postWakeEvent() void {
        const event_type = Self.shared().wake_event_type.load(.acquire);
        if (event_type == 0) return;
        var event = std.mem.zeroes(sdl_c.SDL_Event);
        event.type = event_type;
        if (!sdl_c.SDL_PushEvent(&event)) log.warn("the loop was not woken: {s}", .{sdl_c.SDL_GetError()});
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

    /// Ends the app (AppKit's `terminate`; e.g. a tray "Quit" entry): flips the
    /// flag and signals the loop (`RunLoop`, `.tray`), which then ends,
    /// window hidden or not. Inside macOS's menu tracking SDL's wake event
    /// waits in AppKit's queue until the menu closes, then ends the wait.
    ///
    /// - `self`: the app.
    pub fn terminate(self: *Self) void {
        self.running.store(false, .release);
        events.RunLoop.main.wake();
    }

    /// Whether the loop runs (AppKit's `isRunning`; `AppRuntime.isRunning`
    /// in the core build): from the moment `run`'s loop starts until a quit
    /// ends it or it ends; false before `run`, and at once after `terminate`,
    /// while the loop finishes its pass (after `terminate`). From any thread.
    ///
    /// - Returns: true while the loop runs and no quit has ended it.
    pub fn isRunning() bool {
        return Self.shared().running.load(.acquire);
    }

    /// Quits the app on SIGINT (Ctrl-C) and SIGTERM (POSIX), as SDL would
    /// were there no quit handler: the loop wakes at once (`SignalPipe`), the
    /// quit handler, if any, is told (it may save) but cannot refuse, and the
    /// loop ends. For an app with a quit handler, which turns SDL's own signal
    /// handling off (`quitPublisher`); call it before `run`. Windows has no
    /// such signals: it does nothing there.
    ///
    /// - `self`: the app.
    pub fn quitOnSignals(self: *Self) void {
        _ = self;
        if (mod.os_tag == .windows) return;
        log.debug("{s}:{d} :: {s}", .{ @src().file, @src().line, @src().fn_name });
        mod.SignalPipe.open();
        // std.Io catches no signals, so the handlers go in through std.posix (ZIGSTYLE B.4.c).
        const action: std.posix.Sigaction = .{ .handler = .{ .handler = Self.onQuitSignal }, .mask = std.posix.sigemptyset(), .flags = std.posix.SA.RESTART };
        std.posix.sigaction(.INT, &action, null);
        std.posix.sigaction(.TERM, &action, null);
    }

    /// Takes a quit signal (`quit_signalled`), clearing it.
    ///
    /// - `self`: the app.
    /// - Returns: true when one came.
    pub fn takeQuitSignal(self: *Self) bool {
        return self.quit_signalled.swap(false, .acq_rel);
    }

    /// Takes a request from another launch to come forward
    /// (`activation_requested`), clearing it.
    ///
    /// - `self`: the app.
    /// - Returns: true when one was waiting.
    pub fn takeActivationRequest(self: *Self) bool {
        return self.activation_requested.swap(false, .acq_rel);
    }

    /// Asks the UI thread to act on what the system asked for (a quit
    /// signal, another launch coming forward, documents to open), from any
    /// thread but a signal handler: queues `handleSystemRequests` on zigtask,
    /// which wakes the loop.
    pub fn noteSystemRequest() void {
        task.Task.main(.{ .context = null, .function = Self.handleSystemRequests });
    }

    /// Acts, on the UI thread, on what the system asked for since the last
    /// time: another launch's activation brings the main window forward
    /// (restored when minimized); a quit signal (`quitOnSignals`) tells the
    /// quit handler, then ends the loop; documents macOS handed the app
    /// (`OpenDocuments`) go to the drop handler. Queued by `noteSystemRequest`.
    ///
    /// - `context`: unused.
    pub fn handleSystemRequests(context: ?*anyopaque) void {
        _ = context;
        const self = Self.shared();
        if (!Self.isRunning()) return;
        if (self.takeActivationRequest()) self.mainWindow().makeKeyAndOrderFront();
        if (self.takeQuitSignal()) {
            // Told, so it may save; a signal's quit is not refused.
            _ = self.quit_requests.ask(.{});
            self.terminate();
            // No documents handed over after the quit.
            return;
        }
        // With no subscriber the documents are dropped, and `deliver` logs it.
        if (mod.os_tag == .macos) mod.macos.OpenDocuments.shared().deliver(if (self.drops.hasSubscribers()) Self.sendDrop else null);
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
        if (mod.os_tag == .macos) mod.macos.Cocoa.shared().replaceSubmenu(title, items);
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
        self.restored_frame = mod.window.WindowFrame.current(window) orelse return;
    }

    /// Opens a window beside the main one, at run time (from a tap, a menu
    /// command, the frame hook; once `run` has started): its own `body` drawn
    /// from its own `state`, with its own sheets, alerts, popovers, focus,
    /// hover, scroll and frames. The app runs while any of its windows is
    /// open; closing the last one quits (`quitPublisher` asked), unless the
    /// app hides to the tray. The main window's close button only hides it
    /// while others are open (`mainWindow().makeKeyAndOrderFront()` brings it back).
    ///
    /// - `self`: the app.
    /// - `AppState`: the window's state type.
    /// - `state`: its state, app-owned at a stable address until `closed` is told.
    /// - `specification`: its title, size, place, chrome and handlers.
    /// - `body`: builds its view tree, each frame.
    /// - Returns: the window; `AppError.NotRunning` outside
    ///   `run`, `AppError.SdlInit` when SDL cannot make the window, and
    ///   allocation failure.
    pub fn openWindow(
        self: *Self,
        comptime AppState: type,
        state: *AppState,
        specification: mod.window.WindowSpecification(AppState),
        body: *const fn (*AppState) views.View,
    ) !mod.window.Window {
        log.debug("{s}:{d} :: {s}", .{ @src().file, @src().line, @src().fn_name });
        const resources = self.window_resources orelse return mod.AppError.NotRunning;
        const allocator = resources.allocator;
        try self.opened_windows.ensureUnusedCapacity(allocator, 1);
        const Binding = mod.window.AppWindowBinding(AppState);
        const binding = try allocator.create(Binding);
        binding.* = .{ .state = state, .body = body, .specification = specification };
        // This runtime decides when the last window's close quits, so SDL must not.
        _ = sdl_c.SDL_SetHint(sdl_c.SDL_HINT_QUIT_ON_LAST_WINDOW_CLOSE, "0");
        // `create` frees the binding when it fails.
        const window = try mod.window.AppWindow.create(resources, binding.shape(resources.config), binding, &Binding.vtable);
        self.opened_windows.appendAssumeCapacity(window);
        return mod.window.Window.init(window.id);
    }

    /// The window in front, as AppKit's `keyWindow`: the one that last took
    /// the keyboard while it is still open and shown, else the main window
    /// when it shows, else the newest open window. A macOS menu command acts
    /// on it.
    ///
    /// - `self`: the app.
    /// - Returns: the window, or null with none shown.
    pub fn keyWindow(self: *const Self) ?mod.window.Window {
        if (self.focused_window != .main) {
            if (self.windowOf(self.focused_window)) |opened| if (opened.isVisible()) return mod.window.Window.init(opened.id);
        }
        if (self.window) |main| if ((sdl_c.SDL_GetWindowFlags(main) & sdl_c.SDL_WINDOW_HIDDEN) == 0) return mod.window.Window.init(.main);
        var index = self.opened_windows.items.len;
        while (index > 0) {
            index -= 1;
            if (self.opened_windows.items[index].isVisible()) return mod.window.Window.init(self.opened_windows.items[index].id);
        }
        return null;
    }

    /// The window `run` opens, as AppKit's `mainWindow`.
    ///
    /// - `self`: the app.
    /// - Returns: the main window (it does nothing before `run` opens it).
    pub fn mainWindow(self: *const Self) mod.window.Window {
        _ = self;
        return mod.window.Window.init(.main);
    }

    /// How many windows `openWindow` opened are open and shown (the main
    /// window aside): one ordered out (`Window.orderOut`) does not count, so
    /// closing the main window beside only hidden ones asks to quit rather
    /// than leave nothing on screen.
    ///
    /// - `self`: the app.
    /// - Returns: the count.
    pub fn openWindowCount(self: *const Self) usize {
        var count: usize = 0;
        for (self.opened_windows.items) |opened| {
            if (opened.isVisible()) count += 1;
        }
        return count;
    }

    /// The app's shown windows, as AppKit's `windows`: the main window while
    /// it shows, then those `openWindow` opened that show, oldest first.
    ///
    /// - `self`: the app.
    /// - `buffer`: where the windows go.
    /// - Returns: the windows, a prefix of `buffer` (as many as fit).
    pub fn windows(self: *const Self, buffer: []mod.window.Window) []mod.window.Window {
        var count: usize = 0;
        if (self.mainWindow().isVisible() and count < buffer.len) {
            buffer[count] = mod.window.Window.init(.main);
            count += 1;
        }
        for (self.opened_windows.items) |opened| {
            if (!opened.isVisible() or count == buffer.len) continue;
            buffer[count] = mod.window.Window.init(opened.id);
            count += 1;
        }
        return buffer[0..count];
    }

    /// Every display's usable area (its bounds less the menu bar, Dock or
    /// taskbar), in points, in the desktop coordinates windows are placed
    /// in: the primary display first, then the others in SDL's order.
    ///
    /// - `self`: the app.
    /// - `buffer`: where the areas go.
    /// - Returns: the areas, a prefix of `buffer` (as many as fit); empty
    ///   before SDL's video starts or with no display.
    pub fn displayUsableBounds(self: *const Self, buffer: []mod.window.WindowFrame) []mod.window.WindowFrame {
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
    pub fn windowOf(self: *const Self, window: views.WindowId) ?*mod.window.AppWindow {
        for (self.opened_windows.items) |opened| {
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

    /// Notes that a window took the keyboard: the caret blinks again from
    /// its visible phase (even in the window that had it, back from another
    /// app), the focus the window before it had is kept for it
    /// (`Focus.park`) and this one's given back.
    ///
    /// - `self`: the app.
    /// - `window`: the window that took it.
    pub fn noteFocusedWindow(self: *Self, window: views.WindowId) void {
        self.blink_epoch = sdl_c.SDL_GetTicks();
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
    pub fn reapClosedWindows(self: *Self) void {
        var reaped = false;
        var index: usize = 0;
        while (index < self.opened_windows.items.len) {
            const opened = self.opened_windows.items[index];
            if (!opened.closing) {
                index += 1;
                continue;
            }
            // Told while it is still listed, so its place still answers.
            opened.vtable.closed(opened.binding, opened.id);
            // The handler may have opened or closed windows: find it again.
            const at = std.mem.findScalar(*mod.window.AppWindow, self.opened_windows.items, opened) orelse {
                index += 1;
                continue;
            };
            _ = self.opened_windows.orderedRemove(at);
            // The keyboard was its: the main window's focus is the one in hand
            // until another window takes the keyboard (`noteFocusedWindow`).
            if (self.focused_window == opened.id) {
                views.Focus.shared().unpark(views.WindowId.main.number());
                self.focused_window = .main;
            }
            opened.destroy();
            reaped = true;
        }
        if (reaped and !self.hide_on_close and self.keyWindow() == null) {
            self.requestQuit();
            // Refused (the app asks first, in the main window): bring that
            // window back, or the app runs on with nothing on screen.
            if (Self.isRunning()) self.mainWindow().makeKeyAndOrderFront();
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
        while (self.opened_windows.items.len > 0) {
            const opened = self.opened_windows.items[self.opened_windows.items.len - 1];
            opened.vtable.closed(opened.binding, opened.id);
            // Removed by identity: the handler may have closed others.
            if (std.mem.findScalar(*mod.window.AppWindow, self.opened_windows.items, opened)) |at| _ = self.opened_windows.orderedRemove(at);
            opened.destroy();
        }
        self.opened_windows.deinit(allocator);
        self.opened_windows = .empty;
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

    /// Sets an optional theme provider, queried once per frame so the app can
    /// switch light/dark (or any theme) live without restarting. When null the
    /// loop uses the static `AppConfig.theme`.
    ///
    /// - `self`: the app.
    /// - `provider`: the provider, or null for none.
    pub fn setThemeProvider(self: *Self, provider: ?*const fn () renderer.Theme) void {
        self.theme_provider = provider;
    }

    /// Each pass of the loop, before its frames are drawn: push app state
    /// into retained OS surfaces that live outside the view tree (a tray
    /// menu's labels or icon). Sent on the UI thread, whether or not a window
    /// shows, so the tray follows the app while it is hidden. Subscribe on
    /// the UI thread; before `App.run`, start the runtime first (`ziggui.Rx`).
    ///
    /// - `self`: the app.
    /// - Returns: the stream; `error.RuntimeClosed` with no runtime;
    ///   `error.OutOfMemory`.
    pub fn framePublisher(self: *Self) error{ RuntimeClosed, OutOfMemory }!events.PassthroughSubject(void).Publisher {
        return self.frames.publisher();
    }

    /// Each main-window key-down (`KeyDownEvent`): an app's shortcuts and
    /// clipboard (⌘S, ⌘O, ⌘C, ⌘V). `reply.handle()` consumes the key, so the
    /// loop skips its own handling (a field's editing); reply on the UI
    /// thread, from a subscriber with no `observeOn`.
    ///
    /// - `self`: the app.
    /// - Returns: the stream; `error.RuntimeClosed` with no runtime;
    ///   `error.OutOfMemory`.
    pub fn keyPublisher(self: *Self) error{ RuntimeClosed, OutOfMemory }!events.ReplySubject(mod.KeyDownEvent).Publisher {
        return self.key_downs.publisher();
    }

    /// Each main-window key-up (`KeyUpEvent`), beside the key-downs: an app
    /// tells an Alt tap from the Alt of Alt+Tab or Alt+F4 with it.
    ///
    /// - `self`: the app.
    /// - Returns: the stream; `error.RuntimeClosed` with no runtime;
    ///   `error.OutOfMemory`.
    pub fn keyUpPublisher(self: *Self) error{ RuntimeClosed, OutOfMemory }!events.PassthroughSubject(mod.KeyUpEvent).Publisher {
        return self.key_ups.publisher();
    }

    /// Each quit asked for (`QuitRequest`): on `SDL_EVENT_QUIT` (⌘Q, the app
    /// menu's Quit, a logout), the main window's close button, the last
    /// window closing, or a quit signal. `cancel()` keeps the loop running
    /// (an app with unsaved work asks first); with no one cancelling, it
    /// quits. `terminate()` never asks, so the app's own Quit, after its
    /// question, always ends the loop. The tray's hide-on-close is not a quit.
    /// Subscribe before SDL starts (`run`, `MenuBarExtra.init` or
    /// `StatusItem.create`, whichever comes first, the runtime started
    /// first): while one listens, SDL's signal handlers are off
    /// (`SDL_HINT_NO_SIGNAL_HANDLERS`), so SIGINT and SIGTERM end the process
    /// as usual unless `quitOnSignals` makes them a quit.
    ///
    /// - `self`: the app.
    /// - Returns: the stream; `error.RuntimeClosed` with no runtime;
    ///   `error.OutOfMemory`.
    pub fn quitPublisher(self: *Self) error{ RuntimeClosed, OutOfMemory }!events.ReplySubject(mod.QuitRequest).Publisher {
        return self.quit_requests.publisher();
    }

    /// Each time the main window gains (true) or loses (false) the keyboard:
    /// an app re-reads state that may have changed while another app was in
    /// front.
    ///
    /// - `self`: the app.
    /// - Returns: the stream; `error.RuntimeClosed` with no runtime;
    ///   `error.OutOfMemory`.
    pub fn focusPublisher(self: *Self) error{ RuntimeClosed, OutOfMemory }!events.PassthroughSubject(bool).Publisher {
        return self.focus_changes.publisher();
    }

    /// Each change of the displays: one added, removed, moved, its mode,
    /// scale or orientation changed, or its usable area (a Dock or taskbar
    /// moved). The app re-reads `displayUsableBounds` and refits its windows.
    ///
    /// - `self`: the app.
    /// - Returns: the stream; `error.RuntimeClosed` with no runtime;
    ///   `error.OutOfMemory`.
    pub fn displaysPublisher(self: *Self) error{ RuntimeClosed, OutOfMemory }!events.PassthroughSubject(void).Publisher {
        return self.display_changes.publisher();
    }

    /// Sends that the displays changed (`displaysPublisher`). The event loop
    /// calls it for each of SDL's display events.
    ///
    /// - `self`: the app.
    pub fn noteDisplaysChanged(self: *Self) void {
        self.display_changes.send({});
    }

    /// Each piece of typed text, after IME composition (`TextInputEvent`),
    /// before the focused field gets it. `reply.handle()` consumes it: a
    /// terminal view takes typing this way while it has the keyboard.
    ///
    /// - `self`: the app.
    /// - Returns: the stream; `error.RuntimeClosed` with no runtime;
    ///   `error.OutOfMemory`.
    pub fn textPublisher(self: *Self) error{ RuntimeClosed, OutOfMemory }!events.ReplySubject(mod.TextInputEvent).Publisher {
        return self.text_inputs.publisher();
    }

    /// Each main-window mouse event (`MouseInputEvent`), before the window's
    /// own hit-testing. `reply.handle()` consumes it: a terminal view uses it
    /// for selection, the wheel and the program's own mouse reporting.
    ///
    /// - `self`: the app.
    /// - Returns: the stream; `error.RuntimeClosed` with no runtime;
    ///   `error.OutOfMemory`.
    pub fn mousePublisher(self: *Self) error{ RuntimeClosed, OutOfMemory }!events.ReplySubject(mod.MouseInputEvent).Publisher {
        return self.mouse_inputs.publisher();
    }

    /// The path of each file dropped onto a window (one `openWindow` opened
    /// and did not take it, too), or handed to the app to open (macOS's
    /// open-documents event); borrowed for the delivery only.
    ///
    /// - `self`: the app.
    /// - Returns: the stream; `error.RuntimeClosed` with no runtime;
    ///   `error.OutOfMemory`.
    pub fn dropsPublisher(self: *Self) error{ RuntimeClosed, OutOfMemory }!events.PassthroughSubject([]const u8).Publisher {
        return self.drops.publisher();
    }

    /// Sends a dropped or opened file's path (`dropsPublisher`).
    ///
    /// - `path`: the path, borrowed for the call.
    pub fn sendDrop(path: []const u8) void {
        Self.shared().drops.send(path);
    }

    /// Asks whether to quit (`quitPublisher`) and ends the loop unless a
    /// subscriber refuses.
    ///
    /// - `self`: the app.
    pub fn requestQuit(self: *Self) void {
        // Quitting already (the close button, then SDL's own quit for the
        // last window): asked once.
        if (!Self.isRunning()) return;
        if (self.quit_requests.ask(.{})) return;
        self.running.store(false, .release);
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
    pub fn systemTheme(self: *const Self) mod.backends.SystemTheme {
        _ = self;
        return switch (sdl_c.SDL_GetSystemTheme()) {
            sdl_c.SDL_SYSTEM_THEME_LIGHT => .light,
            sdl_c.SDL_SYSTEM_THEME_DARK => .dark,
            else => .unknown,
        };
    }

    /// The system's light or dark appearance (AppKit's `effectiveAppearance`)
    /// as a `renderer.ColorScheme`, ready to hand to
    /// `family.forScheme(App.shared().effectiveAppearance())`. Falls back to `.light`
    /// when the platform can't report a preference. Re-query it each frame (or
    /// in a theme provider) to follow the OS live.
    ///
    /// - `self`: the app.
    /// - Returns: the color scheme.
    pub fn effectiveAppearance(self: *const Self) renderer.ColorScheme {
        return if (self.systemTheme() == .dark) .dark else .light;
    }

    /// Prepares what every `SDL_Init` here needs first, since SDL reads it only
    /// when it starts (a tray or status item may start it before `run`): with a
    /// quit handler, SDL's signal handlers stay off, as a handler may refuse a
    /// quit (see `quitPublisher`); on macOS a Ctrl-click is a right click, as
    /// everywhere on the Mac, so it opens context menus (`onSecondaryTap`) and
    /// never reaches a tap with Ctrl held; the Mac's own look, which the macOS
    /// theme family's automatic look follows (`MacosSystemLook`); the
    /// notification center's delegate, which must be set before SDL finishes
    /// launching the app (`SystemNotificationBackend.prepare`); on tvOS the
    /// Siri Remote as keys rather than a joystick; the screensaver left to
    /// the system, which SDL, made for games, would otherwise hold off for
    /// as long as the app runs (an app holds it off through
    /// `PowerAssertions`); and a UTF-8 locale (see `useUtf8Locale`).
    ///
    /// - `self`: the app.
    pub fn beforeSdlInit(self: *Self) void {
        if (self.quit_requests.hasSubscribers()) _ = sdl_c.SDL_SetHint(sdl_c.SDL_HINT_NO_SIGNAL_HANDLERS, "1");
        // The Siri Remote as keys (arrows, Return, Escape, Pause), never a joystick.
        if (mod.os_tag == .tvos) _ = sdl_c.SDL_SetHint(sdl_c.SDL_HINT_TV_REMOTE_AS_JOYSTICK, "0");
        if (mod.os_tag == .macos) _ = sdl_c.SDL_SetHint(sdl_c.SDL_HINT_MAC_CTRL_CLICK_EMULATE_RIGHT_CLICK, "1");
        // SDL disables the screensaver as its video starts unless told not to; `PowerAssertions` decides instead.
        _ = sdl_c.SDL_SetHint(sdl_c.SDL_HINT_VIDEO_ALLOW_SCREENSAVER, "1");
        // The macOS family's automatic look follows this Mac's (flat from macOS 27).
        if (mod.os_tag == .macos) if (mod.macos.MacosVersion.major()) |major| renderer.MacosSystemLook.shared().set(renderer.MacosSystemLook.forVersion(major));
        mod.backends.SystemNotificationBackend.prepare();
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

    /// How long the loop may sleep while idle: until the caret's next flip
    /// while it blinks (`caretBlinks`), else until an event or a signal.
    ///
    /// - `self`: the app.
    /// - Returns: milliseconds to wait, or -1 for no limit.
    pub fn idleWaitMs(self: *const Self) c_int {
        if (!self.caretBlinks()) return -1;
        const left = Self.blink_ms - (sdl_c.SDL_GetTicks() -| self.blink_epoch) % Self.blink_ms;
        return @intCast(left + 1);
    }

    /// Whether the caret blinks: a field is focused and one of the app's
    /// windows has the keyboard. Hidden, minimized or behind another app's
    /// window, no window has it, and the caret is not drawn (as macOS draws
    /// none in an inactive window), so it wakes the loop for nothing.
    ///
    /// - `self`: the app.
    /// - Returns: true while it blinks.
    pub fn caretBlinks(self: *const Self) bool {
        _ = self;
        return views.Focus.shared().focused() != null and sdl_c.SDL_GetKeyboardFocus() != null;
    }

    /// Whether the caret is drawn at `now`: while it blinks, in its visible phase.
    ///
    /// - `self`: the app.
    /// - `now`: SDL ticks.
    /// - Returns: true when it is drawn.
    pub fn caretShown(self: *const Self, now: u64) bool {
        return self.caretBlinks() and self.caretPhaseOn(now);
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

    /// The cursor for a pointer look: SDL's system cursor, or on macOS
    /// AppKit's open and closed hands, which SDL lacks (elsewhere the pointing
    /// hand and the move cursor stand in for them).
    ///
    /// - `style`: the look.
    /// - Returns: the cursor, which `releaseCursors` destroys, or null when none can be made.
    fn makeCursor(style: views.PointerStyle) ?*sdl_c.SDL_Cursor {
        if (mod.os_tag == .macos) switch (style) {
            .grabIdle, .grabActive => if (mod.macos.Cocoa.handCursor(style == .grabActive)) |cursor| return cursor,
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
    /// LC_CTYPE is set (as GTK/Qt apps do), and LC_TIME from the environment,
    /// so SDL reads the user's clock style (12- or 24-hour, `TimeZone`);
    /// number formatting and collation stay "C". Uses the user's locale, else
    /// C.UTF-8. No-op off Linux/BSD.
    fn useUtf8Locale() void {
        switch (mod.os_tag) {
            .linux, .freebsd, .openbsd, .netbsd, .dragonfly => {},
            else => return,
        }
        // The user's clock style; left "C" (24-hour) when the environment names no locale.
        _ = std.c.setlocale(.TIME, "");
        if (std.c.setlocale(.CTYPE, "")) |name| {
            const locale = std.mem.span(name);
            if (std.ascii.findIgnoreCase(locale, "utf-8") != null or std.ascii.findIgnoreCase(locale, "utf8") != null) return;
        }
        _ = std.c.setlocale(.CTYPE, "C.UTF-8");
    }

    /// The SIGINT and SIGTERM handler (`quitOnSignals`): sets the flag and
    /// wakes the loop through the `SignalPipe`, both safe in a handler.
    ///
    /// - `signal`: the signal caught.
    fn onQuitSignal(signal: std.posix.SIG) callconv(.c) void {
        _ = signal;
        Self.shared().quit_signalled.store(true, .release);
        mod.SignalPipe.notify();
    }
};

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    std.testing.refAllDecls(App);
}

test "app: every static of the core build's App is the SDL App's too, of the same type" {
    // App code calls `ziggui.App.timestamp()` in both builds: a static on
    // `AppRuntime` that `App` does not forward would compile in the tests
    // (the core build) and fail only in the app build.
    inline for (comptime std.meta.declarations(mod.AppRuntime)) |name| {
        if (!@hasDecl(App, name)) @compileError("App does not forward AppRuntime." ++ name);
        try std.testing.expect(@TypeOf(@field(App, name)) == @TypeOf(@field(mod.AppRuntime, name)));
    }
}

test "quit on signals: SIGTERM becomes a quit the loop takes, woken at once" {
    if (comptime mod.os_tag == .windows) return error.SkipZigTest;
    // The test process's own handlers come back as it ends.
    var old_int: std.posix.Sigaction = undefined;
    var old_term: std.posix.Sigaction = undefined;
    std.posix.sigaction(.INT, null, &old_int);
    std.posix.sigaction(.TERM, null, &old_term);
    defer std.posix.sigaction(.INT, &old_int, null);
    defer std.posix.sigaction(.TERM, &old_term, null);
    const app = App.shared();
    app.quitOnSignals();
    _ = app.takeQuitSignal();
    task.Task.drain();
    try std.posix.raise(.TERM);
    try std.testing.expect(app.takeQuitSignal());
    try std.testing.expect(!app.takeQuitSignal());
    // The pipe's wake asks the UI thread to act (`noteSystemRequest`); on
    // Linux the loop's own wait reads it (the `SignalPipe` test drains it
    // there), elsewhere its thread.
    if (comptime mod.os_tag == .linux) return;
    var tries: usize = 0;
    while (!task.Task.pending()) : (tries += 1) {
        if (tries > 2000) return error.Timeout;
        try std.testing.io.sleep(std.Io.Duration.fromMilliseconds(1), .awake);
    }
    // No loop runs: acting on it does nothing.
    task.Task.drain();
}

test "isRunning: false with no loop, true while it runs, false once a quit from any thread ends it" {
    const Asker = struct {
        const Self = @This();

        /// Refuses the quit, as an app with unsaved work asks first.
        ///
        /// - `request`: the quit asked for; cancelled.
        fn refuse(request: mod.QuitRequest) void {
            request.cancel();
        }

        /// Quits the app, from a thread of its own.
        ///
        /// - `app`: the app.
        fn quitFrom(app: *App) void {
            app.terminate();
        }
    };
    try events.Rx.shared().start(std.testing.allocator, std.testing.io);
    defer events.Rx.shared().stop();
    const app = App.shared();
    try std.testing.expect(!App.isRunning());
    // As `run`'s loop starts.
    app.running.store(true, .release);
    defer app.running.store(false, .release);
    try std.testing.expect(App.isRunning());

    // A close a subscriber refuses keeps the loop running.
    var refusing = try (try app.quitPublisher()).forEach(Asker.refuse);
    defer refusing.release();
    app.mainWindow().performClose();
    try std.testing.expect(App.isRunning());

    // A quit ends it whatever the handler says, from any thread, and wakes the loop.
    _ = events.RunLoop.main.take();
    const thread = try std.Thread.spawn(.{}, Asker.quitFrom, .{app});
    thread.join();
    try std.testing.expect(!App.isRunning());
    try std.testing.expect(events.RunLoop.main.take());
}

test "a window opened outside the loop is refused, and none shows without a loop" {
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
    try std.testing.expectEqual(@as(usize, 0), app.openWindowCount());
    // Without a loop no window shows.
    try std.testing.expectEqual(@as(?mod.window.Window, null), app.keyWindow());
    var buffer: [4]mod.window.Window = undefined;
    try std.testing.expectEqual(@as(usize, 0), app.windows(&buffer).len);
}
