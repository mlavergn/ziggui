//! The colours a `TerminalView` draws a screen in: its defaults, the cursor,
//! the selection, and the 16 ANSI colours the 256-colour palette starts with.

const std = @import("std");
const log = std.log.scoped(.ziggui_terminal_colors);
const mod = @import("module.zig");
const renderer = @import("renderer");
const zigtty = @import("zigtty");

/// A terminal's palette: what each `zigtty.VtColor` a program asks for is
/// drawn as. The first 16 indexed colours are `ansi`; 16–231 are the 6×6×6
/// cube and 232–255 the grey ramp, as xterm draws them; a 24-bit colour is
/// itself. `forTheme` picks a light or a dark set to match the window.
pub const TerminalColors = struct {
    const Self = @This();

    /// The default text colour (SGR 39).
    foreground: renderer.Color,
    /// The default background (SGR 49), behind every cell.
    background: renderer.Color,
    /// The cursor.
    cursor: renderer.Color,
    /// The text under a block cursor.
    cursor_text: renderer.Color,
    /// Behind selected cells.
    selection: renderer.Color,
    /// Indexed colours 0–15: black, red, green, yellow, blue, magenta, cyan,
    /// white, then their bright forms.
    ansi: [16]renderer.Color,

    /// A dark terminal (Terminal.app's and VS Code's dark defaults).
    pub const dark: Self = .{
        .foreground = renderer.Color.hex(0xe5e5e5),
        .background = renderer.Color.hex(0x1e1e1e),
        .cursor = renderer.Color.hex(0xd0d0d0),
        .cursor_text = renderer.Color.hex(0x1e1e1e),
        .selection = renderer.Color.hex(0x264f78),
        .ansi = .{
            renderer.Color.hex(0x000000), renderer.Color.hex(0xcd3131), renderer.Color.hex(0x0dbc79), renderer.Color.hex(0xe5e510),
            renderer.Color.hex(0x2472c8), renderer.Color.hex(0xbc3fbc), renderer.Color.hex(0x11a8cd), renderer.Color.hex(0xe5e5e5),
            renderer.Color.hex(0x666666), renderer.Color.hex(0xf14c4c), renderer.Color.hex(0x23d18b), renderer.Color.hex(0xf5f543),
            renderer.Color.hex(0x3b8eea), renderer.Color.hex(0xd670d6), renderer.Color.hex(0x29b8db), renderer.Color.hex(0xffffff),
        },
    };

    /// A light terminal.
    pub const light: Self = .{
        .foreground = renderer.Color.hex(0x1f1f1f),
        .background = renderer.Color.hex(0xffffff),
        .cursor = renderer.Color.hex(0x3a3a3a),
        .cursor_text = renderer.Color.hex(0xffffff),
        .selection = renderer.Color.hex(0xadd6ff),
        .ansi = .{
            renderer.Color.hex(0x000000), renderer.Color.hex(0xcd3131), renderer.Color.hex(0x00a650), renderer.Color.hex(0x949800),
            renderer.Color.hex(0x0451a5), renderer.Color.hex(0xbc05bc), renderer.Color.hex(0x0598bc), renderer.Color.hex(0x555555),
            renderer.Color.hex(0x666666), renderer.Color.hex(0xcd3131), renderer.Color.hex(0x14ce14), renderer.Color.hex(0xb5ba00),
            renderer.Color.hex(0x0451a5), renderer.Color.hex(0xbc05bc), renderer.Color.hex(0x0598bc), renderer.Color.hex(0xa5a5a5),
        },
    };

    /// The set for a theme: `dark` on a dark window, else `light`, with the
    /// theme's selection colour.
    ///
    /// - `theme`: the window's theme.
    /// - Returns: the palette.
    pub fn forTheme(theme: renderer.Theme) Self {
        var colors = if (theme.colors.window_background.isDark()) Self.dark else Self.light;
        colors.selection = theme.colors.selection;
        return colors;
    }

    /// What a cell's colour is drawn as.
    ///
    /// - `self`: the palette.
    /// - `color`: the colour the program asked for.
    /// - `foreground`: whether it is the text's (the default then being `foreground`, else `background`).
    /// - Returns: the colour.
    pub fn resolve(self: *const Self, color: zigtty.VtColor, foreground: bool) renderer.Color {
        return switch (color) {
            .default => if (foreground) self.foreground else self.background,
            .indexed => |index| self.indexed(index),
            .rgb => |value| renderer.Color.fromRgb8(value[0], value[1], value[2]),
        };
    }

    /// One of the 256 indexed colours.
    ///
    /// - `self`: the palette.
    /// - `index`: the colour's index.
    /// - Returns: the colour.
    pub fn indexed(self: *const Self, index: u8) renderer.Color {
        if (index < 16) return self.ansi[index];
        if (index < 232) {
            // The cube: each channel 0, then 95 to 255 in steps of 40.
            const cube = index - 16;
            return renderer.Color.fromRgb8(Self.cubeLevel(cube / 36), Self.cubeLevel((cube / 6) % 6), Self.cubeLevel(cube % 6));
        }
        const grey: u8 = 8 + (index - 232) * 10;
        return renderer.Color.fromRgb8(grey, grey, grey);
    }

    /// A colour as 8-bit channels, for answering a program's colour query.
    ///
    /// - `color`: the colour, `foreground` or `background`.
    /// - Returns: red, green and blue.
    pub fn channels(color: renderer.Color) [3]u8 {
        const value = color.toRgba8();
        return .{ value.r, value.g, value.b };
    }

    /// One channel's level in the 6×6×6 cube.
    ///
    /// - `step`: the step, 0 to 5.
    /// - Returns: the channel's value.
    fn cubeLevel(step: u8) u8 {
        return if (step == 0) 0 else 55 + step * 40;
    }
};

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    // Nothing here does I/O to trace.
    _ = log;
}

test "indexed colours: the ANSI sixteen, the cube and the grey ramp" {
    const colors = mod.TerminalColors.dark;
    try std.testing.expectEqual(colors.ansi[1], colors.indexed(1));
    try std.testing.expectEqual(renderer.Color.fromRgb8(0, 0, 0), colors.indexed(16));
    try std.testing.expectEqual(renderer.Color.fromRgb8(255, 255, 255), colors.indexed(231));
    try std.testing.expectEqual(renderer.Color.fromRgb8(255, 0, 0), colors.indexed(196));
    try std.testing.expectEqual(renderer.Color.fromRgb8(95, 135, 175), colors.indexed(67));
    try std.testing.expectEqual(renderer.Color.fromRgb8(8, 8, 8), colors.indexed(232));
    try std.testing.expectEqual(renderer.Color.fromRgb8(238, 238, 238), colors.indexed(255));
}

test "a cell's colour resolves to the defaults, an index or itself" {
    const colors = mod.TerminalColors.light;
    try std.testing.expectEqual(colors.foreground, colors.resolve(.default, true));
    try std.testing.expectEqual(colors.background, colors.resolve(.default, false));
    try std.testing.expectEqual(colors.ansi[9], colors.resolve(.{ .indexed = 9 }, true));
    try std.testing.expectEqual(renderer.Color.fromRgb8(1, 2, 3), colors.resolve(.{ .rgb = .{ 1, 2, 3 } }, false));
    const answered = mod.TerminalColors.channels(renderer.Color.fromRgb8(0x12, 0x34, 0x56));
    try std.testing.expectEqualSlices(u8, &.{ 0x12, 0x34, 0x56 }, &answered);
}

test "the theme picks the palette" {
    try std.testing.expectEqual(mod.TerminalColors.dark.background, mod.TerminalColors.forTheme(renderer.MacosTheme.dark).background);
    try std.testing.expectEqual(mod.TerminalColors.light.background, mod.TerminalColors.forTheme(renderer.MacosTheme.light).background);
}
