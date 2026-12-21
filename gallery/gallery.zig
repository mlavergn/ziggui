//! The component gallery (`Gallery`): its sections (`Section`), the state every card binds
//! to, and the window's top bar, sidebar and section panels.

const std = @import("std");
const log = std.log.scoped(.ziggui_gallery);
const gallery = @import("module.zig");
const ziggui = @import("ziggui");

/// One page of the gallery, in sidebar order.
///
/// Adding a component to the gallery means a variant here, its `label` and
/// `icon`, and a panel in `Gallery.panel`.
pub const Section = enum {
    const Self = @This();

    /// Text and the fields that take it: the type scale, a wrapped paragraph, marked search
    /// results, a label, a text field and a search field.
    text,

    /// A plain-text editor with line numbers, a find bar, and open and save dialogs
    /// (`TextEditor`, `FindBar`).
    textEditor,

    /// Buttons in every role and with a key, toggles, a slider, progress indicators, a stepper,
    /// control groups, badges and key caps.
    controls,

    /// Pickers in a `Form` and outside one, a radio group, and segmented controls of words and
    /// of icons.
    pickers,

    /// Images at their size and scaled, a `Canvas` chart, canvas markers, a large picture zoomed
    /// and panned, shapes, a gradient and the icon set.
    images,

    /// Stacks, a stack that wraps into rows, grids, dividers, a `GeometryReader`, and scroll
    /// indicators.
    layout,

    /// Rows: headers, selectable rows, rows dragged to reorder, tiles dragged to swap, a folding
    /// outline, names renamed in place, a check list, and table rows over a virtual list.
    lists,

    /// A table whose columns resize, filling the pane.
    table,

    /// A navigation stack of list rows, an inset split view, a `TabView`, and split views,
    /// filling the pane.
    navigation,

    /// Sheets, alerts, menus, popovers, a popover on hover, and `.onHover`.
    presentations,

    /// The drawn menu bar, key-ups and quitting.
    menus,

    /// Title bars as each platform draws them, macOS's top band, the theme's own title bar, and
    /// status lines.
    windows,

    /// Animation, liquid glass, materials, opacity, borders and corners.
    effects,

    /// Grouped forms, labeled fields, a key/value editor, a macro pad's board, a token field, and
    /// Touch ID.
    forms,

    /// A `FileBrowser` over the fixture folder with a filter, and the system's open and save
    /// panels (`FileDialog`).
    files,

    /// An audio player's bar over its own `Player`, and the audio outputs.
    mediaAudio,

    /// A `VideoPlayer` with the standard controls over the picture, and how the window draws.
    mediaVideo,

    /// A `WebPage` under a browser's toolbar, filling the pane.
    mediaWeb,

    /// An app-made platform view placed by layout (`NativeView`).
    mediaNative,

    /// Status marks, chips, and a transcript of bubbles, disclosure groups, code and a quote.
    chat,

    /// A selectable diff with links on its hunk headers.
    diffs,

    /// A 3D scene (`SceneView`): a lit, textured cube casting a shadow, a sphere and a
    /// translucent pane, its camera orbited and zoomed.
    scenes,

    /// Charts (from `src/charts`): line charts (several series, scales, a log scale, gaps, a
    /// chart built each frame from sliders, sparklines) and bar charts.
    charts,

    /// A terminal (`TerminalView`, over a zigtty `VtScreen`) running a toy shell: colours,
    /// attributes, wide characters, the cursor, history, selection and typing.
    terminal,

    /// Background work started from the UI (`Task.init`, `Task.detached`), its progress
    /// handed back to the UI thread (`Task.main`), and Cancel.
    concurrency,

    /// A live Markdown editor: the source typed into a `TextEditor`, drawn by
    /// `MarkdownView` as it changes (Edit and View).
    markdown,

    /// An app's settings: setting rows, the theme and accent pickers, the
    /// Appearance, Fonts, Editing and Power panes, the rows they share, and
    /// the Settings window (`Settings`, `SettingsWindow`, `SettingsSheet`).
    settings,

    /// Every section, in the enum's order: a section's index (`--section`,
    /// the screenshots) is its place here.
    pub const all = blk: {
        const values = @typeInfo(Self).@"enum".field_values;
        var sections: [values.len]Self = undefined;
        for (values, 0..) |value, index| sections[index] = @fromBackingInt(value);
        break :blk sections;
    };

    /// Every section in the order the sidebar lists them: by label,
    /// alphabetically, case aside.
    pub const sorted = blk: {
        const values = @typeInfo(Self).@"enum".field_values;
        var order: [values.len]Self = undefined;
        for (values, 0..) |value, index| order[index] = @fromBackingInt(value);
        // Insertion sort: a few dozen labels, at compile time.
        @setEvalBranchQuota(100_000);
        for (1..order.len) |index| {
            var place = index;
            while (place > 0 and std.ascii.lessThanIgnoreCase(order[place].label(), order[place - 1].label())) : (place -= 1) {
                const held = order[place];
                order[place] = order[place - 1];
                order[place - 1] = held;
            }
        }
        break :blk order;
    };

    /// The section's name in the sidebar and as its panel's title.
    ///
    /// - `self`: the section.
    /// - Returns: the name.
    pub fn label(self: *const Self) []const u8 {
        return switch (self.*) {
            .text => "Text",
            .textEditor => "Text Editor",
            .controls => "Controls",
            .pickers => "Pickers",
            .images => "Images & Drawing",
            .layout => "Layout",
            .lists => "Lists",
            .table => "Table",
            .navigation => "Navigation",
            .presentations => "Presentations",
            .menus => "Menus & Commands",
            .windows => "Windows",
            .effects => "Effects & Animation",
            .forms => "Forms",
            .files => "Files",
            .mediaAudio => "Media Audio",
            .mediaVideo => "Media Video",
            .mediaWeb => "Media Web",
            .mediaNative => "Media Native",
            .chat => "Chat",
            .diffs => "Diffs",
            .scenes => "Scenes",
            .charts => "Charts",
            .terminal => "Terminal",
            .concurrency => "Concurrency",
            .markdown => "Markdown",
            .settings => "Settings",
        };
    }

    /// The section's sidebar icon.
    ///
    /// - `self`: the section.
    /// - Returns: the icon.
    pub fn icon(self: *const Self) ziggui.IconName {
        return switch (self.*) {
            .text => .sparkles,
            .textEditor => .fileText,
            .controls => .settings,
            .pickers => .chevronsUpDown,
            .images => .image,
            .layout => .boxes,
            .lists => .list,
            .table => .table,
            .navigation => .send,
            .presentations => .layers,
            .menus => .menu,
            .windows => .appWindow,
            .effects => .zap,
            .forms => .listChecks,
            .files => .folderOpen,
            .mediaAudio => .audioLines,
            .mediaVideo => .monitorPlay,
            .mediaWeb => .globe,
            .mediaNative => .pictureInPicture2,
            .chat => .messageSquare,
            .diffs => .gitCompare,
            .scenes => .box,
            .charts => .chartLine,
            .terminal => .squareTerminal,
            .concurrency => .cpu,
            .markdown => .bookOpenText,
            .settings => .slidersHorizontal,
        };
    }

    /// The names lines its cards draw (`CardName`), as written: what the
    /// sidebar's search looks through (`SectionSearch`). A test draws every
    /// section and fails on a line missing here; the Editor's find bar's line
    /// is listed though it shows only while the bar is open.
    ///
    /// - `self`: the section.
    /// - Returns: its lines, each names separated by ` · `.
    pub fn names(self: *const Self) []const []const u8 {
        return switch (self.*) {
            .text => &.{ "ziggui.Text", "ziggui.Text · .fontWeight · .italic · .monospaced", "ziggui.WrappedText", ".truncated · .truncationMode(.middle) · .truncationMode(.head)", "ziggui.RichText · ziggui.RichTextSpaced · ziggui.RichTextPreformatted", "ziggui.HighlightedText · ziggui.TextRange", "ziggui.Label", "ziggui.TextField · .font(.title)", "ziggui.SearchField", "ziggui.SecureField", ".textFieldStyle(.plain) · .textEditorStyle(.plain) · .contentMargins · .placeholder · .softWrap · .textEditorColors" },
            .textEditor => &.{ "ziggui.TextEditor · ziggui.TextEditorSettings · ziggui.TextEditorColors · .font(.custom)", "ziggui.TextEditor · .findNavigator · ziggui.TextFindState · ziggui.FindBar · ziggui.FindActions" },
            .controls => &.{ gallery.Showcase.buttons_names, "ziggui.Toggle · .toggleStyle(.checkbox) · .checkboxStyle(.rounded) · .square · .circular · .compact", "ziggui.Slider · .sliderStep · .onEditingChanged · ziggui.ProgressView", "ziggui.Spinner · ziggui.LoadingDots", "ziggui.Stepper", gallery.Showcase.control_group_names, "ziggui.Badge", "ziggui.KeyCap", ".accessibilityIdentifier · .accessibilityHidden · ziggui.A11yNode" },
            .pickers => &.{ gallery.Pickers.picker_names, "ziggui.ColorPicker", appearance_picker_names },
            .images => &.{ "ziggui.Image · .scaledToFit()", "ziggui.Canvas · GraphicsContext.verticalGradient · .line · .fill · .text", "CanvasMarkers.crosshair · .ring · .halo · .reticle · .pill · .chip · .callout · .nearest", "ziggui.ZoomableImage · ZoomState (invert_scroll_y, invert_scroll_x) · AnnotationState · CanvasMarkers", "ziggui.Rectangle · ziggui.RoundedRectangle · ziggui.Circle · ziggui.Capsule · ziggui.Ellipse", "ziggui.LinearGradient", "ziggui.TimelineView · ziggui.TimelineSchedule · ziggui.TimelineContext", "ziggui.ImageLoader · ImageLoader.image · ziggui.ImageLoaderFetch · ziggui.ImageDecoder", "ziggui.Icon · ziggui.LazyVGrid" },
            .layout => &.{ "ziggui.HStack · ziggui.VStack · ziggui.ZStack · ziggui.Spacer · ziggui.MinSpacer · ziggui.ForEach · ziggui.Empty", "ziggui.FlowStack", gallery.Showcase.grid_names, "ziggui.LazyVGrid", "ziggui.LazyHGrid", "ziggui.Divider · ziggui.VDivider", ".frameMinWidth · .frameCap · .fixedSize", "ziggui.GeometryReader", "ziggui.ScrollView · ziggui.ScrollViewState · ziggui.ScrollViewStateBoth · ziggui.ScrollViewOffset", ".scrollIndicators · ziggui.ScrollIndicatorVisibility" },
            .lists => &.{ "ziggui.PaneHeader", "ziggui.SelectableRow · ziggui.SelectableCompactRow", "ziggui.SelectableLabeledRow", "ziggui.ReorderableRow · ziggui.ReorderState · ziggui.DragTracker", ".draggable · .dropDestination · ziggui.Transferable · ziggui.SwapState · .offset", "ziggui.OutlineState · ziggui.OutlineRow", "ziggui.DisclosureGroup · ziggui.DisclosureGroupAccessory", "ziggui.EditableText · ziggui.EditableTextState", "ziggui.CheckList · ziggui.CheckRow", "ziggui.List · ziggui.ListSelection", "ziggui.ListSection · ziggui.ListStyle · ziggui.List · .selectionDisabled", "ziggui.PaneTitle · ziggui.EmptyState", "ziggui.ContentUnavailableView · .multilineTextAlignment", "ziggui.VirtualListBoth", gallery.GuideDemo.names, "ziggui.TimeZone · TimeZone.secondsFromGmt · .components · .shortTime · .formatClock · .startOfDay · .uses24HourClock · ziggui.DateComponents", "ziggui.VirtualList", ".hoverFill · .hoverScope · .revealOnHover · .concealOnHover · .onSecondaryTap", "ziggui.VirtualList · .textSelection(.enabled) · .selectionId" },
            .table => &.{ "ziggui.Table · ziggui.TableColumn", "ziggui.TableState · ziggui.TableOptions · ziggui.SortColumn", "TableOptions.header_accessory · .empty", "TableOptions.highlighted · .row_height", "ziggui.TableRows · ziggui.TableLayout", "ziggui.Visibility · TableOptions.column_headers", "ziggui.TableSelectionMode · ziggui.TableCell" },
            .navigation => &.{ "ziggui.TabView", "ziggui.TabBar · ziggui.TabBarItem · ziggui.TabBarState", "ziggui.HSplitView · ziggui.VSplitView", "ziggui.NavigationLinkIcon · ziggui.NavigationPath", "ziggui.NavigationLink · ziggui.NavigationBackButton", "ziggui.NavigationSplitView · ziggui.List · ziggui.ListStyle.sidebar", gallery.Showcase.drawers_names, "ziggui.NavigationSplitViewStyle · ziggui.List · ziggui.ListStyle.sidebar" },
            .presentations => &.{ ".sheet · .alert · .presentationPlacement", "ziggui.ConfirmAlert · ziggui.Confirm", ".popover", ".popover · .popoverPassthrough", ".onHover", "ziggui.HoverPopover" },
            .menus => &.{ "ziggui.MenuBar", gallery.RecentMenus.names, "ziggui.Menu", "ziggui.ContextMenu", "ziggui.MenuList · ziggui.MenuItem · .disabled", "ziggui.App.keyUpPublisher · ziggui.Toggle", gallery.ModifiersDemo.focus_names },
            .windows => &.{ "ziggui.TitleBar · ziggui.title_bar_height · ziggui.MenuBar · ziggui.WindowButtons · ziggui.WindowButtonStyle", "ziggui.TitleBar · ziggui.MenuBar · ziggui.WindowButtons", window_chrome_names[0], window_chrome_names[1], window_chrome_names[2], window_chrome_names[3], "ziggui.Canvas · Theme.drawTitleBar · .modalPassthrough", "ziggui.StatusLine · ziggui.KeyHint · ziggui.status_line_height", "ziggui.StatusLine", "ziggui.NoticeBar", "ziggui.App.openWindow · ziggui.Window · ziggui.WindowSpecification · ziggui.WindowId · App.keyWindow · App.mainWindow · App.windows · Window.close · Window.performClose", "App.displayUsableBounds · App.displaysPublisher · Window.setFrame", "ziggui.UserNotifications · ziggui.UserNotification · ziggui.UserNotificationAction · ziggui.UserNotificationResponse" },
            .effects => &.{ "ziggui.Animator · ziggui.ProgressView", ".glassEffect", ".opacity · .border · .borderDashed · .replacingBackground · .cornerRadius", "BuildTokens.system · ziggui.SystemColors", ".backgroundMaterial(.regular)", ".backgroundFill · ziggui.Fill · ziggui.GradientFill" },
            .forms => &.{ "ziggui.GroupedForm · ziggui.GroupedSection · ziggui.GroupedSectionFooter", "ziggui.LabeledField · ziggui.FieldChrome", "ziggui.KeyValueEditor · ziggui.KeyValueState · ziggui.KeyValueRow", "ziggui.TokenField", "ziggui.AuthenticationContext · ziggui.AuthenticationPolicy · ziggui.BiometryType" },
            .files => &.{ "ziggui.FileBrowser · FileBrowserState.shows_file", "ziggui.FileDialog.open · .saveFile · .resultsPublisher · View.onReceive" },
            .mediaAudio => &.{ "ziggui.AudioPlayerControls · ziggui.AudioPlayerControlsState · ziggui.Player", "ziggui.AudioRecorder · ziggui.AudioClipPlayer · ziggui.AudioClip · ziggui.AudioDevices", gallery.MicrophoneDemo.names, "ziggui.AudioInfoView · ziggui.AudioOutputs" },
            .mediaVideo => &.{ "ziggui.VideoPlayer · ziggui.VideoPlayerControls · ziggui.Player", gallery.media_live_names, "ziggui.VideoPlayerControlsWith · ziggui.VideoPlayerControlButton · ziggui.VideoPlayerControlMenu", gallery.CaptureDemo.names, "ziggui.VideoInfoView · ziggui.SystemInfo", "ziggui.SystemInfoView · ziggui.SystemReport" },
            .mediaWeb => &.{"ziggui.WebView · ziggui.WebPage · ziggui.WebPageMessageCallback"},
            .mediaNative => &.{"ziggui.NativeView"},
            .chat => &.{ "ziggui.StatusMark", "ziggui.Chip", "ziggui.Bubble · ziggui.CodeBlock · ziggui.Quote", chat_transcript_names },
            .diffs => &.{ "ziggui.DiffView · ziggui.DiffLine · ziggui.DiffLineKind · ziggui.DiffAnchor · ziggui.DiffLayout · ziggui.diff_row_height", "ziggui.SelectableDiffView", "ziggui.SelectableDiffViewWithBlocks · ziggui.DiffBlock", "ziggui.SelectableDiffViewWithActions · ziggui.HunkAction · ziggui.DiffSelection · ziggui.FindableDiffView · ziggui.DiffFindState · ziggui.DiffMatch" },
            .scenes => &.{ gallery.SceneDemo.names, gallery.SkyDemo.names },
            .charts => &.{ "ziggui.LineChart · ziggui.ChartSeries · ziggui.ChartEmphasis", "ziggui.ChartDomain · LineChartOptions.x_domain · .y_domain · .baseline", "ziggui.ChartScaleType · LineChartOptions.y_scale_type", "ChartSeries.points · LineChartOptions.caption · .x_start_label · .x_end_label", "ChartSeries in the build arena", "ziggui.LineChartOptions", "ziggui.BarChart · ziggui.BarMark · ziggui.BarChartOptions", "BarMark.color · a value below zero" },
            .terminal => &.{"ziggui.TerminalView · ziggui.TerminalState · ziggui.TerminalColors · ziggui.VtScreen"},
            .concurrency => &.{ "ziggui.Task · Task.init · Task.detached · Task.main · .after_ms · task.cancel · Task.forget", "ziggui.Observable · .set · .get · .update · .borrow · App.waker" },
            .markdown => &.{ gallery.MarkdownDemo.names, gallery.MarkdownDemo.inline_names },
            .settings => &.{ "ziggui.SettingRow", "ziggui.ThemeFamilyPicker", "ziggui.ThemeFamilyChoices · ziggui.ThemeFamilyChoicesWithContrast · ziggui.AccentPicker", gallery.SettingsPanel.names, appearance_pane_names, fonts_pane_names, gallery.ComponentsDemo.editing_names, power_pane_names, gallery.ComponentsDemo.window_names, gallery.ComponentsDemo.rows_names },
        };
    }

    /// Reports whether the section's panel fills the detail pane, titling and
    /// scrolling itself (or not scrolling at all), rather than being titled
    /// and scrolled as a whole by the gallery.
    ///
    /// - `self`: the section.
    /// - Returns: true for the panels that fill.
    pub fn fills(self: *const Self) bool {
        return switch (self.*) {
            .textEditor, .navigation, .mediaWeb => true,
            else => false,
        };
    }

    /// The section at index `index` (its place in the enum, as `--section`
    /// names it), clamped to the sections there are.
    ///
    /// - `index`: a section's index.
    /// - Returns: the section.
    pub fn at(index: i64) Self {
        const last: i64 = Self.all.len - 1;
        return @fromBackingInt(@intCast(std.math.clamp(index, 0, last)));
    }
};

/// The window's top-bar switch for the sidebar's list: the sections by
/// label, or every component the cards name.
const listing_segments = [_]ziggui.IconSegment{
    .{ .icon = .list, .title = "Sections" },
    .{ .icon = .boxes, .title = "Components" },
};

/// How wide the top bar's Every State switch draws, its box and title, in points.
const every_state_width: f32 = 110;

/// The Windows section's top band's segmented control's segments, as ziggit's switch has them.
const top_bar_segments = [_]ziggui.IconSegment{
    .{ .icon = .gitBranch, .title = "Git" },
    .{ .icon = .code, .title = "Files" },
    .{ .icon = .package, .title = "Deps" },
};

/// The Appearance pane card's names.
const appearance_pane_names = "ziggui.AppearancePane · AppearancePane.page · AppearancePane.section · AppearancePane.tab · ziggui.AppearanceSettings";

/// The Fonts pane card's names.
const fonts_pane_names = "ziggui.FontsPane · FontsPane.page · FontsPane.section · FontsPane.tab · ziggui.FontSettings · .appFonts · BuildScope.setFonts · ziggui.DiffMetrics";

/// The Power pane card's names.
const power_pane_names = "ziggui.PowerPane · PowerPane.page · PowerPane.section · PowerPane.tab · ziggui.PowerSettings · ziggui.PowerAssertions";

/// The chat transcript card's transcript's height, in points.
const chat_transcript_height: f32 = 300;

/// The chat transcript card's names.
const chat_transcript_names = "ziggui.ChatTranscript · ziggui.ChatMessage · ziggui.ChatBlock · ziggui.ChatRole · ziggui.ChatTranscriptState · ziggui.ChatTranscriptOptions · ziggui.ChatMeasure";

/// The chat transcript card's conversation: a question, a reply with code,
/// a note from the app, and a follow-up quoting the reply.
const chat_conversation = [_]ziggui.ChatMessage{
    .{ .role = .user, .blocks = &.{.{ .text = "How do I keep a list's place when its rows change height?" }} },
    .{ .role = .assistant, .blocks = &.{
        .{ .text = "Tell the scroll position the new height before the list builds, so the same rows stay in view:" },
        .{ .code = "scroll.followRowHeight(new_height);" },
    } },
    .{ .role = .system, .blocks = &.{.{ .text = "Session resumed" }} },
    .{ .role = .user, .blocks = &.{
        .{ .quote = "the same rows stay in view" },
        .{ .text = "Even while the reader has scrolled away from the end?" },
    } },
    .{ .role = .assistant, .blocks = &.{.{ .text = "Yes: the offset is scaled with the rows, wherever it is." }} },
};

/// The window's top band cards' names, one line a card (`Gallery.topBarPanel`).
const window_chrome_names = [_][]const u8{
    "ziggui.WindowChrome · WindowChrome.topBar · WindowChrome.titleBar",
    "ziggui.WindowChrome · WindowChrome.topBarLeading · WindowChrome.titleBarWith · ziggui.IconSegmentedControl",
    "ziggui.WindowChrome · WindowChrome.topBarLeading · WindowChrome.titleBarWith",
    "ziggui.WindowChrome · WindowChrome.topBarWith · WindowChrome.titleBarWith · ziggui.TopBarOptions · ziggui.DrawerToggle",
};

/// The appearance pickers card's names.
const appearance_picker_names = "ziggui.AppearancePicker · ziggui.ThemePicker";

/// The accent switcher's choices, in display order, as `ziggui.Accent.atChoice`
/// names them (so the sidebar and the Settings `ThemePicker` agree): null
/// first, keeping each theme's own accent (macOS uses distinct blues for
/// accent and selection), then every `ziggui.Accent`, as the apps draw it
/// (`Accent.theme`).
const accents = blk: {
    var choices: [ziggui.Accent.all.len + 1]?ziggui.Accent = undefined;
    for (&choices, 0..) |*choice, index| choice.* = ziggui.Accent.atChoice(index);
    break :blk choices;
};

/// The width one accent swatch takes, in points: the nine fit the
/// sidebar's width in one row with the dark-mode button.
const swatch_size: f32 = 18;

/// The side of the sidebar's dark-mode button, in points.
const dark_button_size: f32 = 22;

/// The corner radius of the sidebar's dark-mode button, in points.
const dark_button_radius: f32 = 6;

/// The height of the accent switcher's row, in points.
const swatch_row_height: f32 = 22;

/// The Table section's 10,000-row table's columns: Name shares the card's width.
const file_columns = [_]ziggui.TableColumn{
    .{ .title = "Name", .sortable = true, .min_width = 120 },
    .{ .title = "Kind", .width = 90, .sortable = true },
    .{ .title = "Size", .width = 70, .trailing = true, .help = "A made-up size" },
};

/// How many rows the Lists section's virtual list and large table each hold.
const file_count: usize = 10_000;

/// The height of one of the Lists section's virtual list rows at the default interface size (`SelectableRowStyle.scaled`).
const file_row_height: f32 = 24;

/// How many of the sample diff's rows show at once; the rest scroll.
const diff_rows_shown: f32 = 10;

/// The Fonts card's diff: a few rows in the monospaced face and size chosen.
const fonts_sample_diff = [_]ziggui.DiffLine{
    .{ .kind = .hunkHeader, .text = "@@ -1,3 +1,3 @@ pub const FontSettings = struct {" },
    .{ .kind = .context, .text = "\tui_family: []const u8 = bundled_sans,", .old = 1, .new = 1 },
    .{ .kind = .removed, .text = "\tmono_size: f32 = 12,", .old = 2 },
    .{ .kind = .added, .text = "\tmono_size: f32 = 14,", .new = 2 },
};

/// The Diffs section's sample diff: two files, three hunks, one line wider than
/// the pane (it scrolls sideways).
const sample_diff = [_]ziggui.DiffLine{
    .{ .kind = .fileHeader, .text = "src/split.zig" },
    .{ .kind = .hunkHeader, .text = "@@ -12,6 +12,8 @@ const View = ziggui.View;" },
    .{ .kind = .context, .text = "pub const SplitState = struct {", .old = 12, .new = 12 },
    .{ .kind = .context, .text = "\tconst Self = @This();", .old = 13, .new = 13 },
    .{ .kind = .removed, .text = "\tsize: f32 = 0,", .old = 14 },
    .{ .kind = .added, .text = "\tsize: f32 = -1,", .new = 14 },
    .{ .kind = .added, .text = "\tinitial_ratio: f32 = 0.5,", .new = 15 },
    .{ .kind = .added, .text = "\t// A line wider than the pane runs on: scroll sideways (trackpad, Shift+wheel, or the bar along the bottom) to read the rest of it.", .new = 16 },
    .{ .kind = .context, .text = "};", .old = 15, .new = 17 },
    .{ .kind = .hunkHeader, .text = "@@ -40,4 +42,4 @@ pub fn HSplitView(" },
    .{ .kind = .removed, .text = "\treturn SplitView(.horizontal, state, first, second);", .old = 40 },
    .{ .kind = .added, .text = "\treturn Split.view(.horizontal, state, first, second);", .new = 42 },
    .{ .kind = .fileHeader, .text = "src/chat.zig" },
    .{ .kind = .hunkHeader, .text = "@@ -60,3 +60,3 @@" },
    .{ .kind = .removed, .text = "pub fn Disclosure(header: View, expanded: bool) View {", .old = 60 },
    .{ .kind = .added, .text = "pub fn DisclosureGroup(header: View, expanded: bool) View {", .new = 60 },
    .{ .kind = .note, .text = "\\ No newline at end of file" },
};

/// A Menus & Commands section entry's choice: says which entry was chosen.
const BarChoice = struct {
    const Self = @This();

    /// The gallery the panel shows the choice in.
    gallery: *Gallery,

    /// The entry's title.
    title: []const u8,

    /// Records the choice.
    ///
    /// - `self`: the entry.
    fn choose(self: *Self) void {
        self.gallery.menu_choice = self.title;
    }
};

/// The Menus & Commands section's menus: titles and entries, `ctrl+` keys as off macOS.
const bar_menus = [_]struct { []const u8, []const ziggui.MenuBarItem }{
    .{ "File", &.{
        .{ .title = "New Window", .key_text = "ctrl+N" },
        .{ .title = "Open Folder…", .key_text = "ctrl+O" },
        .{},
        .{ .title = "Save", .key_text = "ctrl+S", .enabled = false },
        .{},
        .{ .title = "Settings…", .key_text = "ctrl+," },
        .{},
        .{ .title = "Quit", .key_text = "ctrl+Q" },
    } },
    .{ "Edit", &.{
        .{ .title = "Undo", .key_text = "ctrl+Z", .enabled = false },
        .{},
        .{ .title = "Cut", .key_text = "ctrl+X" },
        .{ .title = "Copy", .key_text = "ctrl+C" },
        .{ .title = "Paste", .key_text = "ctrl+V" },
    } },
    .{ "View", &.{
        .{ .title = "Zoom In", .key_text = "ctrl+=" },
        .{ .title = "Zoom Out", .key_text = "ctrl+-" },
        .{},
        .{ .title = "Next Pane", .key_text = "tab" },
    } },
    .{ "Help", &.{
        .{ .title = "Search" },
    } },
};

/// How many entries the Menus & Commands section's menus hold, separators included.
const bar_item_count = blk: {
    var count: usize = 0;
    for (bar_menus) |menu| count += menu[1].len;
    break :blk count;
};

/// The ziggui component gallery: a sidebar of sections, one panel per
/// section, and theme and appearance switchers that recolor it live.
///
/// Holds every piece of state the panels bind to, so the window and the
/// headless screenshot draw the same thing from the same value.
pub const Gallery = struct {
    const Self = @This();

    /// Allocates the state the panels bind to.
    allocator: std.mem.Allocator,

    /// The Terminal section's card.
    terminal_demo: gallery.TerminalDemo,
    /// The Markdown section's live editor.
    markdown_demo: gallery.MarkdownDemo,

    /// The Concurrency section's card (its `io` set by `main.zig`).
    task_demo: gallery.TaskDemo = .{},

    /// The Lists section's time grid card.
    guide_demo: gallery.GuideDemo = .{},
    /// The Lists section's TimeZone card.
    time_zone_demo: gallery.TimeZoneDemo = .{},
    /// The Images & Drawing section's ImageLoader card.
    image_loader_demo: gallery.ImageLoaderDemo,

    /// The section shown, its index (an index into `Section.all`, not its
    /// sidebar row: `sidebarSelection` maps the two).
    section: ziggui.State(i64),

    /// The Windows section's top band's segmented control's selection.
    top_bar_mode: ziggui.State(i64),

    /// The Windows section's top band's sidebar toggle's drawer (it slides nothing: the card shows the toggle).
    top_bar_sidebar: ziggui.DrawerState = .{},

    /// The Windows section's top band's inspector toggle's drawer.
    top_bar_inspector: ziggui.DrawerState = .{},

    /// Whether the window draws in its dark appearance.
    dark: ziggui.State(bool),

    /// The theme family drawn, an index into `ziggui.ThemeFamily.all`.
    theme_family: ziggui.State(i64),

    /// The accent drawn, an index into the accent switcher's choices: 0 for
    /// the theme's own, then `ziggui.Accent.all` from 1.
    accent: ziggui.State(i64),

    /// The macOS family's look, an index into `ziggui.MacosLook.all`: 0 for
    /// as this Mac draws, then Liquid Glass and flat.
    macos_look: ziggui.State(i64),

    /// The gallery's fonts, kept as an app keeps its own: published each
    /// frame (`BuildScope.setFonts`) and drawn in by every section's content
    /// (`.appFonts()`), the sidebar and top bar keeping the platform's sizes.
    /// Chosen on the Settings section's Fonts card, and with ⌘+, ⌘− and ⌘0
    /// (Ctrl elsewhere) outside the Text Editor; in memory only, as the theme is.
    fonts: ziggui.FontSettings = .{},

    /// Whether every card draws its every state side by side, its options
    /// hidden (the top bar's Every State switch, `--every-state`), as
    /// screenshots compare; each card shows the options chosen otherwise.
    every_state: ziggui.State(bool),

    /// The window's sidebar: shown or hidden by its toggle in the top bar
    /// and ⌃⌘S, its edge dragged; in memory only, as the theme is.
    sidebar_drawer: ziggui.DrawerState = .{},

    /// The Fonts card's pane over `fonts`, made again each frame where the gallery is (`fontsPane`).
    fonts_pane: ?ziggui.FontsPane = null,

    /// The Fonts card's sample diff's scroll position.
    fonts_diff_scroll: ziggui.ScrollState = .{},

    /// Whether the gallery lets the screensaver and sleep come while open (both, by default),
    /// chosen on the Settings section's Power card or the Settings window's
    /// Power page and applied at once
    /// (`PowerAssertions`); in memory only, as the theme is.
    power: ziggui.PowerSettings = .{},

    /// The Power card's and Power page's pane over `power`, made again each frame where the gallery is (`powerPane`).
    power_pane: ?ziggui.PowerPane = null,

    /// The gallery's look as an app saves it, for the Appearance pane: its
    /// family, accent and macOS look follow the theme switchers each frame
    /// and a choice in the pane sets them (`adoptAppearance`); Light or Dark
    /// sets the dark switch; High contrast draws the window in it. In memory
    /// only, as the theme is.
    appearance: ziggui.AppearanceSettings = .{},

    /// The Appearance card's and page's pane over `appearance`, made again each frame where the gallery is (`appearancePane`).
    appearance_pane: ?ziggui.AppearancePane = null,

    /// The detail pane's scroll position.
    scroll: ziggui.ScrollState = .{},

    /// The sidebar's list's scroll position, for a window too short for every
    /// row, and the list's focus identity (`ListOptions.scroll`).
    sidebar_scroll: ziggui.ScrollState = .{},

    /// Whether the sidebar's list has the keyboard focus (`.focused`): at
    /// launch, and again as the search hands it back, so ↑ and ↓ walk the
    /// sections; a press elsewhere takes it.
    sidebar_focused: ziggui.State(bool),

    /// Whether the sidebar (a tap or a key on its list, or its search's
    /// arrows) brought the section on show in, so it takes no keyboard focus
    /// as it comes in (`track`) and the next arrow still walks the sidebar.
    entered_from_sidebar: bool = false,

    /// The section the last frame showed, null before the first.
    shown_section: ?Section = null,

    /// The sidebar's search: its field, and the rows it leaves the list.
    search: gallery.SectionSearch,

    /// Whether the shown section's row waits to be scrolled into view: at
    /// launch (`--section` may pick one below the fold), and after the list
    /// changes (a search, or its end).
    reveal_pending: bool = true,

    /// The panels folded in from zigui's showcase, and their state.
    showcase: gallery.Showcase,

    /// The Text Editor section's editor.
    editor: gallery.Editor,

    /// The Lists section's row, outline, disclosure and pane cards, and their state.
    lists_demo: gallery.ListsDemo,
    /// The Forms section's cards and the Settings section's setting rows, and their state.
    forms_demo: gallery.FormsDemo,
    /// The Files section's file browser and file dialogs, and their state.
    files_demo: gallery.FilesDemo,
    /// The Scenes section's 3D scene.
    scene_demo: gallery.SceneDemo,
    /// The Scenes section's sky scene.
    sky_demo: gallery.SkyDemo,
    /// The modifier cards spread over several sections, and their state.
    modifiers_demo: gallery.ModifiersDemo,
    /// The Charts section's cards and the state of its sliders' chart.
    charts_demo: gallery.ChartsDemo,
    /// The Forms section's Touch ID card and its prompt.
    authentication_demo: gallery.AuthenticationDemo,
    /// The Windows section's notifications card and the last click.
    notifications_demo: gallery.NotificationsDemo = .{},

    /// The Media Video panel and its player.
    media: gallery.Media,

    /// The Pickers panel and its choices.
    pickers: gallery.Pickers,

    /// The Settings panel and its state.
    settings: gallery.SettingsPanel,

    /// The Settings section's Editing, Settings window and rows cards.
    components_demo: gallery.ComponentsDemo,

    /// The Media Web panel: its page and bookmarks.
    web: gallery.WebPanel,

    /// Whether the Chat panel's tool call is unfolded.
    tool_open: bool = false,

    /// The chat transcript card's transcript state.
    chat_transcript: ziggui.ChatTranscriptState,

    /// The chat transcript card's busy transcript, drawn beside the other under Every State.
    chat_transcript_busy: ziggui.ChatTranscriptState,

    /// The chat transcript card's Busy option.
    chat_busy: ziggui.State(bool),

    /// Whether the Chat panel's thought is unfolded: open at first, so the
    /// card shows a group both folded and unfolded.
    thought_open: bool = true,

    /// The Lists section's virtual list position.
    rows_scroll: ziggui.ScrollState = .{},

    /// The Lists section's selected table row.
    row_selected: usize = 2,

    /// The Diffs section's read-only diff position.
    plain_diff_scroll: ziggui.ScrollState = .{},

    /// The Diffs section's line-selecting diff position.
    lines_diff_scroll: ziggui.ScrollState = .{},

    /// The Diffs section's line-selecting diff's selection.
    lines_selection: ziggui.DiffSelection = .{},

    /// The Diffs section's outlined diff position.
    blocks_diff_scroll: ziggui.ScrollState = .{},

    /// The Diffs section's outlined diff's selection.
    blocks_selection: ziggui.DiffSelection = .{},

    /// The Lists section's wide virtual list position, both ways.
    wide_scroll: ziggui.ScrollState = .{},

    /// The Lists section's wide virtual list's selected lines (several: ⇧ extends, ⌘ toggles).
    wide_selection: ziggui.ListSelection,

    /// The Table section's large table: its scroll, sort, widths and selection.
    files: ziggui.TableState,

    /// The large table's file last opened (a double click or Return), or null.
    files_opened: ?usize = null,

    /// How many of the large table's rows are selected, counted as the selection changes.
    files_selected: usize = 0,

    /// The Diffs section's diff position.
    diff_scroll: ziggui.ScrollState = .{},
    /// The Diffs section's selected lines.
    diff_selection: ziggui.DiffSelection = .{},
    /// The hunk-links diff's find (⌘F while the Diffs section shows).
    diff_find: ziggui.DiffFindState,
    /// Whether that find's bar shows.
    diff_find_shown: ziggui.State(bool),

    /// The Diffs section's selected hunk.
    hunk_selected: usize = 0,

    /// The Navigation section's split views''s column divider.
    columns: ziggui.SplitState = .{ .initial_ratio = 0.35, .min_first = 120, .min_second = 160 },

    /// The Navigation section's split views''s row divider.
    rows: ziggui.SplitState = .{ .initial_ratio = 0.5, .min_first = 60, .min_second = 60 },

    /// The Presentations section's hover popover's rows: which one the pointer rests on.
    hover: ziggui.HoverState = .{},

    /// The Menus & Commands section's bar.
    menu_bar: ziggui.MenuBarState = .{},

    /// The Menus & Commands section's last chosen entry.
    menu_choice: []const u8 = "Nothing chosen yet.",

    /// The Menus & Commands section's recent-projects card, whose table is
    /// also macOS's File menu (`main.zig`).
    recents: gallery.RecentMenus = .{},

    /// The Menus & Commands section's entries, their actions pointing at this gallery (`barMenus`).
    bar_items: [bar_item_count]ziggui.MenuBarItem = undefined,

    /// What each of `bar_items` does.
    bar_choices: [bar_item_count]BarChoice = undefined,

    /// The Menus & Commands section's menus, over `bar_items`.
    bar_menus: [bar_menus.len]ziggui.MenuBarMenu = undefined,

    /// The Windows section's title-bar card's two bars' menus (the second one folded).
    title_menus: [2]ziggui.MenuBarState = .{ .{}, .{} },

    /// The Windows section's drawn title bars' menu bars, one a `WindowChrome` card.
    top_bar_menus: [4]ziggui.MenuBarState = .{ .{}, .{}, .{}, .{} },

    /// What the Windows section's title-bar card's window buttons last did.
    window_said: []const u8 = "No window button pressed yet.",

    /// Constructs a gallery on its first section, light, in the first theme
    /// family with its own accent.
    ///
    /// - `allocator`: allocator for the state; must outlive the gallery.
    /// - Returns: the gallery; propagates allocation failure.
    pub fn init(allocator: std.mem.Allocator) !Self {
        log.debug("{s}:{d} :: {s}", .{ @src().file, @src().line, @src().fn_name });

        var showcase = try gallery.Showcase.init(allocator);
        errdefer showcase.deinit();
        var editor = try gallery.Editor.init(allocator);
        errdefer editor.deinit();
        var lists_demo = try gallery.ListsDemo.init(allocator);
        errdefer lists_demo.deinit();
        var forms_demo = try gallery.FormsDemo.init(allocator);
        errdefer forms_demo.deinit();
        var files_demo = try gallery.FilesDemo.init(allocator);
        errdefer files_demo.deinit();
        var scene_demo = try gallery.SceneDemo.init(allocator);
        errdefer scene_demo.deinit();
        var sky_demo = try gallery.SkyDemo.init(allocator);
        errdefer sky_demo.deinit();
        var terminal_demo = try gallery.TerminalDemo.init(allocator);
        errdefer terminal_demo.deinit();
        var markdown_demo = try gallery.MarkdownDemo.init(allocator);
        errdefer markdown_demo.deinit();
        var components_demo = try gallery.ComponentsDemo.init(allocator);
        errdefer components_demo.deinit();
        const web = try gallery.WebPanel.init(allocator);
        var self = Self{
            .allocator = allocator,
            .terminal_demo = terminal_demo,
            .markdown_demo = markdown_demo,
            .components_demo = components_demo,
            .image_loader_demo = gallery.ImageLoaderDemo.init(allocator),
            .section = ziggui.State(i64).init(allocator, 0),
            .dark = ziggui.State(bool).init(allocator, false),
            .sidebar_focused = ziggui.State(bool).init(allocator, true),
            .every_state = ziggui.State(bool).init(allocator, false),
            .wide_selection = ziggui.ListSelection.init(allocator),
            .theme_family = ziggui.State(i64).init(allocator, 0),
            .accent = ziggui.State(i64).init(allocator, 0),
            .macos_look = ziggui.State(i64).init(allocator, 0),
            .top_bar_mode = ziggui.State(i64).init(allocator, 0),
            .showcase = showcase,
            .editor = editor,
            .lists_demo = lists_demo,
            .forms_demo = forms_demo,
            .files_demo = files_demo,
            .scene_demo = scene_demo,
            .sky_demo = sky_demo,
            .modifiers_demo = gallery.ModifiersDemo.init(allocator),
            .charts_demo = gallery.ChartsDemo.init(allocator),
            .authentication_demo = gallery.AuthenticationDemo.init(),
            .media = gallery.Media.init(allocator),
            .pickers = gallery.Pickers.init(allocator),
            .settings = gallery.SettingsPanel.init(allocator),
            .web = web,
            .search = gallery.SectionSearch.init(allocator),
            .files = ziggui.TableState.init(allocator),
            .diff_find = ziggui.DiffFindState.init(allocator),
            .diff_find_shown = ziggui.State(bool).init(allocator, false),
            .chat_transcript = ziggui.ChatTranscriptState.init(allocator),
            .chat_transcript_busy = ziggui.ChatTranscriptState.init(allocator),
            .chat_busy = ziggui.State(bool).init(allocator, false),
        };
        // The third file starts selected, so the card shows a selection.
        try self.files.ids.put(allocator, 2, {});
        self.files_selected = 1;
        return self;
    }

    /// Releases the gallery's state.
    ///
    /// - `self`: the gallery to tear down.
    pub fn deinit(self: *Self) void {
        // Its query borrows the search field freed below.
        gallery.CardDisplay.shared().* = .{};
        self.chat_busy.deinit();
        self.chat_transcript_busy.deinit();
        self.chat_transcript.deinit();
        self.task_demo.deinit();
        self.components_demo.deinit();
        self.terminal_demo.deinit();
        self.markdown_demo.deinit();
        self.image_loader_demo.deinit();
        self.diff_find_shown.deinit();
        self.diff_find.deinit();
        self.files.deinit();
        self.search.deinit();
        self.web.deinit();
        self.settings.deinit();
        self.pickers.deinit();
        self.media.deinit();
        self.charts_demo.deinit();
        self.authentication_demo.deinit();
        self.modifiers_demo.deinit();
        self.sky_demo.deinit();
        self.scene_demo.deinit();
        self.files_demo.deinit();
        self.forms_demo.deinit();
        self.lists_demo.deinit();
        self.editor.deinit();
        self.showcase.deinit();
        self.top_bar_mode.deinit();
        self.macos_look.deinit();
        self.accent.deinit();
        self.theme_family.deinit();
        self.wide_selection.deinit();
        self.every_state.deinit();
        self.sidebar_focused.deinit();
        self.dark.deinit();
        self.section.deinit();
    }

    /// The theme the switchers select.
    ///
    /// - `self`: the gallery.
    /// - Returns: the theme family (macOS in the chosen look) in its light or
    ///   dark scheme, in the chosen accent as the apps draw it
    ///   (`ziggui.Accent.themeForLook`), or its own.
    pub fn theme(self: *const Self) ziggui.Theme {
        const chosen = if (accents[self.accentIndex()]) |accent| accent.themeForLook(self.family(), self.macosLook(), self.dark.get()) else self.ownTheme();
        return if (self.appearance.high_contrast) ziggui.AppearanceSettings.withHighContrast(chosen) else chosen;
    }

    /// Builds the window's view tree: the sidebar beside the selected panel,
    /// or the Media Video panel's player alone while it is full screen.
    ///
    /// Called once per frame, inside `BuildScope.begin`/`end`.
    ///
    /// - `self`: the gallery supplying the state.
    /// - Returns: the root view.
    pub fn body(self: *Self) ziggui.View {
        // What the content draws in and its diffs and tables measure, before anything is built.
        ziggui.BuildScope.shared().setFonts(self.fonts);
        self.followSearch();
        // What every card reads as it builds: the states it draws, and what the search marks.
        gallery.CardDisplay.shared().* = .{ .every_state = self.every_state.get(), .query = self.search.query() };
        self.track(Section.at(self.section.get()));
        const active_theme = self.theme();
        // The Media Video panel's player, full screen: nothing else shows but the
        // sheet and alerts (the quit question).
        self.media.syncFullScreen();
        // Voice memos record and play on whatever section shows.
        self.media.memos.update();
        // And the Touch ID card's prompt answers whatever section shows.
        self.authentication_demo.update();
        // A notification's click comes back whatever section shows.
        self.notifications_demo.update();
        // The sky card's frame-rate cap holds only while the Scenes section shows.
        self.sky_demo.applyFrameRate(Section.at(self.section.get()) == .scenes);
        if (self.media.expanded) return self.showcase.presentations(self.media.expandedView(), active_theme);
        const root = ziggui.VStack(.{
            self.topBar(active_theme),
            ziggui.Divider(),
            ziggui.NavigationSplitView(.{ .column_visibility = self.sidebar_drawer.visibilityBinding() }, self.sidebar(active_theme), self.detail(active_theme)),
        }).spacing(0);
        return self.showcase.presentations(root, active_theme);
    }

    /// The Menus & Commands section's menus, each entry's action recording its title
    /// in `menu_choice`. Rebuilt in place on each call (no allocation), so
    /// the actions point at the gallery where it is now.
    ///
    /// - `self`: the gallery.
    /// - Returns: the menus, in `self`.
    pub fn barMenus(self: *Self) []const ziggui.MenuBarMenu {
        var at: usize = 0;
        for (bar_menus, 0..) |menu, index| {
            const first = at;
            for (menu[1]) |item| {
                self.bar_choices[at] = .{ .gallery = self, .title = item.title };
                self.bar_items[at] = item;
                if (item.title.len > 0) self.bar_items[at].action = ziggui.Callback.init(BarChoice, &self.bar_choices[at], BarChoice.choose);
                at += 1;
            }
            self.bar_menus[index] = .{ .title = menu[0], .items = self.bar_items[first..at], .width = 220 };
        }
        return &self.bar_menus;
    }

    /// A key went down (ziggui's raw event), for the Menus & Commands section's bar:
    /// `MenuBarState.appKeyDown`, live only while the panel shows with nothing
    /// modal over it (Alt may start a tap; the open menu's keys). Not live,
    /// the bar still learns Alt is down, so a held Alt's repeats start no tap.
    ///
    /// - `self`: the gallery.
    /// - `keycode`: the event's `SDL_Keycode`.
    /// - `modifiers`: its `SDL_Keymod` mask.
    /// - Returns: true when the menu used it.
    pub fn menuKeyDown(self: *Self, keycode: u32, modifiers: u16) bool {
        const live = self.barLive();
        return self.menu_bar.appKeyDown(live, if (live) self.barMenus() else &.{}, keycode, modifiers);
    }

    /// A key went down (ziggui's raw event), after the focused view and the
    /// views around it left it: Esc takes the Media Video panel's player out
    /// of full screen, unless a sheet or alert is up; then the Menu Bar
    /// panel's keys, then, with nothing modal up, the sidebar search's keys
    /// while its field has the keyboard (`searchKeyDown`), the text size
    /// keys, else the section's own (the Text Editor's shortcuts). The
    /// sidebar, lists, tables and the File Browser take their keys
    /// themselves while focused.
    ///
    /// - `self`: the gallery.
    /// - `keycode`: the event's `SDL_Keycode`.
    /// - `modifiers`: its `SDL_Keymod` mask.
    /// - Returns: true when a panel used it.
    pub fn keyDown(self: *Self, keycode: u32, modifiers: u16) bool {
        // Not under a sheet or alert (the quit question): Esc is theirs then.
        if (self.media.expanded and keycode == ziggui.SdlKey.escape and !self.presentsModal()) {
            self.media.toggleExpanded();
            return true;
        }
        if (self.menuKeyDown(keycode, modifiers)) return true;
        if (self.presentsModal()) return false;
        if (self.sidebarKeyDown(keycode, modifiers)) return true;
        if (ziggui.Focus.shared().focused() == &self.search.field) return self.searchKeyDown(keycode, modifiers);
        if (self.textSizeKeyDown(keycode, modifiers)) return true;
        // The sidebar, the lists, tables and the File Browser take their keys
        // themselves while they have the focus (`.focusable`, `.onMoveCommand`).
        return switch (Section.at(self.section.get())) {
            .textEditor => self.editor.keyDown(keycode, modifiers),
            .lists => self.lists_demo.editableKeyDown(keycode, modifiers),
            .mediaAudio => self.media.memos.keyDown(keycode, modifiers),
            .table => self.tableKeyDown(),
            .diffs => self.diffKeyDown(keycode, modifiers),
            else => false,
        };
    }

    /// The Scenes section's scenes, for the event loop's pinches and
    /// ⌘-scrolls, while that section shows with nothing modal over it (each
    /// takes a gesture only over the part of its view on screen).
    ///
    /// - `self`: the gallery.
    /// - Returns: the scenes, or null when they are not showing.
    pub fn shownScenes(self: *Self) ?[2]*ziggui.Scene {
        if (self.presentsModal()) return null;
        if (Section.at(self.section.get()) != .scenes) return null;
        return .{ &self.scene_demo.scene, &self.sky_demo.scene };
    }

    /// The Images & Drawing section's picture zoom, for the event loop's pinches
    /// and ⌘-scrolls, while that panel shows with nothing modal over it.
    ///
    /// - `self`: the gallery.
    /// - Returns: the zoom, or null when the picture is not showing.
    pub fn pictureZoom(self: *Self) ?*ziggui.ZoomState {
        if (self.presentsModal()) return null;
        if (Section.at(self.section.get()) != .images) return null;
        return &self.showcase.picture_zoom;
    }

    /// A key came up (ziggui's raw event): the Menus & Commands section's Alt tap
    /// (`menuKeyUp`), and the Presentations section's last key-up.
    ///
    /// - `self`: the gallery.
    /// - `keycode`: the event's `SDL_Keycode`.
    pub fn keyUp(self: *Self, keycode: u32) void {
        self.menuKeyUp(keycode);
        self.showcase.keyUp(keycode);
    }

    /// A quit was asked for (the window's close button, ⌘Q): the Menus &
    /// Commands section's "Ask before quitting" may present a question instead.
    ///
    /// - `self`: the gallery.
    /// - Returns: true to let the quit end the loop.
    pub fn quitRequested(self: *Self) bool {
        return self.showcase.quitRequested();
    }

    /// A key came up (ziggui's raw event): Alt after a tap opens the Menus &
    /// Commands section's first menu, or closes the open one (`MenuBarState.appKeyUp`).
    /// Taken on every section and under a modal, where the bar is not live:
    /// it opens nothing there but learns Alt is up.
    ///
    /// - `self`: the gallery.
    /// - `keycode`: the event's `SDL_Keycode`.
    pub fn menuKeyUp(self: *Self, keycode: u32) void {
        const live = self.barLive();
        _ = self.menu_bar.appKeyUp(live, if (live) self.barMenus() else &.{}, keycode);
    }

    /// Folds or unfolds the Chat panel's tool call.
    ///
    /// - `self`: the gallery.
    pub fn toggleTool(self: *Self) void {
        self.tool_open = !self.tool_open;
    }

    /// Folds or unfolds the Chat panel's thought.
    ///
    /// - `self`: the gallery.
    pub fn toggleThought(self: *Self) void {
        self.thought_open = !self.thought_open;
    }

    /// Selects a row of the Lists section's table rows.
    ///
    /// - `self`: the gallery.
    /// - `index`: the row.
    pub fn selectRowAt(self: *Self, index: usize) void {
        self.row_selected = index;
    }

    /// Selects a hunk of the Diffs section's diff.
    ///
    /// - `self`: the gallery.
    /// - `index`: the hunk.
    pub fn selectHunk(self: *Self, index: usize) void {
        self.hunk_selected = index;
    }

    /// ⌃⌘S (Ctrl+Alt+S elsewhere), View → Hide Sidebar on a Mac: shows or
    /// hides the window's sidebar, as its toggle in the top bar does.
    ///
    /// - `self`: the gallery.
    /// - `keycode`: the event's `SDL_Keycode`.
    /// - `modifiers`: its `SDL_Keymod` mask.
    /// - Returns: true when it was the key.
    fn sidebarKeyDown(self: *Self, keycode: u32, modifiers: u16) bool {
        const key = ziggui.Key.fromSdl(keycode, modifiers, gallery.is_macos) orelse return false;
        const chord = if (gallery.is_macos) key.command and key.control else key.command and key.alt;
        if (!chord or key.shift or key.char != 's') return false;
        self.sidebar_drawer.shown = !self.sidebar_drawer.shown;
        return true;
    }

    /// ⌘+ (or ⌘=), ⌘− and ⌘0 (Ctrl elsewhere): the gallery's text bigger,
    /// smaller or at its actual size (`FontSettings.step`, `resetSizes`).
    /// Not in the Text Editor, whose own size they set, nor while a terminal
    /// holds the keyboard.
    ///
    /// - `self`: the gallery.
    /// - `keycode`: the event's `SDL_Keycode`.
    /// - `modifiers`: its `SDL_Keymod` mask.
    /// - Returns: true when it was one of them.
    fn textSizeKeyDown(self: *Self, keycode: u32, modifiers: u16) bool {
        const section = Section.at(self.section.get());
        if (section == .textEditor or (section == .terminal and self.terminal_demo.hasKeys())) return false;
        const key = ziggui.Key.fromSdl(keycode, modifiers, gallery.is_macos) orelse return false;
        if (!key.command or key.alt or key.control) return false;
        _ = switch (key.char orelse return false) {
            '=', '+' => self.fonts.step(1),
            '-' => self.fonts.step(-1),
            '0' => self.fonts.resetSizes(),
            else => return false,
        };
        return true;
    }

    /// The window's top band: the sidebar's list switch (sections or
    /// components) after the inset, the title centred. On macOS the band is
    /// the unified title bar, the traffic lights in its inset.
    ///
    /// - `self`: the gallery.
    /// - `active_theme`: the theme this frame draws with.
    /// - Returns: the band.
    fn topBar(self: *Self, active_theme: ziggui.Theme) ziggui.View {
        const title = ziggui.Text(gallery.window_title).font(.headline).foregroundStyle(active_theme.colors.label).truncated();
        return ziggui.WindowChrome.topBarWith(.{
            .sidebar = self.sidebar_drawer.binding(),
            .leading = ziggui.IconSegmentedControl(self.listingBinding(), &listing_segments),
            .leading_width = ziggui.IconSegment.controlWidth(listing_segments.len),
            .trailing = ziggui.Toggle("Every State", self.every_state.binding()).toggleStyle(.checkbox).help("Draw every card in all its states, its options hidden"),
            .trailing_width = every_state_width,
        }, title, gallery.is_macos);
    }

    /// The top bar's switch: which list the sidebar shows.
    ///
    /// - `self`: the gallery.
    /// - Returns: the binding, 0 for the sections, 1 for the components.
    fn listingBinding(self: *Self) ziggui.Binding(i64) {
        return .{ .context = self, .get_fn = Self.listingIndex, .set_fn = Self.chooseListing };
    }

    /// The list the sidebar shows (`listingBinding`'s reader).
    ///
    /// - `context`: the gallery.
    /// - Returns: 0 for the sections, 1 for the components.
    fn listingIndex(context: *anyopaque) i64 {
        const self: *Self = @ptrCast(@alignCast(context));
        return if (self.search.listing == .components) 1 else 0;
    }

    /// Switches the sidebar's list (`listingBinding`'s writer), the section
    /// shown kept and its row scrolled into view once drawn.
    ///
    /// - `context`: the gallery.
    /// - `index`: 0 for the sections, 1 for the components.
    fn chooseListing(context: *anyopaque, index: i64) void {
        const self: *Self = @ptrCast(@alignCast(context));
        if (self.search.setListing(if (index == 1) .components else .sections)) self.reveal_pending = true;
    }

    /// The sidebar: the title, a row per section, then the switchers.
    ///
    /// - `self`: the gallery.
    /// - `active_theme`: the theme this frame draws with.
    /// - Returns: the sidebar view.
    fn sidebar(self: *Self, active_theme: ziggui.Theme) ziggui.View {
        return ziggui.VStack(.{
            ziggui.HStack(.{
                ziggui.Icon(.boxes, 20, active_theme.colors.accent),
                ziggui.Text("ziggui").font(.headline),
                ziggui.Spacer(),
            }).spacing(8).paddingInsets(.{ .top = 8, .leading = 10, .bottom = 4, .trailing = 8 }),
            ziggui.HStack(.{
                ziggui.SearchField("Search components", &self.search.field, ziggui.Callback.init(Self, self, Self.searchSubmitted), null),
            }).paddingInsets(.{ .leading = 2, .bottom = 4, .trailing = 2 }),
            self.sidebarList(active_theme),
            ziggui.Divider(),
            ziggui.VStack(.{
                ziggui.ThemeFamilyPicker(self.theme_family.binding(), self.accent.binding()),
                self.accentSwatches(active_theme),
            }).spacing(8).alignment(.leading).padding(4),
        }).spacing(4).padding(8).frameMaxHeight().backgroundMaterial(.thin);
    }

    /// The sidebar's dark-mode button: a moon on the accent while the window
    /// draws dark, a sun otherwise; a tap flips it.
    ///
    /// - `self`: the gallery.
    /// - `active_theme`: the theme this frame draws with.
    /// - Returns: the button.
    fn darkModeButton(self: *Self, active_theme: ziggui.Theme) ziggui.View {
        const colors = active_theme.colors;
        const dark = self.dark.get();
        return ziggui.ZStack(.{
            ziggui.Icon(if (dark) .moon else .sun, 13, if (dark) colors.on_accent else colors.label),
        }).frame(dark_button_size, dark_button_size)
            .background(if (dark) colors.accent else colors.quaternary_fill)
            .cornerRadius(active_theme.metrics.radius(dark_button_radius))
            .onTapGesture(ziggui.Callback.init(Self, self, Self.toggleDark))
            .help(if (dark) "Dark mode: on" else "Dark mode: off")
            .accessibilityLabel("Dark mode")
            .accessibilityAddTraits(.{ .is_button = true, .is_selected = dark });
    }

    /// Flips the window between its light and dark appearance (the sidebar's dark-mode button).
    ///
    /// - `self`: the gallery.
    fn toggleDark(self: *Self) void {
        self.dark.set(!self.dark.get());
    }

    /// The accent switcher: a row of tappable color dots, the chosen one
    /// ringed; the first shows the theme's own accent; the dark-mode button
    /// ends the row.
    ///
    /// - `self`: the gallery.
    /// - `active_theme`: the theme this frame draws with.
    /// - Returns: the row.
    fn accentSwatches(self: *Self, active_theme: ziggui.Theme) ziggui.View {
        const chosen = self.accentIndex();
        const own = self.ownTheme().colors.accent;
        // The stack copies its children into the frame's build arena.
        var dots: [accents.len + 2]ziggui.View = undefined;
        for (accents, 0..) |choice, index| {
            const swatch = if (choice) |accent| accent.color() else own;
            const dot = if (index == chosen) ziggui.ZStack(.{
                ziggui.Circle(active_theme.colors.label).frame(swatch_size, swatch_size),
                ziggui.Circle(active_theme.colors.window_background).frame(swatch_size - 4, swatch_size - 4),
                ziggui.Circle(swatch).frame(swatch_size - 8, swatch_size - 8),
            }) else ziggui.ZStack(.{
                ziggui.Circle(swatch).frame(swatch_size - 6, swatch_size - 6),
            });
            dots[index] = dot.frame(swatch_size, swatch_row_height).onTapGesture(ziggui.Callback.select(self.accent.binding(), @intCast(index)));
        }
        dots[accents.len] = ziggui.Spacer();
        dots[accents.len + 1] = self.darkModeButton(active_theme);
        return ziggui.HStack(@as([]const ziggui.View, &dots)).spacing(1).frameMaxWidth();
    }

    /// The selected section's panel, titled and scrolled as a whole unless
    /// it fills the pane itself (`Section.fills`).
    ///
    /// - `self`: the gallery.
    /// - `active_theme`: the theme this frame draws with.
    /// - Returns: the detail view.
    fn detail(self: *Self, active_theme: ziggui.Theme) ziggui.View {
        const section = Section.at(self.section.get());
        // The content draws in the gallery's fonts; the sidebar and top bar keep the platform's.
        if (section.fills()) return self.panel(section, active_theme).appFonts();
        const content = ziggui.VStack(.{
            gallery.Card.marked(section.label(), .largeTitle, false, active_theme.typography.large_title.weight, active_theme.colors.label).frameMaxWidth().frameAlign(.leading),
            self.panel(section, active_theme),
        }).spacing(16).appFonts();
        return ziggui.ScrollViewState(&self.scroll, content.padding(20).frameMaxWidth())
            .frameMaxWidth()
            .frameMaxHeight();
    }

    /// The body of `section`'s panel, below its title; for a panel that
    /// fills the pane, the whole panel.
    ///
    /// - `self`: the gallery.
    /// - `section`: the section to draw.
    /// - `active_theme`: the theme this frame draws with.
    /// - Returns: the panel's view.
    fn panel(self: *Self, section: Section, active_theme: ziggui.Theme) ziggui.View {
        return switch (section) {
            .text => Self.cards(.{ self.showcase.typeScaleCard(active_theme), self.modifiers_demo.textStyleCard(active_theme), self.showcase.wrappedTextCard(active_theme), self.showcase.truncationCard(active_theme), self.showcase.richTextCard(active_theme), self.showcase.highlightedTextCard(active_theme), self.showcase.labelCard(active_theme), self.showcase.textFieldCard(active_theme), self.showcase.searchFieldCard(active_theme), self.showcase.secureFieldCard(active_theme), self.modifiers_demo.plainFieldsCard(active_theme) }),
            .textEditor => self.editor.body(active_theme),
            .controls => Self.cards(.{ self.showcase.buttonsCard(active_theme), self.showcase.togglesCard(active_theme), self.showcase.sliderCard(active_theme), self.showcase.progressCard(active_theme), self.showcase.stepperCard(active_theme), self.showcase.controlGroupCard(active_theme), self.showcase.badgeCard(active_theme), self.showcase.keyCapCard(active_theme), self.modifiers_demo.accessibilityCard(active_theme) }),
            .pickers => Self.cards(.{ self.pickers.panel(active_theme), self.pickers.colorCard(active_theme), self.appearancePickerCard(active_theme) }),
            .images => Self.cards(.{ self.showcase.canvasPanel(active_theme), self.showcase.shapesCard(active_theme), self.showcase.gradientCard(active_theme), self.showcase.timelineCard(active_theme), self.image_loader_demo.card(active_theme), self.showcase.iconGalleryCard(active_theme) }),
            .layout => Self.cards(.{ self.showcase.stacksCard(active_theme), self.showcase.flowStackCard(active_theme), self.showcase.gridCard(active_theme), self.showcase.verticalGridCard(active_theme), self.showcase.horizontalGridCard(active_theme), self.showcase.dividersCard(active_theme), self.modifiers_demo.framesCard(active_theme), self.showcase.geometryPanel(active_theme), self.showcase.scrollViewsCard(active_theme), self.showcase.scrollIndicatorsCard(active_theme) }),
            .lists => Self.cards(.{ self.lists_demo.rowsPanel(active_theme), self.lists_demo.reorderPanel(active_theme), self.lists_demo.swapPanel(active_theme), self.lists_demo.outlinePanel(active_theme), self.lists_demo.disclosureCard(active_theme), self.lists_demo.editablePanel(active_theme), self.lists_demo.checkListCard(active_theme), self.lists_demo.listCard(active_theme), self.lists_demo.sectionedListCard(active_theme), self.lists_demo.paneCard(active_theme), self.lists_demo.unavailableCard(active_theme), self.wideListCard(active_theme), self.guide_demo.card(active_theme), self.time_zone_demo.card(active_theme), self.virtualListCard(active_theme), self.modifiers_demo.hoverRowsCard(active_theme), self.modifiers_demo.logCard(active_theme) }),
            .table => Self.cards(.{ self.showcase.tableCard(active_theme), self.manyRowsTableCard(active_theme), self.showcase.filterTableCard(active_theme), self.showcase.highlightTableCard(active_theme), self.showcase.fittedTableCard(active_theme), self.showcase.headerlessTableCard(active_theme), self.showcase.cellTableCard(active_theme) }),
            .navigation => self.showcase.navigationPanel(active_theme, section.label(), Self.cards(.{ self.showcase.tabViewCard(active_theme), self.showcase.tabBarCard(active_theme), self.splitPanel(active_theme) })),
            .presentations => Self.cards(.{ self.showcase.modalCard(active_theme), self.showcase.confirmAlertCard(active_theme), self.showcase.popoverCard(active_theme), self.showcase.passthroughCard(active_theme), self.showcase.onHoverCard(active_theme), self.hoverPanel(active_theme) }),
            .menus => Self.cards(.{ self.menuBarPanel(active_theme), self.recents.card(active_theme), self.showcase.menuCard(active_theme), self.showcase.contextMenuCard(active_theme), self.showcase.menuListCard(active_theme), self.showcase.keyUpsCard(active_theme), self.modifiers_demo.focusCard(active_theme) }),
            .windows => Self.cards(.{ self.titleBarPanel(active_theme), self.topBarPanel(active_theme), self.showcase.customTitleBarCard(active_theme, ziggui.WindowButtonStyle.forFamily(self.family())), Self.statusLinePanel(active_theme), self.noticeBarCard(active_theme), self.windowsCard(active_theme), self.displaysCard(active_theme), self.notifications_demo.card(active_theme) }),
            .terminal => Self.cards(.{self.terminal_demo.card(active_theme)}),
            .concurrency => Self.cards(.{ self.task_demo.card(active_theme), self.task_demo.observableCard(active_theme) }),
            .markdown => Self.cards(.{ self.markdown_demo.card(active_theme), self.markdown_demo.inlineCard(active_theme) }),
            .effects => Self.cards(.{ self.showcase.effectsPanel(active_theme), self.showcase.systemColorsCard(active_theme), self.showcase.materialCard(active_theme), self.modifiers_demo.fillCard(active_theme) }),
            .forms => Self.cards(.{ self.forms_demo.groupedFormCard(active_theme), self.forms_demo.labeledFieldCard(active_theme), self.forms_demo.keyValueEditorCard(active_theme), self.forms_demo.tokenFieldCard(active_theme), self.authentication_demo.card(active_theme) }),
            .settings => Self.cards(.{ self.forms_demo.settingRowCard(active_theme), self.themeFamilyCard(active_theme), self.themeAccentCard(active_theme), self.settings.panel(active_theme), self.appearancePaneCard(active_theme), self.fontsPaneCard(active_theme), self.components_demo.editingCard(active_theme), self.powerPaneCard(active_theme), self.components_demo.windowCard(active_theme, self.settingsPanes()), self.components_demo.rowsCard(active_theme) }),
            .files => self.files_demo.filesPanel(active_theme),
            .mediaAudio => self.media.audioPanel(active_theme),
            .mediaVideo => self.media.videoPanel(active_theme),
            .mediaWeb => self.web.panel(active_theme, section.label()),
            .mediaNative => self.media.nativePanel(active_theme),
            .chat => self.chatPanel(active_theme),
            .diffs => Self.cards(.{ self.diffViewCard(active_theme), self.selectableDiffCard(active_theme), self.blocksDiffCard(active_theme), self.diffCard(active_theme) }),
            .scenes => Self.cards(.{ self.scene_demo.card(active_theme), self.sky_demo.card(active_theme) }),
            .charts => self.charts_demo.panel(active_theme),
        };
    }

    /// A section's cards, top to bottom, 16 points apart, as every panel stacks them.
    ///
    /// - `views`: the cards (or whole panels), a tuple literal.
    /// - Returns: the stack.
    fn cards(views: anytype) ziggui.View {
        return ziggui.VStack(views).spacing(16);
    }

    /// Notes the section this frame shows. On a change, no field or list but
    /// the sidebar's search keeps the keyboard (keys must not reach one not drawn), leaving
    /// Navigation empties its stack, the Editor takes the keyboard as it comes
    /// in unless the sidebar brought it, and the Video and Audio
    /// Player panels read the system the first time.
    ///
    /// - `self`: the gallery.
    /// - `section`: the section this frame shows.
    fn track(self: *Self, section: Section) void {
        if (self.shown_section == section) return;
        self.shown_section = section;
        const by_keys = self.entered_from_sidebar;
        self.entered_from_sidebar = false;
        // The search field keeps the keyboard while what is typed changes the section.
        // A view not drawn loses the focus by itself; a field is let go here.
        if (ziggui.Focus.shared().focused()) |field| if (field != &self.search.field) ziggui.Focus.shared().clear();
        if (section != .navigation) self.showcase.clearNavigation();
        if (section == .textEditor and !by_keys) self.editor.focus();
        if (section == .mediaVideo or section == .mediaAudio) self.media.showPanel();
    }

    /// The Chat panel: status marks, chips, and a transcript of blocks.
    ///
    /// - `self`: the gallery.
    /// - `active_theme`: the theme this frame draws with.
    /// - Returns: the panel's view.
    fn chatPanel(self: *Self, active_theme: ziggui.Theme) ziggui.View {
        const toggle = ziggui.Callback.init(Self, self, Self.toggleTool);
        return ziggui.VStack(.{
            gallery.Card.view(active_theme, "Status marks", "ziggui.StatusMark", ziggui.HStack(.{
                ziggui.StatusMark(.idle, 10),     ziggui.Text("idle").font(.footnote),
                ziggui.StatusMark(.busy, 10),     ziggui.Text("busy").font(.footnote),
                ziggui.StatusMark(.waiting, 10),  ziggui.Text("waiting").font(.footnote),
                ziggui.StatusMark(.starting, 10), ziggui.Text("starting").font(.footnote),
                ziggui.StatusMark(.stopped, 10),  ziggui.Text("stopped").font(.footnote),
                ziggui.Spacer(),
            }).spacing(6)),
            gallery.Card.view(active_theme, "Chips", "ziggui.Chip", ziggui.HStack(.{
                ziggui.Chip("Ask before edits", .shield, toggle),
                ziggui.Chip("Opus", .sparkles, toggle),
                ziggui.Chip("screenshot.png · 84 KB", .image, null),
                ziggui.Spacer(),
            }).spacing(8)),
            gallery.Card.view(active_theme, "Transcript", "ziggui.Bubble · ziggui.CodeBlock · ziggui.Quote", ziggui.VStack(.{
                Self.leading(ziggui.Bubble(ziggui.WrappedText("List the files and explain the build."), active_theme.colors.accent.withAlpha(0.16))),
                ziggui.DisclosureGroup(
                    ziggui.Text("Thought for 4 seconds").font(.footnote).foregroundStyle(active_theme.colors.secondary_label),
                    self.thought_open,
                    ziggui.Callback.init(Self, self, Self.toggleThought),
                    ziggui.WrappedText("The build file names every step; list the folder first.").font(.footnote).foregroundStyle(active_theme.colors.secondary_label),
                ),
                ziggui.DisclosureGroupAccessory(
                    ziggui.Text("ls -la").font(.footnote).monospaced(),
                    ziggui.Badge("3 files", .neutral),
                    self.tool_open,
                    toggle,
                    ziggui.CodeBlock("build.zig\nbuild.zig.zon\nsrc/"),
                ),
                ziggui.WrappedText("The build is driven by build.zig:"),
                ziggui.CodeBlock("pub fn build(b: *std.Build) void {\n    // ...\n}"),
                ziggui.Quote(ziggui.WrappedText("Tip: run zig build test after every change.").foregroundStyle(active_theme.colors.secondary_label)),
            }).spacing(10).alignment(.leading)),
            self.chatTranscriptCard(active_theme),
        }).spacing(16);
    }

    /// The chat transcript card: a short conversation as `ChatTranscript`
    /// draws it, the Busy option marking the newest reply; idle and busy side
    /// by side under Every State.
    ///
    /// - `self`: the gallery.
    /// - `active_theme`: the theme this frame draws with.
    /// - Returns: the card.
    fn chatTranscriptCard(self: *Self, active_theme: ziggui.Theme) ziggui.View {
        const title = "ChatTranscript: messages as bubbles, code and quotes inside, the newest kept in sight, only those in view built";
        const options = gallery.Card.options(.{ziggui.Toggle("Busy", self.chat_busy.binding()).toggleStyle(.checkbox).help("Mark the newest reply as still being written")});
        if (!gallery.CardDisplay.shared().showsEvery(chat_transcript_names)) {
            const transcript = ziggui.ChatTranscript(&self.chat_transcript, &chat_conversation, .{ .busy = self.chat_busy.get() }).frameHeight(chat_transcript_height);
            return gallery.Card.viewWith(active_theme, title, chat_transcript_names, options, gallery.Card.sample(active_theme, "ziggui.ChatTranscript", transcript));
        }
        const every = ziggui.HStack(.{
            gallery.Card.state(active_theme, "Idle", ziggui.ChatTranscript(&self.chat_transcript, &chat_conversation, .{}).frameHeight(chat_transcript_height)),
            gallery.Card.state(active_theme, "Busy", ziggui.ChatTranscript(&self.chat_transcript_busy, &chat_conversation, .{ .busy = true }).frameHeight(chat_transcript_height)),
        }).spacing(16).alignment(.top).frameMaxWidth();
        return gallery.Card.viewWith(active_theme, title, chat_transcript_names, options, every);
    }

    /// The virtual list card: 10,000 selectable rows, only those in view built.
    ///
    /// - `self`: the gallery.
    /// - `active_theme`: the theme this frame draws with.
    /// - Returns: the card.
    fn virtualListCard(self: *Self, active_theme: ziggui.Theme) ziggui.View {
        return gallery.Card.view(active_theme, "A virtual list: 10,000 rows, only those in view built; a tap selects, then ↑↓ PgUp PgDn Home End move", "ziggui.VirtualList", ziggui.VirtualList(Self, self, file_count, ziggui.SelectableRowStyle.scaled(file_row_height), &self.rows_scroll, Self.fileRow, .{ .selection = self.rowSelection() }).frameHeight(150));
    }

    /// The wide list card: 1,000 long lines, built only while in view, that
    /// scroll sideways too.
    ///
    /// - `self`: the gallery.
    /// - `active_theme`: the theme this frame draws with.
    /// - Returns: the card.
    fn wideListCard(self: *Self, active_theme: ziggui.Theme) ziggui.View {
        return gallery.Card.view(active_theme, "A virtual list that scrolls sideways too (1,000 long lines); a tap selects, ⇧ extends, ⌘ toggles, then ↑↓ move", "ziggui.VirtualListBoth", ziggui.VirtualListBoth(Self, self, 1000, ziggui.SelectableRowStyle.scaled(file_row_height), &self.wide_scroll, Self.wideRow, 0, .{ .selections = &self.wide_selection })
            .frameMaxWidth().frameHeight(130).background(active_theme.colors.secondary_background).cornerRadius(6));
    }

    /// One line of the wide list card, longer than the card is wide, filled
    /// while selected: the accent while the list has the keyboard focus.
    ///
    /// - `self`: the gallery.
    /// - `index`: the line.
    /// - Returns: the line.
    fn wideRow(self: *const Self, index: usize) ziggui.View {
        const line = ziggui.BuildScope.shared().allocator().print("{d:0>4}  a line too long for the card, so the list scrolls sideways to show the rest of it, gutter and all", .{index}) catch @panic("oom");
        const text = ziggui.Text(line).monospaced().padding(4);
        if (!self.wide_selection.contains(index)) return text;
        const tokens = ziggui.BuildScope.shared().tokens();
        const focused = ziggui.Focus.shared().holdsView(&self.wide_scroll);
        return text.foregroundStyle(if (focused) tokens.on_accent else tokens.label).background(if (focused) tokens.accent else tokens.quaternary_fill);
    }

    /// The 10,000-row table card: sortable by name and kind, columns that
    /// drag wider, and rows selected by ID with ⌘ and ⇧ and the keys.
    ///
    /// - `self`: the gallery.
    /// - `active_theme`: the theme this frame draws with.
    /// - Returns: the card.
    fn manyRowsTableCard(self: *Self, active_theme: ziggui.Theme) ziggui.View {
        const allocator = ziggui.BuildScope.shared().allocator();
        const opened = if (self.files_opened) |file| allocator.print(" · opened file-{d:0>5}.zig", .{file}) catch @panic("oom") else "";
        const status = allocator.print("{d} selected{s}", .{ self.files_selected, opened }) catch @panic("oom");
        const table = ziggui.Table(Self, self, &file_columns, file_count, Self.fileCell, Self.fileId, &self.files, .{
            .on_activate = ziggui.IndexCallback.init(Self, self, Self.openFile),
            .on_selection = ziggui.Callback.init(Self, self, Self.countSelectedFiles),
        });
        return gallery.Card.view(active_theme, "10,000 rows: sort, drag a column edge, ⌘/⇧-click, ↑↓, ⌘A; a double click or Return opens", "ziggui.TableState · ziggui.TableOptions · ziggui.SortColumn", ziggui.VStack(.{
            table.frameHeight(180),
            ziggui.Text(status).font(.footnote).foregroundStyle(active_theme.colors.secondary_label),
        }).spacing(8).alignment(.leading));
    }

    /// The diff card: a selectable diff with links on its hunk headers.
    ///
    /// - `self`: the gallery.
    /// - `active_theme`: the theme this frame draws with.
    /// - Returns: the card.
    fn diffCard(self: *Self, active_theme: ziggui.Theme) ziggui.View {
        const on_hunk = ziggui.IndexCallback.init(Self, self, Self.selectHunk);
        const actions = ziggui.BuildScope.shared().allocator().dupe(ziggui.HunkAction, &.{
            .{ .label = "Select", .callback = on_hunk },
            .{ .label = "Disabled", .callback = on_hunk, .disabled = true },
        }) catch @panic("oom");
        return gallery.Card.view(active_theme, "SelectableDiffView with hunk links (tap a row for its hunk and line, drag for more, ⌘C copies)", "ziggui.SelectableDiffViewWithActions · ziggui.HunkAction · ziggui.DiffSelection · ziggui.FindableDiffView · ziggui.DiffFindState · ziggui.DiffMatch", ziggui.VStack(.{
            // ⌘F opens its find (`diffKeyDown`); closed, it draws as a SelectableDiffViewWithActions.
            ziggui.FindableDiffView(&sample_diff, self.hunk_selected, &self.diff_scroll, on_hunk, &self.diff_selection, actions, &self.diff_find, self.diff_find_shown.binding()),
        }).spacing(0).frameHeight(diff_rows_shown * ziggui.DiffMetrics.current().row_height));
    }

    /// A key for the hunk-links diff's find while the Diffs section shows:
    /// ⌘F (Ctrl+F) opens it, then its bar's keys.
    ///
    /// - `self`: the gallery.
    /// - `keycode`: the event's `SDL_Keycode`.
    /// - `modifiers`: the event's `SDL_Keymod`.
    /// - Returns: whether the find took the key.
    fn diffKeyDown(self: *Self, keycode: u32, modifiers: u16) bool {
        const focused = ziggui.Focus.shared().focused();
        if (focused != null and focused != &self.diff_find.query) return false;
        const key = ziggui.Key.fromSdl(keycode, modifiers, gallery.is_macos) orelse return false;
        return self.diff_find.handleKey(key);
    }

    /// The read-only diff card.
    ///
    /// - `self`: the gallery.
    /// - `active_theme`: the theme this frame draws with.
    /// - Returns: the card.
    fn diffViewCard(self: *Self, active_theme: ziggui.Theme) ziggui.View {
        const on_hunk = ziggui.IndexCallback.init(Self, self, Self.selectHunk);
        return gallery.Card.view(active_theme, "DiffView: a diff to read (tap a row for its hunk)", "ziggui.DiffView · ziggui.DiffLine · ziggui.DiffLineKind · ziggui.DiffAnchor · ziggui.DiffLayout · ziggui.diff_row_height", ziggui.VStack(.{
            ziggui.DiffView(&sample_diff, self.hunk_selected, &self.plain_diff_scroll, on_hunk),
        }).spacing(0).frameHeight(diff_rows_shown * ziggui.DiffMetrics.current().row_height));
    }

    /// The line-selecting diff card: whole lines selected by a press and a
    /// drag, ⌘C copying them.
    ///
    /// - `self`: the gallery.
    /// - `active_theme`: the theme this frame draws with.
    /// - Returns: the card.
    fn selectableDiffCard(self: *Self, active_theme: ziggui.Theme) ziggui.View {
        const on_hunk = ziggui.IndexCallback.init(Self, self, Self.selectHunk);
        return gallery.Card.view(active_theme, "SelectableDiffView: whole lines selected by a drag (⌘C copies)", "ziggui.SelectableDiffView", ziggui.VStack(.{
            ziggui.SelectableDiffView(&sample_diff, self.hunk_selected, &self.lines_diff_scroll, on_hunk, &self.lines_selection),
        }).spacing(0).frameHeight(diff_rows_shown * ziggui.DiffMetrics.current().row_height));
    }

    /// The outlined diff card: runs of rows framed in a color, each with a
    /// label chip, one faded as dealt with and one wider as the one read.
    ///
    /// - `self`: the gallery.
    /// - `active_theme`: the theme this frame draws with.
    /// - Returns: the card.
    fn blocksDiffCard(self: *Self, active_theme: ziggui.Theme) ziggui.View {
        const on_hunk = ziggui.IndexCallback.init(Self, self, Self.selectHunk);
        const tokens = ziggui.BuildScope.shared().tokens();
        const blocks = ziggui.BuildScope.shared().allocator().dupe(ziggui.DiffBlock, &.{
            .{ .first_row = 4, .last_row = 7, .color = tokens.removed, .label = "Edit · High", .emphasized = true },
            .{ .first_row = 10, .last_row = 11, .color = tokens.added, .label = "Renamed · Low" },
            .{ .first_row = 14, .last_row = 15, .color = tokens.warning, .label = "Edit · Medium", .checked = true },
        }) catch @panic("oom");
        return gallery.Card.view(active_theme, "SelectableDiffViewWithBlocks: runs of rows outlined with a label (a review's blocks)", "ziggui.SelectableDiffViewWithBlocks · ziggui.DiffBlock", ziggui.VStack(.{
            ziggui.SelectableDiffViewWithBlocks(&sample_diff, self.hunk_selected, &self.blocks_diff_scroll, on_hunk, &self.blocks_selection, &.{}, blocks),
        }).spacing(0).frameHeight(diff_rows_shown * ziggui.DiffMetrics.current().row_height));
    }

    /// The Windows section's card for windows opened at run time: a button
    /// that opens one (`App.openWindow`, through the platform; nothing
    /// headless) and how many are open.
    ///
    /// - `self`: the gallery.
    /// - `active_theme`: the theme this frame draws with.
    /// - Returns: the card.
    fn windowsCard(self: *Self, active_theme: ziggui.Theme) ziggui.View {
        const open = self.showcase.platform.openWindows();
        const said = ziggui.BuildScope.shared().print("{d} open. Each draws its own state, with its own sheets, focus and scroll.", .{open});
        return gallery.Card.view(active_theme, "Windows opened at run time", "ziggui.App.openWindow · ziggui.Window · ziggui.WindowSpecification · ziggui.WindowId · App.keyWindow · App.mainWindow · App.windows · Window.close · Window.performClose", ziggui.HStack(.{
            ziggui.Button("Open a Window", ziggui.Callback.init(Self, self, Self.openWindowTapped)),
            ziggui.Text(said).foregroundStyle(active_theme.colors.secondary_label),
        }).spacing(12));
    }

    /// The Windows section's displays card: each display's usable area,
    /// primary first (`App.displayUsableBounds`), how many display changes
    /// the app heard (`App.displaysPublisher`), and a button that centers the
    /// window on the primary display (`App.setWindowFrameOf`); all through
    /// the platform, so headless it says there are none.
    ///
    /// - `self`: the gallery.
    /// - `active_theme`: the theme this frame draws with.
    /// - Returns: the card.
    fn displaysCard(self: *Self, active_theme: ziggui.Theme) ziggui.View {
        const scope = ziggui.BuildScope.shared();
        const platform = &self.showcase.platform;
        var buffer: [gallery.Platform.max_displays]ziggui.WindowPlace = undefined;
        const displays = platform.displays(&buffer);
        const rows = scope.allocator().alloc(ziggui.View, @max(displays.len, 1)) catch @panic("oom");
        if (displays.len == 0) rows[0] = ziggui.Text("No displays: the gallery runs headless.").foregroundStyle(active_theme.colors.secondary_label);
        for (displays, 0..) |display, index| {
            const said = scope.print("Display {d}{s}: at {d}, {d}, {d} × {d} usable", .{ index + 1, if (index == 0) " (primary)" else "", display.x, display.y, display.width, display.height });
            rows[index] = ziggui.HStack(.{ ziggui.Icon(.monitor, 16, active_theme.colors.secondary_label), ziggui.Text(said) }).spacing(8);
        }
        const heard = scope.print("Display changes heard: {d}. Plug in a display, move the Dock or change a resolution.", .{platform.displayChanges()});
        return gallery.Card.view(active_theme, "Displays and the window's frame", "App.displayUsableBounds · App.displaysPublisher · Window.setFrame", ziggui.VStack(.{
            ziggui.VStack(rows).spacing(6).alignment(.leading),
            ziggui.Text(heard).font(.callout).foregroundStyle(active_theme.colors.secondary_label),
            ziggui.HStack(.{
                ziggui.Button("Center on the Primary Display", ziggui.Callback.init(Self, self, Self.centerWindowTapped)).disabled(displays.len == 0),
                ziggui.Spacer(),
            }),
        }).spacing(10).alignment(.leading).frameMaxWidth());
    }

    /// The displays card's button: centers the window on the primary display.
    ///
    /// - `self`: the gallery.
    fn centerWindowTapped(self: *Self) void {
        self.showcase.platform.centerWindow();
    }

    /// The windows card's button: opens a window, in a window.
    ///
    /// - `self`: the gallery.
    fn openWindowTapped(self: *Self) void {
        self.showcase.platform.openWindow();
    }

    /// The notice bar card: the window's notice strip, busy with what it
    /// does, then saying what went wrong with the action that fixes it.
    ///
    /// - `self`: the gallery.
    /// - `active_theme`: the theme this frame draws with.
    /// - Returns: the card.
    fn noticeBarCard(self: *Self, active_theme: ziggui.Theme) ziggui.View {
        const ground = ziggui.BuildScope.shared().tokens().bar_background;
        return gallery.Card.view(active_theme, "NoticeBar: the window's notice strip, busy, then a problem and its action", "ziggui.NoticeBar", ziggui.VStack(.{
            ziggui.NoticeBar(true, "Fetching origin…", false, null, "").frameMaxWidth().frameHeight(28).background(ground).cornerRadius(6),
            ziggui.NoticeBar(false, "Push rejected: the remote has work this branch lacks.", true, ziggui.Callback.init(Self, self, Self.noticeActed), "Pull").frameMaxWidth().frameHeight(28).background(ground).cornerRadius(6),
        }).spacing(8));
    }

    /// The notice bar card's action, which does nothing here.
    ///
    /// - `self`: the gallery.
    fn noticeActed(self: *Self) void {
        _ = self;
    }

    /// The theme family card: the families as mini renderings, bound to the
    /// gallery's own theme, as the sidebar's switcher is.
    ///
    /// - `self`: the gallery.
    /// - `active_theme`: the theme this frame draws with.
    /// - Returns: the card.
    fn themeFamilyCard(self: *Self, active_theme: ziggui.Theme) ziggui.View {
        return gallery.Card.view(active_theme, "ThemeFamilyPicker: the families as mini renderings, for a sidebar", "ziggui.ThemeFamilyPicker", ziggui.HStack(.{
            ziggui.ThemeFamilyPicker(self.theme_family.binding(), self.accent.binding()),
            ziggui.Spacer(),
        }));
    }

    /// The theme and accent card: the families and the accent swatches on
    /// rows of their own, as an Appearance page lays them out, bound to the
    /// gallery's own theme.
    ///
    /// - `self`: the gallery.
    /// - `active_theme`: the theme this frame draws with.
    /// - Returns: the card.
    fn themeAccentCard(self: *Self, active_theme: ziggui.Theme) ziggui.View {
        return gallery.Card.view(active_theme, "ThemeFamilyChoices and AccentPicker: the theme and its accent on rows of their own, the families also in high contrast", "ziggui.ThemeFamilyChoices · ziggui.ThemeFamilyChoicesWithContrast · ziggui.AccentPicker", ziggui.Form(.{
            ziggui.Section(.{
                ziggui.LabeledContent("Theme:", ziggui.ThemeFamilyChoices(self.theme_family.binding(), self.accent.binding())),
                ziggui.LabeledContent("High contrast:", ziggui.ThemeFamilyChoicesWithContrast(self.theme_family.binding(), self.accent.binding(), true)),
                ziggui.LabeledContent("Accent:", ziggui.AccentPicker(self.theme_family.binding(), self.accent.binding())),
            }),
        }));
    }

    /// The appearance pickers card: `AppearancePicker` over the Appearance
    /// pane's appearance and `ThemePicker` over the gallery's own family and
    /// accent, so a choice redraws the window.
    ///
    /// - `self`: the gallery.
    /// - `active_theme`: the theme this frame draws with.
    /// - Returns: the card.
    fn appearancePickerCard(self: *Self, active_theme: ziggui.Theme) ziggui.View {
        const appearance_pane = self.appearancePane();
        return gallery.Card.view(active_theme, "AppearancePicker and ThemePicker: the appearance as little windows, the theme families over their accents", appearance_picker_names, ziggui.Form(.{
            ziggui.Section(.{
                ziggui.LabeledContent("Appearance:", ziggui.AppearancePicker(appearance_pane.appearanceBinding())),
                ziggui.LabeledContent("Theme:", ziggui.ThemePicker(self.theme_family.binding(), self.accent.binding())),
            }),
        }));
    }

    /// The Appearance card: `AppearancePane` over the gallery's own look, so
    /// a choice redraws the window.
    ///
    /// - `self`: the gallery.
    /// - `active_theme`: the theme this frame draws with.
    /// - Returns: the card.
    fn appearancePaneCard(self: *Self, active_theme: ziggui.Theme) ziggui.View {
        const appearance_pane = self.appearancePane();
        return gallery.ComponentsDemo.paneCard(active_theme, "AppearancePane: an app's Appearance page; the gallery draws in what it chooses", appearance_pane_names, "AppearancePane", &self.components_demo.appearance_shown, appearance_pane.page(), ziggui.Form(.{appearance_pane.section()}), null);
    }

    /// The Fonts card: `FontsPane` over the gallery's own fonts, which every
    /// section's content draws in, over a short diff in the monospaced face
    /// and size chosen.
    ///
    /// - `self`: the gallery.
    /// - `active_theme`: the theme this frame draws with.
    /// - Returns: the card.
    fn fontsPaneCard(self: *Self, active_theme: ziggui.Theme) ziggui.View {
        const fonts_pane = self.fontsPane();
        const rows: f32 = @floatFromInt(fonts_sample_diff.len);
        const diff = ziggui.DiffView(&fonts_sample_diff, null, &self.fonts_diff_scroll, null).frameHeight(rows * ziggui.DiffMetrics.current().row_height);
        return gallery.ComponentsDemo.paneCard(active_theme, "FontsPane: an app's Fonts page; the gallery's content draws in what it chooses (⌘+ ⌘− ⌘0 too, outside the Text Editor)", fonts_pane_names, "FontsPane", &self.components_demo.fonts_shown, fonts_pane.page(), ziggui.Form(.{fonts_pane.section()}), gallery.Card.sample(active_theme, "ziggui.DiffView · DiffMetrics.current", diff));
    }

    /// The Power card: `PowerPane` over the gallery's own settings, which
    /// hold the screensaver and sleep off for this window as they change, and
    /// a line saying whether anything can be held here.
    ///
    /// - `self`: the gallery.
    /// - `active_theme`: the theme this frame draws with.
    /// - Returns: the card.
    fn powerPaneCard(self: *Self, active_theme: ziggui.Theme) ziggui.View {
        const power_pane = self.powerPane();
        const status = if (!ziggui.PowerAssertions.isAvailable())
            "No power assertions: the gallery runs headless, so nothing is held."
        else if (!self.power.allow_screensaver)
            "Kept away now: the screensaver, the display's sleep and the computer's."
        else if (!self.power.allow_sleep)
            "Kept away now: the computer's sleep; the display may still sleep."
        else
            "Nothing held: the screensaver and sleep come as the system's settings say.";
        return gallery.ComponentsDemo.paneCard(active_theme, "PowerPane: an app's Allow screensaver and Allow sleep, on by default; turned off, kept away while it is open", power_pane_names, "PowerPane", &self.components_demo.power_shown, power_pane.page(), ziggui.Form(.{power_pane.section()}), ziggui.Text(status).foregroundStyle(active_theme.colors.secondary_label));
    }

    /// The gallery's panes, for the Settings window card's tabs.
    ///
    /// - `self`: the gallery.
    /// - Returns: the panes, at stable addresses for this frame.
    fn settingsPanes(self: *Self) gallery.SettingsPanes {
        return .{ .appearance = self.appearancePane(), .fonts = self.fontsPane(), .power = self.powerPane() };
    }

    /// The appearance pane over `appearance`, made where the gallery is now,
    /// since the gallery moves after `init`: its family, accent and macOS
    /// look read from the theme switchers first, and Light or Dark from the
    /// dark switch, so the pane shows what the window draws.
    ///
    /// - `self`: the gallery.
    /// - Returns: the pane, at a stable address for this frame.
    fn appearancePane(self: *Self) *ziggui.AppearancePane {
        self.appearance.theme = self.family();
        self.appearance.accent = accents[self.accentIndex()];
        self.appearance.macos_look = self.macosLook();
        // Auto follows the dark switch, which stands for the system here.
        if (self.appearance.appearance != .automatic) self.appearance.appearance = if (self.dark.get()) .dark else .light;
        // Restore Defaults puts back the look the gallery starts in: macOS in its own accent.
        self.appearance_pane = .{ .settings = &self.appearance, .on_change = ziggui.Callback.init(Self, self, Self.adoptAppearance), .defaults = .{ .accent = null } };
        return &self.appearance_pane.?;
    }

    /// Takes a choice the Appearance pane made: the theme switchers to its
    /// family, accent and macOS look, the dark switch to Light or Dark.
    ///
    /// - `self`: the gallery.
    fn adoptAppearance(self: *Self) void {
        self.theme_family.set(self.appearance.familyIndex());
        self.accent.set(self.appearance.accentChoice());
        self.macos_look.set(self.appearance.macosLookIndex());
        switch (self.appearance.appearance) {
            .automatic => {},
            .light => self.dark.set(false),
            .dark => self.dark.set(true),
        }
    }

    /// The fonts pane over `fonts`, made where the gallery is now, since the
    /// gallery moves after `init`.
    ///
    /// - `self`: the gallery.
    /// - Returns: the pane, at a stable address for this frame.
    fn fontsPane(self: *Self) *ziggui.FontsPane {
        self.fonts_pane = .{ .settings = &self.fonts };
        return &self.fonts_pane.?;
    }

    /// The power pane over `power`, made where the gallery is now, since the
    /// gallery moves after `init`.
    ///
    /// - `self`: the gallery.
    /// - Returns: the pane, at a stable address for this frame.
    fn powerPane(self: *Self) *ziggui.PowerPane {
        self.power_pane = .{ .settings = &self.power };
        return &self.power_pane.?;
    }

    /// The file at a position of the Table section's large table, in its
    /// sort: by name (the files' own order) or by kind (the tests, every third
    /// file, first), either way round.
    ///
    /// - `self`: the gallery.
    /// - `position`: the row's position in the table.
    /// - Returns: the file's index.
    fn fileAt(self: *const Self, position: usize) usize {
        const sort = self.files.sort;
        const at = if (sort.index >= 0 and sort.order == .reverse) file_count - 1 - position else position;
        if (sort.index != 1) return at;
        const tests = (file_count + 2) / 3;
        if (at < tests) return at * 3;
        const source = at - tests;
        return source / 2 * 3 + 1 + source % 2;
    }

    /// A cell of the Table section's large table.
    ///
    /// - `self`: the gallery.
    /// - `position`: the row's position.
    /// - `column`: the column.
    /// - Returns: the cell.
    fn fileCell(self: *const Self, position: usize, column: usize) ziggui.View {
        const text = Self.fileText(self.fileAt(position), column);
        // The kind's secondary color turns on-accent on a selected row, as its other text does.
        if (column != 1) return text;
        return text.foregroundStyle(ziggui.SelectableRowStyle.secondaryText(self.files.isRowSelected(position), true));
    }

    /// Row `index` of the Lists section's virtual list: the file's name, and
    /// its size at the trailing edge, selectable.
    ///
    /// - `self`: the gallery.
    /// - `index`: the row.
    /// - Returns: the row.
    fn fileRow(self: *const Self, index: usize) ziggui.View {
        // `selectRowAt` takes `*Self`; the list's rows only read the gallery.
        const select = ziggui.IndexCallback.init(Self, @constCast(self), Self.selectRowAt);
        const content = ziggui.HStack(.{ Self.fileText(index, 0), ziggui.Spacer(), Self.fileText(index, 2) });
        return ziggui.SelectableRow(content, index == self.row_selected, ziggui.Focus.shared().holdsView(&self.rows_scroll), select.bind(index));
    }

    /// The Lists section's virtual list's selection, as its keys move it: the
    /// selected row's position as its ID.
    ///
    /// - `self`: the gallery.
    /// - Returns: the binding.
    fn rowSelection(self: *Self) ziggui.Binding(?u64) {
        return .{ .context = self, .get_fn = Self.boundRow, .set_fn = Self.bindRow };
    }

    /// Reads the virtual list's selected row.
    ///
    /// - `context`: the gallery.
    /// - Returns: its position.
    fn boundRow(context: *anyopaque) ?u64 {
        const self: *Self = @ptrCast(@alignCast(context));
        return self.row_selected;
    }

    /// Selects a row of the virtual list.
    ///
    /// - `context`: the gallery.
    /// - `row`: its position, or null for none (the selection stays).
    fn bindRow(context: *anyopaque, row: ?u64) void {
        const self: *Self = @ptrCast(@alignCast(context));
        self.row_selected = @intCast(row orelse return);
    }

    /// What a made-up file shows in a column: its name, its kind (every third
    /// a test) or its size.
    ///
    /// - `index`: the file.
    /// - `column`: 0 the name, 1 the kind, else the size.
    /// - Returns: the cell's text.
    fn fileText(index: usize, column: usize) ziggui.View {
        const allocator = ziggui.BuildScope.shared().allocator();
        return switch (column) {
            0 => ziggui.Text(allocator.print("file-{d:0>5}.zig", .{index}) catch @panic("oom")).truncated(),
            1 => ziggui.Text(if (index % 3 == 0) "Test" else "Source").foregroundStyle(ziggui.BuildScope.shared().tokens().secondary_label),
            else => ziggui.Text(allocator.print("{d} KB", .{(index * 37) % 512 + 1}) catch @panic("oom")).monospaced(),
        };
    }

    /// A row's ID in the Table section's large table: its file's index, so a
    /// selection keeps its files through a re-sort.
    ///
    /// - `self`: the gallery.
    /// - `position`: the row's position.
    /// - Returns: the ID.
    fn fileId(self: *const Self, position: usize) u64 {
        return self.fileAt(position);
    }

    /// A key in the Table section, as the app sees it once a focused table
    /// left it: one typed into the people table's filter reaches the table
    /// first, between frames, while its last frame's rows still answer for
    /// IDs, so a ⇧-range is kept by them. The tables take their own keys.
    ///
    /// - `self`: the gallery.
    /// - Returns: false; the field types the key.
    fn tableKeyDown(self: *Self) bool {
        if (ziggui.Focus.shared().focused()) |field| {
            if (self.showcase.ownsPeopleFilter(field)) self.showcase.people_table.invalidate();
        }
        return false;
    }

    /// Notes the large table's file opened by a double click or Return.
    ///
    /// - `self`: the gallery.
    /// - `position`: the row's position.
    fn openFile(self: *Self, position: usize) void {
        self.files_opened = self.fileAt(position);
    }

    /// Counts the large table's selected rows, as its selection changes.
    ///
    /// - `self`: the gallery.
    fn countSelectedFiles(self: *Self) void {
        var count: usize = 0;
        for (0..file_count) |position| {
            if (self.files.isRowSelected(position)) count += 1;
        }
        self.files_selected = count;
    }

    /// The Navigation section's split views': an `HSplitView` whose trailing pane is a `VSplitView`.
    ///
    /// - `self`: the gallery.
    /// - `active_theme`: the theme this frame draws with.
    /// - Returns: the panel's view.
    fn splitPanel(self: *Self, active_theme: ziggui.Theme) ziggui.View {
        const split = ziggui.HSplitView(
            &self.columns,
            Self.pane(active_theme, "Sidebar", "Drag the divider to resize."),
            ziggui.VSplitView(
                &self.rows,
                Self.pane(active_theme, "Top", "HSplitView and VSplitView, as SwiftUI names them."),
                Self.pane(active_theme, "Bottom", "Each pane is laid out at the size the split gives it."),
            ),
        );
        return gallery.Card.view(active_theme, "HSplitView over a VSplitView", "ziggui.HSplitView · ziggui.VSplitView", split
            .frameMaxWidth()
            .frameHeight(260)
            .border(active_theme.colors.separator, 1));
    }

    /// The Menus & Commands section: a bar over a window's worth of space, and the last choice.
    ///
    /// - `self`: the gallery.
    /// - `active_theme`: the theme this frame draws with.
    /// - Returns: the panel's view.
    fn menuBarPanel(self: *Self, active_theme: ziggui.Theme) ziggui.View {
        return gallery.Card.view(active_theme, "MenuBar (click a title, point at the next; Alt opens the first menu)", "ziggui.MenuBar", ziggui.VStack(.{
            ziggui.MenuBar(&self.menu_bar, self.barMenus(), .{}),
            ziggui.Divider(),
            ziggui.VStack(.{
                ziggui.Text(self.menu_choice).foregroundStyle(active_theme.colors.secondary_label).frameMaxWidth().frameAlign(.leading),
                ziggui.Spacer(),
            }).padding(12).frameHeight(260),
        }).spacing(0).border(active_theme.colors.separator, 1));
    }

    /// The Windows section's title-bar cards: a title bar with the theme
    /// family's window buttons (`WindowButtonStyle.forFamily`: macOS's
    /// lights leading it, Windows' or GNOME's ending it), then a narrow one,
    /// its window maximized and its menus folded, both over the family's own
    /// bar; the buttons say what they would do.
    ///
    /// - `self`: the gallery.
    /// - `active_theme`: the theme this frame draws with.
    /// - Returns: the panel's view.
    fn titleBarPanel(self: *Self, active_theme: ziggui.Theme) ziggui.View {
        const foreground = active_theme.titleBarForeground();
        const actions = self.windowActions();
        const style = ziggui.WindowButtonStyle.forFamily(self.family());
        const folded = ziggui.MenuBarMenu.fold(ziggui.BuildScope.shared().allocator(), self.barMenus()) catch @panic("oom");
        return ziggui.VStack(.{
            gallery.Card.view(active_theme, "TitleBar with the theme family's window buttons (the theme colors the bar)", "ziggui.TitleBar · ziggui.title_bar_height · ziggui.MenuBar · ziggui.WindowButtons · ziggui.WindowButtonStyle", Self.titleBarWith(style, ziggui.WindowButtons(style, false, actions), ziggui.HStack(.{
                ziggui.Icon(.boxes, 16, foreground),
                ziggui.MenuBar(&self.title_menus[0], self.barMenus(), .{ .foreground = foreground, .fill = false }),
            }).spacing(4)).border(active_theme.colors.separator, 1)),
            gallery.Card.view(active_theme, "Narrow, the window maximized and the menus folded", "ziggui.TitleBar · ziggui.MenuBar · ziggui.WindowButtons", Self.leading(Self.titleBarWith(style, ziggui.WindowButtons(style, true, actions), ziggui.HStack(.{
                ziggui.Icon(.boxes, 16, foreground),
                ziggui.MenuBar(&self.title_menus[1], folded, .{ .foreground = foreground, .fill = false }),
            }).spacing(4)).frameWidth(360).border(active_theme.colors.separator, 1))),
            ziggui.Text(self.window_said).foregroundStyle(active_theme.colors.secondary_label).frameMaxWidth().frameAlign(.leading),
        }).spacing(16);
    }

    /// A title bar with its window buttons on the side their style takes
    /// (`WindowButtonStyle.arrange`).
    ///
    /// - `style`: the buttons' style.
    /// - `buttons`: the window buttons.
    /// - `menus`: the icon and menus.
    /// - Returns: the title bar.
    fn titleBarWith(style: ziggui.WindowButtonStyle, buttons: ziggui.View, menus: ziggui.View) ziggui.View {
        const sides = style.arrange(buttons, menus, null);
        return ziggui.TitleBar(sides.leading, "~/src/mlavergn/ziggui", sides.trailing);
    }

    /// The sidebar's selection: the shown section's row in the sidebar's
    /// alphabetical order, by its position; setting it (the list's taps and
    /// keys) shows the section that row lists.
    ///
    /// - `self`: the gallery.
    /// - Returns: the binding.
    fn sidebarSelection(self: *Self) ziggui.Binding(?u64) {
        return .{ .context = self, .get_fn = Self.selectedRow, .set_fn = Self.selectRow };
    }

    /// The sidebar's list: the rows the search leaves (every section with
    /// nothing typed, each match's component under it otherwise), scrolling
    /// when the window is too short for them, or a line saying nothing
    /// matched. Brings the shown row into view as it builds, at launch and
    /// after the list changes (`reveal_pending`).
    ///
    /// - `self`: the gallery.
    /// - `active_theme`: the theme this frame draws with.
    /// - Returns: the list.
    fn sidebarList(self: *Self, active_theme: ziggui.Theme) ziggui.View {
        const rows = self.search.shown();
        if (rows.len == 0) {
            return ziggui.VStack(.{
                ziggui.Text("No component matches.").font(.footnote).foregroundStyle(active_theme.colors.secondary_label).padding(10),
                ziggui.Spacer(),
            }).frameMaxWidth().frameMaxHeight();
        }
        if (self.reveal_pending) {
            self.reveal_pending = false;
            if (self.search.rowOf(Section.at(self.section.get()))) |row| self.revealSidebarRow(row);
        }
        const allocator = ziggui.BuildScope.shared().allocator();
        const row_views = allocator.alloc(ziggui.View, rows.len) catch @panic("oom");
        const focused = ziggui.Focus.shared().holdsView(&self.sidebar_scroll);
        const selected = self.search.rowOf(Section.at(self.section.get()));
        for (rows, row_views, 0..) |row, *row_view, index| {
            row_view.* = gallery.SourceRow.view(row.section.icon(), row.component orelse row.section.label(), row.detail, selected == index, focused);
        }
        // The list scrolls itself and takes the focus, its identity the scroll
        // state's address: its taps and keys walk the sections, the Text Editor
        // chosen by them leaving the keyboard here, as a Mac's sidebar keeps it.
        return ziggui.List(.{ .selection = self.sidebarSelection(), .style = .sidebar, .scroll = &self.sidebar_scroll }, @as([]const ziggui.View, row_views))
            .frameMaxWidth()
            .frameMaxHeight()
            .focused(self.sidebar_focused.binding());
    }

    /// Takes in what was typed in the sidebar's search: makes its rows again
    /// and, when the section shown is not among them, shows the first, as the
    /// sidebar's keys would (the Editor not taking the keyboard from the
    /// search); either way its row is scrolled into view once drawn.
    ///
    /// - `self`: the gallery.
    fn followSearch(self: *Self) void {
        if (!self.search.refresh()) return;
        const rows = self.search.shown();
        if (rows.len > 0 and self.search.rowOf(Section.at(self.section.get())) == null) {
            self.search.choose(0);
            self.section.set(@backingInt(rows[0].section));
            self.entered_from_sidebar = true;
        }
        self.reveal_pending = true;
    }

    /// Gives the sidebar's search field its keys: ↑ and ↓ walk the rows it
    /// leaves, and Esc empties it and hands the keyboard back to the list, the
    /// section found still shown. Enter is the field's (`searchSubmitted`).
    ///
    /// - `self`: the gallery.
    /// - `keycode`: the key's `SDL_Keycode`.
    /// - `modifiers`: its `SDL_Keymod` mask.
    /// - Returns: true when the search took the key; else the field types it.
    fn searchKeyDown(self: *Self, keycode: u32, modifiers: u16) bool {
        if (modifiers & ziggui.SdlKey.modifier_mask != 0) return false;
        switch (keycode) {
            ziggui.SdlKey.up_arrow => self.stepRow(-1),
            ziggui.SdlKey.down_arrow => self.stepRow(1),
            ziggui.SdlKey.escape => {
                self.search.clear();
                ziggui.Focus.shared().clear();
                self.sidebar_focused.set(true);
            },
            else => return false,
        }
        return true;
    }

    /// Enter in the sidebar's search: the keyboard goes back to the list, the
    /// rows found still showing, so ↑ and ↓ walk them.
    ///
    /// - `self`: the gallery.
    fn searchSubmitted(self: *Self) void {
        if (ziggui.Focus.shared().focused() == &self.search.field) ziggui.Focus.shared().clear();
        self.sidebar_focused.set(true);
    }

    /// Shows the section a row away from the one shown among the rows the
    /// search leaves, stopping at the ends, and scrolls its row into view.
    ///
    /// - `self`: the gallery.
    /// - `step`: -1 for the row above, 1 for the one below.
    fn stepRow(self: *Self, step: i64) void {
        const rows = self.search.shown();
        if (rows.len == 0) return;
        const shown = Section.at(self.section.get());
        const position: i64 = if (self.search.rowOf(shown)) |row| @intCast(row) else -1;
        const row: usize = @intCast(std.math.clamp(position + step, 0, @as(i64, @intCast(rows.len - 1))));
        self.search.choose(row);
        if (rows[row].section != shown) {
            self.section.set(@backingInt(rows[row].section));
            self.entered_from_sidebar = true;
        }
        self.revealSidebarRow(row);
    }

    /// Reports whether anything modal covers the window: the Presentations section's
    /// sheet, alert or quit question, the Settings sheet, or the Editor's
    /// Open dialog. Under one, the menu bar, the sidebar's keys and the panel
    /// behind take nothing.
    ///
    /// - `self`: the gallery.
    /// - Returns: true while one is presented.
    fn presentsModal(self: *const Self) bool {
        return self.showcase.presentsModal() or self.settings.window.presented or self.editor.show_dialog.get();
    }

    /// Scrolls the sidebar's list just enough to show a row as it builds next.
    ///
    /// - `self`: the gallery.
    /// - `row`: the row.
    fn revealSidebarRow(self: *Self, row: usize) void {
        ziggui.ScrollTarget.shared().request(@intFromPtr(&self.sidebar_scroll), row);
    }

    /// The sidebar row of the section shown (`sidebarSelection`'s reader).
    ///
    /// - `context`: the gallery.
    /// - Returns: the row, or null when the search leaves it out.
    fn selectedRow(context: *anyopaque) ?u64 {
        const self: *Self = @ptrCast(@alignCast(context));
        return self.search.rowOf(Section.at(self.section.get()));
    }

    /// Shows the section sidebar row `index` lists (`sidebarSelection`'s
    /// writer, called by the list's taps and keys), the keyboard staying with
    /// the sidebar: the section takes none as it comes in (`track`).
    ///
    /// - `context`: the gallery.
    /// - `index`: the row chosen, or null for none.
    fn selectRow(context: *anyopaque, index: ?u64) void {
        const self: *Self = @ptrCast(@alignCast(context));
        const row = index orelse return;
        if (self.showRow(row)) self.entered_from_sidebar = true;
    }

    /// Shows the section sidebar row `row` lists, the row chosen in the search.
    ///
    /// - `self`: the gallery.
    /// - `row`: the row; past the last, the last.
    /// - Returns: whether the section shown changed.
    fn showRow(self: *Self, row: u64) bool {
        const rows = self.search.shown();
        if (rows.len == 0) return false;
        const at: usize = @intCast(@min(row, rows.len - 1));
        self.search.choose(at);
        const changed = rows[at].section != Section.at(self.section.get());
        self.section.set(@backingInt(rows[at].section));
        return changed;
    }

    /// The Windows section's `WindowChrome` cards, as a window on the theme
    /// family's platform draws its frame: on macOS the top band clear of the
    /// traffic lights (drawn in, as AppKit puts them); elsewhere the drawn
    /// title bar a window with `AppConfig.custom_titlebar` shows, the app's
    /// mark and menus, the title, and the family's window buttons. First
    /// with the title alone, then with an icon segmented control at the
    /// leading edge, wide and narrow, then laid out by a `TopBarOptions`
    /// with both drawers' toggles.
    ///
    /// - `self`: the gallery.
    /// - `active_theme`: the theme this frame draws with.
    /// - Returns: the panel's view.
    fn topBarPanel(self: *Self, active_theme: ziggui.Theme) ziggui.View {
        const width = ziggui.IconSegment.controlWidth(top_bar_segments.len);
        const mac = self.family() == .macos;
        const segments = ziggui.IconSegmentedControl(self.top_bar_mode.binding(), &top_bar_segments);
        const drawers: ziggui.TopBarOptions = .{
            .sidebar = self.top_bar_sidebar.binding(),
            .inspector = self.top_bar_inspector.binding(),
            .leading = segments,
            .leading_width = width,
        };
        return ziggui.VStack(.{
            gallery.Card.view(active_theme, "WindowChrome: the window's top, its title centered (a band beside the lights on macOS)", window_chrome_names[0], if (mac)
                Self.windowBand(active_theme, ziggui.WindowChrome.topBar(Self.topBarTitle(active_theme), true))
            else
                self.drawnTitleBar(active_theme, 0, null)),
            gallery.Card.view(active_theme, "A segmented control at the leading edge (after the lights on macOS, the menus elsewhere); the title still centered", window_chrome_names[1], if (mac)
                Self.windowBand(active_theme, ziggui.WindowChrome.topBarLeading(segments, width, Self.topBarTitle(active_theme), true))
            else
                self.drawnTitleBar(active_theme, 1, .{ .leading = segments, .leading_width = width })),
            gallery.Card.view(active_theme, "Narrow: the title truncates before it reaches the control", window_chrome_names[2], Self.leading((if (mac)
                Self.windowBand(active_theme, ziggui.WindowChrome.topBarLeading(segments, width, Self.topBarTitle(active_theme), true))
            else
                self.drawnTitleBar(active_theme, 2, .{ .leading = segments, .leading_width = width })).frameWidth(if (mac) 560 else 440))),
            gallery.Card.view(active_theme, "TopBarOptions: the sidebar's toggle first, the inspector's last, the app's views beside them", window_chrome_names[3], if (mac)
                Self.windowBand(active_theme, ziggui.WindowChrome.topBarWith(drawers, Self.topBarTitle(active_theme), true))
            else
                self.drawnTitleBar(active_theme, 3, drawers)),
            ziggui.Text(ziggui.BuildScope.shared().print("Mode: {s}", .{top_bar_segments[@intCast(std.math.clamp(self.top_bar_mode.get(), 0, top_bar_segments.len - 1))].title})).foregroundStyle(active_theme.colors.secondary_label).frameMaxWidth().frameAlign(.leading),
        }).spacing(16);
    }

    /// The title bar a window off macOS draws for itself
    /// (`AppConfig.custom_titlebar`): `WindowChrome.titleBar`, or
    /// `titleBarWith` given `options`, with the gallery's mark, the menus
    /// (folded when the bar is given a leading view, as a narrow window
    /// folds them) and the theme family's window buttons.
    ///
    /// - `self`: the gallery.
    /// - `active_theme`: the theme this frame draws with.
    /// - `card`: which card's menu bar state it keeps (`top_bar_menus`).
    /// - `options`: the views and drawers at its sides, or null for `titleBar`'s plain bar.
    /// - Returns: the bar, bordered.
    fn drawnTitleBar(self: *Self, active_theme: ziggui.Theme, card: usize, options: ?ziggui.TopBarOptions) ziggui.View {
        const style = ziggui.WindowButtonStyle.forFamily(self.family());
        const buttons = ziggui.WindowButtons(style, false, self.windowActions());
        const menus = if (options == null) self.barMenus() else ziggui.MenuBarMenu.fold(ziggui.BuildScope.shared().allocator(), self.barMenus()) catch @panic("oom");
        const menu_bar = ziggui.MenuBar(&self.top_bar_menus[card], menus, .{ .foreground = active_theme.titleBarForeground(), .fill = false });
        const title = "~/src/mlavergn/ziggui/gallery";
        const given = options orelse return ziggui.WindowChrome.titleBar(gallery.GalleryMark.image, menu_bar, title, buttons).border(active_theme.colors.separator, 1);
        var styled = given;
        styled.button_style = style;
        return ziggui.WindowChrome.titleBarWith(gallery.GalleryMark.image, menu_bar, title, styled, buttons).border(active_theme.colors.separator, 1);
    }

    /// What the Windows section's window buttons do: say which was pressed.
    ///
    /// - `self`: the gallery.
    /// - Returns: the actions.
    fn windowActions(self: *Self) ziggui.WindowActions {
        return .{
            .minimize = ziggui.Callback.init(Self, self, Self.minimizeTapped),
            .maximize = ziggui.Callback.init(Self, self, Self.maximizeTapped),
            .close = ziggui.Callback.init(Self, self, Self.closeTapped),
        };
    }

    /// The Windows section's top band's title: a path, as ziggit shows its repository's.
    ///
    /// - `active_theme`: the theme this frame draws with.
    /// - Returns: the title.
    fn topBarTitle(active_theme: ziggui.Theme) ziggui.View {
        return ziggui.Text("~/src/mlavergn/ziggui/gallery").font(.footnote).monospaced().foregroundStyle(active_theme.colors.secondary_label).truncated();
    }

    /// A macOS window's top band, its traffic lights drawn over it where
    /// macOS puts them in a unified compact titlebar (12pt in, 14pt across,
    /// 9pt apart, centred in the band), on the window's ground.
    ///
    /// - `active_theme`: the theme this frame draws with.
    /// - `band`: the band (`WindowChrome.topBar`, `topBarLeading` or `topBarWith`).
    /// - Returns: the band with its lights.
    fn windowBand(active_theme: ziggui.Theme, band: ziggui.View) ziggui.View {
        const lights = ziggui.HStack(.{
            ziggui.Circle(ziggui.Color.fromRgb8(255, 95, 87)).frame(14, 14),
            ziggui.Circle(ziggui.Color.fromRgb8(254, 188, 46)).frame(14, 14),
            ziggui.Circle(ziggui.Color.fromRgb8(40, 200, 64)).frame(14, 14),
            ziggui.Spacer(),
        }).spacing(9).paddingInsets(.{ .leading = 12 }).frameHeight(ziggui.WindowChrome.top_bar_height).frameMaxWidth();
        return ziggui.ZStack(.{ band, lights })
            .frameHeight(ziggui.WindowChrome.top_bar_height)
            .frameMaxWidth()
            .background(active_theme.colors.window_background)
            .border(active_theme.colors.separator, 1);
    }

    /// The Windows section's status lines: the keys a composer takes, then a list's, each
    /// under a notice row as a window's frame ends.
    ///
    /// - `active_theme`: the theme this frame draws with.
    /// - Returns: the panel's view.
    fn statusLinePanel(active_theme: ziggui.Theme) ziggui.View {
        const typing = [_]ziggui.KeyHint{ .{ .key = "enter", .action = "send" }, .{ .key = "shift+enter", .action = "new line" }, .{ .key = "esc", .action = "stop" }, .{ .key = "/", .action = "commands" } };
        const listing = [_]ziggui.KeyHint{ .{ .key = "↑↓", .action = "rows" }, .{ .key = "space", .action = "stage" }, .{ .key = "ctrl+N", .action = "new" }, .{ .key = "alt", .action = "menus" } };
        return ziggui.VStack(.{
            gallery.Card.view(active_theme, "StatusLine while typing", "ziggui.StatusLine · ziggui.KeyHint · ziggui.status_line_height", ziggui.VStack(.{
                ziggui.Text("Sent to claude-ziggui.").font(.footnote).foregroundStyle(active_theme.colors.secondary_label).frameMaxWidth().frameAlign(.leading).padding(6),
                ziggui.StatusLine(&typing),
            }).spacing(0).border(active_theme.colors.separator, 1)),
            gallery.Card.view(active_theme, "StatusLine over a list", "ziggui.StatusLine", ziggui.StatusLine(&listing).border(active_theme.colors.separator, 1)),
        }).spacing(16);
    }

    /// The Presentations section's hover popover: rows whose details open after the pointer
    /// rests on one for half a second.
    ///
    /// - `self`: the gallery.
    /// - `active_theme`: the theme this frame draws with.
    /// - Returns: the panel's view.
    fn hoverPanel(self: *Self, active_theme: ziggui.Theme) ziggui.View {
        const names = [_][]const u8{ "ziggit", "ziggui", "zigui", "zigtui" };
        const branches = [_][]const u8{ "main", "main", "marc", "main" };
        const rows = ziggui.BuildScope.shared().allocator().alloc(ziggui.View, names.len) catch @panic("oom");
        for (rows, names, branches, 0..) |*row, name, branch, index| {
            const details = if (self.hover.shows(index, ziggui.App.timestamp())) ziggui.VStack(.{
                ziggui.Text(name).font(.headline),
                ziggui.Text(ziggui.BuildScope.shared().allocator().print("~/src/mlavergn/{s} · {s}", .{ name, branch }) catch @panic("oom")).font(.footnote).foregroundStyle(active_theme.colors.secondary_label),
            }).spacing(4).alignment(.leading).padding(12) else ziggui.Empty();
            row.* = ziggui.HoverPopover(ziggui.VStack(.{
                ziggui.Text(name).font(.callout),
                ziggui.Text(branch).font(.caption).foregroundStyle(active_theme.colors.secondary_label),
            }).spacing(2).alignment(.leading).paddingInsets(.{ .top = 4, .leading = 10, .bottom = 4, .trailing = 10 }).frameMaxWidth().frameAlign(.leading), &self.hover, index, details);
        }
        return ziggui.VStack(.{
            gallery.Card.view(active_theme, "Rest the pointer on a row (HoverPopover over a HoverState)", "ziggui.HoverPopover", Self.leading(ziggui.StackBuilder.fromSlice(.vertical, 0, .leading, rows).frameWidth(240).popoverPassthrough())),
        }).spacing(16);
    }

    /// The Windows section's title-bar card's minimize button: says it was pressed.
    ///
    /// - `self`: the gallery.
    fn minimizeTapped(self: *Self) void {
        self.window_said = "Minimize";
    }

    /// The Windows section's title-bar card's maximize or restore button: says it was pressed.
    ///
    /// - `self`: the gallery.
    fn maximizeTapped(self: *Self) void {
        self.window_said = "Maximize or restore";
    }

    /// The Windows section's title-bar card's close button: says it was pressed.
    ///
    /// - `self`: the gallery.
    fn closeTapped(self: *Self) void {
        self.window_said = "Close";
    }

    /// A split view's sample pane: a title and a line of text, top-leading.
    ///
    /// - `active_theme`: the theme this frame draws with.
    /// - `title`: the pane's title.
    /// - `text`: the pane's text.
    /// - Returns: the pane.
    fn pane(active_theme: ziggui.Theme, title: []const u8, text: []const u8) ziggui.View {
        return ziggui.VStack(.{
            ziggui.Text(title).font(.headline).frameMaxWidth().frameAlign(.leading),
            ziggui.WrappedText(text).foregroundStyle(active_theme.colors.secondary_label).frameMaxWidth().frameAlign(.leading),
            ziggui.Spacer(),
        }).spacing(6).padding(12).frameMaxWidth().frameMaxHeight();
    }

    /// Pins `view` to the leading edge of a full-width row, in a stack of its
    /// own: for a view whose own frame, padding or ground must stay its own (a
    /// bubble, a fixed-width bar, a card's content). Any other view takes
    /// `.frameMaxWidth().frameAlign(.leading)`, which changes its own frame.
    ///
    /// - `view`: the view to pin.
    /// - Returns: the row.
    fn leading(view: ziggui.View) ziggui.View {
        return ziggui.HStack(.{ view, ziggui.Spacer() }).frameMaxWidth();
    }

    /// Reports whether the Menus & Commands section's bar takes keys now: its panel
    /// shows, and no sheet or alert is presented over it.
    ///
    /// - `self`: the gallery.
    /// - Returns: true when the bar is live.
    fn barLive(self: *const Self) bool {
        return Section.at(self.section.get()) == .menus and !self.presentsModal();
    }

    /// The chosen theme family, clamped to the families there are.
    ///
    /// - `self`: the gallery.
    /// - Returns: the family.
    fn family(self: *const Self) ziggui.ThemeFamily {
        const last: i64 = ziggui.ThemeFamily.all.len - 1;
        return ziggui.ThemeFamily.all[@intCast(std.math.clamp(self.theme_family.get(), 0, last))];
    }

    /// The chosen macOS look, clamped to the looks there are.
    ///
    /// - `self`: the gallery.
    /// - Returns: the look.
    fn macosLook(self: *const Self) ziggui.MacosLook {
        const last: i64 = ziggui.MacosLook.all.len - 1;
        return ziggui.MacosLook.all[@intCast(std.math.clamp(self.macos_look.get(), 0, last))];
    }

    /// The chosen theme family (macOS in the chosen look) in the chosen
    /// scheme, in its own accent.
    ///
    /// - `self`: the gallery.
    /// - Returns: the theme.
    fn ownTheme(self: *const Self) ziggui.Theme {
        return self.family().forLook(if (self.dark.get()) .dark else .light, self.macosLook());
    }

    /// The chosen accent, clamped to the choices there are.
    ///
    /// - `self`: the gallery.
    /// - Returns: an index into the accent switcher's choices.
    fn accentIndex(self: *const Self) usize {
        const last: i64 = accents.len - 1;
        return @intCast(std.math.clamp(self.accent.get(), 0, last));
    }
};

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    std.testing.refAllDecls(Gallery);
}

test "every section has a sidebar row" {
    try std.testing.expectEqual(@typeInfo(Section).@"enum".field_values.len, Section.all.len);
    try std.testing.expectEqualStrings("Text", Section.all[0].label());
}

test "a selection past the last row shows the last section" {
    try std.testing.expectEqual(Section.text, Section.at(-1));
    try std.testing.expectEqual(@as(Section, @fromBackingInt(@intCast(Section.all.len - 1))), Section.at(99));
}

test "the sidebar lists the sections by label; each keeps its index" {
    for (1..Section.sorted.len) |row| {
        try std.testing.expect(!std.ascii.lessThanIgnoreCase(Section.sorted[row].label(), Section.sorted[row - 1].label()));
    }
    // With nothing searched, the sidebar's rows are the sections in that order.
    var search = gallery.SectionSearch.init(std.testing.allocator);
    defer search.deinit();
    for (Section.sorted, search.shown()) |section, row| try std.testing.expectEqual(section, row.section);
    // Indices are the enum's, whatever the rows: Text first, Settings last.
    try std.testing.expectEqual(Section.text, Section.at(0));
    try std.testing.expectEqual(Section.settings, Section.at(@intCast(Section.all.len - 1)));
    try std.testing.expectEqualStrings("Charts", Section.sorted[0].label());
}

test "the gallery draws every section, light and dark" {
    const allocator = std.testing.allocator;

    var shown = try Gallery.init(allocator);
    defer shown.deinit();

    for (0..Section.all.len) |index| {
        for ([_]bool{ false, true }) |dark| {
            shown.section.set(@intCast(index));
            shown.dark.set(dark);
            const rgba = try ziggui.Screenshot.render(allocator, &shown, Gallery.body, .{ .width = gallery.test_width, .height = gallery.test_height, .theme = shown.theme() });
            defer allocator.free(rgba);
            try std.testing.expectEqual(gallery.test_width * gallery.test_height * 4, rgba.len);
        }
    }
}

test "the split views resolve their dividers when drawn" {
    const allocator = std.testing.allocator;

    var shown = try Gallery.init(allocator);
    defer shown.deinit();

    // They end the Navigation section's page: scrolled to its foot (the
    // first frame clamps the offset), they are drawn.
    shown.section.set(@backingInt(Section.navigation));
    shown.showcase.navigation_scroll.offset = std.math.floatMax(f32);
    const rgba = try ziggui.Screenshot.render(allocator, &shown, Gallery.body, .{ .width = gallery.test_width, .height = gallery.test_height, .theme = shown.theme() });
    defer allocator.free(rgba);
    try std.testing.expect(shown.columns.total > 0 and shown.columns.resolved(shown.columns.total) > 0);
    try std.testing.expect(shown.rows.total > 0 and shown.rows.resolved(shown.rows.total) > 0);
    try std.testing.expectEqual(ziggui.Axis.vertical, shown.rows.axis);
}

test "the picture zooms under a pinch only while the Images & Drawing section shows" {
    const allocator = std.testing.allocator;

    var shown = try Gallery.init(allocator);
    defer shown.deinit();

    try std.testing.expectEqual(null, shown.pictureZoom());
    shown.section.set(@backingInt(Section.images));
    // Tall enough to show the picture card, below the image, chart and markers cards.
    const rgba = try ziggui.Screenshot.render(allocator, &shown, Gallery.body, .{ .width = 980, .height = 1200, .theme = shown.theme() });
    defer allocator.free(rgba);
    const zoom = shown.pictureZoom().?;
    const frame = zoom.geometry.frame;
    try std.testing.expect(frame.width > 0);
    // Over the picture a pinch zooms it; beside it, nothing.
    try std.testing.expect(!zoom.pinch(.{ .x = frame.x - 4, .y = frame.y }, 2));
    try std.testing.expect(zoom.pinch(.{ .x = frame.x + frame.width / 2, .y = frame.y + frame.height / 2 }, 2));
    try std.testing.expectApproxEqAbs(@as(f32, 2), zoom.zoom, 1e-5);

    // At the test size the card is scrolled out of sight: never drawn, it takes no pinch.
    shown.showcase.picture_zoom = .{};
    const small = try ziggui.Screenshot.render(allocator, &shown, Gallery.body, .{ .width = gallery.test_width, .height = gallery.test_height, .theme = shown.theme() });
    defer allocator.free(small);
    try std.testing.expect(!shown.pictureZoom().?.pinch(.{ .x = gallery.test_width / 2, .y = gallery.test_height / 2 }, 2));
}

test "the panel callbacks fold the tool call and select a row and a hunk" {
    const allocator = std.testing.allocator;

    var shown = try Gallery.init(allocator);
    defer shown.deinit();

    shown.toggleTool();
    try std.testing.expect(shown.tool_open);
    shown.toggleThought();
    try std.testing.expect(!shown.thought_open);
    shown.selectRowAt(7);
    try std.testing.expectEqual(@as(usize, 7), shown.row_selected);
    try std.testing.expect(shown.files.isSelectedId(2));
    shown.files.select(7);
    try std.testing.expect(shown.files.isRowSelected(7));
    shown.selectHunk(2);
    try std.testing.expectEqual(@as(usize, 2), shown.hunk_selected);
}

test "the Menu Bar panel's entries record the choice, and Alt opens the first menu there only" {
    const allocator = std.testing.allocator;

    var shown = try Gallery.init(allocator);
    defer shown.deinit();

    const down = ziggui.MenuBarKey.down.toKeycode();
    // Off its section, Alt is left alone.
    try std.testing.expect(!shown.menuKeyDown(ziggui.SdlKey.left_alt, 0));
    shown.menuKeyUp(ziggui.SdlKey.left_alt);
    try std.testing.expect(!shown.menu_bar.isOpen());

    shown.section.set(@backingInt(Section.menus));
    try std.testing.expect(!shown.menuKeyDown(ziggui.SdlKey.left_alt, 0));
    shown.menuKeyUp(ziggui.SdlKey.left_alt);
    try std.testing.expectEqual(@as(?usize, 0), shown.menu_bar.menu);
    const rgba = try ziggui.Screenshot.render(allocator, &shown, Gallery.body, .{ .width = gallery.test_width, .height = gallery.test_height, .theme = shown.theme() });
    defer allocator.free(rgba);
    // Down past New Window to Open Folder…, then choose it.
    try std.testing.expect(shown.menuKeyDown(down, 0));
    try std.testing.expect(shown.menuKeyDown(ziggui.MenuBarKey.enter.toKeycode(), 0));
    try std.testing.expectEqualStrings("Open Folder…", shown.menu_choice);
    try std.testing.expect(!shown.menu_bar.isOpen());
    // Alt with another key between is not a tap.
    _ = shown.menuKeyDown(ziggui.SdlKey.left_alt, 0);
    _ = shown.menuKeyDown('x', 0);
    shown.menuKeyUp(ziggui.SdlKey.left_alt);
    try std.testing.expect(!shown.menu_bar.isOpen());
}

test "an accent draws the theme as the apps do; the first keeps the theme's own" {
    const allocator = std.testing.allocator;

    var shown = try Gallery.init(allocator);
    defer shown.deinit();

    const own = shown.theme();
    try std.testing.expectEqual(ziggui.ThemeFamily.all[0].forScheme(.light).colors.accent, own.colors.accent);
    try std.testing.expectEqual(ziggui.ThemeFamily.all[0].forScheme(.light).colors.selection, own.colors.selection);

    // Index n is `ziggui.Accent.all[n - 1]`, as `--accent` documents.
    for (ziggui.Accent.all, 1..) |accent, index| {
        shown.accent.set(@intCast(index));
        const recolored = shown.theme();
        try std.testing.expectEqual(accent.color(), recolored.colors.accent);
        try std.testing.expectEqual(accent.color(), recolored.colors.selection);
        try std.testing.expectEqual(accent.onColor(), recolored.colors.on_accent);
    }

    // The macOS family's dark draws on true black, as the apps' does.
    shown.dark.set(true);
    shown.accent.set(1);
    try std.testing.expectEqual(ziggui.Accent.orange.theme(.macos, true), shown.theme());
    shown.accent.set(0);
    try std.testing.expectEqual(ziggui.ThemeFamily.macos.forScheme(.dark).colors.window_background, shown.theme().colors.window_background);

    shown.accent.set(99);
    try std.testing.expectEqual(ziggui.Accent.graphite.color(), shown.theme().colors.accent);

    // The macOS look: as this Mac draws by default (Liquid Glass headless), or chosen.
    shown.accent.set(0);
    shown.dark.set(false);
    try std.testing.expectEqual(ziggui.MacosTheme.light.menu_picker, shown.theme().menu_picker);
    shown.macos_look.set(2);
    try std.testing.expectEqual(ziggui.MacosTheme.flat_light.menu_picker, shown.theme().menu_picker);
    try std.testing.expectEqual(ziggui.MacosTheme.flat_light.colors.window_background, shown.theme().colors.window_background);
    shown.macos_look.set(1);
    try std.testing.expectEqual(ziggui.MacosTheme.light.menu_picker, shown.theme().menu_picker);
}

test "the panels that fill the pane are the text editor, navigation and the web view" {
    try std.testing.expect(!Section.controls.fills() and !Section.table.fills());
    try std.testing.expect(Section.textEditor.fills() and Section.navigation.fills() and Section.mediaWeb.fills());
}

test "the showcase and editor sections draw with every overlay presented" {
    const allocator = std.testing.allocator;

    var shown = try Gallery.init(allocator);
    defer shown.deinit();

    shown.showcase.openSheet();
    shown.showcase.openAlert();
    shown.showcase.show_popover.set(true);
    shown.showcase.show_pass_popover.set(true);
    shown.showcase.menu_open.set(true);
    try shown.showcase.navigation.push(1);
    shown.editor.showMatch("greeting");
    shown.editor.openDialog();
    for (0..Section.all.len) |index| {
        shown.section.set(@intCast(index));
        const rgba = try ziggui.Screenshot.render(allocator, &shown, Gallery.body, .{ .width = gallery.test_width, .height = gallery.test_height, .theme = shown.theme() });
        defer allocator.free(rgba);
        try std.testing.expectEqual(gallery.test_width * gallery.test_height * 4, rgba.len);
    }
}

/// Draws one headless frame of a gallery, for the tests that need its
/// `body` to have run (`Gallery.track`).
/// The sidebar's rows with nothing searched (`Section.sorted`), for the tests.
const Rows = struct {
    const Self = @This();

    /// The row a section shows on.
    ///
    /// - `section`: the section.
    /// - Returns: its row.
    fn of(section: Section) i64 {
        for (Section.sorted, 0..) |each, index| {
            if (each == section) return @intCast(index);
        }
        unreachable;
    }

    /// The section a row shows.
    ///
    /// - `row`: the row.
    /// - Returns: the section.
    fn at(row: i64) Section {
        return Section.sorted[@intCast(row)];
    }
};

const Frame = struct {
    const Self = @This();

    /// Draws `shown` once, at the tests' size.
    ///
    /// - `shown`: the gallery to draw.
    /// - Returns: nothing; propagates allocation and rendering failure.
    fn draw(shown: *Gallery) !void {
        const rgba = try ziggui.Screenshot.render(std.testing.allocator, shown, Gallery.body, .{ .width = gallery.test_width, .height = gallery.test_height, .theme = shown.theme() });
        std.testing.allocator.free(rgba);
    }
};

/// A frame the tests draw in a `TestWindow`, which keeps its regions, so a
/// key goes where the event loop sends it: the focused view and the views
/// around it first (without ⌘), then the gallery's key handler.
const KeyFrame = struct {
    const Self = @This();

    /// The window drawn in.
    window: *ziggui.TestWindow,

    /// Makes the window.
    ///
    /// - Returns: the frame; propagates allocation failure.
    fn create() !Self {
        const self = Self{ .window = try ziggui.TestWindow.create(std.testing.allocator) };
        return self;
    }

    /// Frees the window.
    ///
    /// - `self`: the frame.
    fn destroy(self: *Self) void {
        self.window.destroy();
    }

    /// Draws `shown` once, at the tests' size.
    ///
    /// - `self`: the frame.
    /// - `shown`: the gallery.
    /// - Returns: nothing; propagates allocation and rendering failure.
    fn draw(self: *Self, shown: *Gallery) !void {
        self.window.begin(shown.theme());
        const view = shown.body();
        self.window.end();
        var frame = try self.window.render(view, gallery.test_width, gallery.test_height);
        frame.deinit();
    }

    /// Types a key, as the event loop sends it.
    ///
    /// - `self`: the frame.
    /// - `shown`: the gallery.
    /// - `keycode`: the key's `SDL_Keycode`.
    /// - `modifiers`: its `SDL_Keymod` mask.
    /// - Returns: whether anything took it.
    fn typeKey(self: *Self, shown: *Gallery, keycode: u32, modifiers: u16) bool {
        const command = modifiers & (ziggui.SdlKey.gui_mask | ziggui.SdlKey.ctrl_mask) != 0;
        const key = ziggui.Key.fromSdl(keycode, modifiers, gallery.is_macos);
        if (key) |typed| if (!command and self.window.key(typed)) return true;
        return shown.keyDown(keycode, modifiers);
    }

    /// Presses the middle of the focus region `id` (a list, the sidebar), as a click does.
    ///
    /// - `self`: the frame.
    /// - `id`: the region's identity.
    /// - Returns: whether the last frame drew it.
    fn pressRegion(self: *Self, id: u64) bool {
        const at = ziggui.FocusRegion.find(self.window.focuses.items, id, 0) orelse return false;
        const rect = self.window.focuses.items[at].rect;
        _ = self.window.press(.{ .x = rect.midX(), .y = rect.midY() });
        return true;
    }
};

test "the Editor section takes the keyboard and its shortcuts, and gives them up on leaving" {
    const allocator = std.testing.allocator;

    var shown = try Gallery.init(allocator);
    defer shown.deinit();

    // Elsewhere, ⌘F is not the editor's.
    try Frame.draw(&shown);
    try std.testing.expect(!shown.keyDown('f', ziggui.SdlKey.left_gui_mask));
    try std.testing.expect(!shown.editor.show_find.get());

    shown.section.set(@backingInt(Section.textEditor));
    try Frame.draw(&shown);
    try std.testing.expectEqual(@as(?*ziggui.TextFieldState, &shown.editor.document), ziggui.Focus.shared().focused());
    try std.testing.expect(shown.keyDown('f', ziggui.SdlKey.left_gui_mask));
    try std.testing.expect(shown.editor.show_find.get());

    shown.section.set(@backingInt(Section.chat));
    try Frame.draw(&shown);
    try std.testing.expectEqual(@as(?*ziggui.TextFieldState, null), ziggui.Focus.shared().focused());
}

test "the text size keys step the gallery's fonts outside the Text Editor, and a frame publishes them" {
    const allocator = std.testing.allocator;

    var shown = try Gallery.init(allocator);
    defer shown.deinit();
    defer ziggui.BuildScope.shared().setFonts(.{});
    const command = if (gallery.is_macos) ziggui.SdlKey.left_gui_mask else ziggui.SdlKey.left_ctrl_mask;

    shown.section.set(@backingInt(Section.diffs));
    try std.testing.expect(shown.keyDown('=', command | ziggui.SdlKey.left_shift_mask));
    try std.testing.expectEqual(ziggui.FontSettings.default_ui_size + 1, shown.fonts.ui_size);
    try std.testing.expectEqual(ziggui.FontSettings.default_mono_size + 1, shown.fonts.mono_size);
    try Frame.draw(&shown);
    try std.testing.expectEqual(ziggui.FontSettings.default_mono_size + 1, ziggui.DiffMetrics.current().font_size);
    try std.testing.expect(shown.keyDown('-', command));
    try std.testing.expect(shown.keyDown('-', command));
    try std.testing.expectEqual(ziggui.FontSettings.default_ui_size - 1, shown.fonts.ui_size);
    try std.testing.expect(shown.keyDown('0', command));
    try std.testing.expect(shown.fonts.same(.{}));

    // In the Text Editor they are the editor's own.
    shown.section.set(@backingInt(Section.textEditor));
    try Frame.draw(&shown);
    _ = shown.keyDown('=', command);
    try std.testing.expect(shown.fonts.same(.{}));
}

test "Esc takes the expanded video back to its panel, unless an alert is up" {
    const allocator = std.testing.allocator;

    var shown = try Gallery.init(allocator);
    defer shown.deinit();

    shown.media.expanded = true;
    shown.showcase.openAlert();
    try std.testing.expect(!shown.keyDown(ziggui.SdlKey.escape, 0));
    try std.testing.expect(shown.media.expanded);
    shown.showcase.closeAlert();
    try std.testing.expect(shown.keyDown(ziggui.SdlKey.escape, 0));
    try std.testing.expect(!shown.media.expanded);
}

test "leaving Navigation empties its stack; key-ups and quits reach the Menus & Commands section's card" {
    const allocator = std.testing.allocator;

    var shown = try Gallery.init(allocator);
    defer shown.deinit();

    shown.section.set(@backingInt(Section.navigation));
    try Frame.draw(&shown);
    try shown.showcase.navigation.push(3);
    try Frame.draw(&shown);
    try std.testing.expectEqual(@as(usize, 1), shown.showcase.navigation.depth());
    shown.section.set(@backingInt(Section.presentations));
    try Frame.draw(&shown);
    try std.testing.expectEqual(@as(usize, 0), shown.showcase.navigation.depth());

    shown.keyUp('q');
    try std.testing.expectEqual(@as(i64, 'q'), shown.showcase.last_key_up.get());
    try std.testing.expect(shown.quitRequested());
    shown.showcase.ask_quit.set(true);
    try std.testing.expect(!shown.quitRequested());
    try std.testing.expect(shown.showcase.show_quit.get());
}

test "under a sheet or alert an Alt tap opens no menu; once dismissed it does again" {
    const allocator = std.testing.allocator;

    var shown = try Gallery.init(allocator);
    defer shown.deinit();

    shown.section.set(@backingInt(Section.menus));
    shown.showcase.openSheet();
    try std.testing.expect(!shown.keyDown(ziggui.SdlKey.left_alt, 0));
    shown.keyUp(ziggui.SdlKey.left_alt);
    try std.testing.expect(!shown.menu_bar.isOpen());
    shown.showcase.closeSheet();
    shown.showcase.openAlert();
    _ = shown.keyDown(ziggui.SdlKey.left_alt, 0);
    shown.keyUp(ziggui.SdlKey.left_alt);
    try std.testing.expect(!shown.menu_bar.isOpen());

    // Alt pressed under the alert and still held once it is dismissed: no tap.
    _ = shown.keyDown(ziggui.SdlKey.left_alt, 0);
    shown.showcase.closeAlert();
    _ = shown.keyDown(ziggui.SdlKey.left_alt, ziggui.SdlKey.left_alt_mask);
    shown.keyUp(ziggui.SdlKey.left_alt);
    try std.testing.expect(!shown.menu_bar.isOpen());

    // Nothing modal: the tap opens the first menu.
    _ = shown.keyDown(ziggui.SdlKey.left_alt, 0);
    shown.keyUp(ziggui.SdlKey.left_alt);
    try std.testing.expectEqual(@as(?usize, 0), shown.menu_bar.menu);
}

test "an Alt held from another section arms no tap on the Menu Bar section" {
    const allocator = std.testing.allocator;

    var shown = try Gallery.init(allocator);
    defer shown.deinit();

    _ = shown.keyDown(ziggui.SdlKey.left_alt, 0);
    shown.section.set(@backingInt(Section.menus));
    // The held key's repeats, then its release, on the Menus & Commands section.
    _ = shown.keyDown(ziggui.SdlKey.left_alt, ziggui.SdlKey.left_alt_mask);
    _ = shown.keyDown(ziggui.SdlKey.left_alt, ziggui.SdlKey.left_alt_mask);
    shown.keyUp(ziggui.SdlKey.left_alt);
    try std.testing.expect(!shown.menu_bar.isOpen());
}

test "the Editor's shortcuts reach nothing behind a presented sheet, alert or its own dialog" {
    const allocator = std.testing.allocator;

    var shown = try Gallery.init(allocator);
    defer shown.deinit();

    shown.section.set(@backingInt(Section.textEditor));
    try Frame.draw(&shown);
    shown.showcase.openAlert();
    try std.testing.expect(!shown.keyDown('f', ziggui.SdlKey.left_gui_mask));
    try std.testing.expect(!shown.editor.show_find.get());
    shown.showcase.closeAlert();
    shown.showcase.openSheet();
    try std.testing.expect(!shown.keyDown('f', ziggui.SdlKey.left_gui_mask));
    try std.testing.expect(!shown.editor.show_find.get());
    shown.showcase.closeSheet();

    shown.editor.openDialog();
    try std.testing.expect(!shown.keyDown('n', ziggui.SdlKey.left_gui_mask));
    try std.testing.expect(shown.editor.show_dialog.get());
    shown.editor.cancelDialog();
    try std.testing.expect(shown.keyDown('f', ziggui.SdlKey.left_gui_mask));
    try std.testing.expect(shown.editor.show_find.get());
}

test "the arrow keys walk the sidebar's rows while it has the focus, unless a field, the File Browser's list or a modal holds them" {
    const allocator = std.testing.allocator;

    var shown = try Gallery.init(allocator);
    defer shown.deinit();
    var frame = try KeyFrame.create();
    defer frame.destroy();
    defer ziggui.Focus.shared().clear();

    // The sidebar has the focus at launch. The first row stays the first; ↓ goes to the next row, as ⇧↓ does
    // in a list selecting one row; ⌥ moves nothing.
    shown.section.set(@backingInt(Rows.at(0)));
    try frame.draw(&shown);
    try std.testing.expect(ziggui.Focus.shared().holdsView(&shown.sidebar_scroll));
    try std.testing.expect(frame.typeKey(&shown, ziggui.SdlKey.up_arrow, 0));
    try std.testing.expectEqual(@as(i64, 0), Rows.of(Section.at(shown.section.get())));
    try std.testing.expect(frame.typeKey(&shown, ziggui.SdlKey.down_arrow, 0));
    try std.testing.expectEqual(@as(i64, 1), Rows.of(Section.at(shown.section.get())));
    try std.testing.expect(!frame.typeKey(&shown, ziggui.SdlKey.down_arrow, ziggui.SdlKey.left_alt_mask));
    try std.testing.expectEqual(@as(i64, 1), Rows.of(Section.at(shown.section.get())));
    try std.testing.expect(frame.typeKey(&shown, ziggui.SdlKey.down_arrow, ziggui.SdlKey.left_shift_mask));
    try std.testing.expectEqual(@as(i64, 2), Rows.of(Section.at(shown.section.get())));

    // The last row stays the last, scrolled into view.
    shown.section.set(@backingInt(Rows.at(@intCast(Section.sorted.len - 1))));
    try frame.draw(&shown);
    try std.testing.expect(frame.typeKey(&shown, ziggui.SdlKey.down_arrow, 0));
    try std.testing.expectEqual(@as(i64, @intCast(Section.sorted.len - 1)), Rows.of(Section.at(shown.section.get())));

    // Reached by the keys, the Editor leaves them to the sidebar; the next ↓ walks on.
    shown.section.set(@backingInt(Rows.at(Rows.of(.textEditor) - 1)));
    try frame.draw(&shown);
    try std.testing.expect(frame.typeKey(&shown, ziggui.SdlKey.down_arrow, 0));
    try frame.draw(&shown);
    try std.testing.expectEqual(Section.textEditor, Section.at(shown.section.get()));
    try std.testing.expectEqual(@as(?*ziggui.TextFieldState, null), ziggui.Focus.shared().focused());
    try std.testing.expect(frame.typeKey(&shown, ziggui.SdlKey.down_arrow, 0));
    try std.testing.expectEqual(Rows.of(.textEditor) + 1, Rows.of(Section.at(shown.section.get())));

    // A focused field keeps them.
    try frame.draw(&shown);
    ziggui.Focus.shared().set(&shown.showcase.search);
    try std.testing.expect(!frame.typeKey(&shown, ziggui.SdlKey.down_arrow, 0));
    ziggui.Focus.shared().clear();

    // A press on the File Browser's list gives them to it; a press on the sidebar takes them back.
    shown.section.set(@backingInt(Section.files));
    try frame.draw(&shown);
    try std.testing.expect(frame.pressRegion(@intFromPtr(&shown.files_demo.files)));
    try std.testing.expect(ziggui.Focus.shared().holdsView(&shown.files_demo.files));
    _ = frame.typeKey(&shown, ziggui.SdlKey.down_arrow, 0);
    try std.testing.expectEqual(Section.files, Section.at(shown.section.get()));
    try std.testing.expect(frame.pressRegion(@intFromPtr(&shown.sidebar_scroll)));
    shown.sidebarSelection().set(@intCast(Rows.of(.files)));
    try frame.draw(&shown);
    try std.testing.expect(frame.typeKey(&shown, ziggui.SdlKey.down_arrow, 0));
    try std.testing.expectEqual(Rows.of(.files) + 1, Rows.of(Section.at(shown.section.get())));

    // Under a sheet the sidebar keeps still: its scrim covers the sidebar, which keeps the focus but hears nothing.
    shown.showcase.openSheet();
    try frame.draw(&shown);
    try std.testing.expect(!frame.typeKey(&shown, ziggui.SdlKey.down_arrow, 0));
    try std.testing.expectEqual(Rows.of(.files) + 1, Rows.of(Section.at(shown.section.get())));
    try std.testing.expect(ziggui.Focus.shared().holdsView(&shown.sidebar_scroll));
}

test "a section chosen on the sidebar's list leaves the keyboard there; the Editor chosen elsewhere takes it" {
    const allocator = std.testing.allocator;

    var shown = try Gallery.init(allocator);
    defer shown.deinit();
    var frame = try KeyFrame.create();
    defer frame.destroy();
    defer ziggui.Focus.shared().clear();

    shown.section.set(@backingInt(Rows.at(0)));
    try frame.draw(&shown);
    // A tap or a key on the list sets its selection: the Editor comes in without the keyboard.
    shown.sidebarSelection().set(@intCast(Rows.of(.textEditor)));
    try frame.draw(&shown);
    try std.testing.expectEqual(Section.textEditor, Section.at(shown.section.get()));
    try std.testing.expectEqual(@as(?*ziggui.TextFieldState, null), ziggui.Focus.shared().focused());
    try std.testing.expect(ziggui.Focus.shared().holdsView(&shown.sidebar_scroll));

    // Chosen elsewhere (a menu, `--section`), the Editor takes it.
    shown.section.set(@backingInt(Rows.at(0)));
    try frame.draw(&shown);
    shown.section.set(@backingInt(Section.textEditor));
    try frame.draw(&shown);
    try std.testing.expectEqual(@as(?*ziggui.TextFieldState, &shown.editor.document), ziggui.Focus.shared().focused());
}

test "every names line a section draws is in its search index, and every line there is drawn" {
    const allocator = std.testing.allocator;
    var shown = try Gallery.init(allocator);
    defer shown.deinit();
    var lines: std.ArrayList([]const u8) = .empty;
    defer lines.deinit(allocator);
    gallery.CardName.shared().recording = .{ .lines = &lines, .allocator = allocator };
    defer gallery.CardName.shared().recording = null;
    for (0..Section.all.len) |index| {
        const section = Section.at(@intCast(index));
        shown.section.set(@intCast(index));
        lines.clearRetainingCapacity();
        try Frame.draw(&shown);
        // A card shown once the section is used counts as drawn: the
        // Editor's find bar (⌘F, `--find`).
        if (section == .textEditor) {
            shown.editor.showMatch("greeting");
            try Frame.draw(&shown);
        }
        try std.testing.expect(lines.items.len > 0);
        for (lines.items) |line| {
            const listed = for (section.names()) |name| {
                if (std.mem.eql(u8, name, line)) break true;
            } else false;
            if (!listed) std.debug.print("{s} draws \"{s}\", missing from Section.names\n", .{ section.label(), line });
            try std.testing.expect(listed);
        }
        // And the other way: no names line a card no longer draws.
        for (section.names()) |name| {
            const drawn = for (lines.items) |line| {
                if (std.mem.eql(u8, name, line)) break true;
            } else false;
            if (!drawn) std.debug.print("{s} lists \"{s}\" in Section.names, but no card draws it\n", .{ section.label(), name });
            try std.testing.expect(drawn);
        }
    }
}

test "typing in the sidebar's search shows the first match and keeps the field's keyboard; Esc ends it" {
    const allocator = std.testing.allocator;
    var shown = try Gallery.init(allocator);
    defer shown.deinit();
    defer ziggui.Focus.shared().clear();
    try Frame.draw(&shown);

    ziggui.Focus.shared().set(&shown.search.field);
    try shown.search.field.setText("webview");
    try Frame.draw(&shown);
    try std.testing.expectEqual(Section.mediaWeb, Section.at(shown.section.get()));
    try std.testing.expectEqual(@as(?*ziggui.TextFieldState, &shown.search.field), ziggui.Focus.shared().focused());

    // A query matching several: ↓ in the field walks them, the field keeping the keyboard.
    try shown.search.field.setText("ziggui.Toggle");
    try Frame.draw(&shown);
    const rows = shown.search.shown();
    try std.testing.expect(rows.len >= 2);
    try std.testing.expectEqual(rows[0].section, Section.at(shown.section.get()));
    try std.testing.expect(shown.keyDown(ziggui.SdlKey.down_arrow, 0));
    try std.testing.expectEqual(rows[1].section, Section.at(shown.section.get()));
    try Frame.draw(&shown);
    try std.testing.expectEqual(@as(?*ziggui.TextFieldState, &shown.search.field), ziggui.Focus.shared().focused());

    // Esc empties it and lets go of the keyboard; the section found stays.
    const found = Section.at(shown.section.get());
    try std.testing.expect(shown.keyDown(ziggui.SdlKey.escape, 0));
    try Frame.draw(&shown);
    try std.testing.expectEqual(found, Section.at(shown.section.get()));
    try std.testing.expectEqual(Section.sorted.len, shown.search.shown().len);
    try std.testing.expectEqual(@as(?*ziggui.TextFieldState, null), ziggui.Focus.shared().focused());
}

/// Finds `ziggui`'s view constructors, for the test that every one is on a card.
const ViewConstructors = struct {
    const Self = @This();

    /// The public declarations of `ziggui` that make a view: functions,
    /// named in PascalCase, that return a `ziggui.View`.
    ///
    /// - Returns: their names.
    fn names() []const []const u8 {
        comptime {
            @setEvalBranchQuota(200_000);
            var found: []const []const u8 = &.{};
            for (@typeInfo(ziggui).@"struct".decl_names) |name| {
                if (!std.ascii.isUpper(name[0])) continue;
                const Declared = @TypeOf(@field(ziggui, name));
                if (@typeInfo(Declared) != .@"fn") continue;
                const returned = @typeInfo(Declared).@"fn".return_type orelse continue;
                if (returned != ziggui.View) continue;
                found = found ++ .{name};
            }
            const result = found;
            return result;
        }
    }

    /// Whether a card's names line names a public name: `ziggui.<name>` among
    /// its ` · `-separated names.
    ///
    /// - `line`: the names line.
    /// - `name`: the name.
    /// - Returns: true when the line names it.
    fn lineNames(line: []const u8, name: []const u8) bool {
        var parts = std.mem.splitSequence(u8, line, " · ");
        while (parts.next()) |part| {
            if (std.mem.startsWith(u8, part, "ziggui.") and std.mem.eql(u8, part["ziggui.".len..], name)) return true;
        }
        return false;
    }
};

test "every view constructor ziggui offers is named on a gallery card" {
    var missing: usize = 0;
    inline for (comptime ViewConstructors.names()) |name| {
        const shown = for (0..Section.all.len) |index| {
            const names = Section.at(@intCast(index)).names();
            if (for (names) |line| {
                if (ViewConstructors.lineNames(line, name)) break true;
            } else false) break true;
        } else false;
        if (!shown) {
            std.debug.print("ziggui.{s} is on no gallery card\n", .{name});
            missing += 1;
        }
    }
    try std.testing.expectEqual(@as(usize, 0), missing);
}

/// Finds the names the components and window modules export, for the test
/// that every one is on a card under its flat public name.
const ModuleNames = struct {
    const Self = @This();

    /// Every public declaration of `ziggui.components`' groups (`diff`,
    /// `settings`, `timegrid`, …).
    ///
    /// - Returns: their names.
    fn components() []const []const u8 {
        comptime {
            @setEvalBranchQuota(40_000);
            var found: []const []const u8 = &.{};
            for (@typeInfo(ziggui.components).@"struct".decl_names) |group_name| {
                const group = @field(ziggui.components, group_name);
                if (@TypeOf(group) != type) continue;
                for (@typeInfo(group).@"struct".decl_names) |name| found = found ++ .{name};
            }
            const result = found;
            return result;
        }
    }

    /// Every public declaration of `ziggui.window`, a flat module.
    ///
    /// - Returns: their names.
    fn window() []const []const u8 {
        comptime {
            @setEvalBranchQuota(20_000);
            var found: []const []const u8 = &.{};
            for (@typeInfo(ziggui.window).@"struct".decl_names) |name| found = found ++ .{name};
            const result = found;
            return result;
        }
    }

    /// Whether any section's names line names a public name.
    ///
    /// - `name`: the name, after `ziggui.`.
    /// - Returns: true when one does.
    fn shown(name: []const u8) bool {
        for (0..Section.all.len) |index| {
            for (Section.at(@intCast(index)).names()) |line| {
                if (ViewConstructors.lineNames(line, name)) return true;
            }
        }
        return false;
    }
};

test "every name the components and window modules export is on a gallery card" {
    var missing: usize = 0;
    inline for (comptime ModuleNames.components() ++ ModuleNames.window()) |name| {
        if (!ModuleNames.shown(name)) {
            std.debug.print("ziggui.{s} is on no gallery card\n", .{name});
            missing += 1;
        }
    }
    try std.testing.expect(comptime ModuleNames.components().len >= 25);
    try std.testing.expect(comptime ModuleNames.window().len >= 15);
    try std.testing.expectEqual(@as(usize, 0), missing);
}

test "the top bar's switch lists the components; a tap or a key on one shows its section and keeps that row selected" {
    const allocator = std.testing.allocator;
    var shown = try Gallery.init(allocator);
    defer shown.deinit();
    shown.listingBinding().set(1);
    try std.testing.expectEqual(gallery.SidebarListing.components, shown.search.listing);
    try std.testing.expectEqual(@as(i64, 1), shown.listingBinding().get());

    // A tap on ziggui.TableState's row shows Table, and that row stays selected.
    const rows = shown.search.shown();
    const state_row = for (rows, 0..) |row, index| {
        if (std.mem.eql(u8, row.component.?, "ziggui.TableState")) break index;
    } else unreachable;
    shown.sidebarSelection().set(state_row);
    try std.testing.expectEqual(Section.table, Section.at(shown.section.get()));
    try std.testing.expectEqual(@as(?u64, state_row), shown.sidebarSelection().get());

    // ↓ walks to the next component, selected even where it is in the section shown.
    shown.stepRow(1);
    try std.testing.expectEqual(@as(?u64, state_row + 1), shown.sidebarSelection().get());
    try std.testing.expectEqual(rows[state_row + 1].section, Section.at(shown.section.get()));

    // Back to the sections: the section shown keeps its row.
    shown.listingBinding().set(0);
    try std.testing.expectEqual(gallery.SidebarListing.sections, shown.search.listing);
    try std.testing.expect(shown.sidebarSelection().get() != null);
}

test "a key typed into a table's filter keeps a ⇧-range selected by its people" {
    const allocator = std.testing.allocator;
    var shown = try Gallery.init(allocator);
    defer shown.deinit();
    shown.section.set(@backingInt(Section.table));
    const first = try ziggui.Screenshot.render(allocator, &shown, Gallery.body, .{ .width = gallery.test_width, .height = gallery.test_height, .theme = shown.theme() });
    allocator.free(first);

    // Margaret Hamilton (4) through Barbara Liskov (6) selected as a ⇧-range.
    const people = &shown.showcase.people_table;
    people.select(4);
    people.extend(6);
    // A key reaches the Role filter, which then keeps only the engineers.
    const filter = &shown.showcase.people_filters[1];
    ziggui.Focus.shared().set(filter);
    defer ziggui.Focus.shared().clear();
    try std.testing.expect(!shown.keyDown('e', 0));
    try filter.setText("engineer");
    const second = try ziggui.Screenshot.render(allocator, &shown, Gallery.body, .{ .width = gallery.test_width, .height = gallery.test_height, .theme = shown.theme() });
    allocator.free(second);

    // Margaret Hamilton, the one engineer of the range, is still selected, now first.
    try std.testing.expectEqual(@as(usize, 2), shown.showcase.people_shown_count);
    try std.testing.expect(people.isRowSelected(0));
    try std.testing.expect(!people.isRowSelected(1));
}
