//! A Settings sheet's Editing page over an app's `TextEditorSettings`: the
//! editor's faces and sizes, indentation, line ending, gutter, wrapping and
//! colors, each control's binding telling the app when a choice changed so it
//! can save, the ready-made rows, and the whole page.

const std = @import("std");
const log = std.log.scoped(.ziggui_editing_pane);
const mod = @import("module.zig");
const renderer = @import("renderer");
const views = @import("views");

/// One of the colors an `EditingPane` sets: the text, the ground, or one of
/// the `TextEditorColors`, each the theme's while unset.
pub const EditingColor = enum {
    const Self = @This();

    /// `TextEditorSettings.foreground`.
    text,
    /// `TextEditorSettings.background`.
    ground,
    /// `TextEditorColors.caret`.
    caret,
    /// `TextEditorColors.selection`.
    selection,
    /// `TextEditorColors.gutter_background`.
    gutter,
    /// `TextEditorColors.gutter_text`.
    lineNumbers,
    /// `TextEditorColors.current_line`.
    currentLine,
    /// `TextEditorColors.find_match`.
    matches,
    /// `TextEditorColors.find_current`.
    currentMatch,

    /// The editor's own colors, behind the Colors section's disclosure, in order.
    pub const editor = [_]Self{ .caret, .selection, .gutter, .lineNumbers, .currentLine, .matches, .currentMatch };

    /// Each color's title, in the enum's order, as a menu choosing one lists them.
    pub const titles = [_][]const u8{ "Text", "Ground", "Caret", "Selection", "Gutter", "Line numbers", "Current line", "Matches", "Current match" };

    /// The color at an index into `titles`, as a menu over them binds.
    ///
    /// - `index`: the index, clamped to the colors.
    /// - Returns: the color.
    pub fn at(index: i64) Self {
        return @fromBackingInt(@intCast(std.math.clamp(index, 0, titles.len - 1)));
    }

    /// The color's title, without a colon.
    ///
    /// - `self`: the color.
    /// - Returns: the title.
    pub fn title(self: *const Self) []const u8 {
        return titles[@backingInt(self.*)];
    }

    /// The color's row label, its colon included.
    ///
    /// - `self`: the color.
    /// - Returns: the label.
    pub fn label(self: *const Self) []const u8 {
        return switch (self.*) {
            .text => "Text:",
            .ground => "Ground:",
            .caret => "Caret:",
            .selection => "Selection:",
            .gutter => "Gutter:",
            .lineNumbers => "Line numbers:",
            .currentLine => "Current line:",
            .matches => "Matches:",
            .currentMatch => "Current match:",
        };
    }

    /// Where the settings keep the color.
    ///
    /// - `self`: the color.
    /// - `settings`: the editor's settings.
    /// - Returns: the color, null while it is the theme's.
    pub fn slot(self: *const Self, settings: *views.TextEditorSettings) *?renderer.Color {
        return switch (self.*) {
            .text => &settings.foreground,
            .ground => &settings.background,
            .caret => &settings.colors.caret,
            .selection => &settings.colors.selection,
            .gutter => &settings.colors.gutter_background,
            .lineNumbers => &settings.colors.gutter_text,
            .currentLine => &settings.colors.current_line,
            .matches => &settings.colors.find_match,
            .currentMatch => &settings.colors.find_current,
        };
    }

    /// The color a `TextEditor` draws it in while the settings leave it to
    /// the theme, so its picker shows that.
    ///
    /// - `self`: the color.
    /// - Returns: the theme's color for it.
    pub fn themeColor(self: *const Self) renderer.Color {
        const scope = views.BuildScope.shared();
        const colors = scope.theme().colors;
        return switch (self.*) {
            .text => colors.label,
            .ground, .gutter, .currentLine => colors.control_background,
            .caret, .currentMatch => colors.accent,
            .selection => colors.selection,
            .lineNumbers => colors.tertiary_label,
            .matches => scope.tokens().accent_soft,
        };
    }
};

/// What a color row's binding and its Use Theme Color button act on: the
/// pane and which of its colors, made in the build arena each frame.
const EditingColorTarget = struct {
    const Self = @This();

    /// The pane whose settings hold the color.
    pane: *EditingPane,

    /// Which color.
    color: EditingColor,

    /// A target for a pane's color, in the build arena.
    ///
    /// - `pane`: the pane.
    /// - `color`: which color.
    /// - Returns: the target.
    fn make(pane: *EditingPane, color: EditingColor) *Self {
        const target = views.BuildScope.shared().allocator().create(Self) catch @panic("oom");
        target.* = .{ .pane = pane, .color = color };
        return target;
    }

    /// Reads the color: the settings' own, else the theme's.
    ///
    /// - `context`: the target.
    /// - Returns: the color.
    fn bound(context: *anyopaque) renderer.Color {
        const self: *Self = @ptrCast(@alignCast(context));
        return self.color.slot(self.pane.settings).* orelse self.color.themeColor();
    }

    /// Keeps a color as the settings' own.
    ///
    /// - `context`: the target.
    /// - `color`: the color chosen.
    fn bind(context: *anyopaque, color: renderer.Color) void {
        const self: *Self = @ptrCast(@alignCast(context));
        const kept = self.color.slot(self.pane.settings);
        if (kept.*) |held| if (std.meta.eql(held, color)) return;
        kept.* = color;
        self.pane.changed();
    }

    /// Unsets the color, so the editor draws it in the theme's again.
    ///
    /// - `self`: the target.
    fn useTheme(self: *Self) void {
        const kept = self.color.slot(self.pane.settings);
        if (kept.* == null) return;
        kept.* = null;
        self.pane.changed();
    }
};

/// Binds an Editing page's controls to an app's `TextEditorSettings` and
/// draws them as a Settings page's Editing section (`section`: indentation,
/// line ending, gutter and wrapping) or a whole Editing page (`page`, `tab`:
/// the faces, that section, the colors, and Restore Defaults), calling
/// `on_change` after a choice changed the settings, so the app saves them and
/// applies them (`TextEditorSettings.apply`, and `applyTo` for a new
/// document's indentation and line ending; an open document keeps its own).
/// Its color rows want about 580 points of window (a Settings window's
/// `SettingsWindowState.width`). The app owns it at a stable address, as the
/// bindings point at it.
pub const EditingPane = struct {
    const Self = @This();

    /// The settings the controls read and set; app-owned, outliving the pane.
    settings: *views.TextEditorSettings,

    /// Called after a choice changed the settings (never for the one already made); null for none.
    on_change: ?views.Callback = null,

    /// What Restore Defaults puts back.
    defaults: views.TextEditorSettings = .{},

    /// Whether the Colors section shows the editor's own colors (its disclosure open).
    colors_expanded: bool = false,

    /// The line ending pop-up's choices, in `LineEnding`'s order.
    const line_ending_names = [_][]const u8{ "LF: macOS and Linux", "CRLF: Windows" };

    /// The indentation picker's choices, in `IndentationStyle`'s order.
    const indentation_names = [_][]const u8{ "Spaces", "Tabs" };

    /// The indentation picker's width: its two segments, kept beside the width's stepper.
    const indentation_picker_width: f32 = 160;

    /// The indentation width's stepper's width: "16 columns" and its chevrons.
    const indentation_stepper_width: f32 = 112;

    /// Use Theme Color's arrow's size, in points.
    const reset_icon_size: f32 = 14;

    /// The proportional face's family, as its pop-up binds it: its index in
    /// `FontRegistry.namesAlloc`, clamped as it is set.
    ///
    /// - `self`: the pane.
    /// - Returns: the binding.
    pub fn proportionalFamilyBinding(self: *Self) renderer.Binding(i64) {
        return .{ .context = self, .get_fn = Self.boundProportionalFamily, .set_fn = Self.bindProportionalFamily };
    }

    /// The monospaced face's family, as its pop-up binds it: its index in
    /// `FontRegistry.monospacedNamesAlloc`, clamped as it is set.
    ///
    /// - `self`: the pane.
    /// - Returns: the binding.
    pub fn monospacedFamilyBinding(self: *Self) renderer.Binding(i64) {
        return .{ .context = self, .get_fn = Self.boundMonospacedFamily, .set_fn = Self.bindMonospacedFamily };
    }

    /// The proportional face's size in whole points, as its stepper binds it, kept in range.
    ///
    /// - `self`: the pane.
    /// - Returns: the binding.
    pub fn proportionalSizeBinding(self: *Self) renderer.Binding(i64) {
        return .{ .context = self, .get_fn = Self.boundProportionalSize, .set_fn = Self.bindProportionalSize };
    }

    /// The monospaced face's size in whole points, as its stepper binds it, kept in range.
    ///
    /// - `self`: the pane.
    /// - Returns: the binding.
    pub fn monospacedSizeBinding(self: *Self) renderer.Binding(i64) {
        return .{ .context = self, .get_fn = Self.boundMonospacedSize, .set_fn = Self.bindMonospacedSize };
    }

    /// Whether the editor draws in the monospaced face, as its toggle binds it.
    ///
    /// - `self`: the pane.
    /// - Returns: the binding.
    pub fn monospacedBinding(self: *Self) renderer.Binding(bool) {
        return .{ .context = self, .get_fn = Self.boundMonospaced, .set_fn = Self.bindMonospaced };
    }

    /// What Tab inserts, as its picker binds it: its index in `IndentationStyle`, clamped as it is set.
    ///
    /// - `self`: the pane.
    /// - Returns: the binding.
    pub fn indentationStyleBinding(self: *Self) renderer.Binding(i64) {
        return .{ .context = self, .get_fn = Self.boundIndentationStyle, .set_fn = Self.bindIndentationStyle };
    }

    /// A level's width in columns, as its stepper binds it, kept within 1 and `TextIndentation.max_width`.
    ///
    /// - `self`: the pane.
    /// - Returns: the binding.
    pub fn indentationWidthBinding(self: *Self) renderer.Binding(i64) {
        return .{ .context = self, .get_fn = Self.boundIndentationWidth, .set_fn = Self.bindIndentationWidth };
    }

    /// A new document's line ending, as its pop-up binds it: its index in `LineEnding`, clamped as it is set.
    ///
    /// - `self`: the pane.
    /// - Returns: the binding.
    pub fn lineEndingBinding(self: *Self) renderer.Binding(i64) {
        return .{ .context = self, .get_fn = Self.boundLineEnding, .set_fn = Self.bindLineEnding };
    }

    /// Whether the line-number gutter shows, as its toggle binds it.
    ///
    /// - `self`: the pane.
    /// - Returns: the binding.
    pub fn lineNumbersBinding(self: *Self) renderer.Binding(bool) {
        return .{ .context = self, .get_fn = Self.boundLineNumbers, .set_fn = Self.bindLineNumbers };
    }

    /// Whether long lines wrap, as its toggle binds it.
    ///
    /// - `self`: the pane.
    /// - Returns: the binding.
    pub fn softWrapBinding(self: *Self) renderer.Binding(bool) {
        return .{ .context = self, .get_fn = Self.boundSoftWrap, .set_fn = Self.bindSoftWrap };
    }

    /// A color, as its `ColorPicker` binds it: the theme's while unset, kept as the settings' own once set.
    ///
    /// - `self`: the pane.
    /// - `color`: which color.
    /// - Returns: the binding, its context in the build arena.
    pub fn colorBinding(self: *Self, color: EditingColor) renderer.Binding(renderer.Color) {
        return .{ .context = EditingColorTarget.make(self, color), .get_fn = EditingColorTarget.bound, .set_fn = EditingColorTarget.bind };
    }

    /// The Proportional row: the family's pop-up and the size's stepper over a preview.
    ///
    /// - `self`: the pane.
    /// - Returns: the `LabeledContent` row, "Proportional:".
    pub fn proportionalRow(self: *Self) views.View {
        const scope = views.BuildScope.shared();
        const shown = self.settings.validated();
        return mod.SettingsFontRow(.{
            .label = "Proportional:",
            .family = self.proportionalFamilyBinding(),
            .names = mod.SettingsFontFamily.any.names(scope.allocator()) catch @panic("oom"),
            .family_help = "The family the editor draws in while it is not monospaced",
            .size = self.proportionalSizeBinding(),
            .min_size = views.TextEditorSettings.min_size,
            .max_size = views.TextEditorSettings.max_size,
            .size_help = "The proportional face's size",
            .face = .{ .name = shown.proportional_font, .size = shown.proportional_size },
        });
    }

    /// The Monospaced row: the family's pop-up and the size's stepper over a
    /// preview, then the toggle that draws the editor in it.
    ///
    /// - `self`: the pane.
    /// - Returns: the `LabeledContent` row, "Monospaced:", and the toggle's row under it.
    pub fn monospacedRow(self: *Self) views.View {
        const scope = views.BuildScope.shared();
        const shown = self.settings.validated();
        return views.VStack(.{
            mod.SettingsFontRow(.{
                .label = "Monospaced:",
                .family = self.monospacedFamilyBinding(),
                .names = mod.SettingsFontFamily.monospaced.names(scope.allocator()) catch @panic("oom"),
                .family_help = "The family the editor draws in while it is monospaced",
                .size = self.monospacedSizeBinding(),
                .min_size = views.TextEditorSettings.min_size,
                .max_size = views.TextEditorSettings.max_size,
                .size_help = "The monospaced face's size",
                .face = .{ .name = shown.mono_font, .size = shown.mono_size },
                .monospaced = true,
            }),
            views.LabeledContent("", views.Toggle("Draw in the monospaced face", self.monospacedBinding()).help("Draw the editor in the monospaced face; off, in the proportional one")),
        }).spacing(10).alignment(.leading);
    }

    /// The Indentation row: Spaces or Tabs, then a level's width in columns.
    ///
    /// - `self`: the pane.
    /// - Returns: the `LabeledContent` row, "Indent with:".
    pub fn indentationRow(self: *Self) views.View {
        const columns = self.settings.indentation.columns();
        const width_label = views.BuildScope.shared().allocator().print("{d} {s}", .{ columns, if (columns == 1) "column" else "columns" }) catch @panic("oom");
        return views.LabeledContent("Indent with:", views.HStack(.{
            views.Picker(self.indentationStyleBinding(), &indentation_names).pickerStyle(.segmented).frameWidth(indentation_picker_width).help("What Tab inserts: spaces up to the next stop, or a tab character"),
            views.Stepper(width_label, self.indentationWidthBinding(), 1, views.TextIndentation.max_width, 1).frameWidth(indentation_stepper_width).help("A level's width, and where tab characters stop"),
        }).spacing(12));
    }

    /// The Line Ending row: the line ending a new document saves with.
    ///
    /// - `self`: the pane.
    /// - Returns: the `LabeledContent` row, "Line endings:".
    pub fn lineEndingRow(self: *Self) views.View {
        return views.LabeledContent("Line endings:", views.VStack(.{
            views.Picker(self.lineEndingBinding(), &line_ending_names).help("The line ending a new document saves with"),
            mod.SettingsNote("For new documents; an open one keeps the endings it has."),
        }).spacing(4).alignment(.leading));
    }

    /// The Show row: the line-number gutter and soft wrap.
    ///
    /// - `self`: the pane.
    /// - Returns: the `LabeledContent` row, "Show:".
    pub fn showRow(self: *Self) views.View {
        return views.LabeledContent("Show:", views.VStack(.{
            views.Toggle("Line numbers", self.lineNumbersBinding()).help("Number each line in a gutter"),
            views.Toggle("Wrap long lines", self.softWrapBinding()).help("Wrap a line wider than the editor onto the next row, rather than scroll sideways"),
        }).spacing(8).alignment(.leading));
    }

    /// A color's row: its `ColorPicker`, then Use Theme Color (a
    /// counter-clockwise arrow, named in its hint), which unsets it,
    /// disabled while it is the theme's.
    ///
    /// - `self`: the pane.
    /// - `color`: which color.
    /// - Returns: the `LabeledContent` row, the color's label.
    pub fn colorRow(self: *Self, color: EditingColor) views.View {
        const target = EditingColorTarget.make(self, color);
        return views.LabeledContent(color.label(), views.HStack(.{
            views.ColorPicker("", self.colorBinding(color)),
            views.IconButton(.rotateCcw, reset_icon_size, views.Callback.init(EditingColorTarget, target, EditingColorTarget.useTheme))
                .disabled(color.slot(self.settings).* == null)
                .accessibilityLabel("Use Theme Color")
                .help("Use Theme Color: draw it in the theme's color again"),
        }).spacing(10));
    }

    /// The Colors section: the text's and the ground's rows, then the
    /// editor's own colors behind a disclosure (`colors_expanded`). The
    /// disclosure is the header alone and the rows follow it in the section,
    /// so they keep the `Form`'s label column rather than sit indented in
    /// the group.
    ///
    /// - `self`: the pane.
    /// - Returns: the `Section`.
    pub fn colorsSection(self: *Self) views.View {
        const scope = views.BuildScope.shared();
        const shown = if (self.colors_expanded) EditingColor.editor.len else 0;
        const rows = scope.allocator().alloc(views.View, 3 + shown) catch @panic("oom");
        rows[0] = self.colorRow(.text);
        rows[1] = self.colorRow(.ground);
        rows[2] = views.DisclosureGroup(
            views.Text("Caret, selection, gutter, current line and matches"),
            self.colors_expanded,
            views.Callback.init(Self, self, Self.toggleColors),
            views.Empty(),
        ).help("Show or hide the editor's own colors");
        for (EditingColor.editor[0..shown], rows[3..]) |color, *row| row.* = self.colorRow(color);
        return views.Section(rows);
    }

    /// The Editing section of a Settings page's `Form`: indentation, line
    /// endings, then the gutter and wrapping.
    ///
    /// - `self`: the pane.
    /// - Returns: the `Section`.
    pub fn section(self: *Self) views.View {
        return views.Section(.{ self.indentationRow(), self.lineEndingRow(), self.showRow() });
    }

    /// The Editing page of a Settings sheet: the faces, the Editing section,
    /// the colors, then Restore Defaults.
    ///
    /// - `self`: the pane.
    /// - Returns: the page's `Form`.
    pub fn page(self: *Self) views.View {
        return views.Form(.{
            views.Section(.{ self.proportionalRow(), self.monospacedRow() }),
            self.section(),
            self.colorsSection(),
            views.Section(.{
                mod.SettingsRestoreRow(views.Callback.init(Self, self, Self.restoreDefaults), Self.same(self.settings.*, self.defaults), "Put the editor's faces, indentation, line endings, gutter, wrapping and colors back as they first were"),
            }),
        });
    }

    /// The Editing page as a Settings tab (`Settings`' toolbar).
    ///
    /// - `self`: the pane.
    /// - Returns: the tab, "Editing", its icon a pencil.
    pub fn tab(self: *Self) views.Tab {
        return .{ .label = "Editing", .icon = .pencilLine, .content = self.page(), .help = "The editor's faces, indentation, line endings, gutter, wrapping and colors" };
    }

    /// Puts the settings back to `defaults`, telling the app when they changed.
    ///
    /// - `self`: the pane.
    pub fn restoreDefaults(self: *Self) void {
        if (Self.same(self.settings.*, self.defaults)) return;
        self.settings.* = self.defaults;
        self.changed();
    }

    /// Opens or closes the editor's own colors.
    ///
    /// - `self`: the pane.
    fn toggleColors(self: *Self) void {
        self.colors_expanded = !self.colors_expanded;
    }

    /// Tells the app a choice changed the settings.
    ///
    /// - `self`: the pane.
    fn changed(self: *const Self) void {
        if (self.on_change) |callback| callback.call();
    }

    /// Whether two settings are the same: the families by their names, the
    /// rest by value.
    ///
    /// - `first`: one.
    /// - `second`: the other.
    /// - Returns: true when every field matches.
    fn same(first: views.TextEditorSettings, second: views.TextEditorSettings) bool {
        inline for (@typeInfo(views.TextEditorSettings).@"struct".field_names) |name| {
            const matches = if (@TypeOf(@field(first, name)) == []const u8)
                std.mem.eql(u8, @field(first, name), @field(second, name))
            else
                std.meta.eql(@field(first, name), @field(second, name));
            if (!matches) return false;
        }
        return true;
    }

    /// Reads the proportional family's index.
    ///
    /// - `context`: the pane.
    /// - Returns: the index; 0 (the bundled sans) for a name no family has.
    fn boundProportionalFamily(context: *anyopaque) i64 {
        const self: *Self = @ptrCast(@alignCast(context));
        return mod.SettingsFontFamily.any.indexOf(self.settings.proportional_font);
    }

    /// Keeps the proportional family an index names.
    ///
    /// - `context`: the pane.
    /// - `index`: the index; clamped.
    fn bindProportionalFamily(context: *anyopaque, index: i64) void {
        const self: *Self = @ptrCast(@alignCast(context));
        const name = mod.SettingsFontFamily.any.nameAt(index) orelse return;
        if (std.mem.eql(u8, self.settings.proportional_font, name)) return;
        self.settings.proportional_font = name;
        self.changed();
    }

    /// Reads the monospaced family's index.
    ///
    /// - `context`: the pane.
    /// - Returns: the index; 0 (the bundled mono) for a name not among them.
    fn boundMonospacedFamily(context: *anyopaque) i64 {
        const self: *Self = @ptrCast(@alignCast(context));
        return mod.SettingsFontFamily.monospaced.indexOf(self.settings.mono_font);
    }

    /// Keeps the monospaced family an index names.
    ///
    /// - `context`: the pane.
    /// - `index`: the index; clamped.
    fn bindMonospacedFamily(context: *anyopaque, index: i64) void {
        const self: *Self = @ptrCast(@alignCast(context));
        const name = mod.SettingsFontFamily.monospaced.nameAt(index) orelse return;
        if (std.mem.eql(u8, self.settings.mono_font, name)) return;
        self.settings.mono_font = name;
        self.changed();
    }

    /// Reads the proportional size in whole points.
    ///
    /// - `context`: the pane.
    /// - Returns: the size.
    fn boundProportionalSize(context: *anyopaque) i64 {
        const self: *Self = @ptrCast(@alignCast(context));
        return @intFromFloat(@round(self.settings.validated().proportional_size));
    }

    /// Keeps the proportional size.
    ///
    /// - `context`: the pane.
    /// - `points`: the size; kept in range.
    fn bindProportionalSize(context: *anyopaque, points: i64) void {
        const self: *Self = @ptrCast(@alignCast(context));
        self.keepSize(&self.settings.proportional_size, points);
    }

    /// Reads the monospaced size in whole points.
    ///
    /// - `context`: the pane.
    /// - Returns: the size.
    fn boundMonospacedSize(context: *anyopaque) i64 {
        const self: *Self = @ptrCast(@alignCast(context));
        return @intFromFloat(@round(self.settings.validated().mono_size));
    }

    /// Keeps the monospaced size.
    ///
    /// - `context`: the pane.
    /// - `points`: the size; kept in range.
    fn bindMonospacedSize(context: *anyopaque, points: i64) void {
        const self: *Self = @ptrCast(@alignCast(context));
        self.keepSize(&self.settings.mono_size, points);
    }

    /// Keeps a size within `TextEditorSettings`' range, telling the app when it changed.
    ///
    /// - `self`: the pane.
    /// - `size`: the face's size in the settings.
    /// - `points`: the size asked for.
    fn keepSize(self: *Self, size: *f32, points: i64) void {
        const kept = std.math.clamp(@as(f32, @floatFromInt(points)), views.TextEditorSettings.min_size, views.TextEditorSettings.max_size);
        if (size.* == kept) return;
        size.* = kept;
        self.changed();
    }

    /// Reads whether the editor draws monospaced.
    ///
    /// - `context`: the pane.
    /// - Returns: the choice.
    fn boundMonospaced(context: *anyopaque) bool {
        const self: *Self = @ptrCast(@alignCast(context));
        return self.settings.mono;
    }

    /// Keeps whether the editor draws monospaced.
    ///
    /// - `context`: the pane.
    /// - `on`: the choice.
    fn bindMonospaced(context: *anyopaque, on: bool) void {
        const self: *Self = @ptrCast(@alignCast(context));
        if (self.settings.mono == on) return;
        self.settings.mono = on;
        self.changed();
    }

    /// Reads what Tab inserts, as an index.
    ///
    /// - `context`: the pane.
    /// - Returns: 0 for spaces, 1 for tabs.
    fn boundIndentationStyle(context: *anyopaque) i64 {
        const self: *Self = @ptrCast(@alignCast(context));
        return @backingInt(self.settings.indentation.style);
    }

    /// Keeps what Tab inserts.
    ///
    /// - `context`: the pane.
    /// - `index`: 0 for spaces, 1 for tabs; clamped.
    fn bindIndentationStyle(context: *anyopaque, index: i64) void {
        const self: *Self = @ptrCast(@alignCast(context));
        const style: views.IndentationStyle = if (index >= 1) .tabs else .spaces;
        if (self.settings.indentation.style == style) return;
        self.settings.indentation.style = style;
        self.changed();
    }

    /// Reads a level's width.
    ///
    /// - `context`: the pane.
    /// - Returns: the width in columns.
    fn boundIndentationWidth(context: *anyopaque) i64 {
        const self: *Self = @ptrCast(@alignCast(context));
        return @intCast(self.settings.indentation.columns());
    }

    /// Keeps a level's width.
    ///
    /// - `context`: the pane.
    /// - `columns`: the width; kept within 1 and `TextIndentation.max_width`.
    fn bindIndentationWidth(context: *anyopaque, columns: i64) void {
        const self: *Self = @ptrCast(@alignCast(context));
        const width: u8 = @intCast(std.math.clamp(columns, 1, views.TextIndentation.max_width));
        if (self.settings.indentation.width == width) return;
        self.settings.indentation.width = width;
        self.changed();
    }

    /// Reads a new document's line ending, as an index.
    ///
    /// - `context`: the pane.
    /// - Returns: 0 for LF, 1 for CRLF.
    fn boundLineEnding(context: *anyopaque) i64 {
        const self: *Self = @ptrCast(@alignCast(context));
        return @backingInt(self.settings.line_ending);
    }

    /// Keeps a new document's line ending.
    ///
    /// - `context`: the pane.
    /// - `index`: 0 for LF, 1 for CRLF; clamped.
    fn bindLineEnding(context: *anyopaque, index: i64) void {
        const self: *Self = @ptrCast(@alignCast(context));
        const ending: views.LineEnding = if (index >= 1) .crlf else .lf;
        if (self.settings.line_ending == ending) return;
        self.settings.line_ending = ending;
        self.changed();
    }

    /// Reads whether the gutter shows.
    ///
    /// - `context`: the pane.
    /// - Returns: the choice.
    fn boundLineNumbers(context: *anyopaque) bool {
        const self: *Self = @ptrCast(@alignCast(context));
        return self.settings.line_numbers;
    }

    /// Keeps whether the gutter shows.
    ///
    /// - `context`: the pane.
    /// - `on`: the choice.
    fn bindLineNumbers(context: *anyopaque, on: bool) void {
        const self: *Self = @ptrCast(@alignCast(context));
        if (self.settings.line_numbers == on) return;
        self.settings.line_numbers = on;
        self.changed();
    }

    /// Reads whether long lines wrap.
    ///
    /// - `context`: the pane.
    /// - Returns: the choice.
    fn boundSoftWrap(context: *anyopaque) bool {
        const self: *Self = @ptrCast(@alignCast(context));
        return self.settings.soft_wrap;
    }

    /// Keeps whether long lines wrap.
    ///
    /// - `context`: the pane.
    /// - `on`: the choice.
    fn bindSoftWrap(context: *anyopaque, on: bool) void {
        const self: *Self = @ptrCast(@alignCast(context));
        if (self.settings.soft_wrap == on) return;
        self.settings.soft_wrap = on;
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

test "the editing pane reads and keeps every choice, clamped, and reports only a change" {
    var settings: views.TextEditorSettings = .{};
    var probe: TestSupport = .{};
    var pane: EditingPane = .{ .settings = &settings, .on_change = views.Callback.init(TestSupport, &probe, TestSupport.save) };
    const window = try views.TestWindow.create(std.testing.allocator);
    defer window.destroy();
    window.begin(renderer.MacosTheme.light);
    defer window.end();

    // The choices already made change nothing.
    pane.proportionalFamilyBinding().set(-3);
    pane.monospacedFamilyBinding().set(0);
    pane.proportionalSizeBinding().set(13);
    pane.monospacedBinding().set(false);
    pane.indentationStyleBinding().set(0);
    pane.indentationWidthBinding().set(4);
    pane.lineEndingBinding().set(-1);
    pane.lineNumbersBinding().set(true);
    pane.softWrapBinding().set(false);
    try std.testing.expectEqual(@as(u32, 0), probe.saves);

    pane.proportionalFamilyBinding().set(1);
    try std.testing.expectEqualStrings(renderer.FontRegistry.bundled_mono, settings.proportional_font);
    pane.proportionalSizeBinding().set(200);
    try std.testing.expectEqual(views.TextEditorSettings.max_size, settings.proportional_size);
    pane.monospacedSizeBinding().set(1);
    try std.testing.expectEqual(views.TextEditorSettings.min_size, settings.mono_size);
    pane.monospacedBinding().set(true);
    pane.indentationStyleBinding().set(9);
    try std.testing.expectEqual(views.IndentationStyle.tabs, settings.indentation.style);
    pane.indentationWidthBinding().set(99);
    try std.testing.expectEqual(views.TextIndentation.max_width, settings.indentation.width);
    pane.lineEndingBinding().set(1);
    try std.testing.expectEqual(views.LineEnding.crlf, settings.line_ending);
    pane.lineNumbersBinding().set(false);
    pane.softWrapBinding().set(true);
    try std.testing.expectEqual(@as(u32, 9), probe.saves);
    try std.testing.expectEqual(@as(i64, 1), pane.lineEndingBinding().get());
    try std.testing.expectEqual(@as(i64, views.TextIndentation.max_width), pane.indentationWidthBinding().get());

    pane.restoreDefaults();
    try std.testing.expect(EditingPane.same(settings, .{}));
    try std.testing.expectEqual(@as(u32, 10), probe.saves);
    pane.restoreDefaults();
    try std.testing.expectEqual(@as(u32, 10), probe.saves);
    try std.testing.expectEqualStrings("Editing", pane.tab().label);
}

test "a color reads as the theme's until set, and Use Theme Color unsets it" {
    var settings: views.TextEditorSettings = .{};
    var probe: TestSupport = .{};
    var pane: EditingPane = .{ .settings = &settings, .on_change = views.Callback.init(TestSupport, &probe, TestSupport.save) };
    const window = try views.TestWindow.create(std.testing.allocator);
    defer window.destroy();
    window.begin(renderer.MacosTheme.light);
    defer window.end();
    const caret = pane.colorBinding(.caret);
    try std.testing.expectEqual(renderer.MacosTheme.light.colors.accent, caret.get());
    caret.set(renderer.Color.black);
    try std.testing.expectEqual(@as(?renderer.Color, renderer.Color.black), settings.colors.caret);
    caret.set(renderer.Color.black);
    try std.testing.expectEqual(@as(u32, 1), probe.saves);
    const target = EditingColorTarget.make(&pane, .caret);
    target.useTheme();
    target.useTheme();
    try std.testing.expectEqual(@as(?renderer.Color, null), settings.colors.caret);
    try std.testing.expectEqual(@as(u32, 2), probe.saves);
    pane.colorBinding(.ground).set(renderer.Color.white);
    try std.testing.expectEqual(@as(?renderer.Color, renderer.Color.white), settings.background);
}

test "the editing page shows the editor's colors only while open, and Restore Defaults is its lowest tap" {
    var settings: views.TextEditorSettings = .{ .soft_wrap = true };
    var probe: TestSupport = .{};
    var pane: EditingPane = .{ .settings = &settings, .on_change = views.Callback.init(TestSupport, &probe, TestSupport.save) };
    const window = try views.TestWindow.create(std.testing.allocator);
    defer window.destroy();
    var counts: [2]usize = undefined;
    for ([_]bool{ false, true }, &counts) |expanded, *count| {
        pane.colors_expanded = expanded;
        window.begin(renderer.MacosTheme.light);
        const page = pane.page();
        window.end();
        var frame = try window.render(page, 640, 1600);
        defer frame.deinit();
        count.* = window.hits.items.len;
    }
    // Open, each of the seven colors adds its swatches and its button.
    try std.testing.expect(counts[1] > counts[0] + EditingColor.editor.len);
    var lowest = window.hits.items[0].rect;
    for (window.hits.items) |hit| if (hit.rect.y > lowest.y) {
        lowest = hit.rect;
    };
    try std.testing.expect(window.tap(.{ .x = lowest.midX(), .y = lowest.midY() }));
    try std.testing.expect(EditingPane.same(settings, .{}));
    try std.testing.expectEqual(@as(u32, 1), probe.saves);
}

test "every color has a title, its label that title with a colon, and an index back to it" {
    for (std.enums.values(EditingColor), 0..) |color, index| {
        try std.testing.expectEqual(color, EditingColor.at(@intCast(index)));
        const label = color.label();
        try std.testing.expectEqualStrings(color.title(), label[0 .. label.len - 1]);
        try std.testing.expectEqual(':', label[label.len - 1]);
    }
    try std.testing.expectEqual(EditingColor.currentMatch, EditingColor.at(99));
    try std.testing.expectEqual(EditingColor.text, EditingColor.at(-1));
}
