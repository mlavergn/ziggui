//! A Settings sheet's Power row and page over an app's `PowerSettings`: the
//! screensaver's and sleep's toggles, which apply each change at once and
//! tell the app so it can save, and the page with Restore Defaults.

const std = @import("std");
const log = std.log.scoped(.ziggui_power_pane);
const mod = @import("module.zig");
const renderer = @import("renderer");
const views = @import("views");

/// Binds the Allow screensaver and Allow sleep toggles, both on by default,
/// to an app's `PowerSettings` and draws them as a Settings page's row
/// (`row`) or section (`section`), or a whole Power page with Restore
/// Defaults (`page`, `tab`): each change goes to `PowerAssertions.apply` at
/// once, then `on_change` is called, so the app saves. While the screensaver
/// is not allowed, sleep is not either (`PowerSettings.effective`): its
/// toggle reads off and is disabled, its own choice kept for when the
/// screensaver is allowed again. The app owns it at a stable address, as
/// the bindings point at it.
pub const PowerPane = struct {
    const Self = @This();

    /// The settings the toggles read and set; app-owned, outliving the pane.
    settings: *views.PowerSettings,

    /// Called after a toggle changed the settings (never for the choice already made); null for none.
    on_change: ?views.Callback = null,

    /// What Restore Defaults puts back.
    defaults: views.PowerSettings = .{},

    /// Whether the screensaver is allowed, as its toggle binds it.
    ///
    /// - `self`: the pane.
    /// - Returns: the binding.
    pub fn screensaverBinding(self: *Self) renderer.Binding(bool) {
        return .{ .context = self, .get_fn = Self.boundScreensaver, .set_fn = Self.bindScreensaver };
    }

    /// Whether sleep is allowed, as its toggle binds it: off while the
    /// screensaver is not allowed, whatever sleep's own choice.
    ///
    /// - `self`: the pane.
    /// - Returns: the binding.
    pub fn sleepBinding(self: *Self) renderer.Binding(bool) {
        return .{ .context = self, .get_fn = Self.boundSleep, .set_fn = Self.bindSleep };
    }

    /// The row: both toggles, sleep's disabled while the screensaver is not
    /// allowed, over a line saying a toggle turned off holds only while the
    /// app is open.
    ///
    /// - `self`: the pane.
    /// - Returns: the `LabeledContent` row, "While open:".
    pub fn row(self: *Self) views.View {
        const held_by_screensaver = !self.settings.allow_screensaver;
        return views.LabeledContent("While open:", views.VStack(.{
            views.Toggle("Allow screensaver", self.screensaverBinding()).help("Let the screensaver start and the display sleep as the system says; off, the app keeps them away while it is open"),
            views.Toggle("Allow sleep", self.sleepBinding()).disabled(held_by_screensaver)
                .help(if (held_by_screensaver) "The computer stays awake while the screensaver is kept away" else "Let the computer sleep as the system says; off, the app keeps it awake while it is open"),
            mod.SettingsNote("Turned off, each is kept away only while the app is open."),
        }).spacing(8).alignment(.leading));
    }

    /// The row as a `Form`'s section of its own.
    ///
    /// - `self`: the pane.
    /// - Returns: the `Section`.
    pub fn section(self: *Self) views.View {
        return views.Section(.{self.row()});
    }

    /// The Power page of a Settings sheet: the row, then Restore Defaults.
    ///
    /// - `self`: the pane.
    /// - Returns: the page's `Form`.
    pub fn page(self: *Self) views.View {
        return views.Form(.{
            self.section(),
            views.Section(.{
                mod.SettingsRestoreRow(views.Callback.init(Self, self, Self.restoreDefaults), self.settings.same(self.defaults), "Allow the screensaver and sleep again, as at first"),
            }),
        });
    }

    /// The Power page as a Settings tab (`Settings`' toolbar).
    ///
    /// - `self`: the pane.
    /// - Returns: the tab, "Power", its icon a charging battery.
    pub fn tab(self: *Self) views.Tab {
        return .{ .label = "Power", .icon = .batteryCharging, .content = self.page(), .help = "Whether the screensaver and sleep may come while the app is open" };
    }

    /// Puts the settings back to `defaults`, applying them and telling the
    /// app when they changed.
    ///
    /// - `self`: the pane.
    pub fn restoreDefaults(self: *Self) void {
        if (self.settings.same(self.defaults)) return;
        self.settings.* = self.defaults;
        self.changed();
    }

    /// Applies the settings and tells the app they changed.
    ///
    /// - `self`: the pane.
    fn changed(self: *const Self) void {
        views.PowerAssertions.apply(self.settings.*);
        if (self.on_change) |callback| callback.call();
    }

    /// Reads whether the screensaver is allowed.
    ///
    /// - `context`: the pane.
    /// - Returns: the choice.
    fn boundScreensaver(context: *anyopaque) bool {
        const self: *Self = @ptrCast(@alignCast(context));
        return self.settings.allow_screensaver;
    }

    /// Keeps whether the screensaver is allowed.
    ///
    /// - `context`: the pane.
    /// - `allow`: the choice.
    fn bindScreensaver(context: *anyopaque, allow: bool) void {
        const self: *Self = @ptrCast(@alignCast(context));
        if (self.settings.allow_screensaver == allow) return;
        self.settings.allow_screensaver = allow;
        self.changed();
    }

    /// Reads whether sleep is allowed, the screensaver's choice included.
    ///
    /// - `context`: the pane.
    /// - Returns: the choice, as held.
    fn boundSleep(context: *anyopaque) bool {
        const self: *Self = @ptrCast(@alignCast(context));
        return self.settings.effective().allow_sleep;
    }

    /// Keeps whether sleep is allowed; nothing while the screensaver is not,
    /// as its toggle is disabled then.
    ///
    /// - `context`: the pane.
    /// - `allow`: the choice.
    fn bindSleep(context: *anyopaque, allow: bool) void {
        const self: *Self = @ptrCast(@alignCast(context));
        if (!self.settings.allow_screensaver or self.settings.allow_sleep == allow) return;
        self.settings.allow_sleep = allow;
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

    /// How many times the app was told a toggle changed.
    saves: u32 = 0,

    /// Counts a change, as an app would save its settings.
    ///
    /// - `self`: the probe.
    fn save(self: *Self) void {
        self.saves += 1;
    }
};

test "the power pane start allowed, apply and report each change, no sleep while no screensaver" {
    defer views.PowerAssertions.apply(.{});
    var settings: views.PowerSettings = .{};
    var probe: TestSupport = .{};
    var pane: PowerPane = .{ .settings = &settings, .on_change = views.Callback.init(TestSupport, &probe, TestSupport.save) };
    const screensaver = pane.screensaverBinding();
    const sleep = pane.sleepBinding();
    try std.testing.expect(screensaver.get());
    try std.testing.expect(sleep.get());

    // The choice already made changes nothing.
    screensaver.set(true);
    try std.testing.expectEqual(@as(u32, 0), probe.saves);

    sleep.set(false);
    try std.testing.expect(settings.same(.{ .allow_sleep = false }));
    try std.testing.expect(views.PowerAssertions.current().same(settings));
    sleep.set(true);
    screensaver.set(false);
    try std.testing.expectEqual(@as(u32, 3), probe.saves);
    try std.testing.expect(!sleep.get());
    // Held by the screensaver: sleep's own choice stays as it was.
    sleep.set(true);
    try std.testing.expectEqual(@as(u32, 3), probe.saves);
    try std.testing.expect(settings.allow_sleep);
    screensaver.set(true);
    try std.testing.expect(sleep.get());
    try std.testing.expect(views.PowerAssertions.current().same(.{}));
}

test "the power page's Restore Defaults allows both again, applied and reported once" {
    defer views.PowerAssertions.apply(.{});
    var settings: views.PowerSettings = .{ .allow_screensaver = false, .allow_sleep = false };
    var probe: TestSupport = .{};
    var pane: PowerPane = .{ .settings = &settings, .on_change = views.Callback.init(TestSupport, &probe, TestSupport.save) };
    views.PowerAssertions.apply(settings);
    const window = try views.TestWindow.create(std.testing.allocator);
    defer window.destroy();
    window.begin(renderer.MacosTheme.light);
    const page = pane.page();
    window.end();
    var frame = try window.render(page, 520, 240);
    defer frame.deinit();
    // The lowest hit is Restore Defaults.
    var lowest = window.hits.items[0].rect;
    for (window.hits.items) |hit| if (hit.rect.y > lowest.y) {
        lowest = hit.rect;
    };
    try std.testing.expect(window.tap(.{ .x = lowest.midX(), .y = lowest.midY() }));
    try std.testing.expect(settings.same(.{}));
    try std.testing.expect(views.PowerAssertions.current().same(.{}));
    try std.testing.expectEqual(@as(u32, 1), probe.saves);
    pane.restoreDefaults();
    try std.testing.expectEqual(@as(u32, 1), probe.saves);
    window.begin(renderer.MacosTheme.light);
    defer window.end();
    try std.testing.expectEqualStrings("Power", pane.tab().label);
}

test "the power row draws both toggles, sleep's disabled while the screensaver is not allowed" {
    defer views.PowerAssertions.apply(.{});
    var settings: views.PowerSettings = .{};
    var pane: PowerPane = .{ .settings = &settings };
    const window = try views.TestWindow.create(std.testing.allocator);
    defer window.destroy();
    for ([_]bool{ true, false }) |allowed| {
        settings.allow_screensaver = allowed;
        window.begin(renderer.MacosTheme.light);
        const view = views.Form(.{pane.section()});
        window.end();
        var frame = try window.render(view, 520, 200);
        defer frame.deinit();
        var toggles: usize = 0;
        for (window.hits.items) |hit| {
            if (hit.action != .toggle) continue;
            if (toggles == 1) try std.testing.expectEqual(!allowed, hit.disabled);
            toggles += 1;
        }
        try std.testing.expectEqual(@as(usize, 2), toggles);
    }
}
