//! An app's accent, a setting: the brand's orange or one of macOS's, and the theme drawn in it.

const std = @import("std");
const log = std.log.scoped(.ziggui_accent);
const renderer = @import("renderer");

/// The color an app draws its accent in, a setting (GUIDESIGN E.2.i): its
/// brand's safety orange by default, or one of macOS's accent colors.
pub const Accent = enum {
    const Self = @This();

    /// Safety orange (#FF5F00), the brand's.
    orange,
    /// Blue.
    blue,
    /// Purple.
    purple,
    /// Pink.
    pink,
    /// Red.
    red,
    /// Yellow.
    yellow,
    /// Green.
    green,
    /// Graphite.
    graphite,

    /// Every accent, in a Settings sheet's order.
    pub const all = [_]Self{ .orange, .blue, .purple, .pink, .red, .yellow, .green, .graphite };

    /// The accent a picker's choice index names (`ThemePicker`): 0 is none,
    /// the theme family's own accent; 1 and on are `all`, in order.
    ///
    /// - `index`: the choice's index; one past either end is clamped to it.
    /// - Returns: the accent, or null for the theme family's own.
    pub fn atChoice(index: i64) ?Self {
        if (index <= 0) return null;
        return all[@intCast(@min(index, all.len) - 1)];
    }

    /// The choice index a picker shows an accent at: `atChoice` the other way.
    ///
    /// - `accent`: the accent, or null for the theme family's own.
    /// - Returns: 0 for null, else 1 and on, in `all`'s order.
    pub fn choiceIndex(accent: ?Self) i64 {
        const chosen = accent orelse return 0;
        const at = std.mem.findScalar(Self, &all, chosen) orelse return 0;
        return @intCast(at + 1);
    }

    /// The accent as a Settings sheet names it.
    ///
    /// - `self`: the accent.
    /// - Returns: its name.
    pub fn displayName(self: *const Self) []const u8 {
        return switch (self.*) {
            .orange => "Orange",
            .blue => "Blue",
            .purple => "Purple",
            .pink => "Pink",
            .red => "Red",
            .yellow => "Yellow",
            .green => "Green",
            .graphite => "Graphite",
        };
    }

    /// The accent's color.
    ///
    /// - `self`: the accent.
    /// - Returns: the color.
    pub fn color(self: *const Self) renderer.Color {
        return switch (self.*) {
            .orange => renderer.Color.fromRgb8(0xFF, 0x5F, 0x00),
            .blue => renderer.Color.fromRgb8(0x00, 0x6B, 0xE6),
            .purple => renderer.Color.fromRgb8(0x94, 0x44, 0xD2),
            .pink => renderer.Color.fromRgb8(0xFF, 0x2D, 0x78),
            .red => renderer.Color.fromRgb8(0xFF, 0x3B, 0x30),
            .yellow => renderer.Color.fromRgb8(0xFF, 0xCC, 0x00),
            .green => renderer.Color.fromRgb8(0x76, 0xC0, 0x43),
            .graphite => renderer.Color.fromRgb8(0x8E, 0x8E, 0x93),
        };
    }

    /// Text and icons drawn on the accent.
    ///
    /// - `self`: the accent.
    /// - Returns: white, as on macOS, but black on the yellow and the green.
    pub fn onColor(self: *const Self) renderer.Color {
        // White barely shows on the yellow and the green (about 1.5:1 and 2.2:1).
        return switch (self.*) {
            .yellow, .green => renderer.Color.black,
            else => renderer.Color.white,
        };
    }

    /// A theme family's theme in this accent, its macOS Liquid Glass dark on
    /// true black: the theme provider's rules (GUIDESIGN E.2.i, E.2.j), never a view's.
    /// macOS draws in the look the Mac it runs on draws (`MacosLook.automatic`).
    ///
    /// - `self`: the accent.
    /// - `family`: the theme family.
    /// - `dark`: dark rather than light.
    /// - Returns: the theme.
    pub fn theme(self: *const Self, family: renderer.ThemeFamily, dark: bool) renderer.Theme {
        return self.themeForLook(family, .automatic, dark);
    }

    /// A theme family's theme in this accent, macOS in `macos_look`; as
    /// `theme`, its macOS Liquid Glass dark on true black.
    ///
    /// - `self`: the accent.
    /// - `family`: the theme family.
    /// - `macos_look`: the macOS family's look.
    /// - `dark`: dark rather than light.
    /// - Returns: the theme.
    pub fn themeForLook(self: *const Self, family: renderer.ThemeFamily, macos_look: renderer.MacosLook, dark: bool) renderer.Theme {
        var themed = Self.ownThemeForLook(family, macos_look, dark);
        themed.colors.accent = self.color();
        themed.colors.selection = self.color();
        themed.colors.on_accent = self.onColor();
        return themed;
    }

    /// A theme family's theme in its own accent, its macOS Liquid Glass dark
    /// on true black: what the theme provider draws when no accent is chosen
    /// (`atChoice` null; GUIDESIGN E.2.j). macOS draws in the look the Mac it
    /// runs on draws (`MacosLook.automatic`).
    ///
    /// - `family`: the theme family.
    /// - `dark`: dark rather than light.
    /// - Returns: the theme.
    pub fn ownTheme(family: renderer.ThemeFamily, dark: bool) renderer.Theme {
        return Self.ownThemeForLook(family, .automatic, dark);
    }

    /// A theme family's theme in its own accent, macOS in `macos_look`. The
    /// Liquid Glass dark is drawn on true black, where its stock dark is a
    /// washed-out grey; the flat look keeps the dark greys it was sampled in.
    ///
    /// - `family`: the theme family.
    /// - `macos_look`: the macOS family's look.
    /// - `dark`: dark rather than light.
    /// - Returns: the theme.
    pub fn ownThemeForLook(family: renderer.ThemeFamily, macos_look: renderer.MacosLook, dark: bool) renderer.Theme {
        var themed = family.forLook(if (dark) .dark else .light, macos_look);
        if (dark and family == .macos and macos_look.resolved() == .liquidGlass) {
            // True black, where macOS's own dark is a washed-out grey; controls a step above.
            themed.colors.window_background = renderer.Color.black;
            themed.colors.sidebar_background = renderer.Color.black;
            themed.colors.secondary_background = renderer.Color.fromRgb8(12, 12, 12);
            themed.colors.control_background = renderer.Color.fromRgb8(24, 24, 24);
            themed.colors.glass = renderer.Color.fromRgb8(24, 24, 24).withAlpha(0.88);
        }
        return themed;
    }
};

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    // Nothing here does I/O to trace.
    _ = log;
}

test "a choice index names the theme's own accent first, then every accent, clamped" {
    try std.testing.expectEqual(@as(?Accent, null), Accent.atChoice(0));
    try std.testing.expectEqual(@as(?Accent, null), Accent.atChoice(-3));
    try std.testing.expectEqual(@as(?Accent, .orange), Accent.atChoice(1));
    try std.testing.expectEqual(@as(?Accent, .graphite), Accent.atChoice(Accent.all.len));
    try std.testing.expectEqual(@as(?Accent, .graphite), Accent.atChoice(99));
    try std.testing.expectEqual(@as(i64, 0), Accent.choiceIndex(null));
    for (Accent.all) |accent| try std.testing.expectEqual(@as(?Accent, accent), Accent.atChoice(Accent.choiceIndex(accent)));
}

test "every family draws in the accent, white on it but on the yellow and the green" {
    for (renderer.ThemeFamily.all) |family| {
        for ([_]bool{ false, true }) |dark| {
            for (Accent.all) |accent| {
                const themed = accent.theme(family, dark);
                try std.testing.expectEqual(accent.color(), themed.colors.accent);
                try std.testing.expectEqual(accent.color(), themed.colors.selection);
                try std.testing.expectEqual(accent.onColor(), themed.colors.on_accent);
            }
        }
    }
    try std.testing.expectEqual(renderer.Color.white, Accent.orange.onColor());
    try std.testing.expectEqual(renderer.Color.black, Accent.yellow.onColor());
}

test "the macOS family's dark draws on black, its light and other families' dark as their own" {
    try std.testing.expectEqual(renderer.Color.black, Accent.orange.theme(.macos, true).colors.window_background);
    try std.testing.expectEqual(renderer.ThemeFamily.macos.forScheme(.light).colors.window_background, Accent.orange.theme(.macos, false).colors.window_background);
    try std.testing.expectEqual(renderer.ThemeFamily.kde.forScheme(.dark).colors.window_background, Accent.orange.theme(.kde, true).colors.window_background);
    // No accent: the family's own, still on black.
    const own = Accent.ownTheme(.macos, true);
    try std.testing.expectEqual(renderer.Color.black, own.colors.window_background);
    try std.testing.expectEqual(renderer.ThemeFamily.macos.forScheme(.dark).colors.accent, own.colors.accent);
}

test "the flat macOS look keeps its sampled dark, Liquid Glass's goes to true black" {
    const flat = Accent.ownThemeForLook(.macos, .flat, true);
    try std.testing.expect(flat.colors.window_background.approxEql(renderer.MacosTheme.flat_dark.colors.window_background, 0.001));
    try std.testing.expectEqual(renderer.Color.black, Accent.ownThemeForLook(.macos, .liquidGlass, true).colors.window_background);
    // An accent recolors either look alike.
    try std.testing.expectEqual(Accent.orange.color(), Accent.orange.themeForLook(.macos, .flat, false).colors.accent);
}
