//! The system clipboard (NSPasteboard, Win32, X11/Wayland) and the OS URL
//! handler, through the installed `ClipboardBackend`. With no backend
//! (headless, in tests, unless a test installs `TestClipboard`) the clipboard
//! is empty and takes nothing, and no URL opens.

const std = @import("std");
const log = std.log.scoped(.ziggui_clipboard);
const mod = @import("module.zig");
const views = @import("../module.zig");

/// The system clipboard and the OS default handler for URLs. Stateless but
/// for the installed backend: every call goes straight to it.
pub const Clipboard = struct {
    const Self = @This();

    /// The backend every call goes to, installed by the SDL runtime as its
    /// loop starts; null headless and in tests, unless a test installs one.
    var installed_backend: ?*const mod.ClipboardBackend = null;

    /// Installs the backend every call goes to; the SDL runtime calls this as
    /// its loop starts and ends.
    ///
    /// - `backend`: the platform's clipboard; null for none.
    pub fn setBackend(backend: ?*const mod.ClipboardBackend) void {
        installed_backend = backend;
    }

    /// Puts UTF-8 text on the system clipboard; nothing without a backend.
    ///
    /// - `allocator`: for a NUL-terminated copy, freed before returning.
    /// - `value`: the text; it need not be NUL-terminated.
    pub fn setText(allocator: std.mem.Allocator, value: []const u8) void {
        const backend = installed_backend orelse {
            log.debug("no clipboard backend: the text was not copied", .{});
            return;
        };
        backend.set_text(allocator, value);
    }

    /// Reads UTF-8 text from the system clipboard.
    ///
    /// - `allocator`: owns the returned copy.
    /// - Returns: the text, which the caller frees, or null when the clipboard is empty (always, without a backend).
    pub fn text(allocator: std.mem.Allocator) ?[]u8 {
        const backend = installed_backend orelse return null;
        return backend.text(allocator);
    }

    /// Reads the clipboard's PNG image, if it holds one.
    ///
    /// - `allocator`: owns the returned copy.
    /// - Returns: the PNG bytes, which the caller frees, or null (always, without a backend).
    pub fn png(allocator: std.mem.Allocator) ?[]u8 {
        const backend = installed_backend orelse return null;
        return backend.png(allocator);
    }

    /// Opens a URL (or `file://…` path) in the OS default handler: a folder in
    /// Finder/Explorer/the file manager, or a web URL in the browser.
    ///
    /// - `url`: the URL.
    /// - Returns: false on failure, and without a backend.
    pub fn openUrl(url: [*:0]const u8) bool {
        log.debug("{s}:{d} :: {s}", .{ @src().file, @src().line, @src().fn_name });
        const backend = installed_backend orelse {
            log.warn("no clipboard backend: the URL was not opened", .{});
            return false;
        };
        return backend.open_url(url);
    }

    /// Copies a field's current selection to the clipboard (no-op if empty).
    ///
    /// - `field`: the focused field.
    pub fn copySelection(field: *views.TextFieldState) void {
        const selection = field.selectedText();
        if (selection.len == 0) return;
        Self.setText(field.allocator, selection);
    }

    /// Inserts clipboard text at a field's caret, replacing any selection.
    ///
    /// - `field`: the focused field.
    pub fn paste(field: *views.TextFieldState) void {
        const pasted = Self.text(field.allocator) orelse return;
        // The pasted copy may be a password: wiped before it is freed.
        defer {
            std.crypto.secureZero(u8, pasted);
            field.allocator.free(pasted);
        }
        field.paste(pasted) catch |err| log.debug("clipboard text not pasted [{t}]", .{err});
    }
};

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
}

test "clipboard: empty and closed without a backend" {
    const allocator = std.testing.allocator;
    Clipboard.setBackend(null);
    Clipboard.setText(allocator, "dropped");
    try std.testing.expectEqual(@as(?[]u8, null), Clipboard.text(allocator));
    try std.testing.expectEqual(@as(?[]u8, null), Clipboard.png(allocator));
    try std.testing.expect(!Clipboard.openUrl("https://example.com"));
}

test "clipboard: a field's selection is copied, and pasted back at the caret" {
    const allocator = std.testing.allocator;
    const fake = mod.TestClipboard.install();
    defer fake.uninstall();
    var field = views.TextFieldState.init(allocator);
    defer field.deinit();
    try field.setText("hello world");
    // Nothing selected: nothing copied.
    Clipboard.copySelection(&field);
    try std.testing.expectEqual(@as(usize, 0), fake.set_count);
    field.selectAll();
    Clipboard.copySelection(&field);
    try std.testing.expectEqualStrings("hello world", fake.contents());

    fake.setContents("bye");
    field.selectAll();
    Clipboard.paste(&field);
    try std.testing.expectEqualStrings("bye", field.text());
}
