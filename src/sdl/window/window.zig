//! One of the app's windows, as AppKit's `NSWindow`: a handle the app moves,
//! sizes, closes and titles, over the main window or one `App.openWindow`
//! opened.

const std = @import("std");
const log = std.log.scoped(.ziggui_window);
const mod = @import("module.zig");
const sdl = @import("../module.zig");
const views = @import("views");
const sdl_c = @import("sdl_c");

/// One of the app's windows, as AppKit's `NSWindow`: the main one
/// (`App.mainWindow`) or one `App.openWindow` opened, as `App.keyWindow` and
/// `App.windows` hand them out. A handle over its `WindowId`, copied freely;
/// one whose window has closed does nothing and answers nothing. UI thread.
pub const Window = struct {
    const Self = @This();

    /// Which window.
    id: views.WindowId,

    /// A handle on a window.
    ///
    /// - `id`: the window (`.main`, or one `openWindow` opened).
    /// - Returns: the handle.
    pub fn init(id: views.WindowId) Self {
        const self = Self{ .id = id };
        return self;
    }

    /// Shows the window and brings it to the front with the keyboard (a tray
    /// "Open" entry, another launch coming forward); a minimized window is
    /// restored first, as AppKit's deminiaturizes it, since raising alone
    /// leaves it in the Dock or taskbar.
    ///
    /// - `self`: the window.
    pub fn makeKeyAndOrderFront(self: *const Self) void {
        const sdl_window = self.sdlWindow() orelse return;
        if ((sdl_c.SDL_GetWindowFlags(sdl_window) & sdl_c.SDL_WINDOW_MINIMIZED) != 0) _ = sdl_c.SDL_RestoreWindow(sdl_window);
        _ = sdl_c.SDL_ShowWindow(sdl_window);
        _ = sdl_c.SDL_RaiseWindow(sdl_window);
    }

    /// Hides the window without closing it; the app keeps running (the main
    /// window to the tray).
    ///
    /// - `self`: the window.
    pub fn orderOut(self: *const Self) void {
        const sdl_window = self.sdlWindow() orelse return;
        _ = sdl_c.SDL_HideWindow(sdl_window);
    }

    /// Minimizes the window (a drawn title bar's minimize button).
    ///
    /// - `self`: the window.
    pub fn miniaturize(self: *const Self) void {
        const sdl_window = self.sdlWindow() orelse return;
        _ = sdl_c.SDL_MinimizeWindow(sdl_window);
    }

    /// Maximizes the window, or restores it when it is maximized (a drawn
    /// title bar's maximize button).
    ///
    /// - `self`: the window.
    pub fn zoom(self: *const Self) void {
        const sdl_window = self.sdlWindow() orelse return;
        if (self.isZoomed()) _ = sdl_c.SDL_RestoreWindow(sdl_window) else _ = sdl_c.SDL_MaximizeWindow(sdl_window);
    }

    /// Reports whether the window is maximized (a drawn title bar draws
    /// restore rather than maximize).
    ///
    /// - `self`: the window.
    /// - Returns: true when it is; false for a closed window.
    pub fn isZoomed(self: *const Self) bool {
        const sdl_window = self.sdlWindow() orelse return false;
        return (sdl_c.SDL_GetWindowFlags(sdl_window) & sdl_c.SDL_WINDOW_MAXIMIZED) != 0;
    }

    /// Puts the window in full screen, or takes it out (a video player's
    /// ⌃⌘F); on macOS the system's full-screen space, as the green button
    /// gives.
    ///
    /// - `self`: the window.
    pub fn toggleFullScreen(self: *const Self) void {
        self.setFullScreen(!self.isFullScreen());
    }

    /// Puts the window in full screen or takes it out, whichever state it is
    /// in now: a view filling the window asks for the state it wants, so a
    /// window the user moved some other way does not go wrong.
    ///
    /// - `self`: the window.
    /// - `full_screen`: true for full screen.
    pub fn setFullScreen(self: *const Self, full_screen: bool) void {
        const sdl_window = self.sdlWindow() orelse return;
        if (self.isFullScreen() == full_screen) return;
        _ = sdl_c.SDL_SetWindowFullscreen(sdl_window, full_screen);
    }

    /// Reports whether the window is in full screen.
    ///
    /// - `self`: the window.
    /// - Returns: true when it is; false for a closed window.
    pub fn isFullScreen(self: *const Self) bool {
        const sdl_window = self.sdlWindow() orelse return false;
        return (sdl_c.SDL_GetWindowFlags(sdl_window) & sdl_c.SDL_WINDOW_FULLSCREEN) != 0;
    }

    /// Asks to close the window, as its close button does: an opened
    /// window's `should_close` may keep it open; the main window hides to the
    /// tray with `AppConfig.hide_on_close` or while other windows are open,
    /// and otherwise asks the quit handler (`App.setQuitHandler`), which may
    /// refuse.
    ///
    /// - `self`: the window.
    pub fn performClose(self: *const Self) void {
        const app = sdl.App.shared();
        if (self.id == .main) {
            // While windows `openWindow` opened are open, closing the main one hides it: the app runs on.
            if (app.hide_on_close or app.openWindowCount() > 0) return self.orderOut();
            if (sdl.App.isRunning()) app.hooks.requestQuit(&app.running);
            return;
        }
        const opened = app.windowOf(self.id) orelse return;
        if (opened.closing) return;
        if (!opened.vtable.should_close(opened.binding, self.id)) return;
        self.close();
    }

    /// Closes the window without asking (the app's own Close, after its
    /// question): it hides at once, its `closed` handler is told and it is
    /// freed on the loop's next pass, and when it was the last window shown
    /// the app asks to quit (`App.setQuitHandler`), as its close button
    /// does. The main window only hides (its loop owns it; `performClose`
    /// asks to quit). A drag under way in it ends at once.
    ///
    /// - `self`: the window.
    pub fn close(self: *const Self) void {
        if (self.id == .main) return self.orderOut();
        const opened = sdl.App.shared().windowOf(self.id) orelse return;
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

    /// Changes the window's title.
    ///
    /// - `self`: the window.
    /// - `title`: the title (copied; cut at 1023 bytes for the main window).
    pub fn setTitle(self: *const Self, title: []const u8) void {
        if (self.id != .main) {
            const opened = sdl.App.shared().windowOf(self.id) orelse return;
            return opened.setTitle(title);
        }
        const sdl_window = sdl.App.shared().window orelse return;
        var buffer: [1024]u8 = undefined;
        const length = @min(title.len, buffer.len - 1);
        @memcpy(buffer[0..length], title[0..length]);
        buffer[length] = 0;
        _ = sdl_c.SDL_SetWindowTitle(sdl_window, @ptrCast(&buffer));
    }

    /// The window's frame to remember, in points: where it is and how big,
    /// or, while the main window is maximized, minimized or full screen,
    /// where it was before (the frame `AppConfig.x`/`y`/`width`/`height`
    /// take with `maximized`), so a quit from full screen never saves the
    /// screen.
    ///
    /// - `self`: the window.
    /// - Returns: the frame; null for a closed window.
    pub fn frame(self: *const Self) ?mod.WindowFrame {
        if (self.id != .main) {
            const place_now = self.place() orelse return null;
            return .{ .x = place_now.x, .y = place_now.y, .width = place_now.width, .height = place_now.height };
        }
        const app = sdl.App.shared();
        const sdl_window = app.window orelse return null;
        const flags = sdl_c.SDL_GetWindowFlags(sdl_window);
        if ((flags & (sdl_c.SDL_WINDOW_MAXIMIZED | sdl_c.SDL_WINDOW_MINIMIZED | sdl_c.SDL_WINDOW_FULLSCREEN)) != 0) {
            if (app.restored_frame) |restored| return restored;
        }
        return mod.WindowFrame.current(sdl_window);
    }

    /// Moves and resizes the window (a refit after the displays changed):
    /// moved first, then sized, so the system fits the new size to the
    /// display the window lands on rather than the one it leaves. Two
    /// requests, not one: a window manager may apply them a frame apart, and
    /// this does not wait for it (a Wayland compositor never applies the
    /// move). A maximized, minimized or full-screen window is left as it is.
    ///
    /// - `self`: the window.
    /// - `window_frame`: where it goes and how big, in points (desktop coordinates).
    pub fn setFrame(self: *const Self, window_frame: mod.WindowFrame) void {
        const sdl_window = self.sdlWindow() orelse return;
        const flags = sdl_c.SDL_GetWindowFlags(sdl_window);
        if ((flags & (sdl_c.SDL_WINDOW_MAXIMIZED | sdl_c.SDL_WINDOW_MINIMIZED | sdl_c.SDL_WINDOW_FULLSCREEN)) != 0) return;
        _ = sdl_c.SDL_SetWindowPosition(sdl_window, window_frame.x, window_frame.y);
        _ = sdl_c.SDL_SetWindowSize(sdl_window, @intCast(@min(window_frame.width, std.math.maxInt(c_int))), @intCast(@min(window_frame.height, std.math.maxInt(c_int))));
    }

    /// The window's place to save: its frame and whether it is maximized
    /// (`AppConfig.restoring` reopens the main window there,
    /// `WindowSpecification.place` an opened one).
    ///
    /// - `self`: the window.
    /// - Returns: the place; null for a closed window.
    pub fn place(self: *const Self) ?views.WindowPlace {
        if (self.id == .main) {
            const frame_now = self.frame() orelse return null;
            return .{ .x = frame_now.x, .y = frame_now.y, .width = frame_now.width, .height = frame_now.height, .maximized = self.isZoomed() };
        }
        const opened = sdl.App.shared().windowOf(self.id) orelse return null;
        return opened.place();
    }

    /// Reports whether the window is open and shown: the main window while
    /// the loop runs and it shows, an opened one until it is closed or
    /// ordered out.
    ///
    /// - `self`: the window.
    /// - Returns: true when it is.
    pub fn isVisible(self: *const Self) bool {
        if (self.id == .main) {
            const main = sdl.App.shared().window orelse return false;
            return (sdl_c.SDL_GetWindowFlags(main) & sdl_c.SDL_WINDOW_HIDDEN) == 0;
        }
        const opened = sdl.App.shared().windowOf(self.id) orelse return false;
        return opened.isVisible();
    }

    /// The SDL window behind the handle.
    ///
    /// - `self`: the window.
    /// - Returns: the SDL window, or null for an unknown or closed one.
    fn sdlWindow(self: *const Self) ?*sdl_c.SDL_Window {
        const app = sdl.App.shared();
        if (self.id == .main) return app.window;
        const opened = app.windowOf(self.id) orelse return null;
        if (opened.closing) return null;
        return opened.window;
    }
};

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    // Nothing here does I/O to trace.
    _ = log;
}

test "window: an unknown window answers nothing and does nothing" {
    const window = Window.init(views.WindowId.fromNumber(99));
    try std.testing.expect(!window.isVisible());
    try std.testing.expect(!window.isZoomed());
    try std.testing.expect(!window.isFullScreen());
    try std.testing.expectEqual(@as(?views.WindowPlace, null), window.place());
    try std.testing.expectEqual(@as(?mod.WindowFrame, null), window.frame());
    window.close();
    window.performClose();
    window.setTitle("nothing");
    window.setFrame(.{ .x = 0, .y = 0, .width = 100, .height = 100 });
}
