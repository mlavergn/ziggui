//! What a key sends a VT program: the bytes xterm sends for each key and
//! modifier, given the modes the program set.

const std = @import("std");
const log = std.log.scoped(.ziggui_terminal_keys);
const views = @import("views");

/// What changes the bytes a key sends: the program's modes and how the
/// platform's modifiers are read.
pub const TerminalKeyModes = struct {
    const Self = @This();

    /// DECCKM (`zigtty.VtScreen.application_cursor`): the arrows, Home and
    /// End send `ESC O x` rather than `ESC [ x`.
    application_cursor: bool = false,
    /// The left Option (macOS) or left Alt is Meta: with a character key it
    /// sends `ESC` and the character, as xterm's `metaSendsEscape`; off, the
    /// text the platform composes (`å` for ⌥A) is typed instead. The right
    /// one always types what the layout puts on it, as AltGr does (`@` for
    /// AltGr+Q on a German layout; Windows reports AltGr as the right Alt).
    alt_is_meta: bool = true,
};

/// Encodes key-downs as a VT program reads them (xterm's encoding): Return,
/// Backspace, Tab, Escape, the arrows, Home, End, Page Up and Down, Insert,
/// Delete, F1–F12, each with Shift, Alt and Control as xterm's modifier
/// parameter (`ESC[1;5A` is Ctrl-↑), Ctrl with a letter or symbol as its
/// control character, and Alt as Meta. A printable key without Ctrl or Alt
/// sends nothing here: its text arrives as typed text (IME composition
/// included). ⌘ (the Windows key elsewhere) is never the program's.
pub const TerminalKeys = struct {
    const Self = @This();

    /// The most bytes one key sends.
    pub const max_bytes: usize = 16;

    /// The bytes a key-down sends.
    ///
    /// - `keycode`: the SDL keycode (`views.SdlKey`).
    /// - `modifiers`: the modifier mask (`views.SdlKey.*_mask`).
    /// - `modes`: the program's modes.
    /// - `buffer`: where the bytes are written.
    /// - Returns: the bytes, a slice of `buffer`; null when the key sends
    ///   nothing itself (its text follows, it is a modifier, or ⌘ holds it).
    pub fn encode(keycode: u32, modifiers: u16, modes: TerminalKeyModes, buffer: *[max_bytes]u8) ?[]const u8 {
        if ((modifiers & views.SdlKey.gui_mask) != 0) return null;
        if (views.SdlKey.isModifier(keycode)) return null;
        const shift = (modifiers & views.SdlKey.shift_mask) != 0;
        const alt = (modifiers & views.SdlKey.alt_mask) != 0;
        const ctrl = (modifiers & views.SdlKey.ctrl_mask) != 0;
        // xterm's modifier parameter: 1, plus 1 for Shift, 2 for Alt, 4 for Control.
        const parameter: u8 = 1 + @as(u8, @intFromBool(shift)) + 2 * @as(u8, @intFromBool(alt)) + 4 * @as(u8, @intFromBool(ctrl));
        switch (keycode) {
            views.SdlKey.enter, views.SdlKey.keypad_enter => return Self.prefixed(buffer, alt, "\r"),
            views.SdlKey.tab => return if (shift) Self.copy(buffer, "\x1b[Z") else Self.prefixed(buffer, alt, "\t"),
            views.SdlKey.backspace => return Self.prefixed(buffer, alt, if (ctrl) "\x08" else "\x7f"),
            views.SdlKey.escape => return Self.prefixed(buffer, alt, "\x1b"),
            views.SdlKey.up_arrow => return Self.cursorKey(buffer, 'A', parameter, modes),
            views.SdlKey.down_arrow => return Self.cursorKey(buffer, 'B', parameter, modes),
            views.SdlKey.right_arrow => return Self.cursorKey(buffer, 'C', parameter, modes),
            views.SdlKey.left_arrow => return Self.cursorKey(buffer, 'D', parameter, modes),
            views.SdlKey.home => return Self.cursorKey(buffer, 'H', parameter, modes),
            views.SdlKey.end => return Self.cursorKey(buffer, 'F', parameter, modes),
            views.SdlKey.insert => return Self.tildeKey(buffer, 2, parameter),
            views.SdlKey.delete => return Self.tildeKey(buffer, 3, parameter),
            views.SdlKey.page_up => return Self.tildeKey(buffer, 5, parameter),
            views.SdlKey.page_down => return Self.tildeKey(buffer, 6, parameter),
            views.SdlKey.f1 => return Self.functionKey(buffer, 'P', parameter),
            views.SdlKey.f2 => return Self.functionKey(buffer, 'Q', parameter),
            views.SdlKey.f3 => return Self.functionKey(buffer, 'R', parameter),
            views.SdlKey.f4 => return Self.functionKey(buffer, 'S', parameter),
            views.SdlKey.f5 => return Self.tildeKey(buffer, 15, parameter),
            views.SdlKey.f6 => return Self.tildeKey(buffer, 17, parameter),
            views.SdlKey.f7 => return Self.tildeKey(buffer, 18, parameter),
            views.SdlKey.f8 => return Self.tildeKey(buffer, 19, parameter),
            views.SdlKey.f9 => return Self.tildeKey(buffer, 20, parameter),
            views.SdlKey.f10 => return Self.tildeKey(buffer, 21, parameter),
            views.SdlKey.f11 => return Self.tildeKey(buffer, 23, parameter),
            views.SdlKey.f12 => return Self.tildeKey(buffer, 24, parameter),
            else => {},
        }
        // A character key: its keycode is its character.
        if (keycode < 0x20 or keycode > 0x7e) return null;
        const character: u8 = @intCast(keycode);
        if (ctrl) {
            const control = Self.controlCharacter(character) orelse return null;
            return Self.prefixed(buffer, alt, &.{control});
        }
        if ((modifiers & views.SdlKey.left_alt_mask) != 0 and modes.alt_is_meta) {
            const typed = if (shift) Self.shifted(character) else character;
            return Self.prefixed(buffer, true, &.{typed});
        }
        return null;
    }

    /// Whether a key's press may also type text the platform sends after it:
    /// a character key (its keycode a printable ASCII character), whose
    /// Alt or Ctrl combination the terminal sends itself (`ESC b` for
    /// Meta+B, where macOS also types `∫`). Return, Backspace, the arrows
    /// and the function keys type nothing.
    ///
    /// - `keycode`: the SDL keycode.
    /// - Returns: true for a character key.
    pub fn typesText(keycode: u32) bool {
        return keycode >= 0x20 and keycode <= 0x7e;
    }

    /// Text pasted into the program: newlines become Return, as typing them
    /// would; wrapped in `ESC[200~` … `ESC[201~` when the program asked
    /// (`zigtty.VtScreen.bracketed_paste`), with every control byte but Tab,
    /// newline and Return taken out, so no escape in the text (an end marker,
    /// split or whole) can end the paste early and run what follows.
    ///
    /// - `allocator`: owns the result.
    /// - `text`: the pasted text.
    /// - `bracketed`: whether to bracket it.
    /// - Returns: the bytes, caller-owned; propagates allocation failure.
    pub fn paste(allocator: std.mem.Allocator, text: []const u8, bracketed: bool) std.mem.Allocator.Error![]u8 {
        var out: std.ArrayList(u8) = .empty;
        errdefer out.deinit(allocator);
        if (bracketed) try out.appendSlice(allocator, "\x1b[200~");
        var index: usize = 0;
        while (index < text.len) {
            const rest = text[index..];
            if (bracketed and rest[0] < 0x20 and rest[0] != '\t' and rest[0] != '\n' and rest[0] != '\r') {
                index += 1;
                continue;
            }
            if (std.mem.startsWith(u8, rest, "\r\n")) {
                try out.append(allocator, '\r');
                index += 2;
                continue;
            }
            try out.append(allocator, if (rest[0] == '\n') '\r' else rest[0]);
            index += 1;
        }
        if (bracketed) try out.appendSlice(allocator, "\x1b[201~");
        return out.toOwnedSlice(allocator);
    }

    /// The character Shift makes of a key's own (its keycode is unshifted):
    /// the capital, or the symbol a US layout puts above it (`.` is `>`), as
    /// Meta+Shift sends it (`M->`, `M-?`).
    ///
    /// - `character`: the key's unshifted character.
    /// - Returns: the shifted character, or `character` when Shift makes no other.
    fn shifted(character: u8) u8 {
        const plain = "`1234567890-=[]\\;',./";
        const shifted_by_us_layout = "~!@#$%^&*()_+{}|:\"<>?";
        if (std.mem.findScalar(u8, plain, character)) |index| return shifted_by_us_layout[index];
        return std.ascii.toUpper(character);
    }

    /// The control character Ctrl and a key send (Ctrl-A is 1, Ctrl-[ is Escape).
    ///
    /// - `character`: the key's character.
    /// - Returns: the control character, or null when Ctrl makes none of it.
    fn controlCharacter(character: u8) ?u8 {
        return switch (character) {
            'a'...'z' => character - 'a' + 1,
            'A'...'Z' => character - 'A' + 1,
            ' ', '@', '2' => 0,
            '[', '3' => 0x1b,
            '\\', '4' => 0x1c,
            ']', '5' => 0x1d,
            '^', '6' => 0x1e,
            '_', '-', '/', '7' => 0x1f,
            '8', '?' => 0x7f,
            else => null,
        };
    }

    /// An arrow, Home or End: `ESC[1;mX` with modifiers, else `ESC O X` in
    /// application cursor mode, else `ESC [ X`.
    ///
    /// - `buffer`: where the bytes go.
    /// - `final`: the key's final byte.
    /// - `parameter`: xterm's modifier parameter, 1 for none.
    /// - `modes`: the program's modes.
    /// - Returns: the bytes.
    fn cursorKey(buffer: *[max_bytes]u8, final: u8, parameter: u8, modes: TerminalKeyModes) []const u8 {
        if (parameter > 1) return std.mem.print(buffer, "\x1b[1;{d}{c}", .{ parameter, final }) catch unreachable;
        return std.mem.print(buffer, "\x1b{c}{c}", .{ @as(u8, if (modes.application_cursor) 'O' else '['), final }) catch unreachable;
    }

    /// A key sent as `ESC[n~` (`ESC[n;m~` with modifiers).
    ///
    /// - `buffer`: where the bytes go.
    /// - `number`: the key's number.
    /// - `parameter`: xterm's modifier parameter, 1 for none.
    /// - Returns: the bytes.
    fn tildeKey(buffer: *[max_bytes]u8, number: u8, parameter: u8) []const u8 {
        if (parameter > 1) return std.mem.print(buffer, "\x1b[{d};{d}~", .{ number, parameter }) catch unreachable;
        return std.mem.print(buffer, "\x1b[{d}~", .{number}) catch unreachable;
    }

    /// F1–F4: `ESC O P` … `ESC O S` (`ESC[1;mP` with modifiers).
    ///
    /// - `buffer`: where the bytes go.
    /// - `final`: P, Q, R or S.
    /// - `parameter`: xterm's modifier parameter, 1 for none.
    /// - Returns: the bytes.
    fn functionKey(buffer: *[max_bytes]u8, final: u8, parameter: u8) []const u8 {
        if (parameter > 1) return std.mem.print(buffer, "\x1b[1;{d}{c}", .{ parameter, final }) catch unreachable;
        return std.mem.print(buffer, "\x1bO{c}", .{final}) catch unreachable;
    }

    /// Bytes, with `ESC` first when Alt (Meta) is held.
    ///
    /// - `buffer`: where the bytes go.
    /// - `meta`: whether to send `ESC` first.
    /// - `bytes`: the key's bytes.
    /// - Returns: the bytes.
    fn prefixed(buffer: *[max_bytes]u8, meta: bool, bytes: []const u8) []const u8 {
        if (!meta) return Self.copy(buffer, bytes);
        buffer[0] = 0x1b;
        @memcpy(buffer[1..][0..bytes.len], bytes);
        return buffer[0 .. bytes.len + 1];
    }

    /// Bytes copied into the buffer.
    ///
    /// - `buffer`: where the bytes go.
    /// - `bytes`: the bytes.
    /// - Returns: the copy.
    fn copy(buffer: *[max_bytes]u8, bytes: []const u8) []const u8 {
        @memcpy(buffer[0..bytes.len], bytes);
        return buffer[0..bytes.len];
    }
};

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    // Nothing here does I/O to trace.
    _ = log;
}

test "keys encode as xterm sends them" {
    const Case = struct {
        const Self = @This();

        keycode: u32,
        modifiers: u16 = 0,
        modes: TerminalKeyModes = .{},
        sent: ?[]const u8,
    };
    const cases = [_]Case{
        .{ .keycode = views.SdlKey.enter, .sent = "\r" },
        .{ .keycode = views.SdlKey.keypad_enter, .sent = "\r" },
        .{ .keycode = views.SdlKey.enter, .modifiers = views.SdlKey.left_alt_mask, .sent = "\x1b\r" },
        .{ .keycode = views.SdlKey.backspace, .sent = "\x7f" },
        .{ .keycode = views.SdlKey.backspace, .modifiers = views.SdlKey.left_ctrl_mask, .sent = "\x08" },
        .{ .keycode = views.SdlKey.backspace, .modifiers = views.SdlKey.right_alt_mask, .sent = "\x1b\x7f" },
        .{ .keycode = views.SdlKey.tab, .sent = "\t" },
        .{ .keycode = views.SdlKey.tab, .modifiers = views.SdlKey.left_shift_mask, .sent = "\x1b[Z" },
        .{ .keycode = views.SdlKey.escape, .sent = "\x1b" },
        .{ .keycode = views.SdlKey.up_arrow, .sent = "\x1b[A" },
        .{ .keycode = views.SdlKey.down_arrow, .modes = .{ .application_cursor = true }, .sent = "\x1bOB" },
        .{ .keycode = views.SdlKey.right_arrow, .modifiers = views.SdlKey.left_ctrl_mask, .sent = "\x1b[1;5C" },
        .{ .keycode = views.SdlKey.left_arrow, .modifiers = views.SdlKey.left_shift_mask | views.SdlKey.left_alt_mask, .sent = "\x1b[1;4D" },
        .{ .keycode = views.SdlKey.home, .sent = "\x1b[H" },
        .{ .keycode = views.SdlKey.end, .modes = .{ .application_cursor = true }, .sent = "\x1bOF" },
        .{ .keycode = views.SdlKey.page_up, .sent = "\x1b[5~" },
        .{ .keycode = views.SdlKey.page_down, .modifiers = views.SdlKey.left_shift_mask, .sent = "\x1b[6;2~" },
        .{ .keycode = views.SdlKey.insert, .sent = "\x1b[2~" },
        .{ .keycode = views.SdlKey.delete, .sent = "\x1b[3~" },
        .{ .keycode = views.SdlKey.f1, .sent = "\x1bOP" },
        .{ .keycode = views.SdlKey.f4, .modifiers = views.SdlKey.left_ctrl_mask, .sent = "\x1b[1;5S" },
        .{ .keycode = views.SdlKey.f5, .sent = "\x1b[15~" },
        .{ .keycode = views.SdlKey.f12, .modifiers = views.SdlKey.left_shift_mask, .sent = "\x1b[24;2~" },
        .{ .keycode = 'c', .modifiers = views.SdlKey.left_ctrl_mask, .sent = "\x03" },
        .{ .keycode = 'd', .modifiers = views.SdlKey.left_ctrl_mask | views.SdlKey.left_shift_mask, .sent = "\x04" },
        .{ .keycode = ' ', .modifiers = views.SdlKey.left_ctrl_mask, .sent = "\x00" },
        .{ .keycode = '[', .modifiers = views.SdlKey.right_ctrl_mask, .sent = "\x1b" },
        .{ .keycode = '\\', .modifiers = views.SdlKey.left_ctrl_mask, .sent = "\x1c" },
        .{ .keycode = '/', .modifiers = views.SdlKey.left_ctrl_mask, .sent = "\x1f" },
        .{ .keycode = 'x', .modifiers = views.SdlKey.left_ctrl_mask | views.SdlKey.left_alt_mask, .sent = "\x1b\x18" },
        .{ .keycode = 'b', .modifiers = views.SdlKey.left_alt_mask, .sent = "\x1bb" },
        .{ .keycode = 'b', .modifiers = views.SdlKey.left_alt_mask | views.SdlKey.left_shift_mask, .sent = "\x1bB" },
        // The right Alt is AltGr's: the layout's character for it is typed, not sent as Meta.
        .{ .keycode = '.', .modifiers = views.SdlKey.right_alt_mask, .sent = null },
        // Without Meta, the platform's composed text is typed instead.
        .{ .keycode = 'b', .modifiers = views.SdlKey.left_alt_mask, .modes = .{ .alt_is_meta = false }, .sent = null },
        // Meta with Shift sends the shifted symbol; the right Alt (AltGr) types its text instead.
        .{ .keycode = '.', .modifiers = views.SdlKey.left_alt_mask | views.SdlKey.left_shift_mask, .sent = "\x1b>" },
        .{ .keycode = '/', .modifiers = views.SdlKey.left_alt_mask | views.SdlKey.right_shift_mask, .sent = "\x1b?" },
        .{ .keycode = 'q', .modifiers = views.SdlKey.right_alt_mask, .sent = null },
        // A printable key's text comes as typed text; ⌘ keys and modifiers are the app's.
        .{ .keycode = 'a', .sent = null },
        .{ .keycode = 'a', .modifiers = views.SdlKey.left_shift_mask, .sent = null },
        .{ .keycode = 'c', .modifiers = views.SdlKey.left_gui_mask, .sent = null },
        .{ .keycode = views.SdlKey.left_shift, .modifiers = views.SdlKey.left_shift_mask, .sent = null },
        .{ .keycode = views.SdlKey.media_play, .sent = null },
    };
    for (cases) |case| {
        var buffer: [TerminalKeys.max_bytes]u8 = undefined;
        const sent = TerminalKeys.encode(case.keycode, case.modifiers, case.modes, &buffer);
        if (case.sent) |expected| {
            try std.testing.expectEqualStrings(expected, sent orelse return error.TestExpectedEqual);
        } else try std.testing.expect(sent == null);
    }
}

test "a paste types its newlines as Return, bracketed when asked" {
    const allocator = std.testing.allocator;
    const plain = try TerminalKeys.paste(allocator, "one\ntwo\r\nthree", false);
    defer allocator.free(plain);
    try std.testing.expectEqualStrings("one\rtwo\rthree", plain);
    const bracketed = try TerminalKeys.paste(allocator, "a\x1b[201~b", true);
    defer allocator.free(bracketed);
    try std.testing.expectEqualStrings("\x1b[200~a[201~b\x1b[201~", bracketed);
    // Taking a marker out must not join its neighbours into another.
    const split = try TerminalKeys.paste(allocator, "x\x1b[20\x1b[201~1~; rm\t-rf ~\r\x03", true);
    defer allocator.free(split);
    try std.testing.expectEqualStrings("\x1b[200~x[20[201~1~; rm\t-rf ~\r\x1b[201~", split);
}

test "only a character key may type text after its own bytes" {
    try std.testing.expect(TerminalKeys.typesText('b'));
    try std.testing.expect(TerminalKeys.typesText(' '));
    try std.testing.expect(!TerminalKeys.typesText(views.SdlKey.enter));
    try std.testing.expect(!TerminalKeys.typesText(views.SdlKey.backspace));
    try std.testing.expect(!TerminalKeys.typesText(views.SdlKey.up_arrow));
    try std.testing.expect(!TerminalKeys.typesText(views.SdlKey.f5));
}
