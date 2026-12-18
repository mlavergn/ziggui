//! An app's look as one plain value it keeps and saves: the appearance, high
//! contrast, the theme family and the accent its Settings sheet chose, and the
//! theme they draw in (GUIDESIGN E.2.i, E.2.j).

const std = @import("std");
const log = std.log.scoped(.ziggui_appearance_settings);
const mod = @import("module.zig");
const views = @import("../module.zig");
const renderer = @import("renderer");

/// The look an app's Settings sheet chooses: light, dark or as the system
/// is, a theme family (macOS in a look of its own), and an accent. ziggui
/// stores nothing: the app embeds this value in its own settings (ZON writes
/// and reads it as it is, as `.{ .appearance = .automatic, .high_contrast =
/// false, .theme = .macos, .macos_look = .automatic, .accent = .orange }`;
/// settings saved before `macos_look` read as `.automatic`, before
/// `high_contrast` as false) and
/// its theme provider draws in `resolvedTheme` each frame. `AppearancePane`
/// (the components module's) binds a Settings page's pickers to it.
pub const AppearanceSettings = struct {
    const Self = @This();

    /// Light, dark, or as the system is.
    appearance: mod.Appearance = .automatic,

    /// The theme's grounds drawn pure black (dark) or white (light) and all
    /// its text the other, primary, secondary and tertiary (`withHighContrast`);
    /// colored text, placeholders, disabled controls, the accent, separators
    /// and the family's painted chrome kept.
    high_contrast: bool = false,

    /// The theme family the window draws in.
    theme: renderer.ThemeFamily = .macos,

    /// The macOS family's look: as the Mac draws (the default), Liquid Glass or flat.
    macos_look: renderer.MacosLook = .automatic,

    /// The accent; null draws the theme family's own. ziggui's Orange by default (E.2.i).
    accent: ?mod.Accent = .orange,

    /// The color scheme to draw in.
    ///
    /// - `self`: the settings.
    /// - `system`: the system's color scheme now.
    /// - Returns: `system` while following it, else the one kept.
    pub fn scheme(self: *const Self, system: renderer.ColorScheme) renderer.ColorScheme {
        return self.appearance.resolved(system);
    }

    /// Whether the window draws dark.
    ///
    /// - `self`: the settings.
    /// - `system`: the system's color scheme now.
    /// - Returns: true when the scheme to draw in is dark.
    pub fn isDark(self: *const Self, system: renderer.ColorScheme) bool {
        return self.scheme(system) == .dark;
    }

    /// The theme to draw in, the theme provider's: the family (macOS in the
    /// look chosen) in the scheme chosen and the accent chosen (white on it,
    /// black where white barely shows), or its own accent when none is; macOS
    /// Liquid Glass's dark on true black either way.
    ///
    /// - `self`: the settings.
    /// - `system`: the system's color scheme now.
    /// - Returns: the theme.
    pub fn resolvedTheme(self: *const Self, system: renderer.ColorScheme) renderer.Theme {
        const dark = self.isDark(system);
        const themed = if (self.accent) |chosen| chosen.themeForLook(self.theme, self.macos_look, dark) else mod.Accent.ownThemeForLook(self.theme, self.macos_look, dark);
        return if (self.high_contrast) Self.withHighContrast(themed) else themed;
    }

    /// A theme in high contrast: its window, secondary, control and sidebar
    /// grounds pure black in a dark scheme (white in a light one), its
    /// primary, secondary and tertiary text the other; placeholders keep the
    /// theme's secondary grey (`Palette.placeholder`), so an empty field never
    /// reads as filled in, and disabled controls its tertiary grey
    /// (`Palette.disabled_label`), so disabled never reads as enabled. What `resolvedTheme` draws while `high_contrast`,
    /// for an app that resolves its own theme.
    ///
    /// - `theme`: the theme.
    /// - Returns: the theme in high contrast.
    pub fn withHighContrast(theme: renderer.Theme) renderer.Theme {
        var contrasted = theme;
        const dark = theme.scheme == .dark;
        const ground = if (dark) renderer.Color.black else renderer.Color.white;
        contrasted.colors.window_background = ground;
        contrasted.colors.secondary_background = ground;
        contrasted.colors.control_background = ground;
        if (contrasted.colors.sidebar_background != null) contrasted.colors.sidebar_background = ground;
        const ink = if (dark) renderer.Color.white else renderer.Color.black;
        contrasted.colors.placeholder = theme.colors.placeholder orelse theme.colors.secondary_label;
        contrasted.colors.disabled_label = theme.colors.disabledLabel();
        contrasted.colors.label = ink;
        contrasted.colors.secondary_label = ink;
        contrasted.colors.tertiary_label = ink;
        return contrasted;
    }

    /// The settings a Restore Defaults puts back: these, a platform's theme family.
    ///
    /// - `family`: the theme family the platform draws in by default.
    /// - Returns: the defaults, in that family.
    pub fn defaultsIn(family: renderer.ThemeFamily) Self {
        return .{ .theme = family };
    }

    /// The appearance's index, as `AppearancePicker` binds it.
    ///
    /// - `self`: the settings.
    /// - Returns: its index in `Appearance.all`.
    pub fn appearanceIndex(self: *const Self) i64 {
        return @intCast(std.mem.findScalar(mod.Appearance, &mod.Appearance.all, self.appearance) orelse 0);
    }

    /// The theme family's index, as `ThemePicker` binds it.
    ///
    /// - `self`: the settings.
    /// - Returns: its index in `ThemeFamily.all`.
    pub fn familyIndex(self: *const Self) i64 {
        return @intCast(std.mem.findScalar(renderer.ThemeFamily, &renderer.ThemeFamily.all, self.theme) orelse 0);
    }

    /// The macOS look's index, as `AppearancePane.macosLookRow`'s picker binds it.
    ///
    /// - `self`: the settings.
    /// - Returns: its index in `MacosLook.all`.
    pub fn macosLookIndex(self: *const Self) i64 {
        return @intCast(std.mem.findScalar(renderer.MacosLook, &renderer.MacosLook.all, self.macos_look) orelse 0);
    }

    /// The accent's choice index, as `ThemePicker` binds it.
    ///
    /// - `self`: the settings.
    /// - Returns: 0 for the family's own, then `Accent.all` from 1 (`Accent.atChoice`).
    pub fn accentChoice(self: *const Self) i64 {
        return mod.Accent.choiceIndex(self.accent);
    }
};

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    // Nothing here does I/O to trace.
    _ = log;
}

/// Helpers for the tests below.
const TestSupport = struct {
    const Self = @This();

    /// Writes settings as ZON.
    ///
    /// - `settings`: what to write.
    /// - Returns: the text, owned by the caller, NUL-terminated as the parser takes it.
    fn stringify(settings: AppearanceSettings) ![:0]u8 {
        var out = std.Io.Writer.Allocating.init(std.testing.allocator);
        defer out.deinit();
        try std.zon.stringify.serialize(settings, .{}, &out.writer);
        return out.toOwnedSliceSentinel(0);
    }

    /// Reads settings from ZON, as an app reads its settings file.
    ///
    /// - `source`: the text.
    /// - Returns: the settings; `error.ParseZon` for text that does not name them.
    fn parse(source: [:0]const u8) !AppearanceSettings {
        var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
        defer arena.deinit();
        // SAFETY: fromSliceNoAlloc sets it before returning.
        var diagnostics: std.zon.parse.Diagnostics = undefined;
        return std.zon.parse.fromSliceNoAlloc(AppearanceSettings, .{ .gpa = arena.allocator(), .arena = arena.allocator(), .source = source, .diagnostics = &diagnostics, .ignore_unknown_fields = true });
    }
};

test "appearance settings default to the system's appearance, the macOS family and Orange" {
    const settings: AppearanceSettings = .{};
    try std.testing.expectEqual(mod.Appearance.automatic, settings.appearance);
    try std.testing.expectEqual(renderer.ThemeFamily.macos, settings.theme);
    try std.testing.expectEqual(@as(?mod.Accent, .orange), settings.accent);
    try std.testing.expectEqual(@as(i64, 0), settings.appearanceIndex());
    try std.testing.expectEqual(@as(i64, 0), settings.familyIndex());
    try std.testing.expectEqual(@as(i64, 1), settings.accentChoice());
    try std.testing.expect(settings.isDark(.dark) and !settings.isDark(.light));
}

test "appearance settings go through ZON and back, a missing accent included" {
    for ([_]AppearanceSettings{ .{}, .{ .appearance = .dark, .theme = .kde, .accent = null }, .{ .appearance = .light, .theme = .mui, .accent = .graphite } }) |settings| {
        const text = try TestSupport.stringify(settings);
        defer std.testing.allocator.free(text);
        try std.testing.expectEqual(settings, try TestSupport.parse(text));
    }
    const none = try TestSupport.stringify(.{ .accent = null });
    defer std.testing.allocator.free(none);
    try std.testing.expect(std.mem.find(u8, none, ".accent = null") != null);
    // A field left out takes its default; one it does not know is ignored.
    try std.testing.expectEqual(AppearanceSettings{ .theme = .kde }, try TestSupport.parse(".{ .theme = .kde, .vpn_app = \"\" }"));
    // A name it does not know fails, so the app keeps the file rather than overwrite it.
    try std.testing.expectError(error.ParseZon, TestSupport.parse(".{ .theme = .beos }"));
    try std.testing.expectError(error.ParseZon, TestSupport.parse(".{ .accent = .teal }"));
}

test "the macOS family's dark resolves to true black with or without an accent, its light and other families' dark as their own" {
    const dark: AppearanceSettings = .{ .appearance = .dark };
    try std.testing.expectEqual(renderer.Color.black, dark.resolvedTheme(.light).colors.window_background);
    try std.testing.expectEqual(mod.Accent.orange.color(), dark.resolvedTheme(.light).colors.accent);
    const own: AppearanceSettings = .{ .accent = null };
    const own_dark = own.resolvedTheme(.dark);
    try std.testing.expectEqual(renderer.Color.black, own_dark.colors.window_background);
    try std.testing.expectEqual(renderer.Color.black, own_dark.colors.sidebar_background.?);
    try std.testing.expectEqual(renderer.ThemeFamily.macos.forScheme(.dark).colors.accent, own_dark.colors.accent);
    try std.testing.expectEqual(renderer.ThemeFamily.macos.forScheme(.light).colors.window_background, own.resolvedTheme(.light).colors.window_background);
    try std.testing.expectEqual(renderer.ColorScheme.light, own.resolvedTheme(.light).scheme);
    for ([_]?mod.Accent{ null, .blue }) |accent| {
        const kde: AppearanceSettings = .{ .theme = .kde, .accent = accent };
        try std.testing.expectEqual(renderer.ThemeFamily.kde.forScheme(.dark).colors.window_background, kde.resolvedTheme(.dark).colors.window_background);
    }
    // An accent where white barely shows takes black on it.
    const yellow: AppearanceSettings = .{ .accent = .yellow };
    try std.testing.expectEqual(renderer.Color.black, yellow.resolvedTheme(.light).colors.on_accent);
}

test "settings saved before the macOS look read as automatic, and a chosen look draws" {
    const older = try TestSupport.parse(".{ .appearance = .light, .theme = .macos, .accent = .blue }");
    try std.testing.expectEqual(renderer.MacosLook.automatic, older.macos_look);
    try std.testing.expectEqual(@as(i64, 0), older.macosLookIndex());
    const flat: AppearanceSettings = .{ .appearance = .dark, .macos_look = .flat, .accent = null };
    try std.testing.expect(flat.resolvedTheme(.light).colors.window_background.approxEql(renderer.MacosTheme.flat_dark.colors.window_background, 0.001));
    const text = try TestSupport.stringify(flat);
    defer std.testing.allocator.free(text);
    try std.testing.expectEqual(renderer.MacosLook.flat, (try TestSupport.parse(text)).macos_look);
}

test "high contrast draws the grounds black or white and all text the other, the rest kept" {
    for ([_]renderer.ThemeFamily{ .macos, .windows10, .win2000, .kde, .mui }) |family| {
        for ([_]mod.Appearance{ .light, .dark }) |appearance| {
            const plain: AppearanceSettings = .{ .appearance = appearance, .theme = family };
            const contrasted: AppearanceSettings = .{ .appearance = appearance, .theme = family, .high_contrast = true };
            const before = plain.resolvedTheme(.light).colors;
            const after = contrasted.resolvedTheme(.light).colors;
            const dark = appearance == .dark;
            const ground = if (dark) renderer.Color.black else renderer.Color.white;
            const ink = if (dark) renderer.Color.white else renderer.Color.black;
            try std.testing.expectEqual(ground, after.window_background);
            try std.testing.expectEqual(ground, after.secondary_background);
            try std.testing.expectEqual(ground, after.control_background);
            if (after.sidebar_background) |sidebar| try std.testing.expectEqual(ground, sidebar);
            try std.testing.expectEqual(ink, after.label);
            try std.testing.expectEqual(ink, after.secondary_label);
            try std.testing.expectEqual(ink, after.tertiary_label);
            // Placeholders stay grey, so an empty field never reads as filled in.
            try std.testing.expectEqual(before.secondary_label, after.placeholder.?);
            try std.testing.expectEqual(before.tertiary_label, after.disabled_label.?);
            try std.testing.expectEqual(before.separator, after.separator);
            try std.testing.expectEqual(before.accent, after.accent);
            try std.testing.expectEqual(before.control_face, after.control_face);
        }
    }
    // Settings saved before high contrast read as off.
    const older = try TestSupport.parse(".{ .appearance = .dark, .theme = .kde }");
    try std.testing.expect(!older.high_contrast);
    try std.testing.expectEqual(AppearanceSettings{ .theme = .mui }, AppearanceSettings.defaultsIn(.mui));
}

test "in high contrast an editor's placeholder stays grey, wrapped or not" {
    const window = try views.TestWindow.create(std.testing.allocator);
    defer window.destroy();
    var field = views.TextFieldState.init(std.testing.allocator);
    defer field.deinit();
    var scroll: views.ScrollState = .{};
    const contrasted = AppearanceSettings.withHighContrast(renderer.MacosTheme.dark);
    for ([_]bool{ false, true }) |wrapped| {
        window.begin(contrasted);
        // No gutter: its line number is text, drawn in ink.
        const plain = views.TextEditor(&field, &scroll, false).placeholder("Subject, a blank line, then the body");
        const editor = if (wrapped) plain.softWrap() else plain;
        window.end();
        var frame = try window.render(editor, 320, 80);
        defer frame.deinit();
        // The brightest ink inside the editor is the placeholder's grey, never white.
        try std.testing.expect(window.hits.items.len > 0);
        const inside = window.hits.items[0].rect.insetBy(3, 3);
        var brightest: f32 = 0;
        var y: u32 = @intFromFloat(inside.y);
        while (y < @as(u32, @intFromFloat(inside.maxY()))) : (y += 1) {
            var x: u32 = @intFromFloat(inside.x);
            while (x < @as(u32, @intFromFloat(inside.maxX()))) : (x += 1) brightest = @max(brightest, frame.at(x, y).r);
        }
        try std.testing.expect(brightest > 0.2);
        try std.testing.expect(brightest < 0.9);
    }
}
