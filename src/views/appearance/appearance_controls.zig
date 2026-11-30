//! A Settings sheet's Appearance section and page over an app's
//! `AppearanceSettings`: the pickers' bindings, which tell the app when a
//! choice changed so it can save, the ready-made rows, and the whole page.

const std = @import("std");
const log = std.log.scoped(.ziggui_appearance_controls);
const mod = @import("module.zig");
const renderer = @import("renderer");

/// Binds `AppearancePicker`, the High contrast toggle, the theme family and
/// accent pickers (`ThemeFamilyChoicesWithContrast` and `AccentPicker`,
/// stacked as `ThemePicker` does, or on rows of their own) and the macOS look's picker to an
/// app's `AppearanceSettings`, and draws them as a Settings page's Appearance
/// section (`section`) or a whole Appearance page with Restore Defaults
/// (`page`, `tab`), calling `on_change` after a choice changed the settings,
/// so the app saves them. The app owns it at a stable address, as the
/// bindings point at it.
pub const AppearanceControls = struct {
    const Self = @This();

    /// The settings the pickers read and set; app-owned, outliving the controls.
    settings: *mod.AppearanceSettings,

    /// Called after a choice changed the settings (never for the one already made); null for none.
    on_change: ?mod.Callback = null,

    /// What Restore Defaults puts back (`AppearanceSettings.defaultsIn` the platform's family).
    defaults: mod.AppearanceSettings = .{},

    /// The appearance, as `AppearancePicker` binds it: its index in `Appearance.all`, clamped as it is set.
    ///
    /// - `self`: the controls.
    /// - Returns: the binding.
    pub fn appearanceBinding(self: *Self) mod.Binding(i64) {
        return .{ .context = self, .get_fn = Self.boundAppearance, .set_fn = Self.bindAppearance };
    }

    /// The theme family, as the theme pickers bind it: its index in `ThemeFamily.all`, clamped as it is set.
    ///
    /// - `self`: the controls.
    /// - Returns: the binding.
    pub fn familyBinding(self: *Self) mod.Binding(i64) {
        return .{ .context = self, .get_fn = Self.boundFamily, .set_fn = Self.bindFamily };
    }

    /// The accent, as `AccentPicker` binds it: its choice index (`Accent.atChoice`), clamped as it is set.
    ///
    /// - `self`: the controls.
    /// - Returns: the binding.
    pub fn accentBinding(self: *Self) mod.Binding(i64) {
        return .{ .context = self, .get_fn = Self.boundAccent, .set_fn = Self.bindAccent };
    }

    /// High contrast, as `contrastRow`'s toggle binds it.
    ///
    /// - `self`: the controls.
    /// - Returns: the binding.
    pub fn contrastBinding(self: *Self) mod.Binding(bool) {
        return .{ .context = self, .get_fn = Self.boundContrast, .set_fn = Self.bindContrast };
    }

    /// The macOS family's look, as `macosLookRow`'s picker binds it: its index in `MacosLook.all`, clamped as it is set.
    ///
    /// - `self`: the controls.
    /// - Returns: the binding.
    pub fn macosLookBinding(self: *Self) mod.Binding(i64) {
        return .{ .context = self, .get_fn = Self.boundMacosLook, .set_fn = Self.bindMacosLook };
    }

    /// What the chosen appearance draws in, the window's own scheme standing
    /// in for the system's: "Follows the system: draws dark now." or
    /// "Always draws light.".
    ///
    /// - `self`: the controls.
    /// - Returns: the note, in the build arena.
    pub fn note(self: *const Self) []const u8 {
        const scope = mod.BuildScope.shared();
        const name = if (self.settings.isDark(scope.theme().scheme)) "dark" else "light";
        return (if (self.settings.appearance == .automatic)
            scope.allocator().print("Follows the system: draws {s} now.", .{name})
        else
            scope.allocator().print("Always draws {s}.", .{name})) catch @panic("oom");
    }

    /// The Appearance row: `AppearancePicker` over its note.
    ///
    /// - `self`: the controls.
    /// - Returns: the `LabeledContent` row, "Appearance:".
    pub fn appearanceRow(self: *Self) mod.View {
        const tokens = mod.BuildScope.shared().tokens();
        return mod.LabeledContent("Appearance:", mod.VStack(.{
            mod.AppearancePicker(self.appearanceBinding()).help("Draw light, dark, or as the system does"),
            mod.WrappedText(self.note()).font(.callout).foregroundStyle(tokens.secondary_label),
        }).spacing(4).alignment(.leading));
    }

    /// The Theme row of the compact section: the families over the accent
    /// swatches, as `ThemePicker` lays them out, the families in high
    /// contrast while it is on (`ThemeFamilyChoicesWithContrast`, `AccentPicker`).
    ///
    /// - `self`: the controls.
    /// - Returns: the `LabeledContent` row, "Theme:".
    pub fn themeRow(self: *Self) mod.View {
        return mod.LabeledContent("Theme:", mod.StackBuilder.make(.vertical, 12, .leading, .{
            mod.ThemeFamilyChoicesWithContrast(self.familyBinding(), self.accentBinding(), self.settings.high_contrast),
            mod.AccentPicker(self.familyBinding(), self.accentBinding()),
        }).help("The look the window takes, and its accent color"));
    }

    /// The Theme row of the Appearance page: the families alone
    /// (`ThemeFamilyChoicesWithContrast`), in high contrast while it is on.
    ///
    /// - `self`: the controls.
    /// - Returns: the `LabeledContent` row, "Theme:".
    pub fn familiesRow(self: *Self) mod.View {
        return mod.LabeledContent("Theme:", mod.ThemeFamilyChoicesWithContrast(self.familyBinding(), self.accentBinding(), self.settings.high_contrast).help("The look the window takes"));
    }

    /// The Accent row: `AccentPicker`, the theme's own accent first.
    ///
    /// - `self`: the controls.
    /// - Returns: the `LabeledContent` row, "Accent:".
    pub fn accentRow(self: *Self) mod.View {
        return mod.LabeledContent("Accent:", mod.AccentPicker(self.familyBinding(), self.accentBinding()).help("The color selections, buttons and links take"));
    }

    /// The Contrast row: a High contrast toggle over its note.
    ///
    /// - `self`: the controls.
    /// - Returns: the `LabeledContent` row, "Contrast:".
    pub fn contrastRow(self: *Self) mod.View {
        const tokens = mod.BuildScope.shared().tokens();
        return mod.LabeledContent("Contrast:", mod.VStack(.{
            mod.Toggle("High contrast", self.contrastBinding()).help("Draw the window's grounds pure black or white and its text the other"),
            mod.WrappedText("Black and white grounds and text; colored text and the theme's chrome kept.").font(.callout).foregroundStyle(tokens.secondary_label),
        }).spacing(4).alignment(.leading));
    }

    /// The macOS Look row: a pop-up of `MacosLook.all`, as the Mac draws,
    /// Liquid Glass or flat.
    ///
    /// - `self`: the controls.
    /// - Returns: the `LabeledContent` row, "macOS look:".
    pub fn macosLookRow(self: *Self) mod.View {
        const names = mod.BuildScope.shared().allocator().alloc([]const u8, renderer.MacosLook.all.len) catch @panic("oom");
        for (renderer.MacosLook.all, names) |look, *name| name.* = look.displayName();
        return mod.LabeledContent("macOS look:", mod.Picker(self.macosLookBinding(), names).help("Draw as this Mac does, or always as Liquid Glass or flat"));
    }

    /// The Appearance section of a Settings page's `Form`: the Appearance
    /// row, then the Theme row, then, while the family is macOS, its look.
    ///
    /// - `self`: the controls.
    /// - Returns: the `Section`.
    pub fn section(self: *Self) mod.View {
        const rows = mod.BuildScope.shared().allocator().alloc(mod.View, 3) catch @panic("oom");
        rows[0] = self.appearanceRow();
        rows[1] = self.themeRow();
        const shown: []const mod.View = if (self.settings.theme == .macos) rows else rows[0..2];
        if (self.settings.theme == .macos) rows[2] = self.macosLookRow();
        return mod.Section(shown);
    }

    /// The Appearance page of a Settings sheet: the Appearance and Contrast
    /// rows, then Theme, Accent and (while the family is macOS) the macOS
    /// look, then Restore Defaults.
    ///
    /// - `self`: the controls.
    /// - Returns: the page's `Form`.
    pub fn page(self: *Self) mod.View {
        const rows = mod.BuildScope.shared().allocator().alloc(mod.View, 3) catch @panic("oom");
        rows[0] = self.familiesRow();
        rows[1] = self.accentRow();
        const shows_look = self.settings.theme == .macos;
        if (shows_look) rows[2] = self.macosLookRow();
        return mod.Form(.{
            mod.Section(.{ self.appearanceRow(), self.contrastRow() }),
            mod.Section(rows[0..if (shows_look) 3 else 2]),
            mod.Section(.{
                mod.LabeledContent("", mod.Button("Restore Defaults", mod.Callback.init(Self, self, Self.restoreDefaults))
                    .disabled(std.meta.eql(self.settings.*, self.defaults))
                    .help("Put the appearance, contrast, theme, accent and look back as they first were")),
            }),
        });
    }

    /// The Appearance page as a Settings tab (`Settings`' toolbar).
    ///
    /// - `self`: the controls.
    /// - Returns: the tab, "Appearance", its icon a palette.
    pub fn tab(self: *Self) mod.Tab {
        return .{ .label = "Appearance", .icon = .palette, .content = self.page(), .help = "Light or dark, contrast, theme and accent" };
    }

    /// Puts the settings back to `defaults`, telling the app when they changed.
    ///
    /// - `self`: the controls.
    pub fn restoreDefaults(self: *Self) void {
        if (std.meta.eql(self.settings.*, self.defaults)) return;
        self.settings.* = self.defaults;
        self.changed();
    }

    /// Tells the app a choice changed the settings.
    ///
    /// - `self`: the controls.
    fn changed(self: *const Self) void {
        if (self.on_change) |callback| callback.call();
    }

    /// Reads the appearance's index.
    ///
    /// - `context`: the controls.
    /// - Returns: the index.
    fn boundAppearance(context: *anyopaque) i64 {
        const self: *Self = @ptrCast(@alignCast(context));
        return self.settings.appearanceIndex();
    }

    /// Keeps the appearance an index names.
    ///
    /// - `context`: the controls.
    /// - `index`: the index; clamped.
    fn bindAppearance(context: *anyopaque, index: i64) void {
        const self: *Self = @ptrCast(@alignCast(context));
        const appearance = mod.Appearance.at(index);
        if (self.settings.appearance == appearance) return;
        self.settings.appearance = appearance;
        self.changed();
    }

    /// Reads high contrast.
    ///
    /// - `context`: the controls.
    /// - Returns: whether it is on.
    fn boundContrast(context: *anyopaque) bool {
        const self: *Self = @ptrCast(@alignCast(context));
        return self.settings.high_contrast;
    }

    /// Keeps high contrast.
    ///
    /// - `context`: the controls.
    /// - `on`: whether it is on.
    fn bindContrast(context: *anyopaque, on: bool) void {
        const self: *Self = @ptrCast(@alignCast(context));
        if (self.settings.high_contrast == on) return;
        self.settings.high_contrast = on;
        self.changed();
    }

    /// Reads the theme family's index.
    ///
    /// - `context`: the controls.
    /// - Returns: the index.
    fn boundFamily(context: *anyopaque) i64 {
        const self: *Self = @ptrCast(@alignCast(context));
        return self.settings.familyIndex();
    }

    /// Keeps the theme family an index names.
    ///
    /// - `context`: the controls.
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
    /// - `context`: the controls.
    /// - Returns: the index.
    fn boundMacosLook(context: *anyopaque) i64 {
        const self: *Self = @ptrCast(@alignCast(context));
        return self.settings.macosLookIndex();
    }

    /// Keeps the macOS look an index names.
    ///
    /// - `context`: the controls.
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
    /// - `context`: the controls.
    /// - Returns: the choice index.
    fn boundAccent(context: *anyopaque) i64 {
        const self: *Self = @ptrCast(@alignCast(context));
        return self.settings.accentChoice();
    }

    /// Keeps the accent a choice index names.
    ///
    /// - `context`: the controls.
    /// - `index`: the choice index; clamped.
    fn bindAccent(context: *anyopaque, index: i64) void {
        const self: *Self = @ptrCast(@alignCast(context));
        const accent = mod.Accent.atChoice(index);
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

test "appearance controls read and keep the settings, clamped, and report only a change" {
    var settings: mod.AppearanceSettings = .{};
    var probe: TestSupport = .{};
    var controls: AppearanceControls = .{ .settings = &settings, .on_change = mod.Callback.init(TestSupport, &probe, TestSupport.save) };
    const appearance = controls.appearanceBinding();
    const family = controls.familyBinding();
    const accent = controls.accentBinding();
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
    try std.testing.expectEqual(mod.Appearance.dark, settings.appearance);
    try std.testing.expectEqual(renderer.ThemeFamily.all[renderer.ThemeFamily.all.len - 1], settings.theme);
    try std.testing.expectEqual(@as(?mod.Accent, null), settings.accent);
    try std.testing.expectEqual(@as(i64, 2), appearance.get());
    try std.testing.expectEqual(@as(i64, renderer.ThemeFamily.all.len - 1), family.get());
    try std.testing.expectEqual(@as(i64, 0), accent.get());

    // Past the end is the last; the same again is no change.
    accent.set(99);
    accent.set(mod.Accent.all.len);
    try std.testing.expectEqual(@as(?mod.Accent, .graphite), settings.accent);
    try std.testing.expectEqual(@as(u32, 4), probe.saves);

    // The macOS look: clamped, kept, reported once.
    const look = controls.macosLookBinding();
    try std.testing.expectEqual(@as(i64, 0), look.get());
    look.set(99);
    try std.testing.expectEqual(renderer.MacosLook.flat, settings.macos_look);
    look.set(2);
    try std.testing.expectEqual(@as(u32, 5), probe.saves);

    // Without a callback the choice is still kept.
    controls.on_change = null;
    appearance.set(1);
    try std.testing.expectEqual(mod.Appearance.light, settings.appearance);
}

test "the appearance note says what the window draws in" {
    var settings: mod.AppearanceSettings = .{};
    var controls: AppearanceControls = .{ .settings = &settings };
    const window = try mod.TestWindow.create(std.testing.allocator);
    defer window.destroy();
    window.begin(renderer.MacosTheme.dark);
    defer window.end();
    try std.testing.expectEqualStrings("Follows the system: draws dark now.", controls.note());
    settings.appearance = .light;
    try std.testing.expectEqualStrings("Always draws light.", controls.note());
}

test "the appearance section draws both pickers in a form, and a tap is kept and reported" {
    var settings: mod.AppearanceSettings = .{};
    var probe: TestSupport = .{};
    var controls: AppearanceControls = .{ .settings = &settings, .on_change = mod.Callback.init(TestSupport, &probe, TestSupport.save) };
    const window = try mod.TestWindow.create(std.testing.allocator);
    defer window.destroy();
    window.begin(renderer.MacosTheme.light);
    const form = mod.Form(.{controls.section()});
    window.end();
    var frame = try window.render(form, 520, 320);
    defer frame.deinit();
    // Three appearances, five families, the family's own accent and eight
    // more, and macOS's look picker take taps.
    try std.testing.expectEqual(@as(usize, mod.Appearance.all.len + renderer.ThemeFamily.all.len + mod.Accent.all.len + 1 + 1), window.hits.items.len);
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
    try std.testing.expectEqual(mod.Appearance.all.len, row);
    // Auto is already chosen: nothing to save.
    try std.testing.expect(window.tap(.{ .x = auto.midX(), .y = auto.midY() }));
    try std.testing.expectEqual(@as(u32, 0), probe.saves);
    try std.testing.expect(window.tap(.{ .x = dark.midX(), .y = dark.midY() }));
    try std.testing.expectEqual(mod.Appearance.dark, settings.appearance);
    try std.testing.expectEqual(@as(u32, 1), probe.saves);
}

test "the appearance page's contrast toggle and Restore Defaults keep the settings and report a change" {
    var settings: mod.AppearanceSettings = .{ .theme = .kde, .accent = .blue };
    var probe: TestSupport = .{};
    var controls: AppearanceControls = .{ .settings = &settings, .on_change = mod.Callback.init(TestSupport, &probe, TestSupport.save), .defaults = mod.AppearanceSettings.defaultsIn(.mui) };
    const contrast = controls.contrastBinding();
    try std.testing.expect(!contrast.get());
    contrast.set(false);
    try std.testing.expectEqual(@as(u32, 0), probe.saves);
    contrast.set(true);
    try std.testing.expect(settings.high_contrast and contrast.get());
    try std.testing.expectEqual(@as(u32, 1), probe.saves);
    controls.restoreDefaults();
    try std.testing.expectEqual(mod.AppearanceSettings.defaultsIn(.mui), settings);
    try std.testing.expectEqual(@as(u32, 2), probe.saves);
    controls.restoreDefaults();
    try std.testing.expectEqual(@as(u32, 2), probe.saves);
    const window = try mod.TestWindow.create(std.testing.allocator);
    defer window.destroy();
    window.begin(renderer.MacosTheme.light);
    defer window.end();
    try std.testing.expectEqualStrings("Appearance", controls.tab().label);
}

test "the appearance page draws every row's controls, the macOS look only for macOS, and Restore Defaults" {
    var settings: mod.AppearanceSettings = .{ .accent = .green };
    var probe: TestSupport = .{};
    var controls: AppearanceControls = .{ .settings = &settings, .on_change = mod.Callback.init(TestSupport, &probe, TestSupport.save) };
    const window = try mod.TestWindow.create(std.testing.allocator);
    defer window.destroy();
    window.begin(renderer.MacosTheme.light);
    const macos_page = controls.page();
    window.end();
    var frame = try window.render(macos_page, 560, 520);
    defer frame.deinit();
    // Three appearances, the toggle, five families, the family's own accent
    // and eight more, macOS's look picker and Restore Defaults.
    const macos_hits = mod.Appearance.all.len + 1 + renderer.ThemeFamily.all.len + mod.Accent.all.len + 1 + 1 + 1;
    try std.testing.expectEqual(macos_hits, window.hits.items.len);
    // The lowest tap is Restore Defaults: it puts back the defaults.
    var lowest = window.hits.items[0].rect;
    for (window.hits.items) |hit| if (hit.rect.y > lowest.y) {
        lowest = hit.rect;
    };
    try std.testing.expect(window.tap(.{ .x = lowest.midX(), .y = lowest.midY() }));
    try std.testing.expectEqual(mod.AppearanceSettings{}, settings);
    try std.testing.expectEqual(@as(u32, 1), probe.saves);

    settings.theme = .kde;
    window.begin(renderer.MacosTheme.light);
    const kde_page = controls.page();
    window.end();
    var kde_frame = try window.render(kde_page, 560, 520);
    defer kde_frame.deinit();
    try std.testing.expectEqual(macos_hits - 1, window.hits.items.len);
}
