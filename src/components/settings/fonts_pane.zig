//! A Settings sheet's Fonts page over an app's `FontSettings`: the family
//! pickers' and size steppers' bindings, which tell the app when a choice
//! changed so it can save, and the page itself.

const std = @import("std");
const log = std.log.scoped(.ziggui_fonts_pane);
const mod = @import("module.zig");
const renderer = @import("renderer");
const views = @import("views");

/// Binds a Fonts page's pickers and steppers to an app's `FontSettings` and
/// draws the page, calling `on_change` after a choice changed the settings,
/// so the app saves them. The app owns it at a stable address, as the
/// bindings point at it.
pub const FontsPane = struct {
    const Self = @This();

    /// The settings the pickers and steppers read and set; app-owned, outliving the pane.
    settings: *views.FontSettings,

    /// Called after a choice changed the settings (never for the one already made); null for none.
    on_change: ?views.Callback = null,

    /// What Restore Defaults puts back.
    defaults: views.FontSettings = .{},

    /// The interface's family, as its picker binds it: its index in
    /// `FontRegistry.namesAlloc`, clamped as it is set.
    ///
    /// - `self`: the pane.
    /// - Returns: the binding.
    pub fn uiFamilyBinding(self: *Self) renderer.Binding(i64) {
        return .{ .context = self, .get_fn = Self.boundUiFamily, .set_fn = Self.bindUiFamily };
    }

    /// The monospaced family, as its picker binds it: its index in
    /// `FontRegistry.monospacedNamesAlloc`, clamped as it is set.
    ///
    /// - `self`: the pane.
    /// - Returns: the binding.
    pub fn monoFamilyBinding(self: *Self) renderer.Binding(i64) {
        return .{ .context = self, .get_fn = Self.boundMonoFamily, .set_fn = Self.bindMonoFamily };
    }

    /// The interface's size in whole points, as its stepper binds it, kept in range.
    ///
    /// - `self`: the pane.
    /// - Returns: the binding.
    pub fn uiSizeBinding(self: *Self) renderer.Binding(i64) {
        return .{ .context = self, .get_fn = Self.boundUiSize, .set_fn = Self.bindUiSize };
    }

    /// The monospaced size in whole points, as its stepper binds it, kept in range.
    ///
    /// - `self`: the pane.
    /// - Returns: the binding.
    pub fn monoSizeBinding(self: *Self) renderer.Binding(i64) {
        return .{ .context = self, .get_fn = Self.boundMonoSize, .set_fn = Self.bindMonoSize };
    }

    /// The Interface row: the family's pop-up and the size's stepper over a preview.
    ///
    /// - `self`: the pane.
    /// - Returns: the `LabeledContent` row, "Interface:".
    pub fn interfaceRow(self: *Self) views.View {
        const scope = views.BuildScope.shared();
        const shown = self.settings.validated();
        return mod.SettingsFontRow(.{
            .label = "Interface:",
            .family = self.uiFamilyBinding(),
            .names = mod.SettingsFontFamily.any.names(scope.allocator()) catch @panic("oom"),
            .family_help = "The family the window's text draws in",
            .size = self.uiSizeBinding(),
            .min_size = views.FontSettings.min_size,
            .max_size = views.FontSettings.max_size,
            .size_help = "The size of body text; every other text style scales with it",
            .face = .{ .name = shown.ui_family, .size = shown.ui_size },
        });
    }

    /// The Monospaced row: the family's pop-up and the size's stepper over a preview.
    ///
    /// - `self`: the pane.
    /// - Returns: the `LabeledContent` row, "Monospaced:".
    pub fn monospacedRow(self: *Self) views.View {
        const scope = views.BuildScope.shared();
        const shown = self.settings.validated();
        return mod.SettingsFontRow(.{
            .label = "Monospaced:",
            .family = self.monoFamilyBinding(),
            .names = mod.SettingsFontFamily.monospaced.names(scope.allocator()) catch @panic("oom"),
            .family_help = "The family code, diffs and editors draw in",
            .size = self.monoSizeBinding(),
            .min_size = views.FontSettings.min_size,
            .max_size = views.FontSettings.max_size,
            .size_help = "The size of code, diffs and editors",
            .face = .{ .name = shown.mono_family, .size = shown.mono_size },
            .monospaced = true,
        });
    }

    /// The Fonts section of a Settings page's `Form`: the Interface row,
    /// then the Monospaced row.
    ///
    /// - `self`: the pane.
    /// - Returns: the `Section`.
    pub fn section(self: *Self) views.View {
        return views.Section(.{ self.interfaceRow(), self.monospacedRow() });
    }

    /// The Fonts page of a Settings sheet: the Interface and Monospaced
    /// rows, then Restore Defaults.
    ///
    /// - `self`: the pane.
    /// - Returns: the page's `Form`.
    pub fn page(self: *Self) views.View {
        return views.Form(.{
            self.section(),
            views.Section(.{
                mod.SettingsRestoreRow(views.Callback.init(Self, self, Self.restoreDefaults), self.settings.same(self.defaults), "Put both families and sizes back as they first were"),
            }),
        });
    }

    /// The Fonts page as a Settings tab (`Settings`' toolbar).
    ///
    /// - `self`: the pane.
    /// - Returns: the tab, "Fonts", its icon a letter.
    pub fn tab(self: *Self) views.Tab {
        return .{ .label = "Fonts", .icon = .type, .content = self.page(), .help = "The interface's and the monospaced text's families and sizes" };
    }

    /// Puts the settings back to `defaults`, telling the app when they changed.
    ///
    /// - `self`: the pane.
    pub fn restoreDefaults(self: *Self) void {
        if (self.settings.same(self.defaults)) return;
        self.settings.* = self.defaults;
        self.changed();
    }

    /// Tells the app a choice changed the settings.
    ///
    /// - `self`: the pane.
    fn changed(self: *const Self) void {
        if (self.on_change) |callback| callback.call();
    }

    /// Reads the interface family's index.
    ///
    /// - `context`: the pane.
    /// - Returns: the index; 0 (the bundled sans) for a name no family has.
    fn boundUiFamily(context: *anyopaque) i64 {
        const self: *Self = @ptrCast(@alignCast(context));
        return mod.SettingsFontFamily.any.indexOf(self.settings.ui_family);
    }

    /// Keeps the interface family an index names.
    ///
    /// - `context`: the pane.
    /// - `index`: the index; clamped.
    fn bindUiFamily(context: *anyopaque, index: i64) void {
        const self: *Self = @ptrCast(@alignCast(context));
        const name = mod.SettingsFontFamily.any.nameAt(index) orelse return;
        if (std.mem.eql(u8, self.settings.ui_family, name)) return;
        self.settings.ui_family = name;
        self.changed();
    }

    /// Reads the monospaced family's index.
    ///
    /// - `context`: the pane.
    /// - Returns: the index; 0 (the bundled mono) for a name not among them.
    fn boundMonoFamily(context: *anyopaque) i64 {
        const self: *Self = @ptrCast(@alignCast(context));
        return mod.SettingsFontFamily.monospaced.indexOf(self.settings.mono_family);
    }

    /// Keeps the monospaced family an index names.
    ///
    /// - `context`: the pane.
    /// - `index`: the index; clamped.
    fn bindMonoFamily(context: *anyopaque, index: i64) void {
        const self: *Self = @ptrCast(@alignCast(context));
        const name = mod.SettingsFontFamily.monospaced.nameAt(index) orelse return;
        if (std.mem.eql(u8, self.settings.mono_family, name)) return;
        self.settings.mono_family = name;
        self.changed();
    }

    /// Reads the interface's size in whole points.
    ///
    /// - `context`: the pane.
    /// - Returns: the size.
    fn boundUiSize(context: *anyopaque) i64 {
        const self: *Self = @ptrCast(@alignCast(context));
        return @intFromFloat(@round(self.settings.size(.interface)));
    }

    /// Keeps the interface's size.
    ///
    /// - `context`: the pane.
    /// - `points`: the size; kept in range.
    fn bindUiSize(context: *anyopaque, points: i64) void {
        const self: *Self = @ptrCast(@alignCast(context));
        if (self.settings.setSize(.interface, @floatFromInt(points))) self.changed();
    }

    /// Reads the monospaced size in whole points.
    ///
    /// - `context`: the pane.
    /// - Returns: the size.
    fn boundMonoSize(context: *anyopaque) i64 {
        const self: *Self = @ptrCast(@alignCast(context));
        return @intFromFloat(@round(self.settings.size(.monospaced)));
    }

    /// Keeps the monospaced size.
    ///
    /// - `context`: the pane.
    /// - `points`: the size; kept in range.
    fn bindMonoSize(context: *anyopaque, points: i64) void {
        const self: *Self = @ptrCast(@alignCast(context));
        if (self.settings.setSize(.monospaced, @floatFromInt(points))) self.changed();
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

test "the fonts pane read and keep the families and sizes, clamped, and report only a change" {
    var settings: views.FontSettings = .{};
    var probe: TestSupport = .{};
    var pane: FontsPane = .{ .settings = &settings, .on_change = views.Callback.init(TestSupport, &probe, TestSupport.save) };
    const window = try views.TestWindow.create(std.testing.allocator);
    defer window.destroy();
    window.begin(renderer.MacosTheme.light);
    defer window.end();

    const ui_family = pane.uiFamilyBinding();
    const mono_family = pane.monoFamilyBinding();
    const ui_size = pane.uiSizeBinding();
    const mono_size = pane.monoSizeBinding();
    try std.testing.expectEqual(@as(i64, 0), ui_family.get());
    try std.testing.expectEqual(@as(i64, 0), mono_family.get());
    try std.testing.expectEqual(@as(i64, 13), ui_size.get());
    try std.testing.expectEqual(@as(i64, 12), mono_size.get());

    // The choices already made change nothing.
    ui_family.set(-3);
    mono_family.set(9);
    ui_size.set(13);
    try std.testing.expectEqual(@as(u32, 0), probe.saves);

    ui_family.set(1);
    try std.testing.expectEqualStrings(renderer.FontRegistry.bundled_mono, settings.ui_family);
    ui_size.set(40);
    try std.testing.expectEqual(views.FontSettings.max_size, settings.ui_size);
    mono_size.set(2);
    try std.testing.expectEqual(views.FontSettings.min_size, settings.mono_size);
    try std.testing.expectEqual(@as(u32, 3), probe.saves);

    pane.restoreDefaults();
    try std.testing.expect(settings.same(.{}));
    try std.testing.expectEqual(@as(u32, 4), probe.saves);
    pane.restoreDefaults();
    try std.testing.expectEqual(@as(u32, 4), probe.saves);
    try std.testing.expectEqualStrings("Fonts", pane.tab().label);
}

test "the fonts page draws both pickers and steppers and Restore Defaults, which a tap runs" {
    var settings: views.FontSettings = .{ .ui_size = 16 };
    var probe: TestSupport = .{};
    var pane: FontsPane = .{ .settings = &settings, .on_change = views.Callback.init(TestSupport, &probe, TestSupport.save) };
    const window = try views.TestWindow.create(std.testing.allocator);
    defer window.destroy();
    window.begin(renderer.MacosTheme.light);
    const page = pane.page();
    window.end();
    var frame = try window.render(page, 620, 320);
    defer frame.deinit();
    try std.testing.expect(window.hits.items.len >= 5);
    var lowest = window.hits.items[0].rect;
    for (window.hits.items) |hit| if (hit.rect.y > lowest.y) {
        lowest = hit.rect;
    };
    try std.testing.expect(window.tap(.{ .x = lowest.midX(), .y = lowest.midY() }));
    try std.testing.expect(settings.same(.{}));
    try std.testing.expectEqual(@as(u32, 1), probe.saves);
}
