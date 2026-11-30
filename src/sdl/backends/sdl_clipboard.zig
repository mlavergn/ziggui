//! SDL3's cross-platform clipboard (NSPasteboard / Win32 / X11/Wayland) and
//! the OS URL handler, as the `ClipboardBackend` the event loop installs for
//! `Clipboard` as it starts.

const std = @import("std");
const log = std.log.scoped(.ziggui_sdl_clipboard);
const views = @import("views");
const sdl_c = @import("sdl_c");

/// SDL's clipboard as a `ClipboardBackend`.
pub const SdlClipboard = struct {
    const Self = @This();

    /// The backend the event loop installs.
    pub const backend: views.ClipboardBackend = .{
        .set_text = Self.setText,
        .text = Self.text,
        .png = Self.png,
        .open_url = Self.openUrl,
    };

    /// Installs SDL's clipboard as the one `Clipboard` goes to.
    pub fn install() void {
        views.Clipboard.setBackend(&backend);
    }

    /// Uninstalls it; the loop calls this as it ends.
    pub fn uninstall() void {
        views.Clipboard.setBackend(null);
    }

    /// Puts UTF-8 text on the system clipboard.
    ///
    /// - `allocator`: for a NUL-terminated copy, freed before returning.
    /// - `value`: the text; it need not be NUL-terminated.
    fn setText(allocator: std.mem.Allocator, value: []const u8) void {
        const terminated = allocator.dupeSentinel(u8, value, 0) catch |err| {
            log.err("clipboard text not set: {t}", .{err});
            return;
        };
        defer allocator.free(terminated);
        _ = sdl_c.SDL_SetClipboardText(terminated.ptr);
    }

    /// Reads UTF-8 text from the system clipboard. (SDL returns an empty
    /// string rather than null on failure; that is normalized to null.)
    ///
    /// - `allocator`: owns the returned copy.
    /// - Returns: the text, which the caller frees, or null when the clipboard is empty.
    fn text(allocator: std.mem.Allocator) ?[]u8 {
        const pointer = sdl_c.SDL_GetClipboardText();
        defer sdl_c.SDL_free(pointer);
        if (pointer == null) return null;
        const span = std.mem.span(pointer);
        if (span.len == 0) return null;
        return allocator.dupe(u8, span) catch |err| {
            log.warn("clipboard text not read: {t}", .{err});
            return null;
        };
    }

    /// Reads the clipboard's PNG image, if it holds one.
    ///
    /// - `allocator`: owns the returned copy.
    /// - Returns: the PNG bytes, which the caller frees, or null.
    fn png(allocator: std.mem.Allocator) ?[]u8 {
        if (!sdl_c.SDL_HasClipboardData("image/png")) return null;
        var size: usize = 0;
        const pointer = sdl_c.SDL_GetClipboardData("image/png", &size) orelse return null;
        defer sdl_c.SDL_free(pointer);
        if (size == 0) return null;
        const source: [*]const u8 = @ptrCast(pointer);
        return allocator.dupe(u8, source[0..size]) catch |err| {
            log.warn("clipboard image not read: {t}", .{err});
            return null;
        };
    }

    /// Opens a URL (or `file://…` path) in the OS default handler, through
    /// SDL3 (`NSWorkspace` / `ShellExecute` / `xdg-open`).
    ///
    /// - `url`: the URL.
    /// - Returns: false on failure.
    fn openUrl(url: [*:0]const u8) bool {
        return sdl_c.SDL_OpenURL(url);
    }
};

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
}

test "SDL's clipboard installs and uninstalls as Clipboard's backend" {
    SdlClipboard.install();
    defer SdlClipboard.uninstall();
    // Nothing is read or written: SDL's video subsystem is not up in the test.
    try std.testing.expect(SdlClipboard.backend.open_url == &SdlClipboard.openUrl);
}
