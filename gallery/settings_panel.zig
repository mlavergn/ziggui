//! The Settings panel (`SettingsPanel`): an app's settings as `ziggui.Settings` draws them,
//! shown in place and in a sheet, and the state its pages bind to.

const std = @import("std");
const log = std.log.scoped(.ziggui_gallery_settings_panel);
const gallery = @import("module.zig");
const ziggui = @import("ziggui");

/// Where the General page opens files.
const open_options = [_][]const u8{ "New window", "Current window" };

/// The Advanced page's log levels.
const log_options = [_][]const u8{ "Errors", "Warnings", "Info", "Debug" };

/// The Settings panel: an app's settings, as `ziggui.Settings` draws them
/// over two pages of the app's own, shown in place (`ziggui.SettingsWindow`)
/// and presented in a sheet (`ziggui.SettingsSheet`), and the state its pages
/// bind to. The Settings window card after it builds the same over
/// ready-made panes.
pub const SettingsPanel = struct {
    const Self = @This();

    /// The card's names.
    pub const names = "ziggui.Settings · ziggui.Form · ziggui.Section · ziggui.LabeledContent · ziggui.Toggle · ziggui.Picker";

    /// The selected page, whether the sheet is presented, and the width.
    window: ziggui.SettingsWindowState = .{},

    /// General: reopen the last session's windows.
    reopen: ziggui.State(bool),

    /// General: check for updates.
    check_updates: ziggui.State(bool),

    /// General: include beta releases (only while checking for updates).
    beta_updates: ziggui.State(bool),

    /// General: where files open (`open_options`).
    open_in: ziggui.State(i64),

    /// General: send anonymous crash reports.
    crash_reports: ziggui.State(bool),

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
            .reopen = ziggui.State(bool).init(allocator, true),
            .check_updates = ziggui.State(bool).init(allocator, true),
            .beta_updates = ziggui.State(bool).init(allocator, false),
            .open_in = ziggui.State(i64).init(allocator, 0),
            .crash_reports = ziggui.State(bool).init(allocator, false),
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
        self.crash_reports.deinit();
        self.open_in.deinit();
        self.beta_updates.deinit();
        self.check_updates.deinit();
        self.reopen.deinit();
    }

    /// The Settings panel: the settings drawn as a window would show them,
    /// and a button that presents them in a sheet.
    ///
    /// - `self`: the panel.
    /// - `theme`: the theme this frame draws with.
    /// - Returns: the panel's view.
    pub fn panel(self: *Self, theme: ziggui.Theme) ziggui.View {
        const tokens = ziggui.BuildScope.shared().tokens();
        const window = ziggui.SettingsWindow(&self.window, self.tabs())
            .background(theme.colors.window_background)
            .cornerRadius(10)
            .border(theme.colors.separator, theme.metrics.hairline);
        const trigger = ziggui.HStack(.{
            ziggui.Button("Present in a sheet", ziggui.Callback.init(ziggui.SettingsWindowState, &self.window, ziggui.SettingsWindowState.present)).help("Show these settings in a sheet, as an app's Settings window opens"),
            ziggui.Spacer(),
        });
        // The sheet's pages are built only while it is presented: the
        // settings are a whole tree of forms.
        const sheet_tabs: []const ziggui.Tab = if (self.window.presented) self.tabs() else &.{};
        return ziggui.VStack(.{
            ziggui.HStack(.{ ziggui.Spacer(), window, ziggui.Spacer() }).frameMaxWidth(),
            gallery.CardName.shared().view(names, tokens.secondary_label),
            ziggui.SettingsSheet(trigger, &self.window, sheet_tabs),
        }).spacing(12);
    }

    /// The settings' pages: General and Advanced.
    ///
    /// - `self`: the panel.
    /// - Returns: the tabs, in the build arena.
    fn tabs(self: *Self) []const ziggui.Tab {
        return ziggui.BuildScope.shared().allocator().dupe(ziggui.Tab, &.{
            .{ .label = "General", .icon = .settings, .content = self.generalPage(), .help = "Startup, updates, files and crash reports" },
            .{ .label = "Advanced", .icon = .slidersHorizontal, .content = self.advancedPage(), .help = "Logging and how the window draws" },
        }) catch @panic("oom");
    }

    /// The General page.
    ///
    /// - `self`: the panel.
    /// - Returns: the page.
    fn generalPage(self: *Self) ziggui.View {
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
            ziggui.Section(.{
                ziggui.LabeledContent("Open files in:", ziggui.Picker(self.open_in.binding(), &open_options).help("Whether a file you open goes in a new window or the current one")),
            }),
            ziggui.Section(.{
                ziggui.LabeledContent("", ziggui.VStack(.{
                    ziggui.Toggle("Send anonymous crash reports", self.crash_reports.binding()).help("Send a report when the app crashes, so the fault can be fixed"),
                    Self.help("Reports hold no file names or contents."),
                }).spacing(4).alignment(.leading)),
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

test "settings panel: Present in a sheet presents the settings, and Done dismisses them" {
    var panel = SettingsPanel.init(std.testing.allocator);
    defer panel.deinit();
    const window = try ziggui.TestWindow.create(std.testing.allocator);
    defer window.destroy();
    window.begin(ziggui.MacosTheme.light);
    const closed = panel.panel(ziggui.MacosTheme.light);
    window.end();
    var closed_frame = try window.render(closed, 600, 900);
    defer closed_frame.deinit();
    try std.testing.expectEqual(@as(usize, 0), window.overlays.items.len);
    // The button is the panel's last tap region, under the settings and their names.
    const button = window.hits.items[window.hits.items.len - 1].rect;
    try std.testing.expect(window.tap(.{ .x = button.midX(), .y = button.midY() }));
    try std.testing.expect(panel.window.presented);

    window.begin(ziggui.MacosTheme.light);
    const open = panel.panel(ziggui.MacosTheme.light);
    window.end();
    var open_frame = try window.render(open, 600, 900);
    defer open_frame.deinit();
    try std.testing.expectEqual(@as(usize, 1), window.overlays.items.len);
    // The sheet's Done is the frame's last tap region, drawn over everything.
    const done = window.hits.items[window.hits.items.len - 1].rect;
    try std.testing.expect(window.tap(.{ .x = done.midX(), .y = done.midY() }));
    try std.testing.expect(!panel.window.presented);
}

test "settings panel: beta releases are offered only while updates are checked" {
    var panel = SettingsPanel.init(std.testing.allocator);
    defer panel.deinit();
    const window = try ziggui.TestWindow.create(std.testing.allocator);
    defer window.destroy();
    for ([_]bool{ true, false }) |checking| {
        panel.check_updates.set(checking);
        window.begin(ziggui.MacosTheme.light);
        const view = ziggui.SettingsWindow(&panel.window, panel.tabs());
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
