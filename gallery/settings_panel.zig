const std = @import("std");
const log = std.log.scoped(.ziggui_gallery_settings_panel);
const gallery = @import("module.zig");
const ziggui = @import("ziggui");

/// Where the General page opens files.
const open_options = [_][]const u8{ "New window", "Current window" };

/// The Editing page's indent widths.
const indent_options = [_][]const u8{ "2 spaces", "4 spaces", "Tabs" };

/// The Advanced page's log levels.
const log_options = [_][]const u8{ "Errors", "Warnings", "Info", "Debug" };

/// The Settings panel: an app's settings, as `ziggui.Settings` draws them,
/// shown in place and presented in a sheet, and the state its pages bind to.
pub const SettingsPanel = struct {
    const Self = @This();

    /// The selected page.
    tab: ziggui.State(i64),

    /// Whether the settings are presented in a sheet.
    show_sheet: ziggui.State(bool),

    /// General: reopen the last session's windows.
    reopen: ziggui.State(bool),

    /// General: check for updates.
    check_updates: ziggui.State(bool),

    /// General: include beta releases (only while checking for updates).
    beta_updates: ziggui.State(bool),

    /// General: the appearance, a `ziggui.Appearance`'s index.
    appearance: ziggui.State(i64),

    /// General: where files open (`open_options`).
    open_in: ziggui.State(i64),

    /// General: send anonymous crash reports.
    crash_reports: ziggui.State(bool),

    /// Editing: show line numbers.
    line_numbers: ziggui.State(bool),

    /// Editing: wrap long lines.
    wrap_lines: ziggui.State(bool),

    /// Editing: the indent width (`indent_options`).
    indent: ziggui.State(i64),

    /// Editing: trim trailing spaces on save.
    trim_spaces: ziggui.State(bool),

    /// Advanced: the log level (`log_options`).
    log_level: ziggui.State(i64),

    /// Advanced: draw with the GPU.
    gpu: ziggui.State(bool),

    /// Constructs the panel's state, on the General page.
    ///
    /// - `allocator`: allocator for the states.
    /// - Returns: the panel.
    pub fn init(allocator: std.mem.Allocator) Self {
        log.debug("{s}:{d} :: {s}", .{ @src().file, @src().line, @src().fn_name });
        const self = Self{
            .tab = ziggui.State(i64).init(allocator, 0),
            .show_sheet = ziggui.State(bool).init(allocator, false),
            .reopen = ziggui.State(bool).init(allocator, true),
            .check_updates = ziggui.State(bool).init(allocator, true),
            .beta_updates = ziggui.State(bool).init(allocator, false),
            .appearance = ziggui.State(i64).init(allocator, 0),
            .open_in = ziggui.State(i64).init(allocator, 0),
            .crash_reports = ziggui.State(bool).init(allocator, false),
            .line_numbers = ziggui.State(bool).init(allocator, true),
            .wrap_lines = ziggui.State(bool).init(allocator, false),
            .indent = ziggui.State(i64).init(allocator, 1),
            .trim_spaces = ziggui.State(bool).init(allocator, true),
            .log_level = ziggui.State(i64).init(allocator, 1),
            .gpu = ziggui.State(bool).init(allocator, true),
        };
        return self;
    }

    /// Releases the panel's state.
    ///
    /// - `self`: the panel.
    pub fn deinit(self: *Self) void {
        self.gpu.deinit();
        self.log_level.deinit();
        self.trim_spaces.deinit();
        self.indent.deinit();
        self.wrap_lines.deinit();
        self.line_numbers.deinit();
        self.crash_reports.deinit();
        self.open_in.deinit();
        self.appearance.deinit();
        self.beta_updates.deinit();
        self.check_updates.deinit();
        self.reopen.deinit();
        self.show_sheet.deinit();
        self.tab.deinit();
    }

    /// The Settings panel: the settings drawn as a window would show them,
    /// and a button that presents them in a sheet. Their theme and accent are
    /// the gallery's own, so a choice there redraws the whole window.
    ///
    /// - `self`: the panel.
    /// - `theme`: the theme this frame draws with.
    /// - `family`: the gallery's theme family, its index in `ziggui.ThemeFamily.all`.
    /// - `accent`: the gallery's accent, its choice index (`ziggui.Accent.atChoice`).
    /// - `macos_look`: the gallery's macOS look, its index in `ziggui.MacosLook.all`.
    /// - `power`: the gallery's power controls, for the Power page; what it chooses holds for the gallery.
    /// - Returns: the panel's view.
    pub fn panel(self: *Self, theme: ziggui.Theme, family: ziggui.Binding(i64), accent: ziggui.Binding(i64), macos_look: ziggui.Binding(i64), power: *ziggui.PowerControls) ziggui.View {
        const tokens = ziggui.BuildScope.shared().tokens();
        const window = self.settings(family, accent, macos_look, power)
            .frameWidth(500)
            .background(theme.colors.window_background)
            .cornerRadius(10)
            .border(theme.colors.separator, theme.metrics.hairline);
        // Built only while presented: the settings are a whole tree of forms.
        const sheet = if (self.show_sheet.get()) ziggui.VStack(.{
            self.settings(family, accent, macos_look, power),
            ziggui.HStack(.{
                ziggui.Spacer(),
                ziggui.ButtonRoled("Done", .prominent, ziggui.Callback.init(Self, self, Self.closeSheet)).help("Close the settings; every change is already kept"),
            }).paddingInsets(.{ .leading = 20, .bottom = 16, .trailing = 20 }),
        }).spacing(0).frameWidth(500) else ziggui.Empty();
        return ziggui.VStack(.{
            ziggui.HStack(.{ ziggui.Spacer(), window, ziggui.Spacer() }).frameMaxWidth(),
            gallery.CardName.shared().view("ziggui.Settings · ziggui.Form · ziggui.Section · ziggui.LabeledContent · ziggui.Toggle · ziggui.AppearancePicker · ziggui.ThemePicker · PowerControls.tab", tokens.secondary_label),
            ziggui.HStack(.{
                ziggui.Button("Present in a sheet", ziggui.Callback.init(Self, self, Self.openSheet)).help("Show these settings in a sheet, as an app's Settings window opens"),
                ziggui.Spacer(),
            }).sheet(self.show_sheet.binding(), sheet),
        }).spacing(12);
    }

    /// The settings: General, Editing, Power and Advanced pages.
    ///
    /// - `self`: the panel.
    /// - `family`: the theme family's index, for the General page's theme picker.
    /// - `accent`: the accent's choice index, for the same picker.
    /// - `macos_look`: the macOS look's index, for the General page's look picker.
    /// - `power`: the power controls, whose tab is the Power page.
    /// - Returns: the settings view.
    fn settings(self: *Self, family: ziggui.Binding(i64), accent: ziggui.Binding(i64), macos_look: ziggui.Binding(i64), power: *ziggui.PowerControls) ziggui.View {
        const tabs = ziggui.BuildScope.shared().allocator().dupe(ziggui.Tab, &.{
            .{ .label = "General", .icon = .settings, .content = self.generalPage(family, accent, macos_look), .help = "Startup, updates, appearance and theme" },
            .{ .label = "Editing", .icon = .pencilLine, .content = self.editingPage(), .help = "Line numbers, wrapping, indentation and saving" },
            power.tab(),
            .{ .label = "Advanced", .icon = .slidersHorizontal, .content = self.advancedPage(), .help = "Logging and how the window draws" },
        }) catch @panic("oom");
        return ziggui.Settings(self.tab.binding(), tabs);
    }

    /// The General page.
    ///
    /// - `self`: the panel.
    /// - `family`: the theme family's index, for the theme picker.
    /// - `accent`: the accent's choice index, for the theme picker.
    /// - `macos_look`: the macOS look's index, for its picker while the family is macOS.
    /// - Returns: the page.
    fn generalPage(self: *Self, family: ziggui.Binding(i64), accent: ziggui.Binding(i64), macos_look: ziggui.Binding(i64)) ziggui.View {
        // The theme rows: the look picker only while the family is macOS, as `AppearanceControls.section` shows it.
        const allocator = ziggui.BuildScope.shared().allocator();
        const look_names = allocator.alloc([]const u8, ziggui.MacosLook.all.len) catch @panic("oom");
        for (ziggui.MacosLook.all, look_names) |look, *name| name.* = look.displayName();
        const theme_rows = allocator.alloc(ziggui.View, 4) catch @panic("oom");
        theme_rows[0] = ziggui.LabeledContent("Appearance:", ziggui.VStack(.{
            ziggui.AppearancePicker(self.appearance.binding()).help("Draw light, dark, or as the system does"),
            Self.help(self.appearanceHelp()),
        }).spacing(4).alignment(.leading));
        theme_rows[1] = ziggui.LabeledContent("Theme:", ziggui.ThemePicker(family, accent).help("The look the window takes, and its accent color"));
        const last_family: i64 = ziggui.ThemeFamily.all.len - 1;
        const shows_look = ziggui.ThemeFamily.all[@intCast(std.math.clamp(family.get(), 0, last_family))] == .macos;
        theme_rows[2] = ziggui.LabeledContent("macOS look:", ziggui.Picker(macos_look, look_names).help("Draw as this Mac does, or always as Liquid Glass or flat"));
        theme_rows[if (shows_look) 3 else 2] = ziggui.LabeledContent("Open files in:", ziggui.Picker(self.open_in.binding(), &open_options).help("Whether a file you open goes in a new window or the current one"));
        const shown_rows: []const ziggui.View = theme_rows[0..if (shows_look) 4 else 3];
        return ziggui.Form(.{
            ziggui.Section(.{
                ziggui.LabeledContent("Startup:", ziggui.VStack(.{
                    ziggui.Toggle("Reopen windows from the last session", self.reopen.binding()).help("Open the documents you had open when you quit, where they were"),
                    Self.help("Documents open when you quit open again, where they were."),
                }).spacing(4).alignment(.leading)),
                ziggui.LabeledContent("Updates:", ziggui.VStack(.{
                    ziggui.Toggle("Check for updates automatically", self.check_updates.binding()).help("Look for a new version once a day, and offer it when there is one"),
                    // Disabled, its hint says why.
                    ziggui.Toggle("Include beta releases", self.beta_updates.binding()).disabled(!self.check_updates.get())
                        .help(if (self.check_updates.get()) "Offer beta versions too; they may be less stable" else "Turn on automatic updates to include beta releases"),
                }).spacing(8).alignment(.leading)),
            }),
            ziggui.Section(shown_rows),
            ziggui.Section(.{
                ziggui.LabeledContent("", ziggui.VStack(.{
                    ziggui.Toggle("Send anonymous crash reports", self.crash_reports.binding()).help("Send a report when the app crashes, so the fault can be fixed"),
                    Self.help("Reports hold no file names or contents."),
                }).spacing(4).alignment(.leading)),
            }),
        });
    }

    /// What the chosen appearance draws in (`Appearance.resolved`), the
    /// window's own scheme standing in for the system's.
    ///
    /// - `self`: the panel.
    /// - Returns: the help line, in the build arena.
    fn appearanceHelp(self: *const Self) []const u8 {
        const appearance = ziggui.Appearance.at(self.appearance.get());
        const system = ziggui.BuildScope.shared().theme().scheme;
        const scheme = appearance.resolved(system);
        const name = if (scheme == .dark) "dark" else "light";
        const allocator = ziggui.BuildScope.shared().allocator();
        return (if (appearance == .automatic)
            allocator.print("Follows the system: draws {s} now.", .{name})
        else
            allocator.print("Always draws {s}.", .{name})) catch @panic("oom");
    }

    /// The Editing page.
    ///
    /// - `self`: the panel.
    /// - Returns: the page.
    fn editingPage(self: *Self) ziggui.View {
        return ziggui.Form(.{
            ziggui.Section(.{
                ziggui.LabeledContent("Show:", ziggui.VStack(.{
                    ziggui.Toggle("Line numbers", self.line_numbers.binding()).help("Number each line in the margin"),
                    ziggui.Toggle("Wrap long lines", self.wrap_lines.binding()).help("Wrap a line wider than the editor onto the next row, rather than scroll sideways"),
                }).spacing(8).alignment(.leading)),
                ziggui.LabeledContent("Indent with:", ziggui.Picker(self.indent.binding(), &indent_options).help("What Tab inserts: spaces, or a tab character")),
            }),
            ziggui.Section(.{
                ziggui.LabeledContent("On save:", ziggui.Toggle("Trim trailing spaces", self.trim_spaces.binding()).help("Remove spaces at the ends of lines each time a file is saved")),
            }),
        });
    }

    /// The Advanced page.
    ///
    /// - `self`: the panel.
    /// - Returns: the page.
    fn advancedPage(self: *Self) ziggui.View {
        return ziggui.Form(.{
            ziggui.Section(.{
                ziggui.LabeledContent("Log level:", ziggui.Picker(self.log_level.binding(), &log_options).help("How much the app writes to its log")),
                ziggui.LabeledContent("Rendering:", ziggui.VStack(.{
                    ziggui.Toggle("Draw with the GPU", self.gpu.binding()).help("Draw the window on the graphics card; off, it draws in software"),
                    Self.help("Off, the window draws in software: slower, the same pixels."),
                }).spacing(4).alignment(.leading)),
            }),
        });
    }

    /// Presents the settings in a sheet.
    ///
    /// - `self`: the panel.
    fn openSheet(self: *Self) void {
        self.show_sheet.set(true);
    }

    /// Dismisses the sheet.
    ///
    /// - `self`: the panel.
    fn closeSheet(self: *Self) void {
        self.show_sheet.set(false);
    }

    /// A control's help: smaller and secondary, under it.
    ///
    /// - `text`: the help.
    /// - Returns: the view.
    fn help(text: []const u8) ziggui.View {
        return ziggui.Text(text).font(.callout).foregroundStyle(ziggui.BuildScope.shared().tokens().secondary_label);
    }
};

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    _ = gallery;
}

test "settings panel: the sheet opens and closes" {
    var panel = SettingsPanel.init(std.testing.allocator);
    defer panel.deinit();
    panel.openSheet();
    try std.testing.expect(panel.show_sheet.get());
    panel.closeSheet();
    try std.testing.expect(!panel.show_sheet.get());
}

test "settings panel: beta releases are offered only while updates are checked" {
    var panel = SettingsPanel.init(std.testing.allocator);
    defer panel.deinit();
    const window = try ziggui.TestWindow.create(std.testing.allocator);
    defer window.destroy();
    var family = ziggui.State(i64).init(std.testing.allocator, 0);
    defer family.deinit();
    var accent = ziggui.State(i64).init(std.testing.allocator, 0);
    defer accent.deinit();
    var look = ziggui.State(i64).init(std.testing.allocator, 0);
    defer look.deinit();
    var power_settings: ziggui.PowerSettings = .{};
    var power: ziggui.PowerControls = .{ .settings = &power_settings };
    for ([_]bool{ true, false }) |checking| {
        panel.check_updates.set(checking);
        window.begin(ziggui.MacosTheme.light);
        const view = panel.settings(family.binding(), accent.binding(), look.binding(), &power);
        window.end();
        var frame = try window.render(view, 500, 640);
        defer frame.deinit();
        // The General page's toggles in order: reopen, check, beta, crash reports.
        var toggles: usize = 0;
        for (window.hits.items) |hit| {
            if (hit.action != .toggle) continue;
            if (toggles == 2) try std.testing.expectEqual(!checking, hit.disabled);
            toggles += 1;
        }
        try std.testing.expectEqual(@as(usize, 4), toggles);
    }
}

test "settings panel: the appearance's help says what it draws in" {
    var panel = SettingsPanel.init(std.testing.allocator);
    defer panel.deinit();
    const window = try ziggui.TestWindow.create(std.testing.allocator);
    defer window.destroy();
    window.begin(ziggui.MacosTheme.dark);
    defer window.end();
    try std.testing.expectEqualStrings("Follows the system: draws dark now.", panel.appearanceHelp());
    panel.appearance.set(1);
    try std.testing.expectEqualStrings("Always draws light.", panel.appearanceHelp());
}
