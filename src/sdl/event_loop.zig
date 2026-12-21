//! The event loop `App.run` drives: SDL's start-up, the main window (and the
//! optional popover window), the per-frame build, raster and present, the
//! event dispatch, and the idle and busy waits between frames.

const std = @import("std");
const log = std.log.scoped(.ziggui_event_loop);
const mod = @import("module.zig");
const events = @import("events");
const task = @import("task");
const renderer = @import("renderer");
const views = @import("views");
const sdl_c = @import("sdl_c");

/// A wheel event's sideways and vertical deltas.
const WheelDelta = struct {
    const Self = @This();

    /// Sideways lines, positive = to the right.
    x: f32,
    /// Vertical lines, positive = away from the user.
    y: f32,
};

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

    /// Set when a wait stopped at a press (`endsBatch`), which wants its frame at once.
    pressed: *bool,
    /// The main window's hit regions from the last frame.
    hits: []const views.HitRegion,
    /// The main window's scroll regions from the last frame.
    scrolls: []const views.ScrollRegion,
    /// The popover window's mouse handler (`PopoverWindowSpecification.mouse`),
    /// type-erased, or null for none.
    popover_mouse: ?PopoverMouse = null,
    /// Set when an event came that can change what is drawn, so the next
    /// pass draws (`EventLoop.input_since_draw`); null for none kept.
    input: ?*bool = null,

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
        const limit = mod.backends.NativeBackend.beforeWait();
        defer mod.backends.NativeBackend.afterWait();
        // A negative timeout waits for ever; the toolkit's limit caps it.
        const capped: c_int = if (limit) |cap| blk: {
            const cap_ms: c_int = @intCast(@min(cap, std.math.maxInt(c_int)));
            break :blk if (timeout_ms < 0) cap_ms else @min(timeout_ms, cap_ms);
        } else timeout_ms;
        return sdl_c.SDL_WaitEventTimeout(event, capped);
    }

    /// Whether `event` is a pointer move the next queued event supersedes:
    /// another move in the same window with the same buttons held.
    ///
    /// - `event`: the event, before it is handled.
    /// - Returns: true when it can be skipped.
    fn supersededMotion(event: *const sdl_c.SDL_Event) bool {
        if (event.type != sdl_c.SDL_EVENT_MOUSE_MOTION) return false;
        var next: sdl_c.SDL_Event = undefined;
        if (sdl_c.SDL_PeepEvents(&next, 1, sdl_c.SDL_PEEKEVENT, sdl_c.SDL_EVENT_FIRST, sdl_c.SDL_EVENT_LAST) != 1) return false;
        return next.type == sdl_c.SDL_EVENT_MOUSE_MOTION and next.motion.windowID == event.motion.windowID and next.motion.state == event.motion.state;
    }

    /// Reports whether `event` changes nothing ziggui draws: a key only a
    /// placed platform view takes (`nativeKeyOnly`), the toolkit's wake, or
    /// `RunLoop`'s wake, which only ends a wait: whether a frame follows
    /// is `RunLoop.isPending`'s to say, so a wake left in the queue after
    /// its signal was taken draws nothing.
    ///
    /// - `event`: the event, before it is handled.
    /// - Returns: true when it wants no frame.
    fn drawsNothing(event: *const sdl_c.SDL_Event) bool {
        if (event.type == mod.App.shared().wake_event_type.load(.acquire)) return true;
        return Self.nativeKeyOnly(event) or mod.backends.NativeBackend.isWake(event.type);
    }

    /// Reports whether `event` is a key only the placed platform view holding
    /// the keyboard acts on (a key-up, typed text, or a key-down without ⌘ or
    /// Ctrl, in the main window): `nativeOwns` drops it, and nothing ziggui
    /// draws changes, so typing in a web view redraws nothing.
    ///
    /// - `event`: the event, before it is handled.
    /// - Returns: true for a key the view takes alone.
    fn nativeKeyOnly(event: *const sdl_c.SDL_Event) bool {
        if (!mod.backends.NativeBackend.presents) return false;
        const window_id = switch (event.type) {
            sdl_c.SDL_EVENT_KEY_UP => event.key.windowID,
            sdl_c.SDL_EVENT_KEY_DOWN => if ((event.key.mod & (sdl_c.SDL_KMOD_GUI | sdl_c.SDL_KMOD_CTRL)) != 0) return false else event.key.windowID,
            sdl_c.SDL_EVENT_TEXT_INPUT => event.text.windowID,
            else => return false,
        };
        const popover_window = mod.window.PopoverWindow.shared();
        if (popover_window.id != 0 and window_id == popover_window.id) return false;
        // Native views live in the main window: another window's keys are ziggui's.
        if (mod.App.shared().ownsWindow(window_id)) return false;
        return mod.backends.NativeBackend.hasFocus();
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
                if (mod.backends.NativeBackend.contains(app.eventPoint(event.button.x, event.button.y))) return true;
                mod.backends.NativeBackend.release();
                return false;
            },
            sdl_c.SDL_EVENT_KEY_DOWN => {
                if (!mod.backends.NativeBackend.hasFocus()) return false;
                if ((event.key.mod & (sdl_c.SDL_KMOD_GUI | sdl_c.SDL_KMOD_CTRL)) != 0) {
                    // The app's handler first; an editing key it leaves goes
                    // to the view, which has no Edit menu to take it from;
                    // any other a native menu has (⌘Q) goes to that menu,
                    // which the view would otherwise keep it from.
                    const consumed = app.key_downs.ask(.{ .keycode = event.key.key, .modifiers = @intCast(event.key.mod) });
                    if (!consumed and !mod.backends.NativeBackend.performEdit(event.key.key, @intCast(event.key.mod))) {
                        _ = mod.backends.NativeBackend.performMenuKey(event.key.key, @intCast(event.key.mod));
                    }
                }
                return true;
            },
            sdl_c.SDL_EVENT_KEY_UP, sdl_c.SDL_EVENT_TEXT_INPUT => return mod.backends.NativeBackend.hasFocus(),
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
        return if (on_popover_window) mod.window.PopoverWindow.shared().eventPoint(x, y) else mod.App.shared().eventPoint(x, y);
    }

    /// Handles one event.
    ///
    /// - `self`: the router.
    /// - `event`: the event.
    fn handle(self: *const Self, event: *sdl_c.SDL_Event) void {
        // The toolkit's wake only cut the wait short; `wait` runs its work.
        if (mod.backends.NativeBackend.isWake(event.type)) return;
        if (self.input) |input| if (!Self.drawsNothing(event)) {
            input.* = true;
        };
        // A move the next queued event supersedes (another move in the same
        // window, the same buttons held) changes nothing the last one won't:
        // hover, the pointer's style and a drag follow the pointer to where
        // it is, once a batch.
        if (Self.supersededMotion(event)) return;
        const app = mod.App.shared();
        const popover_window = mod.window.PopoverWindow.shared();
        // With frame logging on, also log which events wake the loop (each wake
        // costs a full rebuild+raster) so redraw storms can be attributed.
        if (app.frame_log) mod.FrameStatistics.print("[ziggui] event 0x{x}\n", .{event.type});
        // A window `App.openWindow` opened handles its own events.
        const window_id = Self.windowIdOf(event);
        if (window_id != 0) if (app.windowOf(views.WindowId.fromNumber(window_id))) |window| return self.handleWindow(window, event);
        // A window that went still sends its last events (SDL_DestroyWindow's
        // mouse-leave and focus-lost, after `reapClosedWindows` took it off
        // the list): they are not the main window's.
        if (window_id != 0 and window_id != popover_window.id and window_id != Self.mainWindowId(app)) return;
        const on_popover_window = Self.isPopoverWindowEvent(event, popover_window.id);
        // A release ends the press and any drag whoever takes it: an app's
        // handler that consumes it must not leave a button drawn pressed.
        if (event.type == sdl_c.SDL_EVENT_MOUSE_BUTTON_UP) {
            if (event.button.button == sdl_c.SDL_BUTTON_LEFT) app.press_point = null;
            views.PointerInput.shared().endDrag();
        }
        // Each window's mouse handler hears only its own window's events, in its points.
        if (!views.TextContextMenu.shared().isOpenIn(views.WindowId.main.number())) {
            if (on_popover_window) {
                if (self.popover_mouse) |handler| if (mod.MouseEvent.fromSdl(event, popover_window.event_scale, popover_window.hover)) |mouse| if (handler.function(handler.context, mouse)) return;
            } else if (mod.MouseEvent.fromSdl(event, app.event_scale, app.hover_point)) |mouse| if (app.mouse_inputs.ask(.{ .mouse = mouse })) return;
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
            // A subscriber may refuse (see `App.quitPublisher`).
            sdl_c.SDL_EVENT_QUIT => app.requestQuit(),
            // Clicking anywhere else dismisses the popover, like a native popover window.
            sdl_c.SDL_EVENT_WINDOW_FOCUS_LOST => if (on_popover_window) popover_window.hide() else {
                // A release outside a window that lost focus may never arrive:
                // end what the press armed (a drag, a slider's edit) as one would.
                app.press_point = null;
                views.PointerInput.shared().endDrag();
                app.focus_changes.send(false);
            },
            sdl_c.SDL_EVENT_WINDOW_FOCUS_GAINED => if (event.window.windowID != popover_window.id) {
                // Back from another of the app's windows: the main window's focus comes back.
                app.noteFocusedWindow(.main);
                app.focus_changes.send(true);
            },
            // The flags are read as the event is handled, after a maximize's
            // own resize has set them, so only a restored frame is kept.
            sdl_c.SDL_EVENT_WINDOW_MOVED, sdl_c.SDL_EVENT_WINDOW_RESIZED => if (event.window.windowID != popover_window.id) if (app.window) |window| app.noteWindowFrame(window),
            // A display added, removed, moved or rearranged: the app refits its windows.
            sdl_c.SDL_EVENT_DISPLAY_FIRST...sdl_c.SDL_EVENT_DISPLAY_LAST => app.noteDisplaysChanged(),
            // The close button: as `Window.performClose` (hide to the tray when
            // configured or while opened windows show, else ask to quit). ⌘Q
            // still sends SDL_EVENT_QUIT.
            sdl_c.SDL_EVENT_WINDOW_CLOSE_REQUESTED => if (on_popover_window) popover_window.hide() else app.mainWindow().performClose(),
            sdl_c.SDL_EVENT_MOUSE_BUTTON_DOWN => {
                // The window pressed has the keyboard from here, though its
                // focus-gained comes after the press (X11, Wayland): its own
                // field is back before the press focuses one.
                app.noteFocusedWindow(.main);
                // A press hides the hover hint until the pointer rests on another view.
                views.HelpTip.shared().press();
                const point = Self.pointIn(on_popover_window, event.button.x, event.button.y);
                // The button under it draws pressed until the release.
                if (!on_popover_window and event.button.button == sdl_c.SDL_BUTTON_LEFT) app.press_point = point;
                // A context menu a window `App.openWindow` opened showed closes at a press here.
                if (views.TextContextMenu.shared().openedIn()) |opened_in| if (opened_in != 0) views.TextContextMenu.shared().close();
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
                    // A click defocuses, the view under it that a press focuses taking the
                    // keyboard; dispatch may refocus a field.
                    if (on_popover_window) views.Focus.shared().clear() else views.Focus.shared().press(target_hits, app.focus_regions.items, point);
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
                if (views.TextContextMenu.shared().isOpenIn(views.WindowId.main.number())) views.TextContextMenu.shared().hover(target_hits, motion_point);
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
            sdl_c.SDL_EVENT_KEY_UP => if (!on_popover_window) app.key_ups.send(.{ .keycode = event.key.key, .modifiers = @intCast(event.key.mod) }),
            sdl_c.SDL_EVENT_DROP_FILE => {
                if (event.drop.data != null) app.drops.send(std.mem.span(event.drop.data));
            },
            sdl_c.SDL_EVENT_MOUSE_WHEEL => {
                const delta = Self.wheelDeltas(event.wheel.x, event.wheel.y, @intCast(sdl_c.SDL_GetModState()));
                _ = views.PointerInput.shared().scrollBoth(target_scrolls, Self.pointIn(on_popover_window, event.wheel.mouse_x, event.wheel.mouse_y), delta.x, delta.y);
            },
            sdl_c.SDL_EVENT_TEXT_INPUT => Self.textInput(event),
            sdl_c.SDL_EVENT_SCREEN_KEYBOARD_HIDDEN => mod.ScreenKeyboard.shared().hidden(),
            sdl_c.SDL_EVENT_KEY_DOWN => {
                // Escape dismisses the popover before anything else sees the key.
                if (on_popover_window and event.key.key == sdl_c.SDLK_ESCAPE) {
                    views.PickerMenu.shared().noteKey(false);
                    popover_window.hide();
                    return;
                }
                Self.keyDown(event, self.hits, if (on_popover_window) null else app.focus_regions.items);
            },
            else => {},
        }
    }

    /// A focused view took the key-down: the text that key types (a Space
    /// pressing a button) goes nowhere, as a key the picker menu took.
    fn tookKey() void {
        views.PickerMenu.shared().noteKey(true);
    }

    /// Takes typed text (after IME composition): the app's text handler
    /// first, then a view that reads the keys itself (a terminal), then the
    /// focused field; text a key the picker menu took goes nowhere.
    ///
    /// - `event`: the text event.
    fn textInput(event: *const sdl_c.SDL_Event) void {
        const app = mod.App.shared();
        if (views.PickerMenu.shared().takesText()) return;
        const typed = std.mem.span(event.text.text);
        if (app.text_inputs.ask(.{ .text = typed })) return;
        if (views.Focus.shared().responder()) |responder| if (responder.typeText(typed)) return;
        if (views.Focus.shared().focused()) |field| {
            field.insert(typed) catch |err| log.debug("typed text not inserted [{t}]", .{err});
        }
    }

    /// Takes a key-down in any window: an open picker menu's keys, the
    /// focused view and the views around it for a key without ⌘ (Ctrl
    /// elsewhere), the app's key handler, the focused view's chain for a ⌘
    /// key the app left, Escape for the context menu, a
    /// view reading the keys itself, the find navigator, copying selected
    /// text, then the focused field's editing; Tab moves among the fields
    /// and focusable views.
    ///
    /// - `event`: the key event.
    /// - `hits`: the hit regions of the window the key came to.
    /// - `focus_regions`: the focus regions of its latest frame; null for a
    ///   window with no focus chain (the popover window), whose keys leave
    ///   the main window's focus alone.
    fn keyDown(event: *const sdl_c.SDL_Event, hits: []const views.HitRegion, focus_regions: ?[]const views.FocusRegion) void {
        const app = mod.App.shared();
        // A text event follows its key-down: the menu notes each key it takes.
        views.PickerMenu.shared().noteKey(false);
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
        const command_held = (event.key.mod & (sdl_c.SDL_KMOD_GUI | sdl_c.SDL_KMOD_CTRL)) != 0;
        // Without ⌘ (Ctrl elsewhere) the focused view and the views around it
        // hear the key before the app does, as a focused AppKit view does;
        // the app's menu shortcuts still reach it first.
        if (!command_held) if (focus_regions) |regions| if (views.Key.fromSdl(event.key.key, @intCast(event.key.mod), mod.os_tag == .macos)) |key| {
            if (views.Focus.shared().dispatchKey(hits, regions, key)) return Self.tookKey();
        };
        // App shortcuts/clipboard get first refusal; a true return consumes
        // the key so default editing below is skipped.
        if (app.key_downs.ask(.{ .keycode = event.key.key, .modifiers = @intCast(event.key.mod) })) return;
        // A ⌘ key the app left goes to the focused view and the views around
        // it, as AppKit's responder chain takes one (⌘A selects a table's rows).
        if (command_held) if (focus_regions) |regions| if (views.Key.fromSdl(event.key.key, @intCast(event.key.mod), mod.os_tag == .macos)) |key| {
            if (views.Focus.shared().dispatchKey(hits, regions, key)) return Self.tookKey();
        };
        // Escape closes an open context menu before anything else sees the key.
        if (views.TextContextMenu.shared().isOpen() and event.key.key == sdl_c.SDLK_ESCAPE) {
            views.TextContextMenu.shared().close();
            return;
        }
        // A view that reads the keys itself (a terminal) takes them
        // before the find navigator and the text-editing keys.
        if (views.Focus.shared().responder()) |responder| {
            if (responder.keyDown(event.key.key, @intCast(event.key.mod))) return;
        }
        // A text editor's find navigator takes its keys (⌘F, ⌘G, Esc, …)
        // while the editor or the find's fields hold the keyboard.
        if (views.Key.fromSdl(event.key.key, @intCast(event.key.mod), mod.os_tag == .macos)) |key| {
            if (views.TextFindState.keyDown(key, mod.os_tag == .macos)) return;
        }
        // ⌘C with no field focused copies selected text (chat, code).
        if (views.Focus.shared().focused() == null and event.key.key == sdl_c.SDLK_C and (event.key.mod & (sdl_c.SDL_KMOD_GUI | sdl_c.SDL_KMOD_CTRL)) != 0) {
            if (views.TextSelection.shared().selectedText()) |selected| views.Clipboard.setText(std.heap.page_allocator, selected);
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
                        if (!field.secure) views.Clipboard.copySelection(field);
                        return;
                    },
                    sdl_c.SDLK_X => {
                        if (field.secure) return;
                        views.Clipboard.copySelection(field);
                        _ = field.deleteSelection();
                        return;
                    },
                    sdl_c.SDLK_V => {
                        views.Clipboard.paste(field);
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
                    _ = views.Focus.shared().advance(hits, focus_regions orelse &.{}, shift);
                },
                sdl_c.SDLK_ESCAPE => views.Focus.shared().clear(),
                else => {},
            }
        } else if (event.key.key == sdl_c.SDLK_TAB and !command_held) {
            // No field focused: Tab moves among the fields and focusable views.
            _ = views.Focus.shared().advance(hits, focus_regions orelse &.{}, (event.key.mod & sdl_c.SDL_KMOD_SHIFT) != 0);
        }
    }

    /// The SDL window an event happened in, for the kinds that carry one.
    ///
    /// - `event`: the event.
    /// - Returns: the window's number, 0 when the event names none.
    fn windowIdOf(event: *const sdl_c.SDL_Event) sdl_c.SDL_WindowID {
        return switch (event.type) {
            sdl_c.SDL_EVENT_MOUSE_BUTTON_DOWN, sdl_c.SDL_EVENT_MOUSE_BUTTON_UP => event.button.windowID,
            sdl_c.SDL_EVENT_MOUSE_MOTION => event.motion.windowID,
            sdl_c.SDL_EVENT_MOUSE_WHEEL => event.wheel.windowID,
            sdl_c.SDL_EVENT_KEY_DOWN, sdl_c.SDL_EVENT_KEY_UP => event.key.windowID,
            sdl_c.SDL_EVENT_TEXT_INPUT => event.text.windowID,
            sdl_c.SDL_EVENT_DROP_FILE, sdl_c.SDL_EVENT_DROP_TEXT, sdl_c.SDL_EVENT_DROP_BEGIN, sdl_c.SDL_EVENT_DROP_COMPLETE, sdl_c.SDL_EVENT_DROP_POSITION => event.drop.windowID,
            sdl_c.SDL_EVENT_PINCH_BEGIN, sdl_c.SDL_EVENT_PINCH_UPDATE, sdl_c.SDL_EVENT_PINCH_END => event.pinch.windowID,
            sdl_c.SDL_EVENT_WINDOW_FIRST...sdl_c.SDL_EVENT_WINDOW_LAST => event.window.windowID,
            else => 0,
        };
    }

    /// The main window's SDL window ID.
    ///
    /// - `app`: the app.
    /// - Returns: the ID, 0 before the window exists.
    fn mainWindowId(app: *const mod.App) sdl_c.SDL_WindowID {
        const window = app.window orelse return 0;
        return sdl_c.SDL_GetWindowID(window);
    }

    /// Handles one event of a window `App.openWindow` opened, against that
    /// window's own last frame: its close button, focus, frame, presses,
    /// motion, wheel, dropped files, typing and keys, as the main window's
    /// are handled against its own.
    ///
    /// - `self`: the router.
    /// - `window`: the window.
    /// - `event`: the event.
    fn handleWindow(self: *const Self, window: *mod.window.AppWindow, event: *sdl_c.SDL_Event) void {
        _ = self;
        const app = mod.App.shared();
        if (window.closing) return;
        const hits = window.hits.items;
        const scrolls = window.scrolls.items;
        const number = window.id.number();
        const input = views.PointerInput.shared();
        const menu = views.TextContextMenu.shared();
        // A release ends the press and any drag, whoever takes it.
        if (event.type == sdl_c.SDL_EVENT_MOUSE_BUTTON_UP) {
            if (event.button.button == sdl_c.SDL_BUTTON_LEFT) window.press_point = null;
            input.endDrag();
        }
        switch (event.type) {
            sdl_c.SDL_EVENT_KEY_DOWN, sdl_c.SDL_EVENT_TEXT_INPUT, sdl_c.SDL_EVENT_MOUSE_BUTTON_DOWN => app.blink_epoch = sdl_c.SDL_GetTicks(),
            else => {},
        }
        switch (event.type) {
            sdl_c.SDL_EVENT_WINDOW_FOCUS_LOST => {
                // A release outside a window that lost focus may never arrive.
                window.press_point = null;
                input.endDrag();
                window.vtable.focus_changed(window.binding, window.id, false);
            },
            sdl_c.SDL_EVENT_WINDOW_FOCUS_GAINED => {
                app.noteFocusedWindow(window.id);
                window.vtable.focus_changed(window.binding, window.id, true);
            },
            sdl_c.SDL_EVENT_WINDOW_MOVED, sdl_c.SDL_EVENT_WINDOW_RESIZED => window.noteFrame(),
            sdl_c.SDL_EVENT_WINDOW_CLOSE_REQUESTED => mod.window.Window.init(window.id).performClose(),
            sdl_c.SDL_EVENT_MOUSE_BUTTON_DOWN => {
                // The keyboard is this window's from the press on, as in `handle`.
                app.noteFocusedWindow(window.id);
                views.HelpTip.shared().press();
                const point = window.eventPoint(event.button.x, event.button.y);
                if (event.button.button == sdl_c.SDL_BUTTON_LEFT) window.press_point = point;
                // A context menu another window opened closes at a press here.
                if (menu.openedIn()) |opened_in| if (opened_in != number) menu.close();
                if (event.button.button == sdl_c.SDL_BUTTON_RIGHT) {
                    if (menu.fieldAt(hits, point)) |field| {
                        menu.openInWindow(field, point, number);
                    } else if (!input.secondaryTap(hits, point)) {
                        menu.close();
                    }
                } else if (blk: {
                    const modifiers = sdl_c.SDL_GetModState();
                    input.setClickModifiers((modifiers & sdl_c.SDL_KMOD_SHIFT) != 0, (modifiers & (sdl_c.SDL_KMOD_GUI | sdl_c.SDL_KMOD_CTRL)) != 0);
                    break :blk menu.isOpen();
                }) {
                    _ = input.tap(hits, point);
                } else {
                    views.Focus.shared().press(hits, window.focus_regions.items, point);
                    input.endDrag();
                    if (event.button.clicks >= 3 and input.tripleClick(hits, point)) {} else if (event.button.clicks == 2 and input.doubleClick(hits, point)) {} else {
                        input.setTapCount(event.button.clicks);
                        defer input.setTapCount(1);
                        _ = input.tap(hits, point);
                    }
                }
            },
            sdl_c.SDL_EVENT_MOUSE_MOTION => {
                const point = window.eventPoint(event.motion.x, event.motion.y);
                _ = input.hover(window.hover_regions.items, window.hover_point, point);
                window.hover_point = point;
                if (menu.isOpenIn(number)) menu.hover(hits, point);
                if ((event.motion.state & sdl_c.SDL_BUTTON_LMASK) != 0) input.drag(hits, point);
                app.setPointerStyle(input.pointerStyleAt(hits, point));
            },
            sdl_c.SDL_EVENT_WINDOW_MOUSE_LEAVE => {
                _ = input.hover(window.hover_regions.items, window.hover_point, null);
                window.hover_point = null;
            },
            sdl_c.SDL_EVENT_KEY_UP => app.key_ups.send(.{ .keycode = event.key.key, .modifiers = @intCast(event.key.mod) }),
            sdl_c.SDL_EVENT_DROP_FILE => if (event.drop.data != null) {
                const path = std.mem.span(event.drop.data);
                if (!window.vtable.dropped(window.binding, window.id, path)) app.drops.send(path);
            },
            sdl_c.SDL_EVENT_MOUSE_WHEEL => {
                const delta = Self.wheelDeltas(event.wheel.x, event.wheel.y, @intCast(sdl_c.SDL_GetModState()));
                _ = input.scrollBoth(scrolls, window.eventPoint(event.wheel.mouse_x, event.wheel.mouse_y), delta.x, delta.y);
            },
            sdl_c.SDL_EVENT_TEXT_INPUT => Self.textInput(event),
            sdl_c.SDL_EVENT_KEY_DOWN => Self.keyDown(event, hits, window.focus_regions.items),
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
        popover_window: ?mod.window.PopoverWindowSpecification(AppState),

        /// The main window.
        window: *sdl_c.SDL_Window = undefined,
        /// The GPU backend, or null for the software path.
        gpu_backend: ?mod.gpu.Gpu = null,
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
        statistics: mod.FrameStatistics = .{},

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

        /// Whether a wait in this pass stopped at a press (`EventRouter.pressed`).
        pressed: bool = false,

        /// The main window's frame.
        frame: mod.window.WindowPainter(AppState) = undefined,
        /// The popover window's frame, when there is a popover window.
        popover_frame: ?mod.window.WindowPainter(AppState) = null,
        /// The popover window's hit regions from its last frame.
        popover_hits: std.ArrayList(views.HitRegion) = .empty,
        /// The popover window's scroll regions from its last frame.
        popover_scrolls: std.ArrayList(views.ScrollRegion) = .empty,
        /// What the windows `App.openWindow` opens draw with, lent to `App`
        /// for the loop's duration (`App.window_resources`).
        window_resources: mod.window.WindowResources = undefined,
        /// Whether the loop started the shared zigrx runtime (`Rx`), and so
        /// stops it; false when the app started it before `App.run`.
        owns_rx: bool = false,
        /// Whether an event came since the last pass that drew which can
        /// change what is drawn; true for the first pass.
        input_since_draw: bool = true,
        /// The main window's hit regions from the last frame drawn, which a
        /// pass that draws nothing keeps routing against.
        last_hits: []const views.HitRegion = &.{},
        /// The main window's scroll regions from the last frame drawn.
        last_scrolls: []const views.ScrollRegion = &.{},

        /// Starts SDL, opens the main window (and the hidden popover window when
        /// `popover_window` is set), and readies the renderer, fonts and buffers. On
        /// failure everything started so far is torn down again.
        ///
        /// - `allocator`: owns the loop and its resources, and the shared
        ///   zigrx runtime's (`Rx`); thread-safe.
        /// - `io`: the app's `std.Io`, the shared zigrx runtime's.
        /// - `state`: the app's state, handed to the bodies.
        /// - `config`: the window and rendering configuration.
        /// - `body`: builds the main window's tree.
        /// - `popover_window`: the popover window, or null for none.
        /// - Returns: the loop, which `destroy` frees; propagates SDL start-up,
        ///   the zigrx runtime's start-up and allocation failure.
        pub fn create(
            allocator: std.mem.Allocator,
            io: std.Io,
            state: *AppState,
            config: mod.AppConfig,
            body: *const fn (*AppState) views.View,
            popover_window: ?mod.window.PopoverWindowSpecification(AppState),
        ) !*Self {
            log.debug("{s}:{d} :: {s}", .{ @src().file, @src().line, @src().fn_name });
            const self = try allocator.create(Self);
            errdefer allocator.destroy(self);
            self.* = .{ .allocator = allocator, .state = state, .config = config, .body = body, .popover_window = popover_window };
            const app = mod.App.shared();
            // The shared zigrx runtime first, as it needs no SDL: its default
            // scheduler the run loop's (`RunLoop.main.scheduler()`, over
            // zigtask's queue), this thread its UI thread, which never waits
            // for room in a stream. An app that started it itself (to
            // subscribe before the loop, on this thread) keeps it.
            self.owns_rx = !events.Rx.shared().isRunning();
            if (self.owns_rx) try events.Rx.shared().start(allocator, io);
            errdefer if (self.owns_rx) events.Rx.shared().stop();
            if (!self.owns_rx and !events.RunLoopScheduler.isMainThread()) log.warn("the shared zigrx runtime was started on another thread than the loop's: start it on the thread that runs App.run", .{});

            // A hide-to-tray app must not quit when its last visible window is closed:
            // SDL would send SDL_EVENT_QUIT itself, before our close handler hides it.
            if (config.hide_on_close) _ = sdl_c.SDL_SetHint(sdl_c.SDL_HINT_QUIT_ON_LAST_WINDOW_CLOSE, "0");
            app.beforeSdlInit();
            if (!sdl_c.SDL_Init(sdl_c.SDL_INIT_VIDEO)) {
                std.log.err("SDL_Init failed: {s}", .{sdl_c.SDL_GetError()});
                return mod.AppError.SdlInit;
            }
            errdefer sdl_c.SDL_Quit();
            // Documents macOS hands the app are answered at once, not after AppKit's timeout.
            if (mod.os_tag == .macos) mod.macos.OpenDocuments.shared().install();

            try self.openWindow();
            errdefer sdl_c.SDL_DestroyWindow(self.window);
            self.decorateWindow();

            // Prefer the GPU backend; when device/swapchain creation fails (no Vulkan
            // driver, headless CI, ZIGGUI_SOFTWARE set) fall back to the software
            // rasterizer presented through an SDL streaming texture.
            const want_gpu = config.gpu and sdl_c.SDL_getenv("ZIGGUI_SOFTWARE") == null;
            self.gpu_backend = if (want_gpu) (mod.gpu.Gpu.init(allocator, self.window) orelse if (config.warp_fallback) mod.gpu.Gpu.initOnWarp(allocator, self.window) else null) else null;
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

            // tvOS types through its on-screen keyboard only while a field has the focus (`ScreenKeyboard`).
            if (!mod.ScreenKeyboard.follows_focus) _ = sdl_c.SDL_StartTextInput(self.window);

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
            views.TextContextMenu.shared().setClipboardOperations(.{ .copy = views.Clipboard.copySelection, .paste = views.Clipboard.paste });

            self.wrap_cache = views.WrapCache.init(allocator);
            views.BuildScope.shared().setWrapCache(&self.wrap_cache);

            self.resize_arena = std.heap.ArenaAllocator.init(allocator);

            // Expose the window and the loop to tray callbacks and the close handler.
            app.window = self.window;
            app.running.store(true, .release);
            // Anything on any thread (a folder listing done, a tray entry, a
            // player loaded) wakes the loop through `RunLoop`: its own event type.
            // With no event type left, `SDL_EVENT_USER`: a wake must always push something.
            const registered = sdl_c.SDL_RegisterEvents(1);
            if (registered == 0) log.warn("no SDL event type for the loop's wake; it shares SDL_EVENT_USER", .{});
            app.wake_event_type.store(if (registered != 0) registered else sdl_c.SDL_EVENT_USER, .release);
            events.RunLoop.main.setPoster(mod.App.postWakeEvent);
            // Work queued for the UI thread (zigtask's `Task.main`) wakes the loop through it.
            task.Task.setWaker(Self.wakeForTasks);
            // `Player`s are made with this OS's media player from here on.
            mod.backends.VideoBackend.install();
            // `AudioOutputs` lists its sound outputs.
            mod.backends.AudioBackend.install();
            // `CaptureSession`s capture its cameras and device screens.
            mod.backends.SystemCaptureBackend.install();
            mod.backends.SdlAudioDevices.install();
            // And `WebPage`s with its web view.
            mod.backends.WebBackend.install();
            // `AuthenticationContext`s ask its Touch ID.
            mod.backends.LocalAuthenticationBackend.install();
            // `Keychain`s keep their items in its keychain; left installed as
            // the loop ends, so an app's shutdown can still write one.
            mod.backends.SystemKeychainBackend.install();
            // `UserNotifications` shows its banners through the system's;
            // left installed too, so a shutdown can take one back.
            mod.backends.SystemNotificationBackend.install();
            // `Clipboard` and `FileDialog` go through SDL's clipboard and panels.
            mod.backends.SdlClipboard.install();
            mod.backends.SdlFileDialog.install();
            // `TimeZone` reads the device's zone and clock style through SDL.
            mod.backends.SdlTimeZone.install();
            // `ImageDecoder` decodes PNG and JPEG through SDL's stb_image.
            mod.backends.SdlImageDecoder.install();
            // `App.accessibilityReduceMotion` reads the system's Reduce Motion, kept current.
            mod.backends.AccessibilityReduceMotion.start();
            // `PowerAssertions` holds off the screensaver and sleep, as the app's settings ask.
            mod.backends.SystemPowerAssertions.install();
            app.hide_on_close = config.hide_on_close;
            // Windows opened at run time draw with the loop's caches and workers.
            self.window_resources = .{
                .allocator = allocator,
                .cache = &self.cache,
                .icon_cache = &self.icon_cache,
                .config = config,
                .raster_pool = self.raster_pool,
                .perf_frequency = self.perf_frequency,
                .statistics = &self.statistics,
                .gpu = self.gpu_backend != null,
            };
            app.window_resources = &self.window_resources;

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
                .focus_regions = &app.focus_regions,
                .presents_video = mod.backends.VideoBackend.presents,
                .presents_native = mod.backends.NativeBackend.presents,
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
                .minimum_width = config.min_width,
                .minimum_height = config.min_height,
            };
            _ = sdl_c.SDL_AddEventWatch(mod.window.WindowPainter(AppState).resizeWatch, &self.frame);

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
                    .hover = &mod.window.PopoverWindow.shared().hover,
                    .event_scale = &mod.window.PopoverWindow.shared().event_scale,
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
            // Quitting closes every window the app opened, each told first.
            app.closeAllWindows(self.allocator);
            app.window_resources = null;
            sdl_c.SDL_RemoveEventWatch(mod.window.WindowPainter(AppState).resizeWatch, &self.frame);
            // Before the window goes: the pictures leave it, players live on.
            mod.backends.VideoBackend.uninstall();
            mod.backends.AudioBackend.uninstall();
            mod.backends.SystemCaptureBackend.uninstall();
            mod.backends.SdlAudioDevices.uninstall();
            mod.backends.WebBackend.uninstall();
            mod.backends.LocalAuthenticationBackend.uninstall();
            // Notifications stay installed; only the Windows balloon's icon goes.
            mod.backends.SystemNotificationBackend.withdraw();
            mod.backends.SdlClipboard.uninstall();
            mod.backends.SdlFileDialog.uninstall();
            mod.backends.SdlTimeZone.uninstall();
            mod.backends.SdlImageDecoder.uninstall();
            mod.backends.AccessibilityReduceMotion.stop();
            // The system's own settings apply again.
            mod.backends.SystemPowerAssertions.uninstall();
            // And the app's platform views leave it; the app still owns them.
            mod.backends.NativeBackend.detachAll();
            // Once nothing on another thread sends into a stream: the shared
            // zigrx runtime ends, cancelling every subscription still live,
            // and the work queued on the run loop's scheduler is released.
            views.ReceiveTable.shared().clear();
            if (self.owns_rx) events.Rx.shared().stop();
            app.window = null;
            app.running.store(false, .release);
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
            // The waker first, so a task's late wake never reaches a poster going away.
            task.Task.setWaker(null);
            events.RunLoop.main.setPoster(null);
            // Nothing drains again: what is still queued for the UI thread (a
            // payload, a timer not yet due) is freed rather than left.
            task.Task.discardQueued();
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
            const popover_window = mod.window.PopoverWindow.shared();
            while (mod.App.isRunning()) {
                // What woke the loop since the last pass (`RunLoop`): a change
                // draws; work draws only when the drain runs some. What
                // changed is read as this pass builds.
                const wakes = events.RunLoop.main.takeWakes();
                if (app.frame_log and (wakes.changed or wakes.work)) mod.FrameStatistics.print("[ziggui] woken: change {}, work {}\n", .{ wakes.changed, wakes.work });
                // One frame for every window drawn in this pass: the requests it
                // meets are cleared once. First, so the work below and the frame
                // hook read this pass's time, and a frame they ask for
                // (`FrameClock.requestFrameAt(time() + interval)`, an animation's
                // next) is not taken as met and cleared before it comes.
                const frame_due = views.FrameClock.shared().beginFrame(sdl_c.SDL_GetTicks());
                // What turns on wall-clock time (`TimelineSchedule.everyMinute`) reads it through the offset.
                var wall_ns: sdl_c.SDL_Time = 0;
                if (sdl_c.SDL_GetCurrentTime(&wall_ns)) views.FrameClock.shared().setWallClockOffset(@divTrunc(wall_ns, std.time.ns_per_ms) - @as(i64, @intCast(sdl_c.SDL_GetTicks())));
                // Work tasks scheduled back on the UI thread (`Task.main`), before
                // the frame hook and the build, so this frame shows it.
                task.Task.drain();
                const drained = task.Task.ranInLastDrain();
                // Per-frame hook (e.g. refresh the system-tray menu). Runs whether or not
                // the window is visible, so the tray tracks status even when hidden.
                app.frames.send({});
                // The on-screen keyboard follows the focused field (tvOS).
                mod.ScreenKeyboard.shared().follow(self.window);
                // A quit signal acted on in the drain (`App.handleSystemRequests`)
                // ends the pass here: no window reaped after the quit, whose reap
                // would ask the quit handler a second time.
                if (!mod.App.isRunning()) break;
                // Windows closed since the last pass go, before anything draws;
                // one gone changes what shows (its `closed` handler may too).
                const windows_before = app.opened_windows.items.len;
                app.reapClosedWindows();
                if (!mod.App.isRunning()) break;
                const reaped = app.opened_windows.items.len != windows_before;
                const pressed = self.pressed;
                self.pressed = false;

                // A pass draws only when something can have changed what the
                // windows show: a change woke it, its drain ran work, an event
                // came, a frame a view asked for fell due, the caret flipped,
                // or an animation runs. One woken only for work that ran
                // nothing (a task returned and reaped, a canceled timer's
                // drain) builds nothing, and routes against the last frame.
                const now_ms = sdl_c.SDL_GetTicks();
                const animating = self.animator.active() or views.FrameClock.shared().scrollbarsAnimating(now_ms);
                const caret_flipped = app.caretShown(now_ms) != app.caret_drawn;
                const needs_frame = wakes.changed or drained != 0 or self.input_since_draw or frame_due or caret_flipped or animating or pressed or reaped;
                if (!needs_frame) {
                    const idle_router = self.routerFor(self.last_hits, self.last_scrolls);
                    if (app.frame_log) mod.FrameStatistics.print("[ziggui] pass drew nothing: nothing changed\n", .{});
                    self.waitIdle(&idle_router);
                    continue;
                }
                self.input_since_draw = false;

                // Fresh per-frame region lists (arena-backed via `draw`); discarded at
                // the next arena reset. The main window is skipped while
                // hidden-to-tray; the popover window draws on its own arena/renderer whenever
                // it is shown.
                var hits: std.ArrayList(views.HitRegion) = .empty;
                var scrolls: std.ArrayList(views.ScrollRegion) = .empty;
                const main_hidden = (sdl_c.SDL_GetWindowFlags(self.window) & sdl_c.SDL_WINDOW_HIDDEN) != 0;
                const drew_main = if (main_hidden) false else self.frame.draw(&self.frame_arena, &hits, &scrolls);
                // What the frame built, presented or not (a frame the GPU had no
                // image for was still built): empty when nothing was built.
                mod.window.WindowHitTest.shared().hits = hits.items;
                self.last_hits = hits.items;
                self.last_scrolls = scrolls.items;

                self.popover_hits = .empty;
                self.popover_scrolls = .empty;
                const drew_popover_window = if (self.popover_frame != null and popover_window.shown)
                    self.popover_frame.?.draw(&self.popover_arena, &self.popover_hits, &self.popover_scrolls)
                else
                    false;
                popover_window.hits = if (drew_popover_window) self.popover_hits.items else &.{};
                popover_window.scrolls = if (drew_popover_window) self.popover_scrolls.items else &.{};

                // Each window `App.openWindow` opened, on its own arena and
                // renderer; by index, since a body may open another.
                var drew_windows = false;
                var index: usize = 0;
                while (index < app.opened_windows.items.len) : (index += 1) {
                    if (app.opened_windows.items[index].draw()) drew_windows = true;
                }
                // The native menu bar follows what the app's state says now
                // (`CommandMenu.shown_when`), before this pass's keys reach it.
                if (mod.os_tag == .macos) mod.macos.Cocoa.shared().followMenus();

                // Event handling. Hit/scroll regions stay in design points
                // (renderScaled leaves them unscaled); SDL reports mouse coordinates
                // in logical window points, so the router converts via
                // `App.eventPoint` before dispatch (a no-op on macOS).
                const router = self.routerFor(hits.items, scrolls.items);
                if (!drew_main and !drew_popover_window and !drew_windows) {
                    // Nothing drew: sleep until an event, a signal (a tray Quit with the
                    // window hidden posts one) or a frame a view asked for. A frame the
                    // GPU skipped (no swapchain image free yet, `Gpu.frame`) was built,
                    // and its views' requests (an animating `SceneView`'s) bring the
                    // retry at the next frame's time.
                    if (!events.RunLoop.main.isPending()) _ = router.waitThenDrain(Self.idleLimit());
                    continue;
                }
                self.waitAfterFrame(&router);
            }
        }

        /// The router for a pass's events, against a frame's regions.
        ///
        /// - `self`: the loop.
        /// - `hits`: the frame's hit regions.
        /// - `scrolls`: the frame's scroll regions.
        /// - Returns: the router.
        fn routerFor(self: *Self, hits: []const views.HitRegion, scrolls: []const views.ScrollRegion) EventRouter {
            const popover_mouse: ?PopoverMouse = if (self.popover_window) |specification| (if (specification.mouse != null) .{ .context = self, .function = Self.popoverMouse } else null) else null;
            return .{ .pressed = &self.pressed, .hits = hits, .scrolls = scrolls, .popover_mouse = popover_mouse, .input = &self.input_since_draw };
        }

        /// Waits for the next frame after one drew: a ~60fps tick while
        /// animating; else until an event, a signal or a frame a view asked
        /// for (`waitIdle`). A pending signal skips the wait but neither the
        /// animation's tick nor the frame-rate cap (`holdForCap`), so a source
        /// posting continuously (a player's every frame) draws no faster than
        /// the cap allows.
        ///
        /// - `self`: the loop.
        /// - `router`: handles the events that come.
        fn waitAfterFrame(self: *Self, router: *const EventRouter) void {
            const pending = events.RunLoop.main.isPending();
            const animating = self.animator.active() or views.FrameClock.shared().scrollbarsAnimating(sdl_c.SDL_GetTicks());
            if (animating) {
                // The animation's tick, sooner when a view asked for a frame sooner.
                if (!pending) _ = router.waitThenDrain(@intCast(Self.requestedWait(16)));
                const now = sdl_c.SDL_GetTicks();
                const delta_seconds: f32 = @as(f32, @floatFromInt(now - self.last_ms)) / 1000.0;
                self.last_ms = now;
                self.animator.tick(delta_seconds);
            } else if (!pending) {
                // Idle until an event, a signal, the caret's flip, or a frame a
                // view asked for (a timer coming due), however far ahead.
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
            while (mod.App.isRunning()) {
                const now = sdl_c.SDL_GetTicks();
                if (now >= earliest) return;
                if (router.waitThenDrain(@intCast(earliest - now))) return;
            }
        }

        /// A wait capped by the frame a view asked for (`FrameClock.requestFrameAt`:
        /// an animating `SceneView`, a hover hint's delay, an app's periodic
        /// duty), at least 1 ms, however far ahead; a request that is due is cleared.
        ///
        /// - `wait_ms`: the wait otherwise, 0 for none (wait for input).
        /// - Returns: the wait in ms, 0 when there is none and no frame was asked for.
        fn requestedWait(wait_ms: u32) u32 {
            // Work queued for the UI thread for later (`Task.main` with `.after_ms`) comes as a frame then.
            if (task.Task.nextDue()) |at| views.FrameClock.shared().requestFrameAt(at);
            // Read, not cleared: the pass the wait ends meets it (`beginFrame`) and draws.
            const due = views.FrameClock.shared().frameWaitAt(sdl_c.SDL_GetTicks()) orelse return wait_ms;
            const requested: u32 = @intCast(@max(@min(due, std.math.maxInt(i32)), 1));
            return if (wait_ms == 0) requested else @min(wait_ms, requested);
        }

        /// How long an idle loop may sleep: until a frame a view asked for, or
        /// the caret's next flip while it blinks (`App.caretBlinks`: a field
        /// is focused and a window has the keyboard); else without limit,
        /// until an event or a signal.
        ///
        /// - Returns: milliseconds, or -1 for no limit.
        fn idleLimit() c_int {
            const caret = mod.App.shared().idleWaitMs();
            const requested = Self.requestedWait(0);
            const waited: c_int = if (requested == 0) caret else limit: {
                const requested_ms: c_int = @intCast(requested);
                break :limit if (caret < 0) requested_ms else @min(caret, requested_ms);
            };
            return Self.cappedForPump(waited);
        }

        /// Caps a wait so SDL's pump runs often enough to keep X's screensaver
        /// reset while it is held off (`X11ScreensaverPump`); any other wait as
        /// it is.
        ///
        /// - `waited`: the wait in milliseconds, -1 for no limit.
        /// - Returns: the wait, capped.
        fn cappedForPump(waited: c_int) c_int {
            const pump_cap: c_int = if (comptime mod.os_tag == .linux) mod.linux.X11ScreensaverPump.waitCapMs() else -1;
            if (pump_cap < 0) return waited;
            return if (waited < 0) pump_cap else @min(waited, pump_cap);
        }

        /// Idle: sleeps until an event or a signal (`RunLoop`, whose poster
        /// pushes the wake event: a tray Quit, a player loaded, a worker
        /// done), a frame a view asked for (`requestFrameAt`, a `Task.main`
        /// timer coming due), or the caret's blink while it blinks
        /// (`App.caretBlinks`: a field is focused and a window has the
        /// keyboard), whichever comes first. Events that draw nothing (the
        /// wake event alone, keys a platform view takes alone) keep it
        /// waiting. An event breaks out to the redraw at the top of
        /// the outer loop; it dispatches against the last frame's hit
        /// regions, still valid since no draw has reset the arena.
        ///
        /// - `self`: the loop.
        /// - `router`: handles the events that come.
        fn waitIdle(self: *Self, router: *const EventRouter) void {
            const app = mod.App.shared();
            // A frame a view asked for, or work queued for later (`Task.main`
            // with `.after_ms`), ends the wait at its time.
            const requested = Self.requestedWait(0);
            const deadline: ?u64 = if (requested != 0) sdl_c.SDL_GetTicks() + requested else null;
            while (mod.App.isRunning()) {
                if (events.RunLoop.main.isPending()) break;
                const now = sdl_c.SDL_GetTicks();
                if (deadline) |due| if (now >= due) break;
                const caret = app.idleWaitMs();
                const waited: c_int = if (deadline) |due| limit: {
                    const left: c_int = @intCast(@min(due - now, std.math.maxInt(i32)));
                    break :limit if (caret < 0) left else @min(caret, left);
                } else caret;
                // On X11 with the screensaver held off, SDL's wait returns
                // often enough for its pump to keep resetting it; the loop
                // then sleeps again, drawing nothing.
                const limit = Self.cappedForPump(waited);
                if (router.waitForEvent(limit)) break;
                // A source signalled (its wake event wants no redraw by itself): the outer loop takes it.
                if (events.RunLoop.main.isPending()) break;
                // The caret's blink phase flipped: redraw just for it.
                if (app.caretShown(sdl_c.SDL_GetTicks()) != app.caret_drawn) break;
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
                sdl_c.SDL_WINDOW_RESIZABLE | sdl_c.SDL_WINDOW_HIGH_PIXEL_DENSITY | (if (self.customTitlebar()) sdl_c.SDL_WINDOW_BORDERLESS else 0) |
                    // A television shows one window over the whole screen.
                    (if (mod.os_tag == .tvos) sdl_c.SDL_WINDOW_FULLSCREEN else 0),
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
            // A remembered place, kept only while some display still shows the
            // window: after the unified title bar, then its size again, as
            // every window `App.openWindow` opens is placed.
            const remembered: ?mod.window.WindowFrame = if (config.x) |x| if (config.y) |y| .{ .x = x, .y = y, .width = config.width, .height = config.height } else null else null;
            mod.window.WindowPlacement.place(window, config.unified_titlebar, remembered);
            // Before maximizing: the frame the window returns to when restored.
            mod.App.shared().noteWindowFrame(window);
            if (config.maximized) _ = sdl_c.SDL_MaximizeWindow(window);
            if ((config.menus.len > 0 or config.settings != null) and mod.os_tag == .macos) mod.macos.Cocoa.shared().setMenuBar(config.menus, config.settings);
            if (config.drag_band > 0 or custom_titlebar) mod.window.WindowHitTest.shared().install(window, config.drag_band, custom_titlebar);
            // Window/taskbar icon.
            mod.window.WindowPlacement.setIcon(window, config);
        }

        /// Creates the hidden popover window and its renderer, when there is a
        /// popover window; a failure is logged and leaves the app without one.
        ///
        /// - `self`: the loop.
        fn openPopoverWindow(self: *Self) void {
            const specification = self.popover_window orelse return;
            const popover_window = mod.window.PopoverWindow.shared();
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
            if (mod.os_tag == .macos and sdl_c.SDL_getenv("ZIGGUI_NO_FROST") == null) mod.macos.Cocoa.frostWindow(window, 12);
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
                const popover_window = mod.window.PopoverWindow.shared();
                popover_window.window = null;
                popover_window.id = 0;
                popover_window.shown = false;
                sdl_c.SDL_DestroyWindow(window);
            }
            if (self.popover_rgba.len > 0) self.allocator.free(self.popover_rgba);
            self.popover_framebuffer.deinit();
            self.popover_arena.deinit();
        }

        /// zigtask's waker while the loop runs: work queued for the UI thread
        /// (`Task.main`, a timer set) or a task returned wakes the loop for
        /// work, which draws only when the drain runs some.
        fn wakeForTasks() void {
            events.RunLoop.main.wakeForWork();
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

test "a window opened at run time draws, takes its own events, asks before closing, and goes" {
    // SDL's dummy video: real windows and software renderers, none shown.
    if (!sdl_c.SDL_SetHint(sdl_c.SDL_HINT_VIDEO_DRIVER, "dummy")) return error.SkipZigTest;
    defer _ = sdl_c.SDL_ResetHint(sdl_c.SDL_HINT_VIDEO_DRIVER);
    if (!sdl_c.SDL_Init(sdl_c.SDL_INIT_VIDEO)) return error.SkipZigTest;
    defer sdl_c.SDL_Quit();
    const allocator = std.testing.allocator;
    var font = renderer.FontFile.default();
    var cache = renderer.GlyphCache.init(allocator, &font.face);
    defer cache.deinit();
    var icon_font = renderer.FontFile.icons();
    var icon_cache = renderer.GlyphCache.init(allocator, &icon_font.face);
    defer icon_cache.deinit();
    var statistics: mod.FrameStatistics = .{};
    var resources: mod.window.WindowResources = .{
        .allocator = allocator,
        .cache = &cache,
        .icon_cache = &icon_cache,
        .config = .{ .gpu = false },
        .raster_pool = null,
        .perf_frequency = sdl_c.SDL_GetPerformanceFrequency(),
        .statistics = &statistics,
        .gpu = false,
    };
    const app = mod.App.shared();
    app.window_resources = &resources;
    defer {
        app.closeAllWindows(allocator);
        app.window_resources = null;
    }

    const Project = struct {
        const Self = @This();

        /// How many times the button was tapped.
        taps: u32 = 0,
        /// Whether a close request is let through.
        allows_close: bool = false,
        /// How many times the window was told it closed.
        closes: u32 = 0,
        /// How many times the window gained the keyboard.
        focuses: u32 = 0,
        /// The window's text field.
        note: views.TextFieldState,

        /// A button over a text field.
        ///
        /// - `self`: the window's state.
        /// - Returns: the window's view.
        fn body(self: *Self) views.View {
            return views.VStack(.{
                views.Button("Tap", views.Callback.init(Self, self, Self.tap)),
                views.TextField("Note", &self.note),
            });
        }

        /// Counts a tap on the button.
        ///
        /// - `self`: the window's state.
        fn tap(self: *Self) void {
            self.taps += 1;
        }

        /// Answers a close request as `allows_close` says.
        ///
        /// - `self`: the window's state.
        /// - `window`: the window asked about.
        /// - Returns: whether it may close.
        fn shouldClose(self: *Self, window: views.WindowId) bool {
            _ = window;
            return self.allows_close;
        }

        /// Counts the window's closing.
        ///
        /// - `self`: the window's state.
        /// - `window`: the window that closed.
        fn closed(self: *Self, window: views.WindowId) void {
            _ = window;
            self.closes += 1;
        }

        /// Counts the window's gaining the keyboard.
        ///
        /// - `self`: the window's state.
        /// - `window`: the window.
        /// - `gained`: whether it gained the keyboard, not lost it.
        fn focusChanged(self: *Self, window: views.WindowId, gained: bool) void {
            _ = window;
            if (gained) self.focuses += 1;
        }
    };
    var project: Project = .{ .note = views.TextFieldState.init(allocator) };
    defer project.note.deinit();
    const id = (try app.openWindow(Project, &project, .{
        .title = "Project",
        .width = 240,
        .height = 120,
        .should_close = Project.shouldClose,
        .closed = Project.closed,
        .focus_changed = Project.focusChanged,
    }, Project.body)).id;
    try std.testing.expect(id != .main and mod.window.Window.init(id).isVisible());
    try std.testing.expectEqual(@as(usize, 1), app.openWindowCount());
    // Ordered out, it no longer counts as shown: closing the main window then asks to quit.
    mod.window.Window.init(id).orderOut();
    try std.testing.expect(!mod.window.Window.init(id).isVisible());
    try std.testing.expectEqual(@as(usize, 0), app.openWindowCount());
    mod.window.Window.init(id).makeKeyAndOrderFront();
    try std.testing.expect(mod.window.Window.init(id).isVisible());
    try std.testing.expectEqual(@as(usize, 1), app.openWindowCount());
    try std.testing.expect(mod.window.Window.init(id).place() != null);
    const window = app.windowOf(id).?;
    try std.testing.expect(window.draw());
    try std.testing.expect(window.hits.items.len >= 2);

    var pressed = false;
    const router: EventRouter = .{ .pressed = &pressed, .hits = &.{}, .scrolls = &.{} };
    // The window takes the keyboard: it is the one in front.
    var event = std.mem.zeroes(sdl_c.SDL_Event);
    event.type = sdl_c.SDL_EVENT_WINDOW_FOCUS_GAINED;
    event.window.windowID = id.number();
    router.handle(&event);
    try std.testing.expectEqual(id, app.keyWindow().?.id);
    try std.testing.expectEqual(@as(u32, 1), project.focuses);
    // A press on its button lands on its own frame's regions.
    const button = window.hits.items[0].rect;
    event = std.mem.zeroes(sdl_c.SDL_Event);
    event.type = sdl_c.SDL_EVENT_MOUSE_BUTTON_DOWN;
    event.button.windowID = id.number();
    event.button.button = sdl_c.SDL_BUTTON_LEFT;
    event.button.clicks = 1;
    event.button.x = (button.x + button.width / 2) / window.event_scale;
    event.button.y = (button.y + button.height / 2) / window.event_scale;
    router.handle(&event);
    try std.testing.expectEqual(@as(u32, 1), project.taps);
    // Typing goes to its field once a press focuses it.
    const field = window.hits.items[window.hits.items.len - 1].rect;
    event.button.x = (field.x + field.width / 2) / window.event_scale;
    event.button.y = (field.y + field.height / 2) / window.event_scale;
    router.handle(&event);
    try std.testing.expectEqual(&project.note, views.Focus.shared().focused().?);
    event = std.mem.zeroes(sdl_c.SDL_Event);
    event.type = sdl_c.SDL_EVENT_TEXT_INPUT;
    event.text.windowID = id.number();
    event.text.text = "hi";
    router.handle(&event);
    try std.testing.expectEqualStrings("hi", project.note.text());
    // The main window coming back parks the window's focus, and returning gives it back.
    app.noteFocusedWindow(.main);
    try std.testing.expect(views.Focus.shared().focused() == null);
    app.noteFocusedWindow(id);
    try std.testing.expectEqual(&project.note, views.Focus.shared().focused().?);
    // A press in it before its focus-gained (X11 and Wayland send the press
    // first) hands it the keyboard: its field is its own, never parked as
    // the main window's.
    app.noteFocusedWindow(.main);
    event = std.mem.zeroes(sdl_c.SDL_Event);
    event.type = sdl_c.SDL_EVENT_MOUSE_BUTTON_DOWN;
    event.button.windowID = id.number();
    event.button.button = sdl_c.SDL_BUTTON_LEFT;
    event.button.clicks = 1;
    event.button.x = (field.x + field.width / 2) / window.event_scale;
    event.button.y = (field.y + field.height / 2) / window.event_scale;
    router.handle(&event);
    try std.testing.expectEqual(id, app.keyWindow().?.id);
    event = std.mem.zeroes(sdl_c.SDL_Event);
    event.type = sdl_c.SDL_EVENT_WINDOW_FOCUS_GAINED;
    event.window.windowID = id.number();
    router.handle(&event);
    try std.testing.expectEqual(&project.note, views.Focus.shared().focused().?);
    app.noteFocusedWindow(.main);
    try std.testing.expect(views.Focus.shared().focused() == null);
    app.noteFocusedWindow(id);
    // A window that is gone (no such ID) still sending motion moves nothing of the main window's.
    const saved_hover = app.hover_point;
    defer app.hover_point = saved_hover;
    app.hover_point = .{ .x = 3, .y = 3 };
    event = std.mem.zeroes(sdl_c.SDL_Event);
    event.type = sdl_c.SDL_EVENT_MOUSE_MOTION;
    event.motion.windowID = id.number() + 1000;
    event.motion.x = 50;
    event.motion.y = 50;
    router.handle(&event);
    try std.testing.expectEqual(renderer.Point{ .x = 3, .y = 3 }, app.hover_point.?);

    // Its close button asks first: refused, it stays.
    event = std.mem.zeroes(sdl_c.SDL_Event);
    event.type = sdl_c.SDL_EVENT_WINDOW_CLOSE_REQUESTED;
    event.window.windowID = id.number();
    router.handle(&event);
    try std.testing.expect(mod.window.Window.init(id).isVisible());
    project.allows_close = true;
    router.handle(&event);
    try std.testing.expect(!mod.window.Window.init(id).isVisible());
    try std.testing.expectEqual(@as(u32, 0), project.closes);
    // The next pass tells it and frees it; with no window left, the app quits.
    app.running.store(true, .release);
    defer app.running.store(false, .release);
    app.reapClosedWindows();
    try std.testing.expectEqual(@as(u32, 1), project.closes);
    try std.testing.expect(app.windowOf(id) == null);
    try std.testing.expect(!mod.App.isRunning());
    try std.testing.expect(views.Focus.shared().focused() == null);
}

test "a sidebar opened in a window too narrow widens it, and the window's minimum counts it" {
    // SDL's dummy video: real windows and software renderers, none shown.
    if (!sdl_c.SDL_SetHint(sdl_c.SDL_HINT_VIDEO_DRIVER, "dummy")) return error.SkipZigTest;
    defer _ = sdl_c.SDL_ResetHint(sdl_c.SDL_HINT_VIDEO_DRIVER);
    if (!sdl_c.SDL_Init(sdl_c.SDL_INIT_VIDEO)) return error.SkipZigTest;
    defer sdl_c.SDL_Quit();
    const allocator = std.testing.allocator;
    var font = renderer.FontFile.default();
    var cache = renderer.GlyphCache.init(allocator, &font.face);
    defer cache.deinit();
    var icon_font = renderer.FontFile.icons();
    var icon_cache = renderer.GlyphCache.init(allocator, &icon_font.face);
    defer icon_cache.deinit();
    var statistics: mod.FrameStatistics = .{};
    var resources: mod.window.WindowResources = .{
        .allocator = allocator,
        .cache = &cache,
        .icon_cache = &icon_cache,
        .config = .{ .gpu = false },
        .raster_pool = null,
        .perf_frequency = sdl_c.SDL_GetPerformanceFrequency(),
        .statistics = &statistics,
        .gpu = false,
    };
    const app = mod.App.shared();
    app.window_resources = &resources;
    defer {
        app.closeAllWindows(allocator);
        app.window_resources = null;
    }

    const Mail = struct {
        const Self = @This();

        /// The window's sidebar.
        sidebar: views.DrawerState = .{},

        /// A sidebar at least 100 points wide beside a detail that wants 300.
        ///
        /// - `self`: the window's state.
        /// - Returns: the window's view.
        fn body(self: *Self) views.View {
            return views.NavigationSplitView(
                .{ .column_visibility = self.sidebar.visibilityBinding(), .detail_min_width = 300 },
                views.Text("Inbox").navigationSplitViewColumnWidth(.{ .min = 100, .ideal = 200, .max = 300 }),
                views.Text("Detail"),
            );
        }
    };
    var mail: Mail = .{ .sidebar = .{ .shown = false } };
    const id = (try app.openWindow(Mail, &mail, .{ .title = "Mail", .width = 400, .height = 200 }, Mail.body)).id;
    const window = app.windowOf(id).?;
    var width: c_int = 0;
    var height: c_int = 0;
    var minimum_width: c_int = 0;
    var minimum_height: c_int = 0;
    // Hidden, the minimum is the detail's alone, and the window keeps its size.
    try std.testing.expect(window.draw());
    _ = sdl_c.SDL_GetWindowMinimumSize(window.window, &minimum_width, &minimum_height);
    try std.testing.expectEqual(@as(c_int, 300), minimum_width);
    _ = sdl_c.SDL_GetWindowSize(window.window, &width, &height);
    try std.testing.expectEqual(@as(c_int, 400), width);
    // Opened, the window widens to the sidebar's 200 and hairline beside the
    // detail's 300, and its minimum counts the sidebar's least.
    mail.sidebar.shown = true;
    try std.testing.expect(window.draw());
    _ = sdl_c.SDL_GetWindowSize(window.window, &width, &height);
    try std.testing.expectEqual(@as(c_int, 501), width);
    _ = sdl_c.SDL_GetWindowMinimumSize(window.window, &minimum_width, &minimum_height);
    try std.testing.expectEqual(@as(c_int, 401), minimum_width);
    // Narrowed by the user while open, it is not widened again.
    _ = sdl_c.SDL_SetWindowSize(window.window, 450, 200);
    try std.testing.expect(window.draw());
    try std.testing.expect(window.draw());
    _ = sdl_c.SDL_GetWindowSize(window.window, &width, &height);
    try std.testing.expectEqual(@as(c_int, 450), width);
}

test "a frame drawn during a live resize keeps its focus regions apart from the loop frame's" {
    // SDL's dummy video: real windows and software renderers, none shown.
    if (!sdl_c.SDL_SetHint(sdl_c.SDL_HINT_VIDEO_DRIVER, "dummy")) return error.SkipZigTest;
    defer _ = sdl_c.SDL_ResetHint(sdl_c.SDL_HINT_VIDEO_DRIVER);
    if (!sdl_c.SDL_Init(sdl_c.SDL_INIT_VIDEO)) return error.SkipZigTest;
    defer sdl_c.SDL_Quit();
    const allocator = std.testing.allocator;
    var font = renderer.FontFile.default();
    var cache = renderer.GlyphCache.init(allocator, &font.face);
    defer cache.deinit();
    var icon_font = renderer.FontFile.icons();
    var icon_cache = renderer.GlyphCache.init(allocator, &icon_font.face);
    defer icon_cache.deinit();
    var statistics: mod.FrameStatistics = .{};
    var resources: mod.window.WindowResources = .{
        .allocator = allocator,
        .cache = &cache,
        .icon_cache = &icon_cache,
        .config = .{ .gpu = false },
        .raster_pool = null,
        .perf_frequency = sdl_c.SDL_GetPerformanceFrequency(),
        .statistics = &statistics,
        .gpu = false,
    };
    const app = mod.App.shared();
    app.window_resources = &resources;
    defer {
        app.closeAllWindows(allocator);
        app.window_resources = null;
    }

    const Panes = struct {
        const Self = @This();

        /// How many focusable panes it draws.
        count: usize = 1,

        /// `count` focusable panes side by side.
        ///
        /// - `self`: the window's state.
        /// - Returns: the window's view.
        fn body(self: *Self) views.View {
            const first = views.Rectangle(renderer.Color.red).frame(40, 40).focusable(true).id(1);
            const second = views.Rectangle(renderer.Color.blue).frame(40, 40).focusable(true).id(2);
            return if (self.count == 1) views.HStack(.{first}) else views.HStack(.{ first, second });
        }
    };
    var panes: Panes = .{};
    const id = (try app.openWindow(Panes, &panes, .{ .title = "Panes", .width = 200, .height = 100 }, Panes.body)).id;
    const window = app.windowOf(id).?;
    try std.testing.expect(window.draw());
    try std.testing.expectEqual(@as(usize, 1), window.focus_regions.items.len);
    // A frame from the resize watch, of a tree grown meanwhile: the loop frame's regions stay.
    panes.count = 2;
    const painter = &window.painter;
    try std.testing.expect(painter.draw(painter.resize_arena, painter.resize_hits, painter.resize_scrolls));
    try std.testing.expectEqual(@as(usize, 1), window.focus_regions.items.len);
    try std.testing.expectEqual(@as(usize, 2), painter.resize_focus_regions.items.len);
}

test "windows open as the loop ends are each told once and freed, and none opens then" {
    if (!sdl_c.SDL_SetHint(sdl_c.SDL_HINT_VIDEO_DRIVER, "dummy")) return error.SkipZigTest;
    defer _ = sdl_c.SDL_ResetHint(sdl_c.SDL_HINT_VIDEO_DRIVER);
    if (!sdl_c.SDL_Init(sdl_c.SDL_INIT_VIDEO)) return error.SkipZigTest;
    defer sdl_c.SDL_Quit();
    const allocator = std.testing.allocator;
    var font = renderer.FontFile.default();
    var cache = renderer.GlyphCache.init(allocator, &font.face);
    defer cache.deinit();
    var icon_font = renderer.FontFile.icons();
    var icon_cache = renderer.GlyphCache.init(allocator, &icon_font.face);
    defer icon_cache.deinit();
    var statistics: mod.FrameStatistics = .{};
    var resources: mod.window.WindowResources = .{
        .allocator = allocator,
        .cache = &cache,
        .icon_cache = &icon_cache,
        .config = .{ .gpu = false },
        .raster_pool = null,
        .perf_frequency = sdl_c.SDL_GetPerformanceFrequency(),
        .statistics = &statistics,
        .gpu = false,
    };
    const app = mod.App.shared();
    app.window_resources = &resources;
    defer app.window_resources = null;

    // A document whose close reopens a launcher, as an app might when its
    // last document goes.
    const Document = struct {
        const Self = @This();

        /// How many times the document was told it closed.
        closes: u32 = 0,
        /// Whether the launcher it opened on closing was refused.
        refused: bool = false,

        /// The document's text.
        ///
        /// - `self`: the document.
        /// - Returns: the window's view.
        fn body(self: *Self) views.View {
            _ = self;
            return views.Text("Document");
        }

        /// Counts the closing and opens a launcher in its place.
        ///
        /// - `self`: the document.
        /// - `window`: the window that closed.
        fn closed(self: *Self, window: views.WindowId) void {
            _ = window;
            self.closes += 1;
            _ = mod.App.shared().openWindow(Self, self, .{ .title = "Launcher" }, Self.body) catch |err| {
                self.refused = err == mod.AppError.NotRunning;
            };
        }
    };
    var first: Document = .{};
    var second: Document = .{};
    _ = try app.openWindow(Document, &first, .{ .title = "First", .closed = Document.closed }, Document.body);
    _ = try app.openWindow(Document, &second, .{ .title = "Second", .closed = Document.closed }, Document.body);
    app.closeAllWindows(allocator);
    // Each told once, nothing reopened, nothing leaked (the test allocator checks).
    try std.testing.expectEqual(@as(u32, 1), first.closes);
    try std.testing.expectEqual(@as(u32, 1), second.closes);
    try std.testing.expect(first.refused and second.refused);
    try std.testing.expectEqual(@as(usize, 0), app.openWindowCount());
}

test "displays report their usable areas, a display event reaches the app, and a window refits" {
    // SDL's dummy video: one display, real windows, none shown.
    if (!sdl_c.SDL_SetHint(sdl_c.SDL_HINT_VIDEO_DRIVER, "dummy")) return error.SkipZigTest;
    defer _ = sdl_c.SDL_ResetHint(sdl_c.SDL_HINT_VIDEO_DRIVER);
    if (!sdl_c.SDL_Init(sdl_c.SDL_INIT_VIDEO)) return error.SkipZigTest;
    defer sdl_c.SDL_Quit();
    const allocator = std.testing.allocator;
    try events.Rx.shared().start(allocator, std.testing.io);
    defer events.Rx.shared().stop();
    var font = renderer.FontFile.default();
    var cache = renderer.GlyphCache.init(allocator, &font.face);
    defer cache.deinit();
    var icon_font = renderer.FontFile.icons();
    var icon_cache = renderer.GlyphCache.init(allocator, &icon_font.face);
    defer icon_cache.deinit();
    var statistics: mod.FrameStatistics = .{};
    var resources: mod.window.WindowResources = .{
        .allocator = allocator,
        .cache = &cache,
        .icon_cache = &icon_cache,
        .config = .{ .gpu = false },
        .raster_pool = null,
        .perf_frequency = sdl_c.SDL_GetPerformanceFrequency(),
        .statistics = &statistics,
        .gpu = false,
    };
    const app = mod.App.shared();
    app.window_resources = &resources;
    defer {
        app.closeAllWindows(allocator);
        app.window_resources = null;
    }

    var buffer: [4]mod.window.WindowFrame = undefined;
    const displays = app.displayUsableBounds(&buffer);
    try std.testing.expect(displays.len >= 1);
    try std.testing.expect(displays[0].width > 0 and displays[0].height > 0);
    // Nothing fits in no room.
    try std.testing.expectEqual(@as(usize, 0), app.displayUsableBounds(buffer[0..0]).len);

    // Each of SDL's display events tells the app's handler.
    const Watcher = struct {
        const Self = @This();

        /// How many display changes the subscriber heard.
        var changes: u32 = 0;

        /// Counts a display change.
        ///
        /// - `change`: nothing.
        fn changed(change: void) void {
            _ = change;
            Self.changes += 1;
        }
    };
    var watching = try (try app.displaysPublisher()).forEach(Watcher.changed);
    defer watching.release();
    var pressed = false;
    const router: EventRouter = .{ .pressed = &pressed, .hits = &.{}, .scrolls = &.{} };
    var event = std.mem.zeroes(sdl_c.SDL_Event);
    for ([_]u32{ sdl_c.SDL_EVENT_DISPLAY_ADDED, sdl_c.SDL_EVENT_DISPLAY_REMOVED, sdl_c.SDL_EVENT_DISPLAY_USABLE_BOUNDS_CHANGED }) |kind| {
        event.type = kind;
        router.handle(&event);
    }
    try std.testing.expectEqual(@as(u32, 3), Watcher.changes);

    // A window moved and resized in one step.
    const Note = struct {
        const Self = @This();

        /// A line of text.
        ///
        /// - `self`: the note.
        /// - Returns: the window's view.
        fn body(self: *Self) views.View {
            _ = self;
            return views.Text("Note");
        }
    };
    var note: Note = .{};
    const id = (try app.openWindow(Note, &note, .{ .title = "Note", .width = 240, .height = 120 }, Note.body)).id;
    mod.window.Window.init(id).setFrame(.{ .x = displays[0].x + 10, .y = displays[0].y + 20, .width = 300, .height = 200 });
    const place = mod.window.Window.init(id).place().?;
    try std.testing.expectEqual(@as(u32, 300), place.width);
    try std.testing.expectEqual(@as(u32, 200), place.height);
}

test "a window dismissed mid-drag ends the drag, and a refused quit shows the main window again" {
    if (!sdl_c.SDL_SetHint(sdl_c.SDL_HINT_VIDEO_DRIVER, "dummy")) return error.SkipZigTest;
    defer _ = sdl_c.SDL_ResetHint(sdl_c.SDL_HINT_VIDEO_DRIVER);
    if (!sdl_c.SDL_Init(sdl_c.SDL_INIT_VIDEO)) return error.SkipZigTest;
    defer sdl_c.SDL_Quit();
    const allocator = std.testing.allocator;
    try events.Rx.shared().start(allocator, std.testing.io);
    defer events.Rx.shared().stop();
    var font = renderer.FontFile.default();
    var cache = renderer.GlyphCache.init(allocator, &font.face);
    defer cache.deinit();
    var icon_font = renderer.FontFile.icons();
    var icon_cache = renderer.GlyphCache.init(allocator, &icon_font.face);
    defer icon_cache.deinit();
    var statistics: mod.FrameStatistics = .{};
    var resources: mod.window.WindowResources = .{
        .allocator = allocator,
        .cache = &cache,
        .icon_cache = &icon_cache,
        .config = .{ .gpu = false },
        .raster_pool = null,
        .perf_frequency = sdl_c.SDL_GetPerformanceFrequency(),
        .statistics = &statistics,
        .gpu = false,
    };
    const app = mod.App.shared();
    app.window_resources = &resources;
    defer {
        app.closeAllWindows(allocator);
        app.window_resources = null;
    }
    // The main window, hidden as its close hides it while another is open.
    const main = sdl_c.SDL_CreateWindow("Main", 200, 100, sdl_c.SDL_WINDOW_HIDDEN) orelse return error.SkipZigTest;
    defer sdl_c.SDL_DestroyWindow(main);
    const saved_window = app.window;
    app.window = main;
    defer app.window = saved_window;
    // The app asks before quitting, in the main window.
    const Asker = struct {
        const Self = @This();

        /// How many times the app was asked to quit.
        var asked: u32 = 0;

        /// Counts the question and refuses to quit.
        ///
        /// - `request`: the quit asked for; cancelled, so the app keeps running.
        fn ask(request: mod.QuitRequest) void {
            Self.asked += 1;
            request.cancel();
        }
    };
    var asking = try (try app.quitPublisher()).forEach(Asker.ask);
    defer asking.release();

    const Document = struct {
        const Self = @This();

        /// How many times its drag ended.
        drags_ended: u32 = 0,

        /// The document's text.
        ///
        /// - `self`: the document.
        /// - Returns: the window's view.
        fn body(self: *Self) views.View {
            _ = self;
            return views.Text("Document");
        }

        /// Ignores the drag's movement.
        ///
        /// - `context`: the document.
        /// - `delta_x`: the horizontal movement.
        /// - `delta_y`: the vertical movement.
        fn moved(context: ?*anyopaque, delta_x: f32, delta_y: f32) void {
            _ = context;
            _ = delta_x;
            _ = delta_y;
        }

        /// Counts the drag's end.
        ///
        /// - `context`: the document.
        fn ended(context: ?*anyopaque) void {
            const self: *Self = @ptrCast(@alignCast(context.?));
            self.drags_ended += 1;
        }
    };
    var document: Document = .{};
    const id = (try app.openWindow(Document, &document, .{ .title = "Document" }, Document.body)).id;
    // A drag under way in it, as a press there armed one.
    app.windowOf(id).?.press_point = .{ .x = 10, .y = 10 };
    views.PointerInput.shared().armDrag(.{ .context = &document, .function = Document.moved, .end = Document.ended });
    // A shortcut closes it mid-drag: the drag ends while its state lives.
    mod.window.Window.init(id).close();
    try std.testing.expectEqual(@as(u32, 1), document.drags_ended);
    try std.testing.expect(views.PointerInput.shared().area_drag == null);

    // No window shows, so the app asks to quit, and refuses: the main window comes back.
    app.running.store(true, .release);
    defer app.running.store(false, .release);
    app.reapClosedWindows();
    try std.testing.expect(mod.App.isRunning());
    try std.testing.expectEqual(@as(u32, 1), Asker.asked);
    try std.testing.expectEqual(views.WindowId.main, app.keyWindow().?.id);
}

test "a view that reads the keys itself takes key-downs and typing before the fields" {
    const Probe = struct {
        const Self = @This();

        /// How many Returns it took.
        keys: u32 = 0,
        /// What it was last typed.
        typed: [8]u8 = undefined,
        /// How much of `typed` holds.
        typed_length: usize = 0,

        /// Takes Return, and leaves every other key.
        ///
        /// - `self`: the probe.
        /// - `keycode`: the key's `SDL_Keycode`.
        /// - `modifiers`: its `SDL_Keymod` mask.
        /// - Returns: whether it took the key.
        fn key(self: *Self, keycode: u32, modifiers: u16) bool {
            _ = modifiers;
            if (keycode != sdl_c.SDLK_RETURN) return false;
            self.keys += 1;
            return true;
        }

        /// Keeps what was typed.
        ///
        /// - `self`: the probe.
        /// - `typed`: the text.
        /// - Returns: true: it takes all typing.
        fn text(self: *Self, typed: []const u8) bool {
            @memcpy(self.typed[0..typed.len], typed);
            self.typed_length = typed.len;
            return true;
        }
    };
    var probe: Probe = .{};
    var field = views.TextFieldState.init(std.testing.allocator);
    defer field.deinit();
    views.Focus.shared().setResponder(views.KeyResponder.init(Probe, &probe, Probe.key, Probe.text));
    defer views.Focus.shared().clear();
    var pressed = false;
    const router: EventRouter = .{ .pressed = &pressed, .hits = &.{}, .scrolls = &.{} };
    var event = std.mem.zeroes(sdl_c.SDL_Event);
    event.type = sdl_c.SDL_EVENT_KEY_DOWN;
    event.key.key = sdl_c.SDLK_RETURN;
    router.handle(&event);
    try std.testing.expectEqual(@as(u32, 1), probe.keys);
    event = std.mem.zeroes(sdl_c.SDL_Event);
    event.type = sdl_c.SDL_EVENT_TEXT_INPUT;
    event.text.text = "ok";
    router.handle(&event);
    try std.testing.expectEqualStrings("ok", probe.typed[0..probe.typed_length]);
    // A field taking the focus takes the typing back.
    views.Focus.shared().set(&field);
    router.handle(&event);
    try std.testing.expectEqualStrings("ok", field.text());
}

test "a press focuses the view under it, which hears a plain key before the app; ⌘ keys reach the app first" {
    const Probe = struct {
        const Self = @This();

        /// Arrows the focused view heard.
        var moves: u32 = 0;
        /// Keys the app's key handler heard.
        var app_keys: u32 = 0;

        /// The focused view's arrows.
        ///
        /// - `self`: unused.
        /// - `direction`: the arrow.
        fn move(self: *Self, direction: views.MoveCommandDirection) void {
            _ = self;
            _ = direction;
            moves += 1;
        }

        /// The app's key subscriber: takes every key.
        ///
        /// - `key`: the key-down.
        fn appKey(key: mod.KeyDownEvent) void {
            app_keys += 1;
            key.reply.handle();
        }
    };
    try events.Rx.shared().start(std.testing.allocator, std.testing.io);
    defer events.Rx.shared().stop();
    var probe: Probe = .{};
    const app = mod.App.shared();
    var keys = try (try app.keyPublisher()).forEach(Probe.appKey);
    defer keys.release();
    const region: views.FocusRegion = .{
        .rect = .{ .x = 0, .y = 0, .width = 100, .height = 50 },
        .id = 42,
        .focusable = true,
        .on_move_command = views.MoveCommandCallback.init(Probe, &probe, Probe.move),
    };
    app.focus_regions = .empty;
    try app.focus_regions.append(std.testing.allocator, region);
    defer {
        app.focus_regions.deinit(std.testing.allocator);
        app.focus_regions = .empty;
    }
    defer views.Focus.shared().clear();
    var pressed = false;
    const router: EventRouter = .{ .pressed = &pressed, .hits = &.{}, .scrolls = &.{} };
    var event = std.mem.zeroes(sdl_c.SDL_Event);
    event.type = sdl_c.SDL_EVENT_MOUSE_BUTTON_DOWN;
    event.button.button = sdl_c.SDL_BUTTON_LEFT;
    event.button.clicks = 1;
    event.button.x = 20;
    event.button.y = 20;
    router.handle(&event);
    try std.testing.expect(views.Focus.shared().isFocusedView(42, 0));

    event = std.mem.zeroes(sdl_c.SDL_Event);
    event.type = sdl_c.SDL_EVENT_KEY_DOWN;
    event.key.key = sdl_c.SDLK_DOWN;
    router.handle(&event);
    try std.testing.expectEqual(@as(u32, 1), Probe.moves);
    try std.testing.expectEqual(@as(u32, 0), Probe.app_keys);
    // With ⌘ (Ctrl elsewhere) held, the app's handler hears it first.
    event.key.mod = if (mod.os_tag == .macos) sdl_c.SDL_KMOD_LGUI else sdl_c.SDL_KMOD_LCTRL;
    router.handle(&event);
    try std.testing.expectEqual(@as(u32, 1), Probe.moves);
    try std.testing.expectEqual(@as(u32, 1), Probe.app_keys);
}
