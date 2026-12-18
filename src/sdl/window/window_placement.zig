//! Where a window opens and what it shows the system: its remembered place
//! (while a display shows it), the macOS unified title bar, and the app's
//! icon, the same for the main window and every window `App.openWindow`
//! opens.

const std = @import("std");
const log = std.log.scoped(.ziggui_window_placement);
const mod = @import("module.zig");
const sdl = @import("../module.zig");
const sdl_c = @import("sdl_c");

/// The steps every window takes as it opens, in their order.
pub const WindowPlacement = struct {
    const Self = @This();

    /// The most displays looked at for a remembered place.
    const max_displays: usize = 16;

    /// Gives a window the unified title bar and puts it at its remembered
    /// place, while some display still shows that place.
    ///
    /// The title bar comes first: a titled window placed within its title
    /// bar's height of the menu bar is pushed down by it, a unified one is
    /// not. After moving, the size is set again on its own: the system cuts
    /// a window made larger than the display it opened on (the primary one)
    /// to that display.
    ///
    /// - `window`: the window, just made.
    /// - `unified_titlebar`: whether it takes the macOS unified title bar.
    /// - `remembered`: where it was and how big, in points; null for none.
    pub fn place(window: *sdl_c.SDL_Window, unified_titlebar: bool, remembered: ?mod.WindowFrame) void {
        if (unified_titlebar and sdl.os_tag == .macos) sdl.macos.Cocoa.unifyTitlebar(window);
        const frame = remembered orelse return;
        if (!Self.onSomeDisplay(frame)) return;
        _ = sdl_c.SDL_SetWindowPosition(window, frame.x, frame.y);
        _ = sdl_c.SDL_SetWindowSize(window, @intCast(@min(frame.width, std.math.maxInt(c_int))), @intCast(@min(frame.height, std.math.maxInt(c_int))));
    }

    /// Whether enough of `frame` falls inside some display's usable area to grab.
    ///
    /// - `frame`: the window's frame, in points.
    /// - Returns: true when a display shows it.
    pub fn onSomeDisplay(frame: mod.WindowFrame) bool {
        var buffer: [max_displays]mod.WindowFrame = undefined;
        for (sdl.App.shared().displayUsableBounds(&buffer)) |usable| {
            if (frame.overlaps(usable, 100)) return true;
        }
        return false;
    }

    /// Gives a window the app's icon (`AppConfig.icon`, else `icon_png`
    /// unless the executable carries an icon resource, which Windows shows
    /// itself). SDL copies the picture, so it is let go at once.
    ///
    /// - `window`: the window.
    /// - `config`: the app's configuration.
    pub fn setIcon(window: *sdl_c.SDL_Window, config: sdl.AppConfig) void {
        if (config.icon) |icon| {
            if (icon.surface()) |surface| {
                _ = sdl_c.SDL_SetWindowIcon(window, surface);
                sdl_c.SDL_DestroySurface(surface);
            }
            return;
        }
        const bytes = config.icon_png orelse return;
        if (sdl.windows.Win32.hasIconResource()) return;
        const io = sdl_c.SDL_IOFromConstMem(bytes.ptr, bytes.len);
        if (sdl_c.SDL_LoadPNG_IO(io, true)) |surface| {
            _ = sdl_c.SDL_SetWindowIcon(window, surface);
            sdl_c.SDL_DestroySurface(surface);
        } else log.info("icon_png not loaded ({s})", .{sdl_c.SDL_GetError()});
    }
};

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
}
