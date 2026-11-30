//! The text selected in a `TerminalView`: from one cell to another across
//! its history and screen, and the text it covers.

const std = @import("std");
const log = std.log.scoped(.ziggui_terminal_selection);
const zigtty = @import("zigtty");

/// A cell of a screen's history or rows, by a line number that stays with
/// its line as output scrolls (`zigtty.VtScreen.history_dropped` + its index).
pub const TerminalPosition = struct {
    const Self = @This();

    /// The line's number.
    line: u64 = 0,
    /// The column.
    column: u16 = 0,

    /// Reports whether one position comes before another, in reading order.
    ///
    /// - `self`: one position.
    /// - `other`: the other.
    /// - Returns: true when `self` is earlier.
    pub fn before(self: *const Self, other: Self) bool {
        return self.line < other.line or (self.line == other.line and self.column < other.column);
    }
};

/// The selection: from where the press was (`anchor`) to where the pointer
/// is (`head`), both cells included, in either order. Empty until a drag
/// leaves the cell it began in, or a double or triple click picks a word or
/// a line.
pub const TerminalSelection = struct {
    const Self = @This();

    /// Where it began, or null when nothing is selected.
    anchor: ?TerminalPosition = null,
    /// Where it ends now.
    head: TerminalPosition = .{},

    /// Reports whether nothing is selected.
    ///
    /// - `self`: the selection.
    /// - Returns: true when empty.
    pub fn isEmpty(self: *const Self) bool {
        return self.anchor == null;
    }

    /// Selects nothing.
    ///
    /// - `self`: the selection.
    pub fn clear(self: *Self) void {
        self.anchor = null;
    }

    /// Selects from one cell to another.
    ///
    /// - `self`: the selection.
    /// - `anchor`: where it begins.
    /// - `head`: where it ends.
    pub fn select(self: *Self, anchor: TerminalPosition, head: TerminalPosition) void {
        self.anchor = anchor;
        self.head = head;
    }

    /// The selection's first and last cells, in reading order.
    ///
    /// - `self`: the selection.
    /// - Returns: the two, or null when empty.
    pub fn ordered(self: *const Self) ?[2]TerminalPosition {
        const anchor = self.anchor orelse return null;
        return if (self.head.before(anchor)) .{ self.head, anchor } else .{ anchor, self.head };
    }

    /// Reports whether a cell is selected.
    ///
    /// - `self`: the selection.
    /// - `line`: the cell's line number.
    /// - `column`: its column.
    /// - Returns: true when it is.
    pub fn contains(self: *const Self, line: u64, column: u16) bool {
        const span = self.ordered() orelse return false;
        const cell: TerminalPosition = .{ .line = line, .column = column };
        return !cell.before(span[0]) and !span[1].before(cell);
    }

    /// Selects the word around a cell: the run of characters that are not
    /// blanks or separators, or the cell alone between them.
    ///
    /// - `self`: the selection.
    /// - `screen`: the screen.
    /// - `at`: the cell.
    pub fn selectWord(self: *Self, screen: *const zigtty.VtScreen, at: TerminalPosition) void {
        const index = Self.indexOf(screen, at.line) orelse return self.clear();
        const line = screen.line(index);
        const word = Self.isWordCharacter(line.character(at.column));
        var start = at.column;
        var end = at.column;
        if (word) {
            while (start > 0 and Self.isWordCharacter(line.character(start - 1))) start -= 1;
            while (end + 1 < screen.columns and Self.isWordCharacter(line.character(end + 1))) end += 1;
        }
        self.select(.{ .line = at.line, .column = start }, .{ .line = at.line, .column = end });
    }

    /// Selects a whole line.
    ///
    /// - `self`: the selection.
    /// - `screen`: the screen, for its width.
    /// - `line`: the line's number.
    pub fn selectLine(self: *Self, screen: *const zigtty.VtScreen, line: u64) void {
        self.select(.{ .line = line, .column = 0 }, .{ .line = line, .column = screen.columns - 1 });
    }

    /// The selected text: each line's selected cells, their trailing blanks
    /// dropped, lines joined with `\n`; a double-width character once.
    ///
    /// - `self`: the selection.
    /// - `allocator`: owns the text.
    /// - `screen`: the screen it selects in.
    /// - Returns: the text, caller-owned (empty for an empty selection); propagates allocation failure.
    pub fn text(self: *const Self, allocator: std.mem.Allocator, screen: *const zigtty.VtScreen) std.mem.Allocator.Error![]u8 {
        var out: std.ArrayList(u8) = .empty;
        errdefer out.deinit(allocator);
        const span = self.ordered() orelse return out.toOwnedSlice(allocator);
        var number = @max(span[0].line, screen.history_dropped);
        while (number <= span[1].line) : (number += 1) {
            const index = Self.indexOf(screen, number) orelse break;
            const line = screen.line(index);
            const first: u16 = if (number == span[0].line) span[0].column else 0;
            const last: u16 = if (number == span[1].line) span[1].column else screen.columns - 1;
            const line_start = out.items.len;
            var column = first;
            while (column <= last) : (column += 1) {
                const character = line.character(column);
                if (character == zigtty.VtScreen.wide_continuation) continue;
                var encoded: [4]u8 = undefined;
                const length = std.unicode.utf8Encode(character, &encoded) catch {
                    try out.append(allocator, '?');
                    continue;
                };
                try out.appendSlice(allocator, encoded[0..length]);
            }
            // The blank padding after a line's text is not part of it.
            while (out.items.len > line_start and out.items[out.items.len - 1] == ' ') out.items.len -= 1;
            if (number != span[1].line) try out.append(allocator, '\n');
        }
        return out.toOwnedSlice(allocator);
    }

    /// The `VtScreen.line` index of a line number.
    ///
    /// - `screen`: the screen.
    /// - `number`: the line's number.
    /// - Returns: the index, or null for a line no longer kept (or not yet written).
    pub fn indexOf(screen: *const zigtty.VtScreen, number: u64) ?usize {
        if (number < screen.history_dropped) return null;
        const index = number - screen.history_dropped;
        if (index >= screen.lineCount()) return null;
        return @intCast(index);
    }

    /// Whether a character belongs to a word a double click selects.
    ///
    /// - `character`: the character.
    /// - Returns: true for anything but blanks and the separators of shell text.
    fn isWordCharacter(character: u21) bool {
        return switch (character) {
            ' ', '\t', zigtty.VtScreen.wide_continuation, '"', '\'', '`', '(', ')', '[', ']', '{', '}', '<', '>', '|', ';', ',' => false,
            else => true,
        };
    }
};

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    // Nothing here does I/O to trace.
    _ = log;
}

test "a selection runs in reading order and copies each line's text" {
    const allocator = std.testing.allocator;
    var screen = try zigtty.VtScreen.initWithOptions(allocator, 10, 3, .{ .mode = .terminal, .scrollback_limit = 10 });
    defer screen.deinit();
    try screen.write("hello\r\nworld wide\r\n中x");

    var selection: TerminalSelection = .{};
    try std.testing.expect(selection.isEmpty());
    // Backwards: from the second line's "wide" to the first line's "llo".
    selection.select(.{ .line = 1, .column = 9 }, .{ .line = 0, .column = 2 });
    try std.testing.expect(selection.contains(0, 4) and selection.contains(1, 0) and !selection.contains(0, 1));
    const copied = try selection.text(allocator, &screen);
    defer allocator.free(copied);
    try std.testing.expectEqualStrings("llo\nworld wide", copied);

    // A double-width character is copied once.
    selection.selectLine(&screen, 2);
    const wide = try selection.text(allocator, &screen);
    defer allocator.free(wide);
    try std.testing.expectEqualStrings("中x", wide);
}

test "a double click picks the word, a separator alone" {
    const allocator = std.testing.allocator;
    var screen = try zigtty.VtScreen.init(allocator, 30, 2);
    defer screen.deinit();
    try screen.write("ls /usr/local (bin)");
    var selection: TerminalSelection = .{};
    selection.selectWord(&screen, .{ .line = 0, .column = 6 });
    const word = try selection.text(allocator, &screen);
    defer allocator.free(word);
    try std.testing.expectEqualStrings("/usr/local", word);
    selection.selectWord(&screen, .{ .line = 0, .column = 14 });
    const separator = try selection.text(allocator, &screen);
    defer allocator.free(separator);
    try std.testing.expectEqualStrings("(", separator);
}

test "a selection keeps its lines as the history scrolls and drops what left it" {
    const allocator = std.testing.allocator;
    var screen = try zigtty.VtScreen.initWithOptions(allocator, 8, 2, .{ .mode = .terminal, .scrollback_limit = 1 });
    defer screen.deinit();
    try screen.write("a\r\nb\r\nc");
    // Line 1 is "b", on the screen's top row.
    var selection: TerminalSelection = .{};
    selection.selectLine(&screen, 1);
    const before = try selection.text(allocator, &screen);
    defer allocator.free(before);
    try std.testing.expectEqualStrings("b", before);
    try screen.write("\r\nd");
    // Scrolled into the history, "b" keeps its number.
    const kept = try selection.text(allocator, &screen);
    defer allocator.free(kept);
    try std.testing.expectEqualStrings("b", kept);
    try screen.write("\r\ne");
    // "b" has left the history: nothing of it is copied.
    try std.testing.expectEqual(@as(?usize, null), TerminalSelection.indexOf(&screen, 1));
    const after = try selection.text(allocator, &screen);
    defer allocator.free(after);
    try std.testing.expectEqualStrings("", after);
}
