//! A fake `ClipboardBackend` for tests, the views' and an app's: text held in
//! memory (what `setText` put, what `text` returns), a PNG the test lends it,
//! and the URLs asked to open, recorded rather than opened. Its state is one
//! shared value, since a backend's pointers carry no context.

const std = @import("std");
const log = std.log.scoped(.ziggui_test_clipboard);
const mod = @import("module.zig");

/// The fake clipboard: install it, drive it, uninstall it.
pub const TestClipboard = struct {
    const Self = @This();

    /// The one fake.
    var instance: Self = .{};

    /// The fake's backend.
    const backend: mod.ClipboardBackend = .{
        .set_text = Self.setTextOf,
        .text = Self.textOf,
        .png = Self.pngOf,
        .open_url = Self.openUrlOf,
    };

    /// How many times text was put on the clipboard.
    set_count: usize = 0,
    /// The clipboard's text, cut to the buffer.
    text_buffer: [4096]u8 = undefined,
    /// How much of `text_buffer` holds it; 0 is an empty clipboard.
    text_length: usize = 0,
    /// The PNG `png` returns, borrowed from the test; null for none.
    png_bytes: ?[]const u8 = null,
    /// Refuses to open a URL, as a system with no handler for it.
    refuse_open_url: bool = false,
    /// How many URLs were asked to open.
    opened_count: usize = 0,
    /// The last URL asked to open, cut to the buffer.
    url_buffer: [1024]u8 = undefined,
    /// How much of `url_buffer` holds it.
    url_length: usize = 0,

    /// Installs the fake, empty, as the backend `Clipboard` goes to.
    ///
    /// - Returns: the fake, to drive.
    pub fn install() *Self {
        instance = .{};
        mod.Clipboard.setBackend(&backend);
        return &instance;
    }

    /// Uninstalls the fake.
    ///
    /// - `self`: the fake.
    pub fn uninstall(self: *Self) void {
        _ = self;
        mod.Clipboard.setBackend(null);
    }

    /// The clipboard's text, as the last `setText` (or `setContents`) left it.
    ///
    /// - `self`: the fake.
    /// - Returns: the text, as far as the buffer holds; empty for none.
    pub fn contents(self: *const Self) []const u8 {
        return self.text_buffer[0..self.text_length];
    }

    /// Puts text on the clipboard, as another app would, for `text` to return.
    ///
    /// - `self`: the fake.
    /// - `value`: the text, cut to the buffer; empty empties the clipboard.
    pub fn setContents(self: *Self, value: []const u8) void {
        self.text_length = @min(value.len, self.text_buffer.len);
        @memcpy(self.text_buffer[0..self.text_length], value[0..self.text_length]);
    }

    /// The last URL asked to open.
    ///
    /// - `self`: the fake.
    /// - Returns: the URL, as far as the buffer holds; empty for none.
    pub fn openedUrl(self: *const Self) []const u8 {
        return self.url_buffer[0..self.url_length];
    }

    /// Takes text, as `Clipboard.setText` hands it.
    ///
    /// - `allocator`: unused; the fake copies into its buffer.
    /// - `value`: the text.
    fn setTextOf(allocator: std.mem.Allocator, value: []const u8) void {
        _ = allocator;
        instance.set_count += 1;
        instance.setContents(value);
    }

    /// Returns a copy of the text.
    ///
    /// - `allocator`: owns the copy.
    /// - Returns: the copy, or null when empty (or the copy fails, logged).
    fn textOf(allocator: std.mem.Allocator) ?[]u8 {
        if (instance.text_length == 0) return null;
        return allocator.dupe(u8, instance.contents()) catch |err| {
            log.warn("the fake clipboard's text was not copied [{t}]", .{err});
            return null;
        };
    }

    /// Returns a copy of the PNG the test lent.
    ///
    /// - `allocator`: owns the copy.
    /// - Returns: the copy, or null when none (or the copy fails, logged).
    fn pngOf(allocator: std.mem.Allocator) ?[]u8 {
        const bytes = instance.png_bytes orelse return null;
        return allocator.dupe(u8, bytes) catch |err| {
            log.warn("the fake clipboard's image was not copied [{t}]", .{err});
            return null;
        };
    }

    /// Records a URL rather than opening it.
    ///
    /// - `url`: the URL.
    /// - Returns: true, or false when refusing.
    fn openUrlOf(url: [*:0]const u8) bool {
        if (instance.refuse_open_url) return false;
        const span = std.mem.span(url);
        instance.opened_count += 1;
        instance.url_length = @min(span.len, instance.url_buffer.len);
        @memcpy(instance.url_buffer[0..instance.url_length], span[0..instance.url_length]);
        return true;
    }
};

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
}

test "the fake clipboard keeps what was set, lends its image and records URLs" {
    const allocator = std.testing.allocator;
    const fake = TestClipboard.install();
    defer fake.uninstall();
    try std.testing.expectEqual(@as(?[]u8, null), mod.Clipboard.text(allocator));

    mod.Clipboard.setText(allocator, "copied");
    try std.testing.expectEqual(@as(usize, 1), fake.set_count);
    try std.testing.expectEqualStrings("copied", fake.contents());
    const read = mod.Clipboard.text(allocator).?;
    defer allocator.free(read);
    try std.testing.expectEqualStrings("copied", read);

    try std.testing.expectEqual(@as(?[]u8, null), mod.Clipboard.png(allocator));
    const image = [_]u8{ 0x89, 'P', 'N', 'G' };
    fake.png_bytes = &image;
    const png = mod.Clipboard.png(allocator).?;
    defer allocator.free(png);
    try std.testing.expectEqualSlices(u8, &image, png);

    try std.testing.expect(mod.Clipboard.openUrl("https://example.com/"));
    try std.testing.expectEqual(@as(usize, 1), fake.opened_count);
    try std.testing.expectEqualStrings("https://example.com/", fake.openedUrl());
    fake.refuse_open_url = true;
    try std.testing.expect(!mod.Clipboard.openUrl("file:///tmp/"));
    try std.testing.expectEqual(@as(usize, 1), fake.opened_count);
}
