//! The Lists section's cards built from rows (`ListsDemo`), with the state they bind to.

const std = @import("std");
const log = std.log.scoped(.ziggui_gallery_lists_demo);
const gallery = @import("module.zig");
const ziggui = @import("ziggui");

/// The sample lists' items, a glyph and a name: the Lists section's reorder cards shows them
/// all, the Lists section's rows card the first four (`rows_order`).
const sample_items = [_]struct { ziggui.IconName, []const u8 }{
    .{ .globe, "deepwiki" },
    .{ .terminal, "zigmcp serve" },
    .{ .server, "localhost:8480" },
    .{ .database, "archive" },
    .{ .cloud, "staging" },
};

/// The Lists section's rows card's rows, as indices into `sample_items`.
const rows_order = [_]usize{ 0, 1, 2, 3 };

/// The Lists section's reorder cards's rows in their first order.
const reorder_start = [sample_items.len]usize{ 0, 1, 2, 3, 4 };

/// The space between the sample lists' rows.
const row_spacing: f32 = 2;

/// The Lists section's labeled rows: an icon or none, a title, and its value.
const labeled_rows = [_]struct { ?ziggui.IconName, []const u8, []const u8 }{
    .{ .mapPin, "Pole 12", "app capture" },
    .{ .camera, "Site photos", "3 photos" },
    .{ .fileText, "Survey notes", "" },
    .{ null, "Untitled", "draft" },
};

/// The reorder and drag-and-drop cards' states: the live one, and one held mid-drag.
const drag_titles = [_][]const u8{ "Live", "Mid-drag" };

/// The reorder card's names: everything it can show.
const reorder_names = "ziggui.ReorderableRow · ziggui.ReorderState · ziggui.DragTracker";

/// The sectioned list card's styles, in `ziggui.ListStyle`'s order.
const section_titles = [_][]const u8{ "Plain", "Sidebar" };

/// The sectioned list card's names: everything it can show.
const section_names = "ziggui.ListSection · ziggui.ListStyle · ziggui.List · .selectionDisabled";

/// The drag-and-drop card's names: everything it can show.
const swap_names = ".draggable · .dropDestination · ziggui.Transferable · ziggui.SwapState · .offset";

/// The Lists section's swap cards' tiles, by index: a 3×2 grid.
const swap_labels = [_][]const u8{ "A", "B", "C", "D", "E", "F" };

/// The swap cards' tiles at first, as indices into `swap_labels`, in grid order.
const swap_start = [swap_labels.len]usize{ 0, 1, 2, 3, 4, 5 };

/// How many tiles a row of the swap grid holds.
const swap_columns = 3;

/// A swap tile's side, in points.
const swap_tile: f32 = 56;

/// The space between swap tiles, in points.
const swap_spacing: f32 = 8;

/// The drag-and-drop card's frozen drag: the first tile carried over the fifth.
const swap_frozen = ziggui.SwapState{
    .drag = .{ .pressed = 0, .dragging = 0, .travel = .{ .x = swap_tile + swap_spacing + 20, .y = swap_tile + swap_spacing - 12 } },
    .over = .{ .index = 4 },
};

/// The CheckList card's options: a network's name and what it says under it.
const check_options = [_]struct { []const u8, []const u8 }{
    .{ "Home", "Secured · strong signal" },
    .{ "Office", "Secured" },
    .{ "Café", "Open network" },
};

/// The Lists section's rename card's rows: each one's icon and its name at start.
const rename_start = [_]struct { ziggui.IconName, []const u8 }{
    .{ .folder, "Documents" },
    .{ .fileText, "Notes.txt" },
    .{ .fileText, "Plans.md" },
    .{ .image, "Photo.png" },
};

/// The Lists section's outline's tree, in pre-order: folders first, then files.
const outline_nodes = [_]ziggui.OutlineNode{
    .{ .key = ".zig-cache/", .has_children = true },
    .{ .key = ".zig-cache/h/", .depth = 1, .has_children = true },
    .{ .key = ".zig-cache/h/timestamp", .depth = 2 },
    .{ .key = "cli/", .has_children = true },
    .{ .key = "cli/main.zig", .depth = 1 },
    .{ .key = "src/", .has_children = true },
    .{ .key = "src/flowable/", .depth = 1, .has_children = true },
    .{ .key = "src/flowable/flowable.zig", .depth = 2 },
    .{ .key = "src/operators/", .depth = 1, .has_children = true },
    .{ .key = "src/operators/map.zig", .depth = 2 },
    .{ .key = "src/operators/filter.zig", .depth = 2 },
    .{ .key = "src/schedulers/", .depth = 1, .has_children = true },
    .{ .key = "src/schedulers/queue.zig", .depth = 2 },
    .{ .key = "src/callback.zig", .depth = 1 },
    .{ .key = "src/disposable.zig", .depth = 1 },
    .{ .key = "src/emitter.zig", .depth = 1 },
    .{ .key = "build.zig" },
    .{ .key = "README.md" },
};

/// The Lists section's cards built from rows: selectable, labeled,
/// reorderable, outline and renamed rows, disclosure groups, a check list,
/// a `List`, a pane's title and what an empty pane says, with the state
/// they bind to.
pub const ListsDemo = struct {
    const Self = @This();

    /// The Lists section's rows card's selected row.
    row_selection: ziggui.State(i64),

    /// The Lists section's labeled rows card's selected row.
    labeled_selected: usize = 0,

    /// The Lists section's reorder cards's selected row, by item, so it follows a moved row.
    reorder_selection: ziggui.State(i64),
    /// The reorder card's choice of `drag_titles`.
    reorder_shown: ziggui.State(i64),
    /// The drag-and-drop card's choice of `drag_titles`.
    swap_shown: ziggui.State(i64),

    /// The Lists section's reorder cards's rows, as indices into `sample_items`, in the order shown.
    reorder_order: [sample_items.len]usize = reorder_start,

    /// The Lists section's reorder cards's live list's drag.
    reorder: ziggui.ReorderState = ziggui.ReorderState.init(),

    /// The Lists section's reorder cards's frozen list's drag, reset to `reorderFrozen` each frame.
    reorder_preview: ziggui.ReorderState = ziggui.ReorderState.init(),

    /// The Lists section's swap cards' tiles, as indices into `swap_labels`, in grid order.
    swap_order: [swap_labels.len]usize = swap_start,

    /// The Lists section's swap cards' live grid's drag.
    swap: ziggui.SwapState = ziggui.SwapState.init(),

    /// The Lists section's swap cards' frozen grid's drag, reset to `swap_frozen` each frame.
    swap_preview: ziggui.SwapState = swap_frozen,

    /// The Lists section's outline's folds: collapsed at first, `src/` opened.
    outline: ziggui.OutlineState,

    /// The Lists section's outline's selected node, by index into `outline_nodes`; kept
    /// while folded away, shown on the folder holding it until that opens.
    outline_selection: ziggui.State(i64),

    /// The List card's selected rows, by their IDs: none at first.
    list_selection: ziggui.ListSelection,

    /// The sectioned list card's selected row, by its ID: the first device at first.
    section_selection: ziggui.State(?u64),

    /// The sectioned list card's lists' scroll positions, one a `ziggui.ListStyle`:
    /// each list's focus identity, so the two Every State draws over one
    /// selection are told apart.
    section_scrolls: [section_titles.len]ziggui.ScrollState = .{ .{}, .{} },

    /// The sectioned list card's choice of `section_titles`.
    section_shown: ziggui.State(i64),

    /// The Lists section's rename card's rows' names, renamed in place.
    rename_items: [rename_start.len]ziggui.EditableTextState,

    /// The Lists section's rename card's selected row.
    rename_selection: ziggui.State(i64),

    /// Whether the rename card's list has the keyboard focus (`.focused`):
    /// it takes it back as a rename ends.
    rename_focused: ziggui.State(bool),

    /// The CheckList card's chosen option.
    check_choice: ziggui.State(i64),

    /// The Lists section's rename card's row renamed last, or null before any.
    renamed_last: ?usize = null,

    /// A row the Lists section's rename card starts renaming as it next builds
    /// (`--rename`): after the frame's section change, which drops the keyboard.
    rename_on_show: ?usize = null,

    /// Whether the Lists section's first disclosure group shows its content.
    disclosure_open: bool = true,

    /// Whether the Lists section's disclosure group with an accessory shows its content.
    accessory_open: bool = false,

    /// Constructs the cards' state with the sample rows' selections.
    ///
    /// - `allocator`: allocator for the state; must outlive the demo.
    /// - Returns: the demo; propagates allocation failure.
    pub fn init(allocator: std.mem.Allocator) !Self {
        log.debug("{s}:{d} :: {s}", .{ @src().file, @src().line, @src().fn_name });

        // The only part that can fail before the rest exists, so it cleans up after itself.
        const rename_items = try Self.renameItems(allocator);
        var self = Self{
            .row_selection = ziggui.State(i64).init(allocator, 1),
            .reorder_selection = ziggui.State(i64).init(allocator, 0),
            .reorder_shown = ziggui.State(i64).init(allocator, 0),
            .swap_shown = ziggui.State(i64).init(allocator, 0),
            .outline = ziggui.OutlineState.init(allocator, false),
            .outline_selection = ziggui.State(i64).init(allocator, 5),
            .list_selection = ziggui.ListSelection.init(allocator),
            .section_selection = ziggui.State(?u64).init(allocator, 1),
            .section_shown = ziggui.State(i64).init(allocator, 1),
            .rename_items = rename_items,
            .rename_selection = ziggui.State(i64).init(allocator, 0),
            .rename_focused = ziggui.State(bool).init(allocator, false),
            .check_choice = ziggui.State(i64).init(allocator, 0),
        };
        errdefer self.deinit();
        try self.outline.setExpanded("src/", true);
        return self;
    }

    /// Releases the cards' state; the rename fields leave the focus as they go.
    ///
    /// - `self`: the lists demo to tear down.
    pub fn deinit(self: *Self) void {
        self.check_choice.deinit();
        self.rename_focused.deinit();
        self.rename_selection.deinit();
        self.section_shown.deinit();
        self.section_selection.deinit();
        self.list_selection.deinit();
        self.outline_selection.deinit();
        self.outline.deinit();
        self.reorder_selection.deinit();
        self.reorder_shown.deinit();
        self.swap_shown.deinit();
        // Let go of any drag the pointer still holds on these states.
        self.reorder.deinit();
        self.reorder_preview.deinit();
        self.swap.deinit();
        self.swap_preview.deinit();
        self.row_selection.deinit();
        for (&self.rename_items) |*item| item.deinit();
    }

    /// The Lists section's rows card: a pane header with its accessory, and
    /// selectable rows in a focused and an unfocused list.
    ///
    /// - `self`: the lists demo.
    /// - `theme`: the theme this frame draws with.
    /// - Returns: the panel's view.
    pub fn rowsPanel(self: *Self, theme: ziggui.Theme) ziggui.View {
        const call = ziggui.Callback.init(Self, self, Self.acted);
        return ziggui.VStack(.{
            gallery.Card.view(theme, "PaneHeader", "ziggui.PaneHeader", ziggui.StackBuilder.make(.vertical, 0, .leading, .{ziggui.PaneHeader("deepwiki", "https://mcp.deepwiki.com/mcp · legacy, 2025-11-25", ziggui.HStack(.{
                ziggui.Badge("connected", .success),
                ziggui.Button("Disconnect", call),
                ziggui.ButtonRoled("Call", .prominent, call),
            }).spacing(8))}).background(theme.colors.window_background).cornerRadius(theme.metrics.corner_radius)),
            gallery.Card.view(theme, "SelectableRow: a press gives a list the arrow keys, its selection in the accent only then; SelectableCompactRow, 22pt, for a file tree", "ziggui.SelectableRow · ziggui.SelectableCompactRow", ziggui.HStack(.{
                Self.sampleList(&rows_order, &self.row_selection, @intFromPtr(&self.row_selection), null),
                Self.sampleList(&rows_order, &self.row_selection, @intFromPtr(&self.row_selection) + 1, null),
                ziggui.VStack(.{
                    ziggui.SelectableCompactRow(ziggui.Text("build.zig"), true, false, call),
                    ziggui.SelectableCompactRow(ziggui.Text("README.md"), false, false, call),
                }).spacing(0).frameWidth(160),
            }).spacing(16).alignment(.top)),
            gallery.Card.view(theme, "SelectableLabeledRow: a title with its value at the trailing edge", "ziggui.SelectableLabeledRow", self.labeledList()),
        }).spacing(16);
    }

    /// The List card: rows in a scrolling list with hairlines between them,
    /// selecting several: a tap selects one and gives the list the arrow
    /// keys, ⇧ with a tap or an arrow extends the run, ⌘-tap toggles a row.
    ///
    /// - `self`: the lists demo.
    /// - `theme`: the theme this frame draws with.
    /// - Returns: the card.
    pub fn listCard(self: *Self, theme: ziggui.Theme) ziggui.View {
        return gallery.Card.view(theme, "List: rows with hairlines between them; a tap selects, ⇧ extends, ⌘ toggles, then ↑↓ move", "ziggui.List · ziggui.ListSelection", ziggui.List(.{ .selections = &self.list_selection }, .{
            ziggui.Text("Wi-Fi").frameMaxWidth().frameAlign(.leading),
            ziggui.Text("Bluetooth").frameMaxWidth().frameAlign(.leading),
            ziggui.Text("Network").frameMaxWidth().frameAlign(.leading),
            ziggui.Text("Notifications").frameMaxWidth().frameAlign(.leading),
            ziggui.Text("Sound").frameMaxWidth().frameAlign(.leading),
        }).frameMaxWidth().frameHeight(150));
    }

    /// The sectioned list card: a list in sections, each headed by a title
    /// (the first with a Refresh button beside it), plain or as a window's
    /// sidebar, as the options choose; both while every state shows. Its
    /// device rows are two lines tall; the note under them is
    /// `.selectionDisabled()`, so the selection passes over it.
    ///
    /// - `self`: the lists demo.
    /// - `theme`: the theme this frame draws with.
    /// - Returns: the card.
    pub fn sectionedListCard(self: *Self, theme: ziggui.Theme) ziggui.View {
        const title = "ListSection: a list in sections, plain or as a sidebar; ↑↓ pass over the headers";
        const options = gallery.Card.options(.{ziggui.Picker(self.section_shown.binding(), &section_titles).pickerStyle(.segmented)});
        const plain = gallery.Card.sample(theme, "ziggui.ListStyle.plain", self.sectionedList(theme, .plain));
        const sidebar = gallery.Card.sample(theme, "ziggui.ListStyle.sidebar", self.sectionedList(theme, .sidebar));
        if (!gallery.CardDisplay.shared().showsEvery(section_names)) return gallery.Card.viewWith(theme, title, section_names, options, if (self.section_shown.get() == 1) sidebar else plain);
        const every = ziggui.HStack(.{
            gallery.Card.state(theme, section_titles[0], plain),
            gallery.Card.state(theme, section_titles[1], sidebar),
        }).spacing(16).alignment(.top).frameMaxWidth();
        return gallery.Card.viewWith(theme, title, section_names, options, every);
    }

    /// The pane card: a pane's title over a divider, accented while the pane
    /// has the focus, with a trailing action, over what the empty pane says.
    ///
    /// - `self`: the lists demo.
    /// - `theme`: the theme this frame draws with.
    /// - Returns: the card.
    pub fn paneCard(self: *Self, theme: ziggui.Theme) ziggui.View {
        const call = ziggui.Callback.init(Self, self, Self.acted);
        return gallery.Card.view(theme, "A pane's title, and what an empty pane says", "ziggui.PaneTitle · ziggui.EmptyState", ziggui.VStack(.{
            ziggui.PaneTitle("Inbox", true, ziggui.Button("Refresh", call)),
            ziggui.EmptyState("No messages", "New mail shows up here."),
        }).spacing(0).frameMaxWidth().frameHeight(170).background(theme.colors.window_background).cornerRadius(theme.metrics.corner_radius));
    }

    /// The content-unavailable card: a pane's glyph, bold title, centered
    /// description and action, as SwiftUI's `ContentUnavailableView`.
    ///
    /// - `self`: the lists demo.
    /// - `theme`: the theme this frame draws with.
    /// - Returns: the card.
    pub fn unavailableCard(self: *Self, theme: ziggui.Theme) ziggui.View {
        const call = ziggui.Callback.init(Self, self, Self.acted);
        return gallery.Card.view(theme, "What a pane shows until it has content", "ziggui.ContentUnavailableView · .multilineTextAlignment", ziggui.ContentUnavailableView("No plans yet", .map, "Describe what you want to build or change, and the plan turns it into steps.", .{
            ziggui.ButtonRoled("New Plan", .prominent, call),
        }).frameHeight(220).background(theme.colors.window_background).cornerRadius(theme.metrics.corner_radius));
    }

    /// The Lists section's reorder card: a list whose rows drag up and down,
    /// or one held mid-drag, as the options choose; both while every state
    /// shows. The live list's finished drag reorders it here.
    ///
    /// - `self`: the lists demo.
    /// - `theme`: the theme this frame draws with.
    /// - Returns: the card.
    pub fn reorderPanel(self: *Self, theme: ziggui.Theme) ziggui.View {
        if (self.reorder.takeMove()) |move| move.apply(usize, &self.reorder_order);
        self.reorder_preview = Self.reorderFrozen();
        const title = "ReorderableRow: drag a row up or down; ↑↓ select";
        const options = gallery.Card.options(.{ziggui.Picker(self.reorder_shown.binding(), &drag_titles).pickerStyle(.segmented)});
        const live = gallery.Card.sample(theme, "ziggui.ReorderableRow", Self.sampleList(&self.reorder_order, &self.reorder_selection, @intFromPtr(&self.reorder_selection), &self.reorder));
        const held = gallery.Card.sample(theme, "ziggui.ReorderableRow", Self.sampleList(&reorder_start, &self.reorder_selection, @intFromPtr(&self.reorder_selection) + 1, &self.reorder_preview));
        if (!gallery.CardDisplay.shared().showsEvery(reorder_names)) return gallery.Card.viewWith(theme, title, reorder_names, options, if (self.reorder_shown.get() == 1) held else live);
        const every = ziggui.VStack(.{
            gallery.Card.state(theme, drag_titles[0], live),
            gallery.Card.state(theme, drag_titles[1], held),
        }).spacing(16).alignment(.leading).frameMaxWidth();
        return gallery.Card.viewWith(theme, title, reorder_names, options, every);
    }

    /// The Lists section's drag-and-drop card: a grid whose tiles drag onto
    /// each other to swap, or one held mid-drag, as the options choose; both
    /// while every state shows. The live grid's finished drag swaps here.
    ///
    /// - `self`: the lists demo.
    /// - `theme`: the theme this frame draws with.
    /// - Returns: the card.
    pub fn swapPanel(self: *Self, theme: ziggui.Theme) ziggui.View {
        if (self.swap.takeMove()) |move| std.mem.swap(usize, &self.swap_order[move.from.index], &self.swap_order[move.to.index]);
        self.swap_preview = swap_frozen;
        const title = "Drag and drop: drag a tile onto another to swap them";
        const options = gallery.Card.options(.{ziggui.Picker(self.swap_shown.binding(), &drag_titles).pickerStyle(.segmented)});
        const live = gallery.Card.sample(theme, ".draggable · .dropDestination", Self.swapGrid(theme, &self.swap_order, &self.swap));
        const held = gallery.Card.sample(theme, ".draggable · .dropDestination", Self.swapGrid(theme, &swap_start, &self.swap_preview));
        if (!gallery.CardDisplay.shared().showsEvery(swap_names)) return gallery.Card.viewWith(theme, title, swap_names, options, if (self.swap_shown.get() == 1) held else live);
        const every = ziggui.VStack(.{
            gallery.Card.state(theme, drag_titles[0], live),
            gallery.Card.state(theme, drag_titles[1], held),
        }).spacing(16).alignment(.leading).frameMaxWidth();
        return gallery.Card.viewWith(theme, title, swap_names, options, every);
    }

    /// The Lists section's outline: a folder tree whose folders fold (a tap on a
    /// folder's row), collapsed at first, with expand all and collapse all.
    ///
    /// - `self`: the lists demo.
    /// - `theme`: the theme this frame draws with.
    /// - Returns: the panel's view.
    pub fn outlinePanel(self: *Self, theme: ziggui.Theme) ziggui.View {
        const allocator = ziggui.BuildScope.shared().allocator();
        const shown = self.outline.visible(allocator, &outline_nodes) catch @panic("oom");
        const rows = allocator.alloc(ziggui.View, shown.len) catch @panic("oom");
        const selected_node = self.outline.shownNode(&outline_nodes, @intCast(self.outline_selection.get()));
        // The outline takes the keyboard on a press or Tab, its selection drawn in the accent only then.
        const focused = ziggui.Focus.shared().holdsView(&self.outline);
        for (rows, shown) |*row, index| row.* = self.outlineRow(index, index == selected_node, focused);
        const list = ziggui.StackBuilder.fromSlice(.vertical, 0, .leading, rows)
            .frameMaxWidth()
            .focusable(true)
            .focusEffectDisabled(true)
            .id(@intFromPtr(&self.outline))
            .onKeyPress(ziggui.KeyPressCallback.init(Self, self, Self.outlineKeyPress));
        const buttons = ziggui.HStack(.{
            ziggui.Button("Expand All", ziggui.Callback.init(Self, self, Self.expandedAll)),
            ziggui.Button("Collapse All", ziggui.Callback.init(Self, self, Self.collapsedAll)),
            ziggui.Spacer(),
        }).spacing(8);
        return ziggui.VStack(.{
            gallery.Card.view(theme, "OutlineRow: tap a folder to fold or unfold it; then ↑↓ move, → opens, ← closes or goes up", "ziggui.OutlineState · ziggui.OutlineRow", ziggui.VStack(.{ buttons, list }).spacing(10).frameMaxWidth()),
        }).spacing(16);
    }

    /// The Lists section's rename card: rows selected by a click, each name renamed
    /// in place by a further click on it, and what was renamed last.
    ///
    /// - `self`: the lists demo.
    /// - `theme`: the theme this frame draws with.
    /// - Returns: the panel's view.
    pub fn editablePanel(self: *Self, theme: ziggui.Theme) ziggui.View {
        const allocator = ziggui.BuildScope.shared().allocator();
        const rows = allocator.alloc(ziggui.View, rename_start.len) catch @panic("oom");
        if (self.rename_on_show) |index| {
            self.rename_on_show = null;
            self.rename_selection.set(@intCast(index));
            self.rename_items[index].beginEditing() catch @panic("oom");
        }
        const id = @intFromPtr(&self.rename_selection);
        const focused = gallery.RowKeys.holds(id);
        for (rename_start, &self.rename_items, rows, 0..) |start, *item, *row, index| {
            const selected = self.rename_selection.get() == @as(i64, @intCast(index));
            const color = ziggui.SelectableRowStyle.selectionText(selected, focused);
            const tapped = ziggui.Callback.tagged(Self, self, Self.renameTapped, index);
            const name = ziggui.EditableText(item, selected, tapped, ziggui.Callback.tagged(Self, self, Self.renamed, index));
            // Editing, the field keeps its own colors on the selection's accent
            // and takes the rest of the row.
            const content = if (item.editing)
                ziggui.HStack(.{ ziggui.Icon(start[0], 13, color), name })
            else
                ziggui.HStack(.{ ziggui.Icon(start[0], 13, color), name.foregroundStyle(color), ziggui.Spacer() });
            row.* = ziggui.SelectableRow(content.spacing(6), selected, focused, tapped);
        }
        // Return renames the selected row, as Finder's does; the list takes the keys back as a rename ends.
        const list = gallery.RowKeys.attach(ziggui.StackBuilder.fromSlice(.vertical, row_spacing, .leading, rows).frameMaxWidth(), id, .{
            .selection = self.rename_selection.binding(),
            .count = rename_start.len,
            .on_enter = ziggui.Callback.init(Self, self, Self.renameSelected),
        }).focused(self.rename_focused.binding());
        const said = if (self.renamed_last) |index|
            allocator.print("Renamed “{s}” to “{s}”.", .{ rename_start[index][1], self.rename_items[index].text() }) catch @panic("oom")
        else
            "Select a row (↑↓ move), then click its name again or press Return to rename it. Enter saves, Esc cancels.";
        return ziggui.VStack(.{
            gallery.Card.view(theme, "EditableText: a selected row's name renamed in place, as Finder renames", "ziggui.EditableText · ziggui.EditableTextState", ziggui.VStack(.{
                list,
                ziggui.Text(said).foregroundStyle(theme.colors.secondary_label).truncated().frameMaxWidth().frameAlign(.leading),
            }).spacing(10).frameMaxWidth()),
        }).spacing(16);
    }

    /// The DisclosureGroup card: a header whose chevron folds its content
    /// away, and one with an accessory (a count) at its trailing edge.
    ///
    /// - `self`: the lists demo.
    /// - `theme`: the theme this frame draws with.
    /// - Returns: the card.
    pub fn disclosureCard(self: *Self, theme: ziggui.Theme) ziggui.View {
        const secondary = theme.colors.secondary_label;
        return gallery.Card.view(theme, "DisclosureGroup: tap a header to fold its content away", "ziggui.DisclosureGroup · ziggui.DisclosureGroupAccessory", ziggui.VStack(.{
            ziggui.DisclosureGroup(
                ziggui.Text("Advanced"),
                self.disclosure_open,
                ziggui.Callback.init(Self, self, Self.toggleDisclosure),
                ziggui.WrappedText("Content shown while the group is open, folded away under its header otherwise.").foregroundStyle(secondary),
            ),
            ziggui.DisclosureGroupAccessory(
                ziggui.Text("Downloads"),
                ziggui.Badge("3", .neutral),
                self.accessory_open,
                ziggui.Callback.init(Self, self, Self.toggleAccessory),
                ziggui.VStack(.{ ziggui.Text("report.pdf"), ziggui.Text("photo.jpg"), ziggui.Text("notes.txt") }).spacing(4).alignment(.leading),
            ),
        }).spacing(10).alignment(.leading));
    }

    /// The CheckList card: a choice as macOS lists one, the chosen row checked;
    /// a tap anywhere on a row chooses it.
    ///
    /// - `self`: the lists demo.
    /// - `theme`: the theme this frame draws with.
    /// - Returns: the card.
    pub fn checkListCard(self: *Self, theme: ziggui.Theme) ziggui.View {
        const rows = ziggui.BuildScope.shared().allocator().alloc(ziggui.View, check_options.len) catch @panic("oom");
        for (check_options, rows, 0..) |option, *row, index| {
            const content = ziggui.VStack(.{
                ziggui.Text(option[0]),
                ziggui.Text(option[1]).font(.footnote).foregroundStyle(theme.colors.secondary_label),
            }).spacing(2).alignment(.leading);
            row.* = ziggui.CheckRow(content, self.check_choice.get() == @as(i64, @intCast(index)), ziggui.Callback.tagged(Self, self, Self.checkChosen, index));
        }
        return gallery.Card.view(theme, "CheckList: a choice in a grouped list, the chosen row checked", "ziggui.CheckList · ziggui.CheckRow", ziggui.CheckList(rows));
    }

    /// Gives a key to the Lists section's rename card's row being renamed: Esc cancels it.
    ///
    /// - `self`: the lists demo.
    /// - `keycode`: the key's `SDL_Keycode`.
    /// - `modifiers`: its `SDL_Keymod` mask.
    /// - Returns: true when a row took it.
    pub fn editableKeyDown(self: *Self, keycode: u32, modifiers: u16) bool {
        for (&self.rename_items) |*item| {
            if (!item.keyDown(keycode, modifiers)) continue;
            // A rename cancelled: the list takes the keys back.
            self.rename_focused.set(true);
            return true;
        }
        return false;
    }

    /// The labeled rows card's list: each row's icon and title, its value
    /// at the trailing edge, the selected row in a focused list.
    ///
    /// - `self`: the lists demo.
    /// - Returns: the list.
    fn labeledList(self: *Self) ziggui.View {
        const id = @intFromPtr(&self.labeled_selected);
        const focused = gallery.RowKeys.holds(id);
        const rows = ziggui.BuildScope.shared().allocator().alloc(ziggui.View, labeled_rows.len) catch @panic("oom");
        for (labeled_rows, rows, 0..) |entry, *row, index| {
            const tapped = ziggui.Callback.tagged(Self, self, Self.labeledTapped, index);
            row.* = ziggui.SelectableLabeledRow(entry[0], entry[1], entry[2], index == self.labeled_selected, focused, tapped);
        }
        const list = ziggui.StackBuilder.fromSlice(.vertical, row_spacing, .leading, rows).frameMaxWidth();
        return gallery.RowKeys.attach(list, id, .{ .selection = .{ .context = self, .get_fn = Self.boundLabeled, .set_fn = Self.bindLabeled }, .count = labeled_rows.len });
    }

    /// Reads the labeled rows card's selected row.
    ///
    /// - `context`: the lists demo.
    /// - Returns: its position.
    fn boundLabeled(context: *anyopaque) i64 {
        const self: *Self = @ptrCast(@alignCast(context));
        return @intCast(self.labeled_selected);
    }

    /// Selects a row of the labeled rows card.
    ///
    /// - `context`: the lists demo.
    /// - `index`: its position.
    fn bindLabeled(context: *anyopaque, index: i64) void {
        const self: *Self = @ptrCast(@alignCast(context));
        self.labeled_selected = @intCast(@max(index, 0));
    }

    /// A click on a row of the Lists section's labeled rows card: selects it.
    ///
    /// - `self`: the lists demo.
    /// - `index`: the row.
    fn labeledTapped(self: *Self, index: usize) void {
        self.labeled_selected = index;
    }

    /// Opens or folds the DisclosureGroup card's first group.
    ///
    /// - `self`: the lists demo.
    fn toggleDisclosure(self: *Self) void {
        self.disclosure_open = !self.disclosure_open;
    }

    /// Opens or folds the DisclosureGroup card's group with an accessory.
    ///
    /// - `self`: the lists demo.
    fn toggleAccessory(self: *Self) void {
        self.accessory_open = !self.accessory_open;
    }

    /// The Lists section's rename card's rows' states, with their names at start;
    /// those made are released again when one fails.
    ///
    /// - `allocator`: owns the names.
    /// - Returns: the states; propagates allocation failure.
    fn renameItems(allocator: std.mem.Allocator) std.mem.Allocator.Error![rename_start.len]ziggui.EditableTextState {
        var items: [rename_start.len]ziggui.EditableTextState = undefined;
        var made: usize = 0;
        errdefer for (items[0..made]) |*item| item.deinit();
        for (rename_start, &items) |start, *item| {
            item.* = try ziggui.EditableTextState.init(allocator, start[1]);
            made += 1;
        }
        return items;
    }

    /// A tap on a CheckList row: chooses it.
    ///
    /// - `self`: the lists demo.
    /// - `index`: the row.
    fn checkChosen(self: *Self, index: usize) void {
        self.check_choice.set(@intCast(index));
    }

    /// A click on a row of the Lists section's rename card, or on its name: selects it.
    ///
    /// - `self`: the lists demo.
    /// - `index`: the row.
    fn renameTapped(self: *Self, index: usize) void {
        self.rename_selection.set(@intCast(index));
    }

    /// A row of the Lists section's rename card had its name committed changed.
    ///
    /// - `self`: the lists demo.
    /// - `index`: the row.
    fn renamed(self: *Self, index: usize) void {
        self.renamed_last = index;
        self.rename_focused.set(true);
    }

    /// Return in the rename card's list: renames the selected row.
    ///
    /// - `self`: the lists demo.
    fn renameSelected(self: *Self) void {
        const index: usize = @intCast(std.math.clamp(self.rename_selection.get(), 0, @as(i64, rename_start.len - 1)));
        self.rename_items[index].beginEditing() catch |err| log.warn("cannot rename: {s}", .{@errorName(err)});
    }

    /// One sample list: a row for each of `order`'s items, the one `selection`
    /// names selected (by item, so it follows a moved row), each row dragged
    /// up and down when `reorder` is given.
    ///
    /// - `order`: the rows, as indices into `sample_items`.
    /// - `selection`: the selected item.
    /// - `id`: the list's identity: a press gives it the keys, and it draws focused only then.
    /// - `reorder`: the list's drag; null for a list that does not reorder.
    /// - Returns: the list.
    fn sampleList(order: []const usize, selection: *ziggui.State(i64), id: u64, reorder: ?*ziggui.ReorderState) ziggui.View {
        const focused = gallery.RowKeys.holds(id);
        const rows = ziggui.BuildScope.shared().allocator().alloc(ziggui.View, order.len) catch @panic("oom");
        for (rows, order, 0..) |*row, item, index| {
            const selected = selection.get() == @as(i64, @intCast(item));
            const color = ziggui.SelectableRowStyle.selectionText(selected, focused);
            const glyph = ziggui.Icon(sample_items[item][0], 14, color);
            const name = ziggui.Text(sample_items[item][1]).foregroundStyle(color);
            const tapped = ziggui.Callback.select(selection.binding(), @intCast(item));
            if (reorder) |state| {
                const label = ziggui.HStack(.{ ziggui.Icon(.gripVertical, 14, color), glyph, name }).spacing(8);
                row.* = ziggui.ReorderableRow(ziggui.SelectableRow(label, selected, focused, tapped), state, index, order.len, Self.reorderPitch());
            } else {
                row.* = ziggui.SelectableRow(ziggui.HStack(.{ glyph, name }).spacing(8), selected, focused, tapped);
            }
        }
        const list = ziggui.StackBuilder.fromSlice(.vertical, row_spacing, .leading, rows).frameMaxWidth();
        return gallery.RowKeys.attach(list, id, .{ .selection = selection.binding(), .count = order.len, .order = order });
    }

    /// One Outline row: the node's name, a folder or file glyph, selected by a
    /// tap, a folder's tap folding it too.
    ///
    /// - `self`: the lists demo.
    /// - `index`: the node, by index into `outline_nodes`.
    /// - `selected`: whether it shows the selection (`OutlineState.shownNode`).
    /// - `focused`: whether the outline has the keyboard focus (the selection's fill).
    /// - Returns: the row.
    fn outlineRow(self: *Self, index: usize, selected: bool, focused: bool) ziggui.View {
        const node = outline_nodes[index];
        const color = ziggui.SelectableRowStyle.selectionText(selected, focused);
        const expanded = self.outline.isExpanded(node.key);
        const trimmed = std.mem.trimEnd(u8, node.key, "/");
        const name = if (std.mem.findScalarLast(u8, trimmed, '/')) |slash| trimmed[slash + 1 ..] else trimmed;
        const glyph: ziggui.IconName = if (!node.has_children) .fileText else if (expanded) .folderOpen else .folder;
        const label = ziggui.HStack(.{ ziggui.Icon(glyph, 13, color), ziggui.Text(name).foregroundStyle(color) }).spacing(6);
        const tapped = ziggui.Callback.tagged(Self, self, Self.outlineTapped, index);
        // Its key is what the row is: rows move under the pointer as folders fold.
        const identity = std.hash.Wyhash.hash(0, node.key);
        return ziggui.SelectableRow(ziggui.OutlineRow(node.depth, node.has_children, expanded, color, null, label), selected, focused, tapped).id(identity);
    }

    /// The Lists section's outline's keys while it has the focus
    /// (`OutlineState.handleKey`): ↑ and ↓ move, → opens or steps in, ←
    /// closes or goes up, Home and End go to the ends.
    ///
    /// - `self`: the lists demo.
    /// - `key`: the key.
    /// - Returns: handled when the outline took it.
    fn outlineKeyPress(self: *Self, key: ziggui.Key) ziggui.KeyPressResult {
        var selection: usize = @intCast(std.math.clamp(self.outline_selection.get(), 0, @as(i64, outline_nodes.len - 1)));
        const taken = self.outline.handleKey(&outline_nodes, &selection, key) catch |err| {
            log.warn("cannot fold the outline: {s}", .{@errorName(err)});
            return .handled;
        };
        if (!taken) return .ignored;
        self.outline_selection.set(@intCast(selection));
        return .handled;
    }

    /// A tap on an Outline row: selects it, and folds or unfolds a folder.
    ///
    /// - `self`: the lists demo.
    /// - `index`: the node, by index into `outline_nodes`.
    fn outlineTapped(self: *Self, index: usize) void {
        self.outline_selection.set(@intCast(index));
        if (!outline_nodes[index].has_children) return;
        self.outline.toggle(outline_nodes[index].key) catch |err| log.warn("cannot fold the outline: {s}", .{@errorName(err)});
    }

    /// Expand All: every folder opens.
    ///
    /// - `self`: the lists demo.
    fn expandedAll(self: *Self) void {
        self.outline.expandAll();
    }

    /// Collapse All: every folder closes.
    ///
    /// - `self`: the lists demo.
    fn collapsedAll(self: *Self) void {
        self.outline.collapseAll();
    }

    /// The sectioned list card's list in one style: a Devices section, its
    /// header with a Refresh button, over a Places section.
    ///
    /// - `self`: the lists demo.
    /// - `theme`: the theme this frame draws with.
    /// - `style`: how the list draws.
    /// - Returns: the list.
    fn sectionedList(self: *Self, theme: ziggui.Theme, style: ziggui.ListStyle) ziggui.View {
        const call = ziggui.Callback.init(Self, self, Self.acted);
        const devices = ziggui.HStack(.{ ziggui.Text("Devices"), ziggui.Spacer(), ziggui.Button("Refresh", call).buttonStyle(.link) }).frameMaxWidth();
        const scroll = &self.section_scrolls[@backingInt(style)];
        const focused = ziggui.Focus.shared().holdsView(scroll);
        const selected = self.section_selection.get();
        const list = ziggui.List(.{ .selection = self.section_selection.binding(), .style = style, .scroll = scroll }, .{
            ziggui.ListSection(devices, .{
                gallery.SourceRow.view(null, "Studio Display", "USB-C · connected", selected == 1, focused).id(1),
                gallery.SourceRow.view(null, "Uno Q 1588998252", "ADB · ready", selected == 2, focused).id(2),
                ziggui.Text("Connect a device with USB-C").font(.subheadline).foregroundStyle(theme.colors.secondary_label).selectionDisabled(),
            }),
            ziggui.ListSection(ziggui.Text("Places"), .{
                gallery.SourceRow.view(.clock, "Recents", null, selected == 3, focused).id(3),
                gallery.SourceRow.view(.folder, "Documents", null, selected == 4, focused).id(4),
                gallery.SourceRow.view(.download, "Downloads", null, selected == 5, focused).id(5),
            }),
        }).frameMaxWidth().frameHeight(250);
        // A sidebar sits on its pane's ground, as a split view's sidebar does.
        if (style == .sidebar) return list.background(theme.colors.sidebar_background orelse theme.colors.window_background).cornerRadius(theme.metrics.corner_radius);
        return list;
    }

    /// The buttons on the Lists cards' panes (Disconnect, Call, Refresh, New
    /// Plan): they do nothing, as the cards show the rows and panes around them.
    ///
    /// - `self`: the lists demo.
    fn acted(self: *Self) void {
        _ = self;
    }

    /// A swap card's grid: `swap_columns` tiles a row, each `.draggable` onto the others.
    ///
    /// - `theme`: the theme this frame draws with.
    /// - `order`: the tiles, as indices into `swap_labels`, in grid order.
    /// - `state`: the grid's swap state.
    /// - Returns: the grid.
    fn swapGrid(theme: ziggui.Theme, order: []const usize, state: *ziggui.SwapState) ziggui.View {
        const allocator = ziggui.BuildScope.shared().allocator();
        const rows = allocator.alloc(ziggui.View, order.len / swap_columns) catch @panic("oom");
        for (rows, 0..) |*row, row_index| {
            const tiles = allocator.alloc(ziggui.View, swap_columns) catch @panic("oom");
            for (tiles, 0..) |*tile, column| {
                const place = row_index * swap_columns + column;
                const face = ziggui.Text(swap_labels[order[place]]).font(.headline)
                    .frame(swap_tile, swap_tile).background(theme.colors.window_background).cornerRadius(theme.metrics.corner_radius);
                const transferable = ziggui.Transferable.at(place, 0);
                tile.* = face.draggable(transferable, state, null).dropDestination(transferable, state);
            }
            row.* = ziggui.StackBuilder.fromSlice(.horizontal, swap_spacing, .center, tiles);
        }
        return ziggui.StackBuilder.fromSlice(.vertical, swap_spacing, .leading, rows).frameMaxWidth();
    }

    /// The distance from one reorder row's top to the next's: a
    /// `SelectableRow`'s height now and the rows' spacing.
    ///
    /// - Returns: the pitch, in points.
    fn reorderPitch() f32 {
        return ziggui.SelectableRowStyle.height() + row_spacing;
    }

    /// The reorder card's frozen drag: the second row held most of two rows
    /// down, over the gap above the last row, at the rows' height now.
    ///
    /// - Returns: the state.
    fn reorderFrozen() ziggui.ReorderState {
        const held = ziggui.SelectableRowStyle.scaled(50);
        const frozen = ziggui.ReorderState{ .drag = .{ .vertical = true, .pressed = 1, .dragging = 1, .travel = .{ .y = held } }, .row_height = Self.reorderPitch(), .count = sample_items.len };
        return frozen;
    }
};

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    std.testing.refAllDecls(ListsDemo);
}

test "the Reorder panel's list reorders on a drag and selects on a tap" {
    var lists_demo = try ListsDemo.init(std.testing.allocator);
    defer lists_demo.deinit();
    const window = try ziggui.TestWindow.create(std.testing.allocator);
    defer window.destroy();
    const input = ziggui.PointerInput.shared();
    defer input.endDrag();

    window.begin(ziggui.MacosTheme.light);
    var list = ListsDemo.sampleList(&lists_demo.reorder_order, &lists_demo.reorder_selection, @intFromPtr(&lists_demo.reorder_selection), &lists_demo.reorder);
    window.end();
    var frame = try window.render(list, 300, 150);
    frame.deinit();
    // A tap selects the third row's item.
    try std.testing.expect(window.tap(.{ .x = 100, .y = 2 * ListsDemo.reorderPitch() + 10 }));
    input.endDrag();
    try std.testing.expectEqual(@as(i64, 2), lists_demo.reorder_selection.get());
    // Drag the first row three rows down: it lands fourth.
    try std.testing.expect(window.tap(.{ .x = 100, .y = 10 }));
    input.drag(window.hits.items, .{ .x = 100, .y = 10 + 3 * ListsDemo.reorderPitch() });
    input.endDrag();

    window.begin(ziggui.MacosTheme.light);
    _ = lists_demo.reorderPanel(ziggui.MacosTheme.light);
    list = ListsDemo.sampleList(&lists_demo.reorder_order, &lists_demo.reorder_selection, @intFromPtr(&lists_demo.reorder_selection), &lists_demo.reorder);
    window.end();
    try std.testing.expectEqualSlices(usize, &.{ 1, 2, 3, 0, 4 }, &lists_demo.reorder_order);
    // The selection follows its item, not its place.
    try std.testing.expectEqual(@as(i64, 0), lists_demo.reorder_selection.get());
    frame = try window.render(list, 300, 150);
    frame.deinit();
}

test "the Swap panel's grid swaps two tiles on a drag" {
    var lists_demo = try ListsDemo.init(std.testing.allocator);
    defer lists_demo.deinit();
    const window = try ziggui.TestWindow.create(std.testing.allocator);
    defer window.destroy();
    const input = ziggui.PointerInput.shared();
    defer input.endDrag();

    window.begin(ziggui.MacosTheme.light);
    const grid = ListsDemo.swapGrid(ziggui.MacosTheme.light, &lists_demo.swap_order, &lists_demo.swap);
    window.end();
    // At the grid's own width, so its first tile sits at the left edge.
    var frame = try window.render(grid, 3 * swap_tile + 2 * swap_spacing, 2 * swap_tile + swap_spacing);
    frame.deinit();
    // Drag tile A onto tile E, a row down and a column across.
    const start = ziggui.Point{ .x = swap_tile / 2, .y = swap_tile / 2 };
    const end = ziggui.Point{ .x = start.x + swap_tile + swap_spacing, .y = start.y + swap_tile + swap_spacing };
    _ = window.hover(null, start);
    try std.testing.expect(window.press(start));
    input.drag(window.hits.items, end);
    _ = window.hover(start, end);
    input.endDrag();

    window.begin(ziggui.MacosTheme.light);
    _ = lists_demo.swapPanel(ziggui.MacosTheme.light);
    window.end();
    try std.testing.expectEqualSlices(usize, &.{ 4, 1, 2, 3, 0, 5 }, &lists_demo.swap_order);
}

test "the Outline panel takes the keyboard on a press: ↑↓ move, → opens, ← closes or goes up" {
    var lists_demo = try ListsDemo.init(std.testing.allocator);
    defer lists_demo.deinit();
    const window = try ziggui.TestWindow.create(std.testing.allocator);
    defer window.destroy();
    const focus = ziggui.Focus.shared();
    defer focus.clear();
    window.begin(ziggui.MacosTheme.light);
    const panel = lists_demo.outlinePanel(ziggui.MacosTheme.light);
    window.end();
    var frame = try window.render(panel, 400, 600);
    defer frame.deinit();
    // Not before a press: nothing has the keys.
    try std.testing.expect(!window.key(.{ .name = .down }));

    // A press on the outline gives it the keys; then, from every folder closed, src/ selected:
    const at = ziggui.FocusRegion.find(window.focuses.items, @intFromPtr(&lists_demo.outline), 0).?;
    const outline = window.focuses.items[at].rect;
    _ = window.press(.{ .x = outline.midX(), .y = outline.midY() });
    try std.testing.expect(focus.holdsView(&lists_demo.outline));
    lists_demo.outline.collapseAll();
    lists_demo.outline_selection.set(5);
    try std.testing.expect(!lists_demo.outline.isExpanded("src/"));
    try std.testing.expect(window.key(.{ .name = .right }));
    try std.testing.expect(lists_demo.outline.isExpanded("src/"));
    try std.testing.expect(window.key(.{ .name = .right }));
    try std.testing.expectEqual(@as(i64, 6), lists_demo.outline_selection.get());
    try std.testing.expect(window.key(.{ .name = .down }));
    try std.testing.expectEqual(@as(i64, 8), lists_demo.outline_selection.get());
    try std.testing.expect(window.key(.{ .name = .left }));
    try std.testing.expectEqual(@as(i64, 5), lists_demo.outline_selection.get());
    try std.testing.expect(window.key(.{ .name = .left }));
    try std.testing.expect(!lists_demo.outline.isExpanded("src/"));
    try std.testing.expect(window.key(.{ .name = .up }));
    try std.testing.expectEqual(@as(i64, 3), lists_demo.outline_selection.get());
    // A letter is not the outline's.
    try std.testing.expect(!window.key(.{ .char = 'j' }));
}

test "the Outline panel starts collapsed but for src/, folds on a tap, and expands and collapses all" {
    var lists_demo = try ListsDemo.init(std.testing.allocator);
    defer lists_demo.deinit();
    const window = try ziggui.TestWindow.create(std.testing.allocator);
    defer window.destroy();

    const top = try lists_demo.outline.visible(std.testing.allocator, &outline_nodes);
    defer std.testing.allocator.free(top);
    // .zig-cache/, cli/, src/ and its six, build.zig, README.md.
    try std.testing.expectEqual(11, top.len);

    lists_demo.outlineTapped(3);
    try std.testing.expect(lists_demo.outline.isExpanded("cli/"));
    try std.testing.expectEqual(@as(i64, 3), lists_demo.outline_selection.get());
    lists_demo.outlineTapped(4);
    try std.testing.expect(lists_demo.outline.isExpanded("cli/"));
    lists_demo.expandedAll();
    const all = try lists_demo.outline.visible(std.testing.allocator, &outline_nodes);
    defer std.testing.allocator.free(all);
    try std.testing.expectEqual(outline_nodes.len, all.len);
    // A file folded away keeps the selection, shown on its top folder.
    lists_demo.outlineTapped(9);
    lists_demo.collapsedAll();
    const none = try lists_demo.outline.visible(std.testing.allocator, &outline_nodes);
    defer std.testing.allocator.free(none);
    try std.testing.expectEqual(5, none.len);
    try std.testing.expectEqual(@as(i64, 9), lists_demo.outline_selection.get());
    try std.testing.expectEqual(5, lists_demo.outline.shownNode(&outline_nodes, 9));

    window.begin(ziggui.MacosTheme.light);
    const panel = lists_demo.outlinePanel(ziggui.MacosTheme.light);
    window.end();
    var frame = try window.render(panel, 400, 400);
    frame.deinit();
}

test "the Lists section's rename card selects a row on a click, renames it on a later one, and Esc cancels" {
    var lists_demo = try ListsDemo.init(std.testing.allocator);
    defer lists_demo.deinit();
    defer ziggui.Focus.shared().clear();
    defer ziggui.App.setTimestamp(0);
    const window = try ziggui.TestWindow.create(std.testing.allocator);
    defer window.destroy();

    // A click on the second row's name selects it and arms nothing.
    lists_demo.rename_items[1].press();
    try std.testing.expect(lists_demo.rename_items[1].armed_at == null);
    lists_demo.renameTapped(1);

    // Drawn selected, a later click with the pointer resting arms the edit, which starts after the delay.
    ziggui.App.setTimestamp(500);
    window.begin(ziggui.MacosTheme.light);
    _ = lists_demo.editablePanel(ziggui.MacosTheme.light);
    window.end();
    ziggui.EditableTextState.hoverChanged(&lists_demo.rename_items[1], true);
    lists_demo.rename_items[1].press();
    ziggui.App.setTimestamp(500 + ziggui.EditableTextState.edit_delay_ms);
    window.begin(ziggui.MacosTheme.light);
    _ = lists_demo.editablePanel(ziggui.MacosTheme.light);
    window.end();
    try std.testing.expect(lists_demo.rename_items[1].editing);

    // Esc, through the panel's keys, puts the name back.
    try lists_demo.rename_items[1].field.setText("Draft.txt");
    try std.testing.expect(lists_demo.editableKeyDown(ziggui.SdlKey.escape, 0));
    try std.testing.expectEqualStrings("Notes.txt", lists_demo.rename_items[1].text());

    // A committed change is what the panel reports.
    try lists_demo.rename_items[1].beginEditing();
    try lists_demo.rename_items[1].field.setText("Ideas.txt");
    lists_demo.rename_items[1].commit();
    try std.testing.expectEqual(@as(?usize, 1), lists_demo.renamed_last);
    try std.testing.expectEqualStrings("Ideas.txt", lists_demo.rename_items[1].text());
}

test "every Lists list takes the arrow keys once pressed: the sample rows, the labeled rows, and Return renames" {
    var lists_demo = try ListsDemo.init(std.testing.allocator);
    defer lists_demo.deinit();
    const window = try ziggui.TestWindow.create(std.testing.allocator);
    defer window.destroy();
    const focus = ziggui.Focus.shared();
    defer focus.clear();

    // The sample rows: a press gives the list the keys, ↓ selects the next item in its order.
    window.begin(ziggui.MacosTheme.light);
    const rows = lists_demo.rowsPanel(ziggui.MacosTheme.light);
    window.end();
    var rows_frame = try window.render(rows, 600, 500);
    rows_frame.deinit();
    const sample_at = ziggui.FocusRegion.find(window.focuses.items, @intFromPtr(&lists_demo.row_selection), 0).?;
    const sample = window.focuses.items[sample_at].rect;
    _ = window.press(.{ .x = sample.midX(), .y = sample.minY() + 4 });
    try std.testing.expect(focus.isFocusedView(@intFromPtr(&lists_demo.row_selection), 0));
    const before = lists_demo.row_selection.get();
    try std.testing.expect(window.key(.{ .name = .end }));
    try std.testing.expect(lists_demo.row_selection.get() != before);
    // The labeled rows likewise.
    const labeled_at = ziggui.FocusRegion.find(window.focuses.items, @intFromPtr(&lists_demo.labeled_selected), 0).?;
    const labeled = window.focuses.items[labeled_at].rect;
    _ = window.press(.{ .x = labeled.midX(), .y = labeled.minY() + 4 });
    try std.testing.expect(window.key(.{ .name = .down }));
    try std.testing.expectEqual(@as(usize, 1), lists_demo.labeled_selected);

    // The rename list: ↓ moves, Return renames the selected row in place.
    window.begin(ziggui.MacosTheme.light);
    const renames = lists_demo.editablePanel(ziggui.MacosTheme.light);
    window.end();
    var rename_frame = try window.render(renames, 600, 400);
    rename_frame.deinit();
    const rename_at = ziggui.FocusRegion.find(window.focuses.items, @intFromPtr(&lists_demo.rename_selection), 0).?;
    const rename = window.focuses.items[rename_at].rect;
    _ = window.press(.{ .x = rename.maxX() - 4, .y = rename.minY() + 4 });
    lists_demo.rename_selection.set(0);
    try std.testing.expect(window.key(.{ .name = .down }));
    try std.testing.expectEqual(@as(i64, 1), lists_demo.rename_selection.get());
    try std.testing.expect(window.key(.{ .name = .enter }));
    try std.testing.expect(lists_demo.rename_items[1].editing);
    try std.testing.expectEqual(@as(?*ziggui.TextFieldState, &lists_demo.rename_items[1].field), focus.focused());
}
