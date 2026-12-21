//! A plain status icon whose click runs a callback, so the app can open its
//! own popover window: an NSStatusItem on macOS, a notification-area icon on
//! Windows and a StatusNotifierItem on Linux.

const std = @import("std");
const log = std.log.scoped(.ziggui_status_item);
const mod = @import("module.zig");
const sdl = @import("../module.zig");
const views = @import("views");
const sdl_c = @import("sdl_c");

/// The status icon (no menu attached). One per process (`shared`).
pub const StatusItem = struct {
    const Self = @This();

    /// Linux: the click callback, run on the UI thread by `linuxClicked`.
    linux_callback: ?views.Callback = null,

    /// The process's status item.
    var shared_item: Self = .{};

    /// The process's status item.
    ///
    /// - Returns: the shared status item.
    pub fn shared() *Self {
        return &shared_item;
    }

    /// Creates the status icon; its click (either button) runs `on_click`.
    /// `rgba` is the HiDPI (2x) bitmap; on macOS the icon shows at half its
    /// pixel size in points (36 px → 18 pt, the usual menu-bar glyph).
    ///
    /// - `self`: the status item.
    /// - `rgba`: the icon, row-major RGBA8.
    /// - `width`: the icon's width, in pixels.
    /// - `height`: the icon's height, in pixels.
    /// - `tooltip`: the hover text.
    /// - `on_click`: runs on a click.
    /// - Returns: false on other platforms and when the OS has no tray to
    ///   reach; callers fall back to `MenuBarExtra`.
    pub fn create(self: *Self, rgba: []const u8, width: c_int, height: c_int, tooltip: [:0]const u8, on_click: views.Callback) bool {
        sdl.App.shared().beforeSdlInit();
        _ = sdl_c.SDL_Init(sdl_c.SDL_INIT_VIDEO);
        switch (sdl.os_tag) {
            .macos => return sdl.macos.Cocoa.shared().createStatusItem(rgba, width, height, tooltip, on_click),
            .windows => return sdl.windows.Win32.shared().createStatusItem(rgba, width, height, tooltip, on_click),
            .linux => {
                if (!sdl.linux.StatusNotifier.shared().create(std.heap.c_allocator, rgba, width, height, tooltip)) return false;
                self.linux_callback = on_click;
                return true;
            },
            else => return false,
        }
    }

    /// Removes the status icon (macOS and Windows).
    ///
    /// - `self`: the status item.
    pub fn destroy(self: *const Self) void {
        _ = self;
        switch (sdl.os_tag) {
            .macos => sdl.macos.Cocoa.shared().destroyStatusItem(),
            .windows => sdl.windows.Win32.shared().destroyStatusItem(),
            else => {},
        }
    }

    /// Linux: runs the click callback for a click the status notifier handed
    /// over (a zigtask callback, on the UI thread at the next pass),
    /// anchoring the popover window where it happened.
    ///
    /// - `context`: unused.
    pub fn linuxClicked(context: ?*anyopaque) void {
        _ = context;
        if (sdl.os_tag != .linux) return;
        const self = Self.shared();
        const at = sdl.linux.StatusNotifier.shared().takeClick() orelse return;
        const callback = self.linux_callback orelse return;
        const popover_window = mod.PopoverWindow.shared();
        if (!popover_window.statusClickCounts()) return;
        popover_window.click_at = at;
        defer popover_window.click_at = null;
        callback.call();
    }
};

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    std.testing.refAllDecls(StatusItem);
    // Nothing here does I/O to trace.
    _ = log;
}
