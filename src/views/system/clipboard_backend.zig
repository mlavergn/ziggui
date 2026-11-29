//! The platform's clipboard and URL handler, as function pointers: the SDL
//! runtime installs its own as its loop starts (as it does a
//! `FileDialogBackend`), so `Clipboard` stays free of platform code and an
//! app's headless tests can name it, and tests install `TestClipboard`.

const std = @import("std");
const log = std.log.scoped(.ziggui_clipboard_backend);

/// One platform's clipboard. Every pointer runs on the UI thread.
pub const ClipboardBackend = struct {
    const Self = @This();

    /// Puts UTF-8 text on the clipboard.
    ///
    /// - `allocator`: for any copy the platform needs, freed before returning.
    /// - `text`: the text; it need not be NUL-terminated.
    set_text: *const fn (allocator: std.mem.Allocator, text: []const u8) void,
    /// Reads UTF-8 text from the clipboard.
    ///
    /// - `allocator`: owns the returned copy.
    /// - Returns: the text, which the caller frees, or null when there is none.
    text: *const fn (allocator: std.mem.Allocator) ?[]u8,
    /// Reads the clipboard's PNG image.
    ///
    /// - `allocator`: owns the returned copy.
    /// - Returns: the PNG bytes, which the caller frees, or null when there is none.
    png: *const fn (allocator: std.mem.Allocator) ?[]u8,
    /// Opens a URL (or a `file://` path) in the OS default handler.
    ///
    /// - `url`: the URL.
    /// - Returns: false on failure.
    open_url: *const fn (url: [*:0]const u8) bool,
};

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    // Nothing here does I/O to trace.
    _ = log;
}
