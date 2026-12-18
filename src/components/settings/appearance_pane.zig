//! A Settings sheet's Appearance section and page over an app's
//! `AppearanceSettings`: the pickers' bindings, which tell the app when a
//! choice changed so it can save, the ready-made rows, and the whole page.

const std = @import("std");
const log = std.log.scoped(.ziggui_appearance_pane);
const mod = @import("module.zig");
const renderer = @import("renderer");
const views = @import("views");

/// Binds `AppearancePicker`, the High contrast toggle, the theme family and
/// accent pickers (`ThemeFamilyChoicesWithContrast` and `AccentPicker`,
/// stacked as `ThemePicker` does, or on rows of their own) and the macOS look's picker to an
/// app's `AppearanceSettings`, and draws them as a Settings page's Appearance
/// section (`section`) or a whole Appearance page with Restore Defaults
/// (`page`, `tab`), calling `on_change` after a choice changed the settings,
/// so the app saves them. The app owns it at a stable address, as the
/// bindings point at it.
pub const AppearancePane = struct {
    const Self = @This();

    /// The settings the pickers read and set; app-owned, outliving the pane.
    settings: *views.AppearanceSettings,

    /// Called after a choice changed the settings (never for the one already made); null for none.
    on_change: ?views.Callback = null,

    /// What Restore Defaults puts back (`AppearanceSettings.defaultsIn` the platform's family).
    defaults: views.AppearanceSettings = .{},

    /// The appearance, as `AppearancePicker` binds it: its index in `Appearance.all`, clamped as it is set.
    ///
    /// - `self`: the pane.
    /// - Returns: the binding.
    pub fn appearanceBinding(self: *Self) renderer.Binding(i64) {
        return .{ .context = self, .get_fn = Self.boundAppearance, .set_fn = Self.bindAppearance };
    }

    /// The theme family, as the theme pickers bind it: its index in `ThemeFamily.all`, clamped as it is set.
    ///
    /// - `self`: the pane.
    /// - Returns: the binding.
    pub fn familyBinding(self: *Self) renderer.Binding(i64) {
        return .{ .context = self, .get_fn = Self.boundFamily, .set_fn = Self.bindFamily };
    }

    /// The accent, as `AccentPicker` binds it: its choice index (`Accent.atChoice`), clamped as it is set.
    ///
    /// - `self`: the pane.
    /// - Returns: the binding.
    pub fn accentBinding(self: *Self) renderer.Binding(i64) {
        return .{ .context = self, .get_fn = Self.boundAccent, .set_fn = Self.bindAccent };
    }

    /// High contrast, as `contrastRow`'s toggle binds it.
    ///
    /// - `self`: the pane.
    /// - Returns: the binding.
    pub fn contrastBinding(self: *Self) renderer.Binding(bool) {
        return .{ .context = self, .get_fn = Self.boundContrast, .set_fn = Self.bindContrast };
    }

    /// The macOS family's look, as `macosLookRow`'s picker binds it: its index in `MacosLook.all`, clamped as it is set.
    ///
    /// - `self`: the pane.
    /// - Returns: the binding.
    pub fn macosLookBinding(self: *Self) renderer.Binding(i64) {
        return .{ .context = self, .get_fn = Self.boundMacosLook, .set_fn = Self.bindMacosLook };
    }

    /// What the chosen appearance draws in, the window's own scheme standing
    /// in for the system's: "Follows the system: draws dark now." or
    /// "Always draws light.".
    ///
    /// - `self`: the pane.
    /// - Returns: the note, in the build arena.
    pub fn note(self: *const Self) []const u8 {
        const scope = views.BuildScope.shared();
        const name = if (self.settings.isDark(scope.theme().scheme)) "dark" else "light";
        return (if (self.settings.appearance == .automatic)
            scope.allocator().print("Follows the system: draws {s} now.", .{name})
        else
            scope.allocator().print("Always draws {s}.", .{name})) catch @panic("oom");
    }

    /// The Appearance row: `AppearancePicker` over its note.
    ///
    /// - `self`: the pane.
    /// - Returns: the `LabeledContent` row, "Appearance:".
    pub fn appearanceRow(self: *Self) views.View {
        return views.LabeledContent("Appearance:", views.VStack(.{
            views.AppearancePicker(self.appearanceBinding()).help("Draw light, dark, or as the system does"),
            mod.SettingsNote(self.note()),
        }).spacing(4).alignment(.leading));
    }

    /// The Theme row of the compact section: the families over the accent
    /// swatches, as `ThemePicker` lays them out, the families in high
    /// contrast while it is on (`ThemeFamilyChoicesWithContrast`, `AccentPicker`).
    ///
    /// - `self`: the pane.
    /// - Returns: the `LabeledContent` row, "Theme:".
    pub fn themeRow(self: *Self) views.View {
        return views.LabeledContent("Theme:", views.StackBuilder.make(.vertical, 12, .leading, .{
            views.ThemeFamilyChoicesWithContrast(self.familyBinding(), self.accentBinding(), self.settings.high_contrast),
            views.AccentPicker(self.familyBinding(), self.accentBinding()),
        }).help("The look the window takes, and its accent color"));
    }

    /// The Theme row of the Appearance page: the families alone
    /// (`ThemeFamilyChoicesWithContrast`), in high contrast while it is on.
    ///
    /// - `self`: the pane.
    /// - Returns: the `LabeledContent` row, "Theme:".
    pub fn familiesRow(self: *Self) views.View {
        return views.LabeledContent("Theme:", views.ThemeFamilyChoicesWithContrast(self.familyBinding(), self.accentBinding(), self.settings.high_contrast).help("The look the window takes"));
    }

    /// The Accent row: `AccentPicker`, the theme's own accent first.
    ///
    /// - `self`: the pane.
    /// - Returns: the `LabeledContent` row, "Accent:".
    pub fn accentRow(self: *Self) views.View {
        return views.LabeledContent("Accent:", views.AccentPicker(self.familyBinding(), self.accentBinding()).help("The color selections, buttons and links take"));
    }

    /// The Contrast row: a High contrast toggle over its note.
    ///
    /// - `self`: the pane.
    /// - Returns: the `LabeledContent` row, "Contrast:".
    pub fn contrastRow(self: *Self) views.View {
        return views.LabeledContent("Contrast:", views.VStack(.{
            views.Toggle("High contrast", self.contrastBinding()).help("Draw the window's grounds pure black or white and its text the other"),
            mod.SettingsNote("Black and white grounds and text; colored text and the theme's chrome kept."),
        }).spacing(4).alignment(.leading));
    }

    /// The macOS Look row: a pop-up of `MacosLook.all`, as the Mac draws,
    /// Liquid Glass or flat.
    ///
    /// - `self`: the pane.
    /// - Returns: the `LabeledContent` row, "macOS look:".
    pub fn macosLookRow(self: *Self) views.View {
        const names = views.BuildScope.shared().allocator().alloc([]const u8, renderer.MacosLook.all.len) catch @panic("oom");
        for (renderer.MacosLook.all, names) |look, *name| name.* = look.displayName();
        return views.LabeledContent("macOS look:", views.Picker(self.macosLookBinding(), names).help("Draw as this Mac does, or always as Liquid Glass or flat"));
    }

    /// The Appearance section of a Settings page's `Form`: the Appearance
    /// row, then the Theme row, then, while the family is macOS, its look.
    ///
    /// - `self`: the pane.
    /// - Returns: the `Section`.
    pub fn section(self: *Self) views.View {
        const rows = views.BuildScope.shared().allocator().alloc(views.View, 3) catch @panic("oom");
        rows[0] = self.appearanceRow();
        rows[1] = self.themeRow();
        const shown: []const views.View = if (self.settings.theme == .macos) rows else rows[0..2];
        if (self.settings.theme == .macos) rows[2] = self.macosLookRow();
        return views.Section(shown);
    }

    /// The Appearance page of a Settings sheet: the Appearance and Contrast
    /// rows, then Theme, Accent and (while the family is macOS) the macOS
    /// look, then Restore Defaults.
    ///
    /// - `self`: the pane.
    /// - Returns: the page's `Form`.
    pub fn page(self: *Self) views.View {
        const rows = views.BuildScope.shared().allocator().alloc(views.View, 3) catch @panic("oom");
        rows[0] = self.familiesRow();
        rows[1] = self.accentRow();
        const shows_look = self.settings.theme == .macos;
        if (shows_look) rows[2] = self.macosLookRow();
        return views.Form(.{
            views.Section(.{ self.appearanceRow(), self.contrastRow() }),
            views.Section(rows[0..if (shows_look) 3 else 2]),
            views.Section(.{
                mod.SettingsRestoreRow(views.Callback.init(Self, self, Self.restoreDefaults), std.meta.eql(self.settings.*, self.defaults), "Put the appearance, contrast, theme, accent and look back as they first were"),
            }),
        });
    }

    /// The Appearance page as a Settings tab (`Settings`' toolbar).
    ///
    /// - `self`: the pane.
    /// - Returns: the tab, "Appearance", its icon a palette.
    pub fn tab(self: *Self) views.Tab {
        return .{ .label = "Appearance", .icon = .palette, .content = self.page(), .help = "Light or dark, contrast, theme and accent" };
    }

    /// Puts the settings back to `defaults`, telling the app when they changed.
    ///
    /// - `self`: the pane.
    pub fn restoreDefaults(self: *Self) void {
        if (std.meta.eql(self.settings.*, self.defaults)) return;
        self.settings.* = self.defaults;
        self.changed();
    }

    /// Tells the app a choice changed the settings.
    ///
    /// - `self`: the pane.
    fn changed(self: *const Self) void {
        if (self.on_change) |callback| callback.call();
    }

    /// Reads the appearance's index.
    ///
    /// - `context`: the pane.
    /// - Returns: the index.
    fn boundAppearance(context: *anyopaque) i64 {
        const self: *Self = @ptrCast(@alignCast(context));
        return self.settings.appearanceIndex();
    }

    /// Keeps the appearance an index names.
    ///
    /// - `context`: the pane.
    /// - `index`: the index; clamped.
    fn bindAppearance(context: *anyopaque, index: i64) void {
        const self: *Self = @ptrCast(@alignCast(context));
        const appearance = views.Appearance.at(index);
        if (self.settings.appearance == appearance) return;
        self.settings.appearance = appearance;
        self.changed();
    }

    /// Reads high contrast.
    ///
    /// - `context`: the pane.
    /// - Returns: whether it is on.
    fn boundContrast(context: *anyopaque) bool {
        const self: *Self = @ptrCast(@alignCast(context));
        return self.settings.high_contrast;
    }

    /// Keeps high contrast.
    ///
    /// - `context`: the pane.
    /// - `on`: whether it is on.
    fn bindContrast(context: *anyopaque, on: bool) void {
        const self: *Self = @ptrCast(@alignCast(context));
        if (self.settings.high_contrast == on) return;
        self.settings.high_contrast = on;
        self.changed();
    }

    /// Reads the theme family's index.
    ///
    /// - `context`: the pane.
    /// - Returns: the index.
    fn boundFamily(context: *anyopaque) i64 {
        const self: *Self = @ptrCast(@alignCast(context));
        return self.settings.familyIndex();
    }

    /// Keeps the theme family an index names.
    ///
    /// - `context`: the pane.
    /// - `index`: the index; clamped.
    fn bindFamily(context: *anyopaque, index: i64) void {
        const self: *Self = @ptrCast(@alignCast(context));
        const last: i64 = renderer.ThemeFamily.all.len - 1;
        const family = renderer.ThemeFamily.all[@intCast(std.math.clamp(index, 0, last))];
        if (self.settings.theme == family) return;
        self.settings.theme = family;
        self.changed();
    }

    /// Reads the macOS look's index.
    ///
    /// - `context`: the pane.
    /// - Returns: the index.
    fn boundMacosLook(context: *anyopaque) i64 {
        const self: *Self = @ptrCast(@alignCast(context));
        return self.settings.macosLookIndex();
    }

    /// Keeps the macOS look an index names.
    ///
    /// - `context`: the pane.
    /// - `index`: the index; clamped.
    fn bindMacosLook(context: *anyopaque, index: i64) void {
        const self: *Self = @ptrCast(@alignCast(context));
        const last: i64 = renderer.MacosLook.all.len - 1;
        const look = renderer.MacosLook.all[@intCast(std.math.clamp(index, 0, last))];
        if (self.settings.macos_look == look) return;
        self.settings.macos_look = look;
        self.changed();
    }

    /// Reads the accent's choice index.
    ///
    /// - `context`: the pane.
    /// - Returns: the choice index.
    fn boundAccent(context: *anyopaque) i64 {
        const self: *Self = @ptrCast(@alignCast(context));
        return self.settings.accentChoice();
    }

    /// Keeps the accent a choice index names.
    ///
    /// - `context`: the pane.
    /// - `index`: the choice index; clamped.
    fn bindAccent(context: *anyopaque, index: i64) void {
        const self: *Self = @ptrCast(@alignCast(context));
        const accent = views.Accent.atChoice(index);
        if (self.settings.accent == accent) return;
        self.settings.accent = accent;
        self.changed();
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

    /// How many times the app was told a choice changed.
    saves: u32 = 0,

    /// Counts a change, as an app would save its settings.
    ///
    /// - `self`: the probe.
    fn save(self: *Self) void {
        self.saves += 1;
    }
};

test "the appearance pane read and keep the settings, clamped, and report only a change" {
    var settings: views.AppearanceSettings = .{};
    var probe: TestSupport = .{};
    var pane: AppearancePane = .{ .settings = &settings, .on_change = views.Callback.init(TestSupport, &probe, TestSupport.save) };
    const appearance = pane.appearanceBinding();
    const family = pane.familyBinding();
    const accent = pane.accentBinding();
    try std.testing.expectEqual(@as(i64, 0), appearance.get());
    try std.testing.expectEqual(@as(i64, 0), family.get());
    // Orange, the default, is the first accent after the family's own.
    try std.testing.expectEqual(@as(i64, 1), accent.get());

    // The choices already made change nothing.
    appearance.set(0);
    family.set(-5);
    accent.set(1);
    try std.testing.expectEqual(@as(u32, 0), probe.saves);

    appearance.set(2);
    family.set(99);
    accent.set(0);
    try std.testing.expectEqual(@as(u32, 3), probe.saves);
    try std.testing.expectEqual(views.Appearance.dark, settings.appearance);
    try std.testing.expectEqual(renderer.ThemeFamily.all[renderer.ThemeFamily.all.len - 1], settings.theme);
    try std.testing.expectEqual(@as(?views.Accent, null), settings.accent);
    try std.testing.expectEqual(@as(i64, 2), appearance.get());
    try std.testing.expectEqual(@as(i64, renderer.ThemeFamily.all.len - 1), family.get());
    try std.testing.expectEqual(@as(i64, 0), accent.get());

    // Past the end is the last; the same again is no change.
    accent.set(99);
    accent.set(views.Accent.all.len);
    try std.testing.expectEqual(@as(?views.Accent, .graphite), settings.accent);
    try std.testing.expectEqual(@as(u32, 4), probe.saves);

    // The macOS look: clamped, kept, reported once.
    const look = pane.macosLookBinding();
    try std.testing.expectEqual(@as(i64, 0), look.get());
    look.set(99);
    try std.testing.expectEqual(renderer.MacosLook.flat, settings.macos_look);
    look.set(2);
    try std.testing.expectEqual(@as(u32, 5), probe.saves);

    // Without a callback the choice is still kept.
    pane.on_change = null;
    appearance.set(1);
    try std.testing.expectEqual(views.Appearance.light, settings.appearance);
}

test "the appearance note says what the window draws in" {
    var settings: views.AppearanceSettings = .{};
    var pane: AppearancePane = .{ .settings = &settings };
    const window = try views.TestWindow.create(std.testing.allocator);
    defer window.destroy();
    window.begin(renderer.MacosTheme.dark);
    defer window.end();
    try std.testing.expectEqualStrings("Follows the system: draws dark now.", pane.note());
    settings.appearance = .light;
    try std.testing.expectEqualStrings("Always draws light.", pane.note());
}

test "the appearance section draws both pickers in a form, and a tap is kept and reported" {
    var settings: views.AppearanceSettings = .{};
    var probe: TestSupport = .{};
    var pane: AppearancePane = .{ .settings = &settings, .on_change = views.Callback.init(TestSupport, &probe, TestSupport.save) };
    const window = try views.TestWindow.create(std.testing.allocator);
    defer window.destroy();
    window.begin(renderer.MacosTheme.light);
    const form = views.Form(.{pane.section()});
    window.end();
    var frame = try window.render(form, 520, 320);
    defer frame.deinit();
    // Three appearances, five families, the family's own accent and eight
    // more, and macOS's look picker take taps.
    try std.testing.expectEqual(@as(usize, views.Appearance.all.len + renderer.ThemeFamily.all.len + views.Accent.all.len + 1 + 1), window.hits.items.len);
    for (window.hits.items) |hit| try std.testing.expect(hit.rect.maxX() <= 520 and hit.rect.maxY() <= 320);
    // The Appearance row sits above the Theme row: its hits are the topmost,
    // Auto leftmost and Dark rightmost.
    var top: f32 = std.math.inf(f32);
    for (window.hits.items) |hit| top = @min(top, hit.rect.y);
    var auto = window.hits.items[0].rect;
    var dark = auto;
    var row: usize = 0;
    for (window.hits.items) |hit| {
        if (hit.rect.y > top + 1) continue;
        if (row == 0 or hit.rect.x < auto.x) auto = hit.rect;
        if (row == 0 or hit.rect.x > dark.x) dark = hit.rect;
        row += 1;
    }
    try std.testing.expectEqual(views.Appearance.all.len, row);
    // Auto is already chosen: nothing to save.
    try std.testing.expect(window.tap(.{ .x = auto.midX(), .y = auto.midY() }));
    try std.testing.expectEqual(@as(u32, 0), probe.saves);
    try std.testing.expect(window.tap(.{ .x = dark.midX(), .y = dark.midY() }));
    try std.testing.expectEqual(views.Appearance.dark, settings.appearance);
    try std.testing.expectEqual(@as(u32, 1), probe.saves);
}

test "the appearance page's contrast toggle and Restore Defaults keep the settings and report a change" {
    var settings: views.AppearanceSettings = .{ .theme = .kde, .accent = .blue };
    var probe: TestSupport = .{};
    var pane: AppearancePane = .{ .settings = &settings, .on_change = views.Callback.init(TestSupport, &probe, TestSupport.save), .defaults = views.AppearanceSettings.defaultsIn(.mui) };
    const contrast = pane.contrastBinding();
    try std.testing.expect(!contrast.get());
    contrast.set(false);
    try std.testing.expectEqual(@as(u32, 0), probe.saves);
    contrast.set(true);
    try std.testing.expect(settings.high_contrast and contrast.get());
    try std.testing.expectEqual(@as(u32, 1), probe.saves);
    pane.restoreDefaults();
    try std.testing.expectEqual(views.AppearanceSettings.defaultsIn(.mui), settings);
    try std.testing.expectEqual(@as(u32, 2), probe.saves);
    pane.restoreDefaults();
    try std.testing.expectEqual(@as(u32, 2), probe.saves);
    const window = try views.TestWindow.create(std.testing.allocator);
    defer window.destroy();
    window.begin(renderer.MacosTheme.light);
    defer window.end();
    try std.testing.expectEqualStrings("Appearance", pane.tab().label);
}

test "the appearance page draws every row's controls, the macOS look only for macOS, and Restore Defaults" {
    var settings: views.AppearanceSettings = .{ .accent = .green };
    var probe: TestSupport = .{};
    var pane: AppearancePane = .{ .settings = &settings, .on_change = views.Callback.init(TestSupport, &probe, TestSupport.save) };
    const window = try views.TestWindow.create(std.testing.allocator);
    defer window.destroy();
    window.begin(renderer.MacosTheme.light);
    const macos_page = pane.page();
    window.end();
    var frame = try window.render(macos_page, 560, 520);
    defer frame.deinit();
    // Three appearances, the toggle, five families, the family's own accent
    // and eight more, macOS's look picker and Restore Defaults.
    const macos_hits = views.Appearance.all.len + 1 + renderer.ThemeFamily.all.len + views.Accent.all.len + 1 + 1 + 1;
    try std.testing.expectEqual(macos_hits, window.hits.items.len);
    // The lowest tap is Restore Defaults: it puts back the defaults.
    var lowest = window.hits.items[0].rect;
    for (window.hits.items) |hit| if (hit.rect.y > lowest.y) {
        lowest = hit.rect;
    };
    try std.testing.expect(window.tap(.{ .x = lowest.midX(), .y = lowest.midY() }));
    try std.testing.expectEqual(views.AppearanceSettings{}, settings);
    try std.testing.expectEqual(@as(u32, 1), probe.saves);

    settings.theme = .kde;
    window.begin(renderer.MacosTheme.light);
    const kde_page = pane.page();
    window.end();
    var kde_frame = try window.render(kde_page, 560, 520);
    defer kde_frame.deinit();
    try std.testing.expectEqual(macos_hits - 1, window.hits.items.len);
}
