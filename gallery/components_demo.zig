//! The Forms & Settings section's component and window cards and their state:
//! the Editing pane over an
//! editor's settings of its own, a small editor drawn in them, the Settings
//! window in place and in a sheet, and the rows every pane shares. The
//! Appearance, Fonts and Power panes, bound to the gallery's own settings,
//! are the gallery's cards (`Gallery.appearancePaneCard`, …), drawn through
//! `paneCard` here.

const std = @import("std");
const log = std.log.scoped(.ziggui_gallery_components_demo);
const gallery = @import("module.zig");
const ziggui = @import("ziggui");

/// The sample the Editing card's editor shows.
const editor_sample =
    \\fn main() void {
    \\    const greeting = "Hello, components";
    \\    std.debug.print("{s}\n", .{greeting});
    \\}
;

/// The gallery's panes the Settings window's tabs are made of, bound to the
/// gallery's own settings: a choice there redraws the whole window.
pub const SettingsPanes = struct {
    const Self = @This();

    /// The gallery's appearance, as its theme switchers choose it.
    appearance: *ziggui.AppearancePane,

    /// The gallery's fonts, which every section's content draws in.
    fonts: *ziggui.FontsPane,

    /// The gallery's screensaver and sleep, applied as they change.
    power: *ziggui.PowerPane,
};

/// What Forms & Settings' Editing, Settings window and rows cards keep.
pub const ComponentsDemo = struct {
    const Self = @This();

    /// The Editing card's names.
    pub const editing_names = "ziggui.EditingPane · EditingPane.page · EditingPane.section · EditingPane.tab · ziggui.EditingColor · ziggui.TextEditorSettings";

    /// The Settings window card's names.
    pub const window_names = "ziggui.SettingsWindow · ziggui.SettingsSheet · ziggui.SettingsWindowState · AppearancePane.tab · FontsPane.tab · EditingPane.tab · PowerPane.tab";

    /// The rows card's names.
    pub const rows_names = "ziggui.SettingsNote · ziggui.SettingsFontRow · ziggui.SettingsFontRowOptions · ziggui.SettingsFontFamily · ziggui.SettingsRestoreRow · ziggui.SettingsPaneShape";

    /// Each pane card's options' titles: the whole page, or the section a page of the app's own holds.
    const shown_titles = [_][]const u8{ "Page", "Section" };

    /// The rows card's font row's smallest size.
    const rows_min_size: f32 = 9;
    /// The rows card's font row's largest size.
    const rows_max_size: f32 = 24;
    /// The rows card's font row's size at first.
    const rows_default_size: i64 = 13;

    /// The Appearance card's choice of `shown_titles`.
    appearance_shown: ziggui.State(i64),

    /// The Fonts card's choice of `shown_titles`.
    fonts_shown: ziggui.State(i64),

    /// The Editing card's choice of `shown_titles`.
    editing_shown: ziggui.State(i64),

    /// The Power card's choice of `shown_titles`.
    power_shown: ziggui.State(i64),

    /// The Editing card's editor settings: its own, not the Text Editor section's.
    editing: ziggui.TextEditorSettings = .{},

    /// The Editing card's pane over `editing`, kept so its disclosure stays
    /// open; its pointer set again each frame, as the gallery moves after `init`.
    editing_pane: ?ziggui.EditingPane = null,

    /// The Editing card's editor, drawn in `editing`.
    preview: ziggui.TextFieldState,

    /// The Editing card's editor's scroll.
    preview_scroll: ziggui.ScrollState = .{},

    /// The Settings window card's selected tab, sheet and width.
    window: ziggui.SettingsWindowState = .{ .width = 580 },

    /// The Settings window's own General tab: reopen the last session's windows.
    reopen: ziggui.State(bool),

    /// The rows card's option, which its note explains.
    rows_option: ziggui.State(bool),

    /// The rows card's font row's family, its index among the registered families.
    rows_family: ziggui.State(i64),

    /// The rows card's font row's size in points.
    rows_size: ziggui.State(i64),

    /// The section's state, the Editing card's editor holding its sample.
    ///
    /// - `allocator`: backs the states and the editor.
    /// - Returns: the demo; propagates allocation failure.
    pub fn init(allocator: std.mem.Allocator) !Self {
        log.debug("{s}:{d} :: {s}", .{ @src().file, @src().line, @src().fn_name });
        var preview = ziggui.TextFieldState.init(allocator);
        errdefer preview.deinit();
        try preview.setText(editor_sample);
        const self = Self{
            .appearance_shown = ziggui.State(i64).init(allocator, 0),
            .fonts_shown = ziggui.State(i64).init(allocator, 0),
            .editing_shown = ziggui.State(i64).init(allocator, 0),
            .power_shown = ziggui.State(i64).init(allocator, 0),
            .preview = preview,
            .reopen = ziggui.State(bool).init(allocator, true),
            .rows_option = ziggui.State(bool).init(allocator, false),
            .rows_family = ziggui.State(i64).init(allocator, 0),
            .rows_size = ziggui.State(i64).init(allocator, rows_default_size),
        };
        return self;
    }

    /// Frees the states and the editor.
    ///
    /// - `self`: the demo.
    pub fn deinit(self: *Self) void {
        self.rows_size.deinit();
        self.rows_family.deinit();
        self.rows_option.deinit();
        self.reopen.deinit();
        self.preview.deinit();
        self.power_shown.deinit();
        self.editing_shown.deinit();
        self.fonts_shown.deinit();
        self.appearance_shown.deinit();
    }

    /// A pane's card: its page or its section, as the options choose, or
    /// both while every state shows, each named, with what the card adds
    /// under them.
    ///
    /// - `theme`: the theme drawn in.
    /// - `title`: the card's headline.
    /// - `names`: everything the card can show, as code names it.
    /// - `pane_name`: the pane's type, as code writes it ("AppearancePane").
    /// - `shown`: the card's choice of page or section.
    /// - `page`: the pane's page.
    /// - `section`: the pane's section, in a `Form`.
    /// - `extra`: what the card shows under the pane, or null.
    /// - Returns: the card.
    pub fn paneCard(theme: ziggui.Theme, title: []const u8, names: []const u8, pane_name: []const u8, shown: *ziggui.State(i64), page: ziggui.View, section: ziggui.View, extra: ?ziggui.View) ziggui.View {
        const allocator = ziggui.BuildScope.shared().allocator();
        const page_name = allocator.print("{s}.page", .{pane_name}) catch @panic("oom");
        const section_name = allocator.print("{s}.section", .{pane_name}) catch @panic("oom");
        const options = gallery.Card.options(.{ziggui.Picker(shown.binding(), &shown_titles).pickerStyle(.segmented)});
        const tail = extra orelse ziggui.Empty();
        if (!gallery.CardDisplay.shared().showsEvery(names)) {
            const chosen = if (shown.get() == 1) gallery.Card.sample(theme, section_name, section) else gallery.Card.sample(theme, page_name, page);
            return gallery.Card.viewWith(theme, title, names, options, ziggui.VStack(.{ chosen, tail }).spacing(12).alignment(.leading));
        }
        const every = ziggui.VStack(.{
            gallery.Card.state(theme, shown_titles[0], gallery.Card.sample(theme, page_name, page)),
            gallery.Card.state(theme, shown_titles[1], gallery.Card.sample(theme, section_name, section)),
            tail,
        }).spacing(16).alignment(.leading).frameMaxWidth();
        return gallery.Card.viewWith(theme, title, names, options, every);
    }

    /// The Editing card: `EditingPane` over the card's own editor settings,
    /// over a small editor drawn in them.
    ///
    /// - `self`: the demo, at a stable address while drawn.
    /// - `theme`: the theme drawn in.
    /// - Returns: the card.
    pub fn editingCard(self: *Self, theme: ziggui.Theme) ziggui.View {
        const pane = self.editingPane();
        const editor = self.editing.apply(ziggui.TextEditor(&self.preview, &self.preview_scroll, self.editing.line_numbers)).frameMaxWidth().frameHeight(96);
        return Self.paneCard(theme, "EditingPane: an app's Editing page over its editor's settings, drawn in the editor under it", editing_names, "EditingPane", &self.editing_shown, pane.page(), ziggui.Form(.{pane.section()}), gallery.Card.sample(theme, "TextEditorSettings.apply", editor));
    }

    /// The Settings window card: `SettingsWindow` in place over a custom
    /// General tab and the four panes, the gallery's own three among them,
    /// and a button presenting it in a sheet (`SettingsSheet`).
    ///
    /// - `self`: the demo, at a stable address while drawn.
    /// - `theme`: the theme drawn in.
    /// - `panes`: the gallery's panes.
    /// - Returns: the card.
    pub fn windowCard(self: *Self, theme: ziggui.Theme, panes: SettingsPanes) ziggui.View {
        const tabs = self.windowTabs(panes);
        const in_place = ziggui.SettingsWindow(&self.window, tabs)
            .background(theme.colors.window_background)
            .cornerRadius(10)
            .border(theme.colors.separator, theme.metrics.hairline);
        const trigger = ziggui.HStack(.{
            ziggui.Button("Present in a sheet", ziggui.Callback.init(ziggui.SettingsWindowState, &self.window, ziggui.SettingsWindowState.present)).help("Show these settings in a sheet, as an app's Settings window opens"),
            ziggui.Spacer(),
        });
        return gallery.Card.view(theme, "SettingsWindow: the panes' tabs beside an app's own, in place or in a sheet", window_names, ziggui.VStack(.{
            ziggui.HStack(.{ ziggui.Spacer(), in_place, ziggui.Spacer() }).frameMaxWidth(),
            ziggui.SettingsSheet(trigger, &self.window, tabs),
        }).spacing(12));
    }

    /// The rows card: the rows a pane is made of, over the card's own state.
    ///
    /// - `self`: the demo, at a stable address while drawn.
    /// - `theme`: the theme drawn in.
    /// - Returns: the card.
    pub fn rowsCard(self: *Self, theme: ziggui.Theme) ziggui.View {
        const scope = ziggui.BuildScope.shared();
        const registry = ziggui.FontRegistry.shared();
        const family_index: usize = @intCast(std.math.clamp(self.rows_family.get(), 0, @as(i64, @intCast(registry.familyCount() - 1))));
        const size: f32 = @floatFromInt(std.math.clamp(self.rows_size.get(), @as(i64, @intFromFloat(rows_min_size)), @as(i64, @intFromFloat(rows_max_size))));
        return gallery.Card.view(theme, "The rows every pane shares: a note under a control, a font row, Restore Defaults", rows_names, ziggui.Form(.{
            ziggui.Section(.{
                ziggui.LabeledContent("Option:", ziggui.VStack(.{
                    ziggui.Toggle("Keep the last window's place", self.rows_option.binding()).help("A control a note explains"),
                    ziggui.SettingsNote("A note says what a control does, wrapped to the row, in the secondary color."),
                }).spacing(4).alignment(.leading)),
                ziggui.SettingsFontRow(.{
                    .label = "Font:",
                    .family = self.rows_family.binding(),
                    .names = registry.namesAlloc(scope.allocator()) catch @panic("oom"),
                    .family_help = "The family the preview draws in",
                    .size = self.rows_size.binding(),
                    .min_size = rows_min_size,
                    .max_size = rows_max_size,
                    .size_help = "The size the preview draws at",
                    .face = .{ .name = registry.familyName(family_index) orelse ziggui.FontRegistry.bundled_sans, .size = size },
                }),
            }),
            ziggui.Section(.{
                ziggui.SettingsRestoreRow(ziggui.Callback.init(Self, self, Self.restoreRows), self.rowsAtDefaults(), "Put the option, the family and the size back as they first were"),
            }),
        }));
    }

    /// The Settings window's tabs: the app's own General, then Appearance,
    /// Fonts, Editing and Power.
    ///
    /// - `self`: the demo.
    /// - `panes`: the gallery's panes.
    /// - Returns: the tabs, in the build arena.
    fn windowTabs(self: *Self, panes: SettingsPanes) []const ziggui.Tab {
        const general = ziggui.Form(.{
            ziggui.Section(.{
                ziggui.LabeledContent("Startup:", ziggui.VStack(.{
                    ziggui.Toggle("Reopen windows from the last session", self.reopen.binding()).help("Open the documents you had open when you quit, where they were"),
                    ziggui.SettingsNote("Documents open when you quit open again, where they were."),
                }).spacing(4).alignment(.leading)),
            }),
        });
        return ziggui.BuildScope.shared().allocator().dupe(ziggui.Tab, &.{
            .{ .label = "General", .icon = .settings, .content = general, .help = "Startup: the app's own page beside the panes" },
            panes.appearance.tab(),
            panes.fonts.tab(),
            self.editingPane().tab(),
            panes.power.tab(),
        }) catch @panic("oom");
    }

    /// The Editing card's pane over `editing`, made where the demo is now.
    ///
    /// - `self`: the demo.
    /// - Returns: the pane, at a stable address for this frame.
    fn editingPane(self: *Self) *ziggui.EditingPane {
        if (self.editing_pane) |*pane| {
            pane.settings = &self.editing;
        } else {
            self.editing_pane = .{ .settings = &self.editing };
        }
        return &self.editing_pane.?;
    }

    /// Whether the rows card's option, family and size are as they first were.
    ///
    /// - `self`: the demo.
    /// - Returns: true at the defaults.
    fn rowsAtDefaults(self: *const Self) bool {
        return !self.rows_option.get() and self.rows_family.get() == 0 and self.rows_size.get() == rows_default_size;
    }

    /// Puts the rows card's option, family and size back.
    ///
    /// - `self`: the demo.
    fn restoreRows(self: *Self) void {
        self.rows_option.set(false);
        self.rows_family.set(0);
        self.rows_size.set(rows_default_size);
    }
};

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    _ = gallery;
}

test "the rows card's Restore Defaults puts its option, family and size back" {
    var demo = try ComponentsDemo.init(std.testing.allocator);
    defer demo.deinit();
    try std.testing.expect(demo.rowsAtDefaults());
    demo.rows_option.set(true);
    demo.rows_size.set(20);
    try std.testing.expect(!demo.rowsAtDefaults());
    demo.restoreRows();
    try std.testing.expect(demo.rowsAtDefaults());
}

test "the editing pane keeps its disclosure across frames, its settings the demo's" {
    var demo = try ComponentsDemo.init(std.testing.allocator);
    defer demo.deinit();
    demo.editingPane().colors_expanded = true;
    const pane = demo.editingPane();
    try std.testing.expect(pane.colors_expanded);
    try std.testing.expectEqual(&demo.editing, pane.settings);
}
