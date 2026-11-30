//! A Settings sheet's Fonts page over an app's `FontSettings`: the family
//! pickers' and size steppers' bindings, which tell the app when a choice
//! changed so it can save, and the page itself.

const std = @import("std");
const log = std.log.scoped(.ziggui_font_controls);
const mod = @import("module.zig");
const renderer = @import("renderer");

/// Binds a Fonts page's pickers and steppers to an app's `FontSettings` and
/// draws the page, calling `on_change` after a choice changed the settings,
/// so the app saves them. The app owns it at a stable address, as the
/// bindings point at it.
pub const FontControls = struct {
    const Self = @This();

    /// The settings the controls read and set; app-owned, outliving the controls.
    settings: *mod.FontSettings,

    /// Called after a choice changed the settings (never for the one already made); null for none.
    on_change: ?mod.Callback = null,

    /// What Restore Defaults puts back.
    defaults: mod.FontSettings = .{},

    /// A size stepper's width: its label and chevrons, kept beside the family's pop-up.
    const stepper_width: f32 = 84;

    /// The line each face's preview draws.
    pub const preview_text = "The quick brown fox jumps over the lazy dog 0123456789";

    /// The interface's family, as its picker binds it: its index in
    /// `FontRegistry.namesAlloc`, clamped as it is set.
    ///
    /// - `self`: the controls.
    /// - Returns: the binding.
    pub fn uiFamilyBinding(self: *Self) mod.Binding(i64) {
        return .{ .context = self, .get_fn = Self.boundUiFamily, .set_fn = Self.bindUiFamily };
    }

    /// The monospaced family, as its picker binds it: its index in
    /// `FontRegistry.monospacedNamesAlloc`, clamped as it is set.
    ///
    /// - `self`: the controls.
    /// - Returns: the binding.
    pub fn monoFamilyBinding(self: *Self) mod.Binding(i64) {
        return .{ .context = self, .get_fn = Self.boundMonoFamily, .set_fn = Self.bindMonoFamily };
    }

    /// The interface's size in whole points, as its stepper binds it, kept in range.
    ///
    /// - `self`: the controls.
    /// - Returns: the binding.
    pub fn uiSizeBinding(self: *Self) mod.Binding(i64) {
        return .{ .context = self, .get_fn = Self.boundUiSize, .set_fn = Self.bindUiSize };
    }

    /// The monospaced size in whole points, as its stepper binds it, kept in range.
    ///
    /// - `self`: the controls.
    /// - Returns: the binding.
    pub fn monoSizeBinding(self: *Self) mod.Binding(i64) {
        return .{ .context = self, .get_fn = Self.boundMonoSize, .set_fn = Self.bindMonoSize };
    }

    /// The Interface row: the family's pop-up and the size's stepper over a preview.
    ///
    /// - `self`: the controls.
    /// - Returns: the `LabeledContent` row, "Interface:".
    pub fn interfaceRow(self: *Self) mod.View {
        const scope = mod.BuildScope.shared();
        const names = renderer.FontRegistry.shared().namesAlloc(scope.allocator()) catch @panic("oom");
        const shown = self.settings.validated();
        return mod.LabeledContent("Interface:", mod.VStack(.{
            mod.HStack(.{
                mod.Picker(self.uiFamilyBinding(), names).help("The family the window's text draws in"),
                Self.sizeStepper(self.uiSizeBinding(), shown.ui_size).help("The size of body text; every other text style scales with it"),
            }).spacing(12),
            Self.preview(mod.Text(preview_text).font(.custom(shown.ui_family, shown.ui_size))),
        }).spacing(6).alignment(.leading));
    }

    /// The Monospaced row: the family's pop-up and the size's stepper over a preview.
    ///
    /// - `self`: the controls.
    /// - Returns: the `LabeledContent` row, "Monospaced:".
    pub fn monospacedRow(self: *Self) mod.View {
        const scope = mod.BuildScope.shared();
        const names = renderer.FontRegistry.shared().monospacedNamesAlloc(scope.allocator()) catch @panic("oom");
        const shown = self.settings.validated();
        return mod.LabeledContent("Monospaced:", mod.VStack(.{
            mod.HStack(.{
                mod.Picker(self.monoFamilyBinding(), names).help("The family code, diffs and editors draw in"),
                Self.sizeStepper(self.monoSizeBinding(), shown.mono_size).help("The size of code, diffs and editors"),
            }).spacing(12),
            Self.preview(mod.Text(preview_text).font(.custom(shown.mono_family, shown.mono_size)).monospaced()),
        }).spacing(6).alignment(.leading));
    }

    /// The Fonts page of a Settings sheet: the Interface and Monospaced
    /// rows, then Restore Defaults.
    ///
    /// - `self`: the controls.
    /// - Returns: the page's `Form`.
    pub fn page(self: *Self) mod.View {
        return mod.Form(.{
            mod.Section(.{ self.interfaceRow(), self.monospacedRow() }),
            mod.Section(.{
                mod.LabeledContent("", mod.Button("Restore Defaults", mod.Callback.init(Self, self, Self.restoreDefaults))
                    .disabled(self.settings.same(self.defaults))
                    .help("Put both families and sizes back as they first were")),
            }),
        });
    }

    /// The Fonts page as a Settings tab (`Settings`' toolbar).
    ///
    /// - `self`: the controls.
    /// - Returns: the tab, "Fonts", its icon a letter.
    pub fn tab(self: *Self) mod.Tab {
        return .{ .label = "Fonts", .icon = .type, .content = self.page(), .help = "The interface's and the monospaced text's families and sizes" };
    }

    /// Puts the settings back to `defaults`, telling the app when they changed.
    ///
    /// - `self`: the controls.
    pub fn restoreDefaults(self: *Self) void {
        if (self.settings.same(self.defaults)) return;
        self.settings.* = self.defaults;
        self.changed();
    }

    /// A size's stepper, labeled with the size in points.
    ///
    /// - `value`: the size's binding.
    /// - `points`: the size now.
    /// - Returns: the stepper.
    fn sizeStepper(value: mod.Binding(i64), points: f32) mod.View {
        const label = mod.BuildScope.shared().allocator().print("{d} pt", .{@as(i64, @intFromFloat(@round(points)))}) catch @panic("oom");
        return mod.Stepper(label, value, @intFromFloat(mod.FontSettings.min_size), @intFromFloat(mod.FontSettings.max_size), 1).frameWidth(stepper_width);
    }

    /// A face's preview line, cut at the row's end rather than wrapped.
    ///
    /// - `text`: the line in the face and size.
    /// - Returns: the preview.
    fn preview(text: mod.View) mod.View {
        return text.lineLimit(1).foregroundStyle(mod.BuildScope.shared().tokens().secondary_label);
    }

    /// Tells the app a choice changed the settings.
    ///
    /// - `self`: the controls.
    fn changed(self: *const Self) void {
        if (self.on_change) |callback| callback.call();
    }

    /// Reads the interface family's index.
    ///
    /// - `context`: the controls.
    /// - Returns: the index; 0 (the bundled sans) for a name no family has.
    fn boundUiFamily(context: *anyopaque) i64 {
        const self: *Self = @ptrCast(@alignCast(context));
        return @intCast(renderer.FontRegistry.shared().familyIndex(self.settings.ui_family) orelse 0);
    }

    /// Keeps the interface family an index names.
    ///
    /// - `context`: the controls.
    /// - `index`: the index; clamped.
    fn bindUiFamily(context: *anyopaque, index: i64) void {
        const self: *Self = @ptrCast(@alignCast(context));
        const registry = renderer.FontRegistry.shared();
        const last: i64 = @intCast(registry.familyCount() - 1);
        const name = registry.familyName(@intCast(std.math.clamp(index, 0, last))) orelse return;
        if (std.mem.eql(u8, self.settings.ui_family, name)) return;
        self.settings.ui_family = name;
        self.changed();
    }

    /// Reads the monospaced family's index.
    ///
    /// - `context`: the controls.
    /// - Returns: the index; 0 (the bundled mono) for a name not among them.
    fn boundMonoFamily(context: *anyopaque) i64 {
        const self: *Self = @ptrCast(@alignCast(context));
        return @intCast(renderer.FontRegistry.shared().monospacedIndex(self.settings.mono_family) orelse 0);
    }

    /// Keeps the monospaced family an index names.
    ///
    /// - `context`: the controls.
    /// - `index`: the index; clamped.
    fn bindMonoFamily(context: *anyopaque, index: i64) void {
        const self: *Self = @ptrCast(@alignCast(context));
        const registry = renderer.FontRegistry.shared();
        const last: i64 = @intCast(registry.monospacedCount() - 1);
        const name = registry.monospacedName(@intCast(std.math.clamp(index, 0, last))) orelse return;
        if (std.mem.eql(u8, self.settings.mono_family, name)) return;
        self.settings.mono_family = name;
        self.changed();
    }

    /// Reads the interface's size in whole points.
    ///
    /// - `context`: the controls.
    /// - Returns: the size.
    fn boundUiSize(context: *anyopaque) i64 {
        const self: *Self = @ptrCast(@alignCast(context));
        return @intFromFloat(@round(self.settings.size(.interface)));
    }

    /// Keeps the interface's size.
    ///
    /// - `context`: the controls.
    /// - `points`: the size; kept in range.
    fn bindUiSize(context: *anyopaque, points: i64) void {
        const self: *Self = @ptrCast(@alignCast(context));
        if (self.settings.setSize(.interface, @floatFromInt(points))) self.changed();
    }

    /// Reads the monospaced size in whole points.
    ///
    /// - `context`: the controls.
    /// - Returns: the size.
    fn boundMonoSize(context: *anyopaque) i64 {
        const self: *Self = @ptrCast(@alignCast(context));
        return @intFromFloat(@round(self.settings.size(.monospaced)));
    }

    /// Keeps the monospaced size.
    ///
    /// - `context`: the controls.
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

test "font controls read and keep the families and sizes, clamped, and report only a change" {
    var settings: mod.FontSettings = .{};
    var probe: TestSupport = .{};
    var controls: FontControls = .{ .settings = &settings, .on_change = mod.Callback.init(TestSupport, &probe, TestSupport.save) };
    const window = try mod.TestWindow.create(std.testing.allocator);
    defer window.destroy();
    window.begin(renderer.MacosTheme.light);
    defer window.end();

    const ui_family = controls.uiFamilyBinding();
    const mono_family = controls.monoFamilyBinding();
    const ui_size = controls.uiSizeBinding();
    const mono_size = controls.monoSizeBinding();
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
    try std.testing.expectEqual(mod.FontSettings.max_size, settings.ui_size);
    mono_size.set(2);
    try std.testing.expectEqual(mod.FontSettings.min_size, settings.mono_size);
    try std.testing.expectEqual(@as(u32, 3), probe.saves);

    controls.restoreDefaults();
    try std.testing.expect(settings.same(.{}));
    try std.testing.expectEqual(@as(u32, 4), probe.saves);
    controls.restoreDefaults();
    try std.testing.expectEqual(@as(u32, 4), probe.saves);
    try std.testing.expectEqualStrings("Fonts", controls.tab().label);
}

test "the fonts page draws both pickers and steppers and Restore Defaults, which a tap runs" {
    var settings: mod.FontSettings = .{ .ui_size = 16 };
    var probe: TestSupport = .{};
    var controls: FontControls = .{ .settings = &settings, .on_change = mod.Callback.init(TestSupport, &probe, TestSupport.save) };
    const window = try mod.TestWindow.create(std.testing.allocator);
    defer window.destroy();
    window.begin(renderer.MacosTheme.light);
    const page = controls.page();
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
