//! Cards for view modifiers no component's card shows on its own: text
//! weight and slant, fields and editors drawn plain on a ground of their
//! own, the frame modifiers, rows that react to the pointer, selectable rows
//! of a list built only where it shows, fills behind a view, and the names
//! accessibility reads. Each goes in the section SwiftUI's documentation
//! files it under (`Gallery.panel`).

const std = @import("std");
const log = std.log.scoped(.ziggui_gallery_modifiers_demo);
const gallery = @import("module.zig");
const ziggui = @import("ziggui");

/// The hover rows' names.
const hover_rows = [_][]const u8{ "Inbox", "Drafts", "Sent", "Archive" };

/// Each hover row's count, which gives way to its delete button under the pointer.
const hover_counts = [_][]const u8{ "12", "3", "48", "7" };

/// What the log card's lines say: few, so many lines read alike, which is
/// what `.selectionId` tells apart.
const log_lines = [_][]const u8{ "GET /health 200", "GET /health 200", "POST /orders 201", "GET /health 200", "GET /orders/17 404" };

/// The state behind the modifier cards: the plain field and editor, the
/// hover rows, the log's scroll and the frames card's toggles.
pub const ModifiersDemo = struct {
    const Self = @This();

    /// How many lines the log card's list holds.
    const log_count = 1000;
    /// The focus card's grid: its columns.
    const grid_columns: usize = 5;
    /// The focus card's grid: its rows.
    const grid_rows: usize = 3;
    /// The focus card's grid: a cell's side, in points.
    const grid_cell: f32 = 22;
    /// The focus card's names line.
    pub const focus_names = ".focusable · .focused · .focusInteractions · .focusEffectDisabled · .onKeyPress · .onMoveCommand · .onExitCommand";
    /// A log line's height at the default interface size (`SelectableRowStyle.scaled`).
    const log_row_height: f32 = 22;
    /// Added to a log line's index to make its selection identity, so it
    /// never meets another list's row numbers ("log" in its top bytes).
    const log_selection_base: u64 = 0x6c6f_6700_0000_0000;

    /// The plain field's text.
    plain_field: ziggui.TextFieldState,
    /// The plain editor's text.
    notes: ziggui.TextFieldState,
    /// The plain editor's scroll.
    notes_scroll: ziggui.ScrollState = .{},
    /// Which hover rows were deleted.
    removed: [hover_rows.len]bool = @splat(false),
    /// The hover row last right-clicked, or null.
    right_clicked: ?usize = null,
    /// The hover row selected (a tap, or ↑↓ once the list has the keys), or null.
    hover_selected: ?usize = null,
    /// The log card's selected lines (several: ⇧ extends, ⌘ toggles).
    log_selection: ziggui.ListSelection,
    /// The log card's scroll.
    log_scroll: ziggui.ScrollState = .{},
    /// The frames card's toggle kept at its ideal width.
    fixed_toggle: ziggui.State(bool),
    /// The frames card's toggle left to share the row.
    shared_toggle: ziggui.State(bool),
    /// The focus card's dot: its column in the grid.
    dot_column: i64 = 2,
    /// The focus card's dot: its row in the grid.
    dot_row: i64 = 1,
    /// The last key the focus card's grid heard, as text.
    heard: [24]u8 = @splat(0),
    /// How much of `heard` is set.
    heard_length: usize = 0,
    /// Whether the focus card's grid has the keyboard focus (`.focused`).
    grid_focused: ziggui.State(bool),

    /// Makes the demo's state.
    ///
    /// - `allocator`: what the fields and toggles keep their state with.
    /// - Returns: the demo.
    pub fn init(allocator: std.mem.Allocator) Self {
        log.debug("{s}:{d} :: {s}", .{ @src().file, @src().line, @src().fn_name });
        const self = Self{
            .plain_field = ziggui.TextFieldState.init(allocator),
            .notes = ziggui.TextFieldState.init(allocator),
            .fixed_toggle = ziggui.State(bool).init(allocator, true),
            .shared_toggle = ziggui.State(bool).init(allocator, true),
            .grid_focused = ziggui.State(bool).init(allocator, false),
            .log_selection = ziggui.ListSelection.init(allocator),
        };
        return self;
    }

    /// Frees the demo's state.
    ///
    /// - `self`: the demo.
    pub fn deinit(self: *Self) void {
        self.log_selection.deinit();
        self.grid_focused.deinit();
        self.shared_toggle.deinit();
        self.fixed_toggle.deinit();
        self.notes.deinit();
        self.plain_field.deinit();
    }

    /// The Text section's styling card: weights, italic and monospaced.
    ///
    /// - `self`: the demo.
    /// - `theme`: the theme this frame draws with.
    /// - Returns: the card.
    pub fn textStyleCard(self: *const Self, theme: ziggui.Theme) ziggui.View {
        _ = self;
        return gallery.Card.view(theme, "Weight, slant and fixed width", "ziggui.Text · .fontWeight · .italic · .monospaced", ziggui.VStack(.{
            ziggui.Text("Regular: the quick brown fox"),
            ziggui.Text("Semibold: the quick brown fox").fontWeight(.semibold),
            ziggui.Text("Bold: the quick brown fox").fontWeight(.bold),
            ziggui.Text("Italic: the quick brown fox").italic(),
            ziggui.Text("Bold italic: the quick brown fox").fontWeight(.bold).italic(),
            ziggui.Text("Monospaced: let width = 640;").monospaced(),
        }).spacing(6).alignment(.leading).frameMaxWidth().frameAlign(.leading));
    }

    /// The Text section's plain fields card: a field and an editor drawn
    /// without the theme's field, on a ground their container draws, the
    /// editor with wider margins, a placeholder, soft wrapping and colors of
    /// its own.
    ///
    /// - `self`: the demo.
    /// - `theme`: the theme this frame draws with.
    /// - Returns: the card.
    pub fn plainFieldsCard(self: *Self, theme: ziggui.Theme) ziggui.View {
        const tokens = ziggui.BuildScope.shared().tokens();
        const ground = tokens.accent_soft;
        return gallery.Card.view(
            theme,
            "Plain fields on a ground of their own",
            ".textFieldStyle(.plain) · .textEditorStyle(.plain) · .contentMargins · .placeholder · .softWrap · .textEditorColors",
            ziggui.VStack(.{
                ziggui.HStack(.{
                    ziggui.Icon(.atSign, 14, tokens.accent),
                    ziggui.TextField("Email address", &self.plain_field).textFieldStyle(.plain).frameMaxWidth(),
                }).spacing(8).padding(10).background(ground).cornerRadius(10).frameMaxWidth(),
                ziggui.TextEditor(&self.notes, &self.notes_scroll, false)
                    .textEditorStyle(.plain)
                    .contentMargins(14)
                    .placeholder("Notes: long lines wrap to the width, the caret and selection drawn in the accent.")
                    .softWrap()
                    .textEditorColors(.{ .caret = tokens.accent, .selection = tokens.accent.withAlpha(0.25) })
                    .background(ground).cornerRadius(10).frameMaxWidth().frameHeight(110),
            }).spacing(10),
        );
    }

    /// The Layout section's frames card: a least width, a greatest width
    /// that wraps past it, and a toggle kept at its ideal width beside one
    /// that shares the row.
    ///
    /// - `self`: the demo.
    /// - `theme`: the theme this frame draws with.
    /// - Returns: the card.
    pub fn framesCard(self: *Self, theme: ziggui.Theme) ziggui.View {
        const tokens = ziggui.BuildScope.shared().tokens();
        return gallery.Card.view(theme, "Least, greatest and ideal widths", ".frameMinWidth · .frameCap · .fixedSize", ziggui.VStack(.{
            ziggui.HStack(.{
                ziggui.Text("OK").padding(8).frameMinWidth(140).background(tokens.accent_soft).cornerRadius(6),
                ziggui.Text("never narrower than 140pt").font(.footnote).foregroundStyle(theme.colors.secondary_label),
            }).spacing(12),
            ziggui.HStack(.{
                ziggui.WrappedText("A caption that hugs its words up to 220pt, then wraps onto another line.").padding(8).frameCap(236).background(tokens.accent_soft).cornerRadius(6),
                ziggui.Text("at most 220pt").font(.footnote).foregroundStyle(theme.colors.secondary_label),
            }).spacing(12),
            ziggui.HStack(.{ ziggui.Toggle("Fixed size", self.fixed_toggle.binding()).fixedSize(), ziggui.Spacer() }).frameMaxWidth(),
            ziggui.HStack(.{ ziggui.Toggle("Shares the row", self.shared_toggle.binding()), ziggui.Spacer() }).frameMaxWidth(),
        }).spacing(10).alignment(.leading).frameMaxWidth().frameAlign(.leading));
    }

    /// The Lists section's hover rows card: each row filled while the
    /// pointer is over it, its delete button shown only then, and a
    /// right-click noted.
    ///
    /// - `self`: the demo.
    /// - `theme`: the theme this frame draws with.
    /// - Returns: the card.
    pub fn hoverRowsCard(self: *Self, theme: ziggui.Theme) ziggui.View {
        const allocator = ziggui.BuildScope.shared().allocator();
        const tokens = ziggui.BuildScope.shared().tokens();
        const id = @intFromPtr(&self.removed);
        const focused = gallery.RowKeys.holds(id);
        var rows: std.ArrayList(ziggui.View) = .empty;
        var shown: std.ArrayList(usize) = .empty;
        for (hover_rows, 0..) |name, index| {
            if (self.removed[index]) continue;
            const selected = self.hover_selected == index;
            const ink = ziggui.SelectableRowStyle.selectionText(selected, focused);
            var row = ziggui.HStack(.{
                ziggui.Icon(.folder, 14, if (selected and focused) ink else tokens.accent),
                ziggui.Text(name).foregroundStyle(ink),
                ziggui.Spacer(),
                ziggui.ZStack(.{
                    ziggui.Text(hover_counts[index]).font(.footnote).foregroundStyle(if (selected and focused) ink else tokens.secondary_label).concealOnHover(),
                    ziggui.IconButton(.trash2, 13, ziggui.Callback.tagged(Self, self, Self.remove, index)).help("Delete").revealOnHover(),
                }),
            }).spacing(8).padding(6).cornerRadius(6).hoverScope()
                .onTapGesture(ziggui.Callback.tagged(Self, self, Self.selectHover, index))
                .onSecondaryTap(ziggui.Callback.tagged(Self, self, Self.noteRightClick, index));
            row = if (selected) row.background(if (focused) tokens.accent else tokens.quaternary_fill) else row.hoverFill(tokens.hover);
            rows.append(allocator, row) catch @panic("oom");
            shown.append(allocator, index) catch @panic("oom");
        }
        const status = if (self.right_clicked) |index|
            allocator.print("Right-clicked: {s}", .{hover_rows[index]}) catch @panic("oom")
        else
            "Hover a row to swap its count for its delete button; right-click one. A tap selects, ↑↓ move, Delete removes.";
        const list = gallery.RowKeys.attach(ziggui.VStack(rows.items).spacing(2).frameMaxWidth(), id, .{
            .selection = .{ .context = self, .get_fn = Self.boundHover, .set_fn = Self.bindHover },
            .count = shown.items.len,
            .order = shown.items,
            .on_delete = ziggui.Callback.init(Self, self, Self.removeSelected),
        });
        return gallery.Card.view(theme, "Rows that answer the pointer", ".hoverFill · .hoverScope · .revealOnHover · .concealOnHover · .onSecondaryTap", ziggui.VStack(.{
            list,
            ziggui.HStack(.{
                ziggui.Text(status).font(.footnote).foregroundStyle(theme.colors.secondary_label),
                ziggui.Spacer(),
                ziggui.Button("Restore", ziggui.Callback.init(Self, self, Self.restore)),
            }).spacing(8),
        }).spacing(8));
    }

    /// The Lists section's log card: a thousand lines, many alike, in a list
    /// that builds only those in view, each selectable by its own identity.
    ///
    /// - `self`: the demo.
    /// - `theme`: the theme this frame draws with.
    /// - Returns: the card.
    pub fn logCard(self: *Self, theme: ziggui.Theme) ziggui.View {
        return gallery.Card.view(theme, "Selectable lines in a virtual list", "ziggui.VirtualList · .textSelection(.enabled) · .selectionId", ziggui.VStack(.{
            ziggui.VirtualList(Self, self, log_count, ziggui.SelectableRowStyle.scaled(log_row_height), &self.log_scroll, Self.logRow, .{ .selections = &self.log_selection }).frameHeight(132),
            ziggui.Text("Drag across a line's text to select it: alike lines select apart, scrolled or not. A tap beside it selects the line, ⇧ extends, ⌘ toggles, ↑↓ move.")
                .font(.footnote).foregroundStyle(theme.colors.secondary_label).frameMaxWidth().frameAlign(.leading),
        }).spacing(8));
    }

    /// The Menus & Commands section's focus card: a grid that takes the
    /// keyboard on a press or Tab, its arrows moving a dot, Esc putting it
    /// back and every other key shown; a toggle bound to its focus; a view
    /// focused without a ring; and one Tab reaches but a press does not.
    ///
    /// - `self`: the demo.
    /// - `theme`: the theme this frame draws with.
    /// - Returns: the card.
    pub fn focusCard(self: *Self, theme: ziggui.Theme) ziggui.View {
        const tokens = ziggui.BuildScope.shared().tokens();
        const allocator = ziggui.BuildScope.shared().allocator();
        const rows = allocator.alloc(ziggui.View, grid_rows) catch @panic("oom");
        for (rows, 0..) |*row, row_index| {
            const cells = allocator.alloc(ziggui.View, grid_columns) catch @panic("oom");
            for (cells, 0..) |*cell, column_index| {
                const dot = row_index == self.dot_row and column_index == self.dot_column;
                cell.* = ziggui.Empty().frame(grid_cell, grid_cell).background(if (dot) tokens.accent else tokens.quaternary_fill).cornerRadius(4);
            }
            row.* = ziggui.StackBuilder.fromSlice(.horizontal, 4, .center, cells);
        }
        const grid = ziggui.StackBuilder.fromSlice(.vertical, 4, .leading, rows)
            .padding(8)
            .cornerRadius(8)
            .id(@intFromPtr(&self.grid_focused))
            .focused(self.grid_focused.binding())
            .onKeyPress(ziggui.KeyPressCallback.init(Self, self, Self.gridKey))
            .onMoveCommand(ziggui.MoveCommandCallback.init(Self, self, Self.gridMoved))
            .onExitCommand(ziggui.Callback.init(Self, self, Self.gridReset));
        const heard = if (self.heard_length == 0) "No key yet" else allocator.print("Heard: {s}", .{self.heard[0..self.heard_length]}) catch @panic("oom");
        return gallery.Card.view(theme, "Keyboard focus: press the grid or Tab to it; the arrows move the dot, Esc puts it back, other keys show", focus_names, ziggui.HStack(.{
            grid,
            ziggui.VStack(.{
                ziggui.Toggle("Grid focused", self.grid_focused.binding()),
                ziggui.Text(heard).foregroundStyle(theme.colors.secondary_label),
                ziggui.Text("Focusable, no ring").padding(6).focusable(true).focusEffectDisabled(true),
                ziggui.Text("Tab only, no press").padding(6).focusable(true).focusInteractions(.activate),
            }).spacing(8).alignment(.leading),
            ziggui.Spacer(),
        }).spacing(20).alignment(.top));
    }

    /// The Effects section's fills card: a gradient and a flat color behind
    /// text, as a `Fill`.
    ///
    /// - `self`: the demo.
    /// - `theme`: the theme this frame draws with.
    /// - Returns: the card.
    pub fn fillCard(self: *const Self, theme: ziggui.Theme) ziggui.View {
        _ = self;
        const tokens = ziggui.BuildScope.shared().tokens();
        const gradient = ziggui.Fill{ .linearGradient = .{ .start_color = tokens.accent, .end_color = theme.colors.accent.withAlpha(0.35), .start = .{ .x = 0, .y = 0 }, .end = .{ .x = 1, .y = 1 } } };
        return gallery.Card.view(theme, "Fills behind a view", ".backgroundFill · ziggui.Fill · ziggui.GradientFill", ziggui.HStack(.{
            ziggui.Text("Gradient").font(.headline).foregroundStyle(tokens.on_accent).padding(16).backgroundFill(gradient).cornerRadius(10),
            ziggui.Text("Color").font(.headline).padding(16).backgroundFill(.{ .color = tokens.accent_soft }).cornerRadius(10),
        }).spacing(12).frameMaxWidth().frameAlign(.leading));
    }

    /// The Controls section's accessibility card: a button tests find by a
    /// stable identifier, and a decorative icon left out of the tree.
    ///
    /// - `self`: the demo.
    /// - `theme`: the theme this frame draws with.
    /// - Returns: the card.
    pub fn accessibilityCard(self: *const Self, theme: ziggui.Theme) ziggui.View {
        _ = self;
        return gallery.Card.view(theme, "Accessibility names", ".accessibilityIdentifier · .accessibilityHidden · ziggui.A11yNode", ziggui.VStack(.{
            ziggui.HStack(.{
                ziggui.Icon(.sparkles, 16, theme.colors.accent).accessibilityHidden(true),
                ziggui.Button("Share…", ziggui.Callback.action(Self.share)).accessibilityIdentifier("gallery.share"),
            }).spacing(10),
            ziggui.WrappedText("The button is \"gallery.share\" to UI tests (A11yNode.find) in every language; the sparkles are decoration, hidden from screen readers.")
                .font(.footnote).foregroundStyle(theme.colors.secondary_label),
        }).spacing(8).alignment(.leading).frameMaxWidth().frameAlign(.leading));
    }

    /// A log line: its number and its text, selectable by its index.
    ///
    /// - `self`: the demo.
    /// - `index`: the line.
    /// - Returns: the row.
    fn logRow(self: *const Self, index: usize) ziggui.View {
        const allocator = ziggui.BuildScope.shared().allocator();
        const tokens = ziggui.BuildScope.shared().tokens();
        const selected = self.log_selection.contains(index);
        const focused = ziggui.Focus.shared().holdsView(&self.log_scroll);
        const number = allocator.print("{d:>4}", .{index + 1}) catch @panic("oom");
        const row = ziggui.HStack(.{
            ziggui.Text(number).monospaced().foregroundStyle(ziggui.SelectableRowStyle.secondaryText(selected, focused)),
            ziggui.Text(log_lines[index % log_lines.len]).monospaced().textSelection(.enabled).selectionId(log_selection_base + index).foregroundStyle(ziggui.SelectableRowStyle.selectionText(selected, focused)),
            ziggui.Spacer(),
        }).spacing(10).frameHeight(ziggui.SelectableRowStyle.scaled(log_row_height));
        if (!selected) return row;
        return row.background(if (focused) tokens.accent else tokens.quaternary_fill);
    }

    /// Selects a hover row (a tap on it).
    ///
    /// - `self`: the demo.
    /// - `index`: the row.
    fn selectHover(self: *Self, index: usize) void {
        self.hover_selected = index;
    }

    /// Reads the hover rows' selected row.
    ///
    /// - `context`: the demo.
    /// - Returns: the row, or -1 for none.
    fn boundHover(context: *anyopaque) i64 {
        const self: *Self = @ptrCast(@alignCast(context));
        return if (self.hover_selected) |index| @intCast(index) else -1;
    }

    /// Selects a hover row (its keys).
    ///
    /// - `context`: the demo.
    /// - `index`: the row.
    fn bindHover(context: *anyopaque, index: i64) void {
        const self: *Self = @ptrCast(@alignCast(context));
        self.hover_selected = if (index >= 0) @intCast(index) else null;
    }

    /// Delete in the hover rows: removes the selected row, the selection moving to the next one shown.
    ///
    /// - `self`: the demo.
    fn removeSelected(self: *Self) void {
        const index = self.hover_selected orelse return;
        self.remove(index);
        self.hover_selected = for (index + 1..hover_rows.len) |next| {
            if (!self.removed[next]) break next;
        } else null;
    }

    /// Deletes a hover row.
    ///
    /// - `self`: the demo.
    /// - `index`: the row.
    fn remove(self: *Self, index: usize) void {
        self.removed[index] = true;
    }

    /// Notes the hover row right-clicked.
    ///
    /// - `self`: the demo.
    /// - `index`: the row.
    fn noteRightClick(self: *Self, index: usize) void {
        self.right_clicked = index;
    }

    /// Brings every hover row back.
    ///
    /// - `self`: the demo.
    fn restore(self: *Self) void {
        self.removed = @splat(false);
        self.right_clicked = null;
    }

    /// What the Share button does: nothing but log, being a demo.
    fn share() void {
        log.info("share", .{});
    }

    /// The focus card's grid's key handler: a character is shown and taken;
    /// a named key is shown and left to the arrows' and Esc's handlers.
    ///
    /// - `self`: the demo.
    /// - `key`: the key.
    /// - Returns: handled for a character.
    fn gridKey(self: *Self, key: ziggui.Key) ziggui.KeyPressResult {
        if (key.char) |char| {
            self.heard_length = std.unicode.utf8Encode(char, &self.heard) catch |err| {
                log.warn("key not shown: {s}", .{@errorName(err)});
                return .handled;
            };
            return .handled;
        }
        const name = @tagName(key.name orelse return .ignored);
        const length = @min(name.len, self.heard.len);
        @memcpy(self.heard[0..length], name[0..length]);
        self.heard_length = length;
        return .ignored;
    }

    /// The focus card's grid's arrows: the dot moves a cell, stopping at the edges.
    ///
    /// - `self`: the demo.
    /// - `direction`: the arrow.
    fn gridMoved(self: *Self, direction: ziggui.MoveCommandDirection) void {
        switch (direction) {
            .up => self.dot_row = @max(self.dot_row - 1, 0),
            .down => self.dot_row = @min(self.dot_row + 1, grid_rows - 1),
            .left => self.dot_column = @max(self.dot_column - 1, 0),
            .right => self.dot_column = @min(self.dot_column + 1, grid_columns - 1),
        }
    }

    /// The focus card's grid's Esc: the dot goes back to the middle.
    ///
    /// - `self`: the demo.
    fn gridReset(self: *Self) void {
        self.dot_column = 2;
        self.dot_row = 1;
    }
};

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
}

test "the hover rows delete and come back, and a right-click is noted" {
    var demo = ModifiersDemo.init(std.testing.allocator);
    defer demo.deinit();
    demo.remove(1);
    demo.noteRightClick(2);
    try std.testing.expect(demo.removed[1]);
    try std.testing.expectEqual(@as(?usize, 2), demo.right_clicked);
    demo.restore();
    try std.testing.expect(!demo.removed[1]);
    try std.testing.expectEqual(@as(?usize, null), demo.right_clicked);
}

test "the focus card's grid takes the keyboard on a press: the arrows move the dot, Esc puts it back, keys show" {
    var demo = ModifiersDemo.init(std.testing.allocator);
    defer demo.deinit();
    const window = try ziggui.TestWindow.create(std.testing.allocator);
    defer window.destroy();
    const focus = ziggui.Focus.shared();
    defer focus.clear();
    window.begin(ziggui.MacosTheme.light);
    const card = demo.focusCard(ziggui.MacosTheme.light);
    window.end();
    var frame = try window.render(card, 600, 300);
    defer frame.deinit();
    const at = ziggui.FocusRegion.find(window.focuses.items, @intFromPtr(&demo.grid_focused), 0).?;
    const grid = window.focuses.items[at].rect;
    _ = window.press(.{ .x = grid.midX(), .y = grid.midY() });
    try std.testing.expect(focus.holdsView(&demo.grid_focused));
    try std.testing.expect(window.key(.{ .name = .right }));
    try std.testing.expect(window.key(.{ .name = .up }));
    try std.testing.expectEqual(@as(i64, 3), demo.dot_column);
    try std.testing.expectEqual(@as(i64, 0), demo.dot_row);
    try std.testing.expect(window.key(.{ .char = 'q' }));
    try std.testing.expectEqualStrings("q", demo.heard[0..demo.heard_length]);
    try std.testing.expect(window.key(.{ .name = .escape }));
    try std.testing.expectEqual(@as(i64, 2), demo.dot_column);
    try std.testing.expectEqualStrings("escape", demo.heard[0..demo.heard_length]);
}
