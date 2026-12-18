//! The Terminal section's card: a `TerminalView` over a screen the gallery
//! writes itself, with a toy shell (`help`, `colors`, `clear`) in place of a
//! program on a pseudo-terminal, so it draws the same headless as in a window.

const std = @import("std");
const log = std.log.scoped(.ziggui_gallery_terminal_demo);
const gallery = @import("module.zig");
const ziggui = @import("ziggui");

/// What the terminal card shows first: the attributes, the colours, wide
/// characters and a prompt, as a program would write them.
const welcome =
    "\x1b[1mziggui\x1b[0m TerminalView over a zigtty VtScreen. Type \x1b[36mhelp\x1b[0m.\r\n" ++
    "\x1b[1mbold\x1b[0m \x1b[3mitalic\x1b[0m \x1b[4munderline\x1b[0m \x1b[7minverse\x1b[0m \x1b[2mfaint\x1b[0m \x1b[9mstruck\x1b[0m  wide: ⚡✨ ✓\r\n";

/// The prompt the toy shell writes.
const prompt = "\x1b[32mgallery\x1b[0m:\x1b[34m~\x1b[0m$ ";

/// The Terminal section's card: a `TerminalView` over a screen the gallery
/// writes itself, a toy shell in place of a program on a pseudo-terminal
/// (it echoes what is typed and runs `help`, `colors` and `clear`), so the
/// card draws the same headless as in a window.
pub const TerminalDemo = struct {
    const Self = @This();

    /// The most bytes a typed line holds.
    const max_line: usize = 256;

    /// Backs the screen.
    allocator: std.mem.Allocator,
    /// The screen the view draws (void without the terminal).
    screen: if (ziggui.has_terminal) ziggui.VtScreen else void,
    /// The view's state (void without the terminal).
    state: if (ziggui.has_terminal) ziggui.TerminalState else void,
    /// The line being typed.
    line: [max_line]u8 = undefined,
    /// How many bytes of `line` are typed.
    line_length: usize = 0,

    /// A terminal showing the welcome text and a prompt.
    ///
    /// - `allocator`: backs the screen.
    /// - Returns: the demo; propagates allocation failure.
    pub fn init(allocator: std.mem.Allocator) !Self {
        log.debug("{s}:{d} :: {s}", .{ @src().file, @src().line, @src().fn_name });
        if (comptime !ziggui.has_terminal) {
            const self = Self{ .allocator = allocator, .screen = {}, .state = {} };
            return self;
        }
        var screen = try ziggui.VtScreen.initWithOptions(allocator, 72, 14, .{ .mode = .terminal, .scrollback_limit = 500 });
        errdefer screen.deinit();
        try screen.write(welcome);
        try Self.writeColors(&screen);
        try screen.write(prompt);
        var self = Self{ .allocator = allocator, .screen = screen, .state = ziggui.TerminalState.init(allocator) };
        self.state.font_size = ziggui.FontSettings.default_mono_size;
        return self;
    }

    /// Frees the screen and lets go of the keyboard.
    ///
    /// - `self`: the demo.
    pub fn deinit(self: *Self) void {
        if (comptime !ziggui.has_terminal) return;
        self.state.deinit();
        self.screen.deinit();
    }

    /// Reports whether the terminal holds the keyboard (the sidebar leaves the keys to it).
    ///
    /// - `self`: the demo.
    /// - Returns: true when it does.
    pub fn hasKeys(self: *const Self) bool {
        if (comptime !ziggui.has_terminal) return false;
        return self.state.isFocused();
    }

    /// The card.
    ///
    /// - `self`: the demo, at a stable address while drawn.
    /// - `theme`: the theme this frame draws with.
    /// - Returns: the card.
    pub fn card(self: *Self, theme: ziggui.Theme) ziggui.View {
        const names = "ziggui.TerminalView · ziggui.TerminalState · ziggui.TerminalColors · ziggui.VtScreen";
        if (comptime !ziggui.has_terminal) {
            return gallery.Card.view(theme, "A terminal (built without -Dterminal)", names, ziggui.Text("This gallery was built without the terminal.").foregroundStyle(theme.colors.secondary_label));
        }
        // Bound each frame: the demo sits inside the gallery, which moves as it is made.
        self.state.on_input = ziggui.TerminalInputCallback.init(Self, self, Self.input);
        self.state.on_resize = ziggui.TerminalResizeCallback.init(Self, self, Self.resize);
        return gallery.Card.view(theme, "A terminal: tap it and type (help, colors, clear)", names, ziggui.TerminalView(&self.state, &self.screen).frameHeight(260));
    }

    /// What the view sends its program: the toy shell's input. Printable
    /// text echoes, Return runs the line, Backspace erases, Ctrl-C abandons
    /// the line and Ctrl-L clears; other keys' sequences are ignored.
    ///
    /// - `self`: the demo.
    /// - `bytes`: the input.
    fn input(self: *Self, bytes: []const u8) void {
        if (comptime !ziggui.has_terminal) return;
        self.take(bytes) catch |err| log.warn("terminal input not shown: {s}", .{@errorName(err)});
    }

    /// The toy shell's reading of `bytes`.
    ///
    /// - `self`: the demo.
    /// - `bytes`: the input.
    /// - Returns: nothing; propagates allocation failure.
    fn take(self: *Self, bytes: []const u8) !void {
        if (bytes.len > 0 and bytes[0] == 0x1b) return;
        for (bytes) |byte| switch (byte) {
            '\r' => {
                try self.screen.write("\r\n");
                try self.run(self.line[0..self.line_length]);
                self.line_length = 0;
                try self.screen.write(prompt);
            },
            0x7f, 0x08 => if (self.line_length > 0) {
                // A whole character goes: back over its continuation bytes.
                self.line_length -= 1;
                while (self.line_length > 0 and (self.line[self.line_length] & 0xc0) == 0x80) self.line_length -= 1;
                try self.screen.write("\x08 \x08");
            },
            0x03 => {
                self.line_length = 0;
                try self.screen.write("^C\r\n" ++ prompt);
            },
            0x0c => {
                try self.screen.write("\x1b[2J\x1b[H" ++ prompt);
                try self.screen.write(self.line[0..self.line_length]);
            },
            else => if (byte >= 0x20 and self.line_length < max_line) {
                self.line[self.line_length] = byte;
                self.line_length += 1;
                try self.screen.write(&.{byte});
            },
        };
    }

    /// Runs a typed line.
    ///
    /// - `self`: the demo.
    /// - `command`: the line.
    /// - Returns: nothing; propagates allocation failure.
    fn run(self: *Self, command: []const u8) !void {
        const trimmed = std.mem.trim(u8, command, " ");
        if (trimmed.len == 0) return;
        if (std.mem.eql(u8, trimmed, "help")) return self.screen.write("commands: \x1b[1mhelp\x1b[0m, \x1b[1mcolors\x1b[0m, \x1b[1mclear\x1b[0m; anything else is echoed\r\n");
        if (std.mem.eql(u8, trimmed, "colors")) return Self.writeColors(&self.screen);
        if (std.mem.eql(u8, trimmed, "clear")) return self.screen.write("\x1b[2J\x1b[3J\x1b[H");
        try self.screen.write("\x1b[33m");
        try self.screen.write(trimmed);
        try self.screen.write("\x1b[0m\r\n");
    }

    /// The view fits a new size: the screen takes it, as a pseudo-terminal would.
    ///
    /// - `self`: the demo.
    /// - `columns`: the columns.
    /// - `rows`: the rows.
    fn resize(self: *Self, columns: u16, rows: u16) void {
        if (comptime !ziggui.has_terminal) return;
        self.screen.resize(columns, rows) catch |err| log.warn("terminal not resized: {s}", .{@errorName(err)});
    }

    /// Writes the 16 colours, a strip of the 256 and a 24-bit ramp.
    ///
    /// - `screen`: the screen.
    /// - Returns: nothing; propagates allocation failure.
    fn writeColors(screen: *ziggui.VtScreen) !void {
        var buffer: [64]u8 = undefined;
        for (0..16) |index| {
            const sequence = try std.mem.print(&buffer, "\x1b[48;5;{d}m  ", .{index});
            try screen.write(sequence);
        }
        try screen.write("\x1b[0m 16\r\n");
        for (0..36) |step| {
            const sequence = try std.mem.print(&buffer, "\x1b[48;5;{d}m ", .{16 + step * 6});
            try screen.write(sequence);
        }
        try screen.write("\x1b[0m 256\r\n");
        for (0..36) |step| {
            const red: u8 = @intCast(step * 7);
            const sequence = try std.mem.print(&buffer, "\x1b[48;2;{d};{d};200m ", .{ red, 255 - red });
            try screen.write(sequence);
        }
        try screen.write("\x1b[0m 24-bit\r\n");
    }
};

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    std.testing.refAllDecls(TerminalDemo);
}

test "the toy shell echoes, erases, runs a line and prompts again" {
    if (comptime !ziggui.has_terminal) return error.SkipZigTest;
    var demo = try TerminalDemo.init(std.testing.allocator);
    defer demo.deinit();
    demo.input("hi");
    demo.input("x\x7f");
    demo.input("\r");
    const text = try demo.screen.renderOwned(std.testing.allocator);
    defer std.testing.allocator.free(text);
    try std.testing.expect(std.mem.endsWith(u8, text, "gallery:~$ hi\nhi\ngallery:~$"));
    demo.input("\x1b[A");
    try std.testing.expectEqual(@as(usize, 0), demo.line_length);
}
