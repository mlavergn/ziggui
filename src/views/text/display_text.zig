//! Text made safe to draw: every byte that is not part of valid UTF-8 becomes
//! U+FFFD, so a file name, a key or a log line from outside never reaches the
//! text painter as bad UTF-8.

const std = @import("std");
const log = std.log.scoped(.ziggui_display_text);
const mod = @import("module.zig");
const renderer = @import("renderer");

/// Cleans text for drawing, as an app's views do with every string from outside.
///
/// Valid text is returned as it is, with no copy; control characters are left
/// alone (the painter draws them as it can). Only invalid bytes are replaced,
/// one replacement character each.
pub const DisplayText = struct {
    const Self = @This();

    /// What an invalid byte becomes.
    pub const replacement = "\u{FFFD}";

    /// The text, or a copy with each invalid byte replaced.
    ///
    /// Like every allocation a view constructor makes, a copy that cannot be
    /// made panics (`oom`): a view cannot fail.
    ///
    /// - `allocator`: owns a copy when one is made; typically the build arena.
    /// - `text`: the text.
    /// - Returns: `text` itself when it is valid UTF-8, else the cleaned copy.
    pub fn clean(allocator: std.mem.Allocator, text: []const u8) []const u8 {
        return Self.cleanAlloc(allocator, text) catch @panic("oom");
    }

    /// The text, or a copy with each invalid byte replaced, for code that can
    /// fail rather than panic (a menu built outside a view).
    ///
    /// - `allocator`: owns a copy when one is made; the caller frees it only
    ///   when the result is not `text` itself.
    /// - `text`: the text.
    /// - Returns: `text` itself when it is valid UTF-8, else the cleaned copy;
    ///   propagates allocation failure.
    pub fn cleanAlloc(allocator: std.mem.Allocator, text: []const u8) std.mem.Allocator.Error![]const u8 {
        if (std.unicode.utf8ValidateSlice(text)) return text;
        return Self.copy(allocator, text);
    }

    /// A name (a file's, a folder's) made safe to show as text: invalid
    /// bytes replaced as `clean` does, and every character that would hide
    /// or disguise it shown as an escape: control characters (`\x0A`,
    /// `\x7F`, C1's `\u{0085}`) and the invisible ones that reorder or hide
    /// text (direction marks, embeddings and isolates such as the
    /// right-to-left override `\u{202E}`, zero-width spaces and joiners, the
    /// byte-order mark). A name that is already plain comes back as it is.
    ///
    /// Like every allocation a view constructor makes, a copy that cannot be
    /// made panics (`oom`): a view cannot fail.
    ///
    /// - `allocator`: owns a copy when one is made; typically the build arena.
    /// - `text`: the name.
    /// - Returns: `text` itself when it needs nothing, else the escaped copy.
    pub fn cleanName(allocator: std.mem.Allocator, text: []const u8) []const u8 {
        return Self.cleanNameAlloc(allocator, text) catch @panic("oom");
    }

    /// `cleanName` for code that can fail rather than panic.
    ///
    /// - `allocator`: owns a copy when one is made; the caller frees it only
    ///   when the result is not `text` itself.
    /// - `text`: the name.
    /// - Returns: `text` itself when it needs nothing, else the escaped copy;
    ///   propagates allocation failure.
    pub fn cleanNameAlloc(allocator: std.mem.Allocator, text: []const u8) std.mem.Allocator.Error![]const u8 {
        const valid = try Self.cleanAlloc(allocator, text);
        if (!Self.hidesAny(valid)) return valid;
        defer if (valid.ptr != text.ptr) allocator.free(valid);
        var out: std.Io.Writer.Allocating = .init(allocator);
        errdefer out.deinit();
        const lines = mod.TextLines.init(valid);
        var start: usize = 0;
        while (start < valid.len) {
            const end = lines.nextCodepointEnd(start);
            const character = valid[start..end];
            start = end;
            const codepoint = Self.decode(character);
            const written = if (!Self.hides(codepoint))
                out.writer.writeAll(character)
            else if (codepoint < 0x80)
                out.writer.print("\\x{X:0>2}", .{codepoint})
            else
                out.writer.print("\\u{{{X:0>4}}}", .{codepoint});
            // An allocating writer fails only when it cannot grow.
            written catch return error.OutOfMemory;
        }
        return out.toOwnedSlice();
    }

    /// The character one UTF-8 sequence of valid text encodes.
    ///
    /// - `character`: one sequence, as `TextLines.nextCodepointEnd` steps
    ///   over it in text `cleanAlloc` made valid.
    /// - Returns: its codepoint.
    fn decode(character: []const u8) u21 {
        // `cleanAlloc` replaced every byte that does not decode, so this never fails.
        return renderer.TextShaper.decodeSequence(character) catch @panic("a cleaned sequence does not decode");
    }

    /// Whether a character would hide or disguise a name shown as text.
    ///
    /// - `codepoint`: the character.
    /// - Returns: true for a control character or an invisible format one.
    fn hides(codepoint: u21) bool {
        return switch (codepoint) {
            0x00...0x1F, 0x7F...0x9F => true,
            0x061C, 0x180E, 0x200B...0x200F, 0x202A...0x202E, 0x2060...0x2064, 0x2066...0x2069, 0xFEFF => true,
            else => false,
        };
    }

    /// Whether any character of valid UTF-8 text would hide or disguise it.
    ///
    /// - `text`: valid UTF-8.
    /// - Returns: true when one would.
    fn hidesAny(text: []const u8) bool {
        const lines = mod.TextLines.init(text);
        var start: usize = 0;
        while (start < text.len) {
            const end = lines.nextCodepointEnd(start);
            if (Self.hides(Self.decode(text[start..end]))) return true;
            start = end;
        }
        return false;
    }

    /// How much of `text` fits in `capacity` bytes, cut on a character,
    /// never inside one (a fixed buffer's failure, a message cut to a line).
    ///
    /// - `text`: UTF-8 text.
    /// - `capacity`: the room, in bytes.
    /// - Returns: the length to keep: all of `text` when it fits.
    pub fn fitLength(text: []const u8, capacity: usize) usize {
        if (text.len <= capacity) return text.len;
        var length = capacity;
        while (length > 0 and (text[length] & 0xC0) == 0x80) length -= 1;
        return length;
    }

    /// Cleans text into a fixed buffer, as `clean` does, cut on a character
    /// when it does not fit: what a fixed field handed to the system (a
    /// notification's title) can hold, always valid UTF-8.
    ///
    /// - `buffer`: where the cleaned text goes.
    /// - `text`: the text.
    /// - Returns: the cleaned text, a prefix of `buffer`.
    pub fn cleanInto(buffer: []u8, text: []const u8) []u8 {
        var used: usize = 0;
        var index: usize = 0;
        while (index < text.len) {
            const valid = Self.sequenceAt(text, index);
            const character = valid orelse replacement;
            if (used + character.len > buffer.len) break;
            @memcpy(buffer[used..][0..character.len], character);
            used += character.len;
            index += if (valid) |sequence| sequence.len else 1;
        }
        return buffer[0..used];
    }

    /// The valid UTF-8 sequence starting at `index`, if one does.
    ///
    /// - `text`: the text.
    /// - `index`: where the sequence starts; below `text.len`.
    /// - Returns: the sequence, or null for a byte that starts none.
    fn sequenceAt(text: []const u8, index: usize) ?[]const u8 {
        const length = std.unicode.utf8ByteSequenceLength(text[index]) catch return null;
        if (index + length > text.len) return null;
        const sequence = text[index..][0..length];
        return if (std.unicode.utf8ValidateSlice(sequence)) sequence else null;
    }

    /// Copies `text`, each byte that does not start a valid sequence replaced.
    ///
    /// - `allocator`: owns the copy.
    /// - `text`: the text.
    /// - Returns: the copy; propagates allocation failure.
    fn copy(allocator: std.mem.Allocator, text: []const u8) std.mem.Allocator.Error![]const u8 {
        var out: std.ArrayList(u8) = .empty;
        errdefer out.deinit(allocator);
        var index: usize = 0;
        while (index < text.len) {
            if (Self.sequenceAt(text, index)) |sequence| {
                try out.appendSlice(allocator, sequence);
                index += sequence.len;
            } else {
                try out.appendSlice(allocator, replacement);
                index += 1;
            }
        }
        return out.toOwnedSlice(allocator);
    }
};

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    std.testing.refAllDecls(DisplayText);
    // Nothing here does I/O to trace.
    _ = log;
}

test "display text's copy is exactly as long as it says, for an allocator that frees" {
    const cleaned = try DisplayText.copy(std.testing.allocator, "a\xffb");
    defer std.testing.allocator.free(cleaned);
    try std.testing.expectEqualStrings("a\u{FFFD}b", cleaned);
}

test "display text keeps valid text and replaces each bad byte" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const allocator = arena.allocator();
    const fine = "src/é.zig";
    try std.testing.expectEqual(fine.ptr, DisplayText.clean(allocator, fine).ptr);
    try std.testing.expectEqualStrings("a\u{FFFD}b\u{FFFD}", DisplayText.clean(allocator, "a\xffb\xc3"));
    try std.testing.expectEqualStrings("\x1b[0m", DisplayText.clean(allocator, "\x1b[0m"));
}

test "display text fits a fixed buffer on a character" {
    // "é" is two bytes: room for one byte more than "ab" keeps "ab", not half of it.
    try std.testing.expectEqual(@as(usize, 2), DisplayText.fitLength("abé", 3));
    try std.testing.expectEqual(@as(usize, 4), DisplayText.fitLength("abé", 4));
    try std.testing.expectEqual(@as(usize, 4), DisplayText.fitLength("abé", 10));
    try std.testing.expectEqual(@as(usize, 0), DisplayText.fitLength("é", 1));
}

test "display text cleans into a fixed buffer, cut on a character" {
    var buffer: [6]u8 = undefined;
    try std.testing.expectEqualStrings("ab", DisplayText.cleanInto(&buffer, "ab"));
    // A bad byte becomes U+FFFD (three bytes); the next one no longer fits.
    try std.testing.expectEqualStrings("a\u{FFFD}b", DisplayText.cleanInto(&buffer, "a\xffb\xff"));
    // "é" is two bytes: six bytes of room keep "abcé" (five) and not half of the next one.
    try std.testing.expectEqualStrings("abcé", DisplayText.cleanInto(&buffer, "abcéé"));
    // A sequence cut short at the end is one bad byte per byte.
    try std.testing.expectEqualStrings("\u{FFFD}\u{FFFD}", DisplayText.cleanInto(&buffer, "\xe2\x82"));
    try std.testing.expect(std.unicode.utf8ValidateSlice(DisplayText.cleanInto(&buffer, "\xf0\x9f\x98\x80\xf0\x9f")));
}

test "a name shows its hidden characters as escapes, and a plain one comes back as it is" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const allocator = arena.allocator();
    const plain = "main é.zig";
    try std.testing.expectEqual(plain.ptr, DisplayText.cleanName(allocator, plain).ptr);
    try std.testing.expectEqualStrings("a\\x0Ab", DisplayText.cleanName(allocator, "a\nb"));
    // The right-to-left override that makes "evil\u{202E}gpj.exe" read "evilexe.jpg".
    try std.testing.expectEqualStrings("evil\\u{202E}gpj.exe", DisplayText.cleanName(allocator, "evil\u{202E}gpj.exe"));
    try std.testing.expectEqualStrings("a\\u{200B}b\\x7F", DisplayText.cleanName(allocator, "a\u{200B}b\x7f"));
    try std.testing.expectEqualStrings("a\u{FFFD}\\x1B", DisplayText.cleanName(allocator, "a\xff\x1b"));
    const copied = try DisplayText.cleanNameAlloc(std.testing.allocator, "\x01");
    defer std.testing.allocator.free(copied);
    try std.testing.expectEqualStrings("\\x01", copied);
}
