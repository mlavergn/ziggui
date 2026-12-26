//! A unified diff over a `VirtualListBoth` (its lines run on, or wrap when
//! the caller wraps them): plain, selectable, with hunk actions, and findable.
//! Pure composition over ziggui's lists and stacks; the types it takes
//! (`IndexCallback`, `RowRange`, `DiffLine`) have files of their own.

// View constructors are PascalCase functions, as in SwiftUI.
// zlint-disable case-convention

const std = @import("std");
const log = std.log.scoped(.ziggui_diff_view);
const mod = @import("module.zig");
const renderer = @import("renderer");
const views = @import("views");

/// A hunk or file header's row, where the hunk the rows below belong to changes.
const DiffMark = struct {
    const Self = @This();

    /// The header's row.
    row: usize,

    /// The hunk it starts; null for a file header, whose rows belong to none.
    hunk: ?usize,

    /// Whether `mark` lies at or before `row`, for a binary search.
    ///
    /// - `row`: the row looked up.
    /// - `mark`: a mark.
    /// - Returns: true when the mark's row is at most `row`.
    fn startsBy(row: usize, mark: Self) bool {
        return mark.row <= row;
    }
};

/// What a `DiffView` learns from its whole diff (the gutter's digits, the
/// widest row, where hunks start), kept between frames for the diff shown
/// last: a frame then costs what its rows in view do, not the whole diff.
/// One per thread, as `BuildScope` is.
const DiffIndex = struct {
    const Self = @This();

    /// The diff indexed: a hash of all its lines (see `keyFor`).
    key: u64 = 0,

    /// Whether `key` names an indexed diff.
    indexed: bool = false,

    /// The widest line number's digits, for the gutter.
    digits: usize = 1,

    /// The row with the longest text (tabs expanded).
    widest: usize = 0,

    /// Every hunk and file header, in row order.
    marks: std.ArrayList(DiffMark) = .empty,

    /// The current thread's index.
    threadlocal var shared_index: Self = .{};

    /// The current thread's index.
    ///
    /// - Returns: the shared index.
    fn shared() *Self {
        return &shared_index;
    }

    /// Indexes `lines` in one pass with no allocation per line, unless it is
    /// the diff indexed last.
    ///
    /// - `self`: the index.
    /// - `lines`: the diff.
    fn update(self: *Self, lines: []const mod.DiffLine) void {
        const key = Self.keyFor(lines);
        if (self.indexed and self.key == key) return;
        self.marks.clearRetainingCapacity();
        var next: usize = 0;
        var widest: u32 = 0;
        var longest: usize = 0;
        self.widest = 0;
        for (lines, 0..) |line, at| {
            if (!line.continued) switch (line.kind) {
                .hunkHeader => {
                    self.marks.append(std.heap.page_allocator, .{ .row = at, .hunk = next }) catch @panic("oom");
                    next += 1;
                },
                .fileHeader => self.marks.append(std.heap.page_allocator, .{ .row = at, .hunk = null }) catch @panic("oom"),
                else => {},
            };
            widest = @max(widest, @max(line.old orelse 0, line.new orelse 0));
            const cells = mod.DiffLayout.columns(line.text);
            if (cells > longest) {
                longest = cells;
                self.widest = at;
            }
        }
        self.digits = std.fmt.count("{d}", .{widest});
        self.key = key;
        self.indexed = true;
    }

    /// The hunk of each row in `range`, in the build arena.
    ///
    /// - `self`: the index, updated for the diff.
    /// - `range`: the rows in view.
    /// - Returns: one hunk (or null) per row.
    fn hunks(self: *const Self, range: views.RowRange) []const ?usize {
        const hunk_of = views.BuildScope.shared().allocator().alloc(?usize, range.end - range.start) catch @panic("oom");
        const marks = self.marks.items;
        // The marks at or before the first row; the last of them holds.
        var after = std.sort.partitionPoint(DiffMark, marks, range.start, DiffMark.startsBy);
        var current: ?usize = if (after > 0) marks[after - 1].hunk else null;
        for (hunk_of, range.start..) |*hunk, row| {
            while (after < marks.len and marks[after].row <= row) : (after += 1) current = marks[after].hunk;
            hunk.* = current;
        }
        return hunk_of;
    }

    /// What tells one diff from another: every line's kind, numbers, text
    /// and whether it is continued. Hashing is several times cheaper than
    /// the pass it saves, and a diff rebuilt at the same address (an arena
    /// reused) is still told apart.
    ///
    /// - `lines`: the diff.
    /// - Returns: the key.
    fn keyFor(lines: []const mod.DiffLine) u64 {
        var hasher = std.hash.Wyhash.init(0xd1ff);
        hasher.update(std.mem.asBytes(&lines.len));
        for (lines) |line| {
            const fields = [_]usize{ @backingInt(line.kind), if (line.old) |old| @as(usize, old) + 1 else 0, if (line.new) |new| @as(usize, new) + 1 else 0, @intFromPtr(line.text.ptr), line.text.len, @intFromBool(line.continued) };
            hasher.update(std.mem.asBytes(&fields));
            hasher.update(line.text);
        }
        return hasher.final();
    }
};

/// What a `DiffView`'s rows are built from, in the build arena.
const DiffModel = struct {
    const Self = @This();

    /// The drag area under a hunk action's link: it takes the press, so the
    /// row's line selection does not start, and does nothing as it moves.
    const link_drag: views.DragCallback = .{ .function = Self.ignoreDrag };

    /// The diff.
    lines: []const mod.DiffLine,

    /// The marked hunk.
    selected: ?usize,

    /// The tap handler.
    on_hunk: ?views.IndexCallback,

    /// The selected lines, for a `SelectableDiffView`; null for a plain `DiffView`.
    selection: ?*mod.DiffSelection = null,

    /// The links on every hunk header, for a `SelectableDiffViewWithActions`.
    actions: []const mod.HunkAction = &.{},

    /// The find whose matches the rows mark while its bar shows, for a `FindableDiffView`.
    find: ?*mod.DiffFindState = null,

    /// The runs of rows outlined, in row order, for a `SelectableDiffViewWithBlocks`.
    blocks: []const mod.DiffBlock = &.{},

    /// How far from the row's leading edge a block's chip ends, so it stays
    /// at the pane's right edge however far the diff scrolled sideways (on a
    /// hunk header with links, before them: `chipEnd`); null while the
    /// pane's width is unknown, the chip then ending at the row's.
    chip_pin: ?f32 = null,

    /// How wide a hunk header's text is drawn before its links, so they end
    /// at the pane's right edge however far it scrolled sideways; null while
    /// the pane's width is unknown (the first frame), the links then
    /// following the text.
    pin: ?f32 = null,

    /// The colors, read once per frame (the build scope's, borrowed).
    tokens: *const views.BuildTokens,
    /// The rows' measures in the app's monospaced face and size (`DiffMetrics.current`), taken once per frame.
    metrics: mod.DiffMetrics = mod.DiffMetrics.default,

    /// The first row in view; `hunk_of` starts there.
    first: usize = 0,

    /// The hunk of each row in view (only those: a long diff costs what a
    /// screenful does), built once per frame.
    hunk_of: []const ?usize = &.{},

    /// The widest line number's digits, for the gutter.
    digits: usize = 1,

    /// The row with the longest text (tabs expanded), which sets how far the
    /// diff scrolls sideways.
    widest: usize = 0,

    /// Finds the hunk of each row in `range`, the gutter's width and the
    /// widest row: the whole diff is read once (`DiffIndex`), each frame
    /// only its rows in view.
    ///
    /// - `self`: the model.
    /// - `range`: the rows in view.
    fn indexHunks(self: *Self, range: views.RowRange) void {
        DiffIndex.shared().update(self.lines);
        self.indexRows(range);
    }

    /// `indexHunks` over a `DiffIndex` already updated for `lines`.
    ///
    /// - `self`: the model.
    /// - `range`: the rows in view.
    fn indexRows(self: *Self, range: views.RowRange) void {
        const index = DiffIndex.shared();
        self.first = range.start;
        self.hunk_of = index.hunks(range);
        self.digits = index.digits;
        self.widest = index.widest;
    }

    /// Builds diff row `index`.
    ///
    /// - `self`: the model.
    /// - `index`: the row.
    /// - Returns: the row.
    fn row(self: *const Self, index: usize) views.View {
        const line = self.lines[index];
        const tokens = self.tokens;
        // Only the rows in view have a hunk recorded; the widest row, built
        // to size the list, may lie outside them.
        const hunk = if (index >= self.first and index - self.first < self.hunk_of.len) self.hunk_of[index - self.first] else null;
        const selected = hunk != null and self.selected != null and hunk.? == self.selected.?;
        const bar = views.Rectangle(if (selected) tokens.accent else renderer.Color.transparent).frameWidth(mod.DiffLayout.bar_width);
        const gutter_width = mod.DiffLayout.gutterWidth(self.digits);
        const body: views.View = switch (line.kind) {
            .hunkHeader, .fileHeader, .note => blk: {
                const text = self.lineText(index, line, if (line.kind == .fileHeader) .semibold else null).monospaced().font(views.Font.custom(self.metrics.family, self.metrics.font_size))
                    .foregroundStyle(if (line.kind == .fileHeader) tokens.label else tokens.secondary_label)
                    .fontWeight(if (line.kind == .fileHeader) .semibold else .regular);
                if (line.kind != .hunkHeader or line.continued or self.actions.len == 0) break :blk text;
                break :blk self.withActions(text, hunk orelse break :blk text);
            },
            else => views.HStack(.{
                Self.numberCell(line.old, gutter_width, self.metrics, tokens.secondary_label),
                Self.numberCell(line.new, gutter_width, self.metrics, tokens.secondary_label),
                // A continued row has no marker: it is the line above, wrapped.
                views.Text(if (line.continued) " " else switch (line.kind) {
                    .added => "+",
                    .removed => "-",
                    else => " ",
                }).monospaced().font(views.Font.custom(self.metrics.family, self.metrics.font_size)).foregroundStyle(Self.lineColor(line.kind, tokens)).frameWidth(mod.DiffLayout.marker_width),
                self.lineText(index, line, null).monospaced().font(views.Font.custom(self.metrics.family, self.metrics.font_size)).foregroundStyle(Self.lineColor(line.kind, tokens)),
            }).spacing(mod.DiffLayout.cell_spacing),
        };
        var row_view = views.HStack(.{ bar, body.frameMaxWidth().frameAlign(.leading) }).spacing(mod.DiffLayout.bar_spacing).frameMaxWidth();
        row_view = switch (line.kind) {
            .added => row_view.background(tokens.added.withAlpha(0.12)),
            .removed => row_view.background(tokens.removed.withAlpha(0.12)),
            .hunkHeader => row_view.background(tokens.row_stripe),
            .fileHeader => row_view.background(tokens.quaternary_fill),
            else => row_view,
        };
        if (self.on_hunk) |callback| if (hunk) |hunk_index| {
            row_view = row_view.onTapGesture(callback.bind(hunk_index));
        };
        // The selection's ground stands in for the kind's, as a selected row's does in a list.
        if (self.selection) |selection| if (selection.contains(index)) {
            row_view = row_view.replacingBackground(tokens.selection.withAlpha(0.28));
        };
        if (mod.DiffBlock.at(self.blocks, index)) |block_index| row_view = self.outlined(row_view, self.blocks[block_index], index);
        const selection = self.selection orelse return row_view;
        // Beneath the row's own tap, so a press both picks the hunk and starts the selection.
        return views.HStack(.{row_view}).spacing(0).frameMaxWidth().onDrag(selection.dragCallback(index));
    }

    /// A row of a block with its part of the block's outline over it: both
    /// sides, the top on its first row and the chip, the bottom on its last.
    /// The outline takes no taps; the row beneath keeps them.
    ///
    /// - `self`: the model.
    /// - `row_view`: the row.
    /// - `block`: its block.
    /// - `index`: the row's index.
    /// - Returns: the outlined row.
    fn outlined(self: *const Self, row_view: views.View, block: mod.DiffBlock, index: usize) views.View {
        const color = if (block.checked) block.color.withAlpha(mod.DiffBlock.checked_alpha) else block.color;
        const width = if (block.emphasized) mod.DiffBlock.emphasized_width else mod.DiffBlock.outline_width;
        const outline = if (block.outlines()) color else renderer.Color.transparent;
        const across = views.VStack(.{
            views.Rectangle(if (index == block.first_row) outline else renderer.Color.transparent).frameHeight(width),
            views.Spacer(),
            views.Rectangle(if (index == block.last_row) outline else renderer.Color.transparent).frameHeight(width),
        }).spacing(0).frameMaxWidth().frameMaxHeight();
        const down = views.HStack(.{
            views.Rectangle(outline).frameWidth(width),
            views.Spacer(),
            views.Rectangle(outline).frameWidth(width),
        }).spacing(0).frameMaxWidth().frameMaxHeight();
        if (index != block.first_row or block.label.len == 0) return views.ZStack(.{ row_view, across, down }).frameMaxWidth();
        const text = if (block.checked) views.BuildScope.shared().allocator().print("✓ {s}", .{block.label}) catch @panic("oom") else block.label;
        // The theme's caption size scaled as the rows are, by the monospaced size, not the interface's.
        const text_size = views.BuildScope.shared().theme().typography.caption2.size * self.metrics.font_size / mod.DiffLayout.font_size;
        // From just below the top edge to just above the row's end, so it never spills onto the next row.
        const chip_height = @max(0, self.metrics.row_height - width - 2 * mod.DiffBlock.chip_inset);
        const chip = views.Text(text).font(views.Font.system(text_size)).fontWeight(.semibold).foregroundStyle(color)
            .paddingInsets(.{ .leading = mod.DiffBlock.chip_padding, .trailing = mod.DiffBlock.chip_padding })
            .frameHeight(chip_height)
            .background(color.withAlpha(mod.DiffBlock.chip_fill_alpha))
            .cornerRadius(mod.DiffBlock.chip_corner_radius);
        // A modifier is a slot, so the space clear of the edges is a wrapper's.
        const inset = width + mod.DiffBlock.chip_inset;
        const placed = views.HStack(.{ views.Spacer(), views.HStack(.{chip}).spacing(0).paddingInsets(.{ .top = inset, .trailing = inset }) }).spacing(0);
        const pinned = if (self.chipEnd(index)) |pin|
            views.HStack(.{ placed.frameWidth(pin), views.Spacer() }).spacing(0).frameMaxWidth().frameMaxHeight()
        else
            placed.frameMaxWidth().frameMaxHeight();
        return views.ZStack(.{ row_view, across, down, pinned.frameAlign(.top) }).frameMaxWidth();
    }

    /// Where row `index`'s chip ends, from the row's leading edge: at the
    /// pane's right edge (`chip_pin`), or, on a hunk header carrying links,
    /// a link's spacing before them, so it never covers them.
    ///
    /// - `self`: the model.
    /// - `index`: the row.
    /// - Returns: the chip's end; null while the pane's width is unknown.
    fn chipEnd(self: *const Self, index: usize) ?f32 {
        const pin = self.chip_pin orelse return null;
        const line = self.lines[index];
        if (line.kind != .hunkHeader or line.continued or self.actions.len == 0) return pin;
        // The links start `groupWidth` before the pane's edge, which lies `trailing` past `chip_pin`.
        return @max(0, pin + mod.HunkAction.trailing - mod.HunkAction.groupWidth(self.actions) - mod.HunkAction.spacing);
    }

    /// A row's text, tabs expanded: a plain `Text`, or, while a find's bar
    /// shows and the row holds matches, spans marking each match on the
    /// accent's soft ground and the current one on the accent in its
    /// on-accent color, in the monospaced face (the caller sets the size and
    /// color, as for the plain text).
    ///
    /// - `self`: the model.
    /// - `index`: the row.
    /// - `line`: its line.
    /// - `weight`: the marked spans' weight, or null for the row's.
    /// - Returns: the text.
    fn lineText(self: *const Self, index: usize, line: mod.DiffLine, weight: ?renderer.FontWeight) views.View {
        const expanded = Self.expandTabs(line.text);
        const find = self.find orelse return views.Text(expanded);
        if (!find.shown()) return views.Text(expanded);
        const found = find.matchesOn(index);
        if (found.len == 0) return views.Text(expanded);
        const first = find.firstOn(index);
        const tokens = self.tokens;
        const arena = views.BuildScope.shared().allocator();
        // Byte offsets in the row's text, moved past each tab expanded before them.
        const ranges = arena.alloc(views.TextRange, found.len) catch @panic("oom");
        for (found, ranges) |match, *range| range.* = .{ .start = Self.expandedOffset(line.text, match.start), .end = Self.expandedOffset(line.text, match.end) };
        const current: ?usize = if (find.current) |at| (if (at >= first and at - first < found.len) at - first else null) else null;
        const spans = views.HighlightSpans.build(arena, expanded, ranges, current, .{
            .plain = .{ .text = "", .mono = true, .weight = weight },
            .marked = .{ .text = "", .mono = true, .weight = weight, .background = tokens.accent_soft },
            .current = .{ .text = "", .mono = true, .weight = weight, .background = tokens.accent, .color = tokens.on_accent },
        }) catch @panic("oom");
        // Built in the build arena already, so not copied again as `RichText` would.
        return .{ .kind = .{ .richText = .{ .spans = spans, .line_multiple = 1, .preformatted = true } } };
    }

    /// Where a byte of a row's text lands once its tabs are expanded (`DiffLayout.tab`).
    ///
    /// - `text`: the row's text.
    /// - `byte`: the byte, at most its length.
    /// - Returns: the byte's offset in the expanded text.
    fn expandedOffset(text: []const u8, byte: usize) usize {
        const upto = @min(byte, text.len);
        return upto + std.mem.count(u8, text[0..upto], "\t") * (mod.DiffLayout.tab.len - 1);
    }

    /// A hunk header's text, cut where its links begin, then the links. A
    /// copy of the whole text at zero height keeps the row as wide as its
    /// text, so the diff still scrolls sideways as far as it did.
    ///
    /// - `self`: the model.
    /// - `text`: the header's text.
    /// - `hunk`: the hunk the header starts.
    /// - Returns: the header's body.
    fn withActions(self: *const Self, text: views.View, hunk: usize) views.View {
        const links = views.BuildScope.shared().allocator().alloc(views.View, self.actions.len) catch @panic("oom");
        for (self.actions, links) |action, *link| link.* = Self.actionLink(action, hunk, self.tokens, self.metrics);
        const group = views.StackBuilder.fromSlice(.horizontal, mod.HunkAction.spacing, .center, links);
        const pin = self.pin orelse return views.HStack(.{ text, group }).spacing(mod.DiffLayout.cell_spacing);
        return views.StackBuilder.make(.vertical, 0, .leading, .{
            // A cell of space between the cut text and the first link.
            views.HStack(.{ text.frameWidth(@max(0, pin - self.metrics.cell_width)).frameAlign(.leading).clipped(), group }).spacing(@min(pin, self.metrics.cell_width)),
            text.frameHeight(0).clipped(),
        });
    }

    /// One hunk action's link: its label in the accent color (the secondary
    /// label color, and no tap, when disabled), over a drag area of its own,
    /// so a press on it starts no line selection in the row beneath.
    ///
    /// - `action`: the action.
    /// - `hunk`: the hunk it is called with.
    /// - `tokens`: the frame's colors.
    /// - `metrics`: the rows' measures.
    /// - Returns: the link.
    fn actionLink(action: mod.HunkAction, hunk: usize, tokens: *const views.BuildTokens, metrics: mod.DiffMetrics) views.View {
        const label = views.Text(action.label).monospaced().font(views.Font.custom(metrics.family, metrics.font_size))
            .foregroundStyle(if (action.disabled) tokens.disabled_label orelse tokens.secondary_label else tokens.accent)
            .paddingInsets(.{ .leading = mod.HunkAction.padding, .trailing = mod.HunkAction.padding })
            .frameHeight(metrics.row_height);
        if (action.disabled) return label;
        return views.HStack(.{label.onTapGesture(action.callback.bind(hunk))}).spacing(0).onDrag(Self.link_drag);
    }

    /// A gutter cell: a line number, right-aligned, or blank.
    ///
    /// - `line_number`: the line number, if the line has one on this side.
    /// - `width`: the gutter's width.
    /// - `metrics`: the rows' measures: the number's family and size.
    /// - `color`: the number's color.
    /// - Returns: the cell.
    fn numberCell(line_number: ?u32, width: f32, metrics: mod.DiffMetrics, color: renderer.Color) views.View {
        const text = if (line_number) |number| views.BuildScope.shared().allocator().print("{d}", .{number}) catch @panic("oom") else "";
        return views.Text(text).monospaced().font(views.Font.custom(metrics.family, metrics.number_size)).foregroundStyle(color).frameWidth(width).frameAlign(.trailing);
    }

    /// The text color of a diff line.
    ///
    /// - `kind`: what the line is.
    /// - `tokens`: the frame's colors.
    /// - Returns: the color.
    fn lineColor(kind: mod.DiffLineKind, tokens: *const views.BuildTokens) renderer.Color {
        return switch (kind) {
            .added => tokens.added,
            .removed => tokens.removed,
            else => tokens.label,
        };
    }

    /// Text with each tab as spaces (`DiffLayout.expandTabs`), in the build arena.
    ///
    /// - `text`: the text.
    /// - Returns: the expanded text, or `text` itself when it has no tab.
    fn expandTabs(text: []const u8) []const u8 {
        return mod.DiffLayout.expandTabs(views.BuildScope.shared().allocator(), text) catch @panic("oom");
    }

    /// A drag handler that does nothing: a hunk action's link takes the
    /// press, so the row's line selection does not start.
    fn ignoreDrag(_: ?*anyopaque, _: f32, _: f32) void {}
};

/// A unified diff, a row per line under a gutter of old and new line numbers.
///
/// Hunk `selected` (counted across `lines`) is marked by an accent bar. Builds
/// only the rows in view (`VirtualListBoth`), so a long diff is cheap. A line
/// wider than the pane runs on and the diff scrolls sideways to it, the gutter
/// with it; set `scroll.offset_x` to 0 to show a new diff from its left edge.
/// To wrap instead, pass `DiffLine.wrap(arena, lines, DiffLine.wrapColumns(digits,
/// scroll.viewport_width))`, `digits` being `DiffLayout.digitsOf(lines)`: its
/// continued rows draw with no line numbers or marker, and keep their line's
/// hunk. Both read the whole diff, so keep the wrapped rows until the diff or
/// the column count changes, never wrap per frame; when they change, carry
/// `scroll.offset` over with `DiffLine.anchorAt` (old rows) and
/// `DiffLine.offsetAt` (new rows), or the rows above it move it to other text.
///
/// The pass over the whole diff (the gutter's width, the widest line, where
/// hunks start) is kept between frames for the diff shown last, known by a
/// hash of all its lines, so a changed diff is read afresh however it changed.
///
/// - `lines`: the diff.
/// - `selected`: the hunk to mark, if any.
/// - `scroll`: the diff's scroll position, both ways.
/// - `on_hunk`: when set, called with the hunk a tapped row belongs to.
/// - Returns: the diff.
pub fn DiffView(lines: []const mod.DiffLine, selected: ?usize, scroll: *views.ScrollState, on_hunk: ?views.IndexCallback) views.View {
    return DiffList.rows(lines, selected, scroll, on_hunk, null, &.{});
}

/// A `DiffView` whose lines can be selected and copied: a press selects a
/// line (and still picks its hunk), a drag or a shift-press extends the run
/// row by row, and ⌘C (Ctrl+C) copies the lines' text, without the gutter or
/// the `+`/`-` marks (`DiffSelection`). Selected rows are tinted in the
/// theme's selection color. It takes the keyboard focus on a press or Tab:
/// ↑ and ↓ then select the line above or below, ⇧↑ and ⇧↓ extend the run,
/// Esc ends it (`DiffSelection.handleKey`). A selection ends with a press
/// elsewhere, as a text selection does, and when the view draws other rows.
///
/// - `lines`: the diff.
/// - `selected`: the hunk to mark, if any.
/// - `scroll`: the diff's scroll position, both ways.
/// - `on_hunk`: when set, called with the hunk a tapped row belongs to.
/// - `selection`: the selected lines, kept by the app beside `scroll`.
/// - Returns: the diff.
pub fn SelectableDiffView(lines: []const mod.DiffLine, selected: ?usize, scroll: *views.ScrollState, on_hunk: ?views.IndexCallback, selection: *mod.DiffSelection) views.View {
    selection.track(lines);
    return DiffList.rows(lines, selected, scroll, on_hunk, selection, &.{});
}

/// A `SelectableDiffView` with links on every hunk header (a hunk's Stage and
/// Discard, say): borderless labels in the accent color, pinned to the pane's
/// right edge, so they stay put as the diff scrolls sideways and cover the
/// end of a header too long for the pane (the row is still as wide as its
/// text). A tap calls the action with the header's hunk and starts no line
/// selection; a disabled action is drawn in the secondary label color and a
/// tap on it is the row's. Rows stay one row tall
/// (`DiffMetrics.current().row_height`); a wrapped header's continued rows
/// have none. No actions draws as `SelectableDiffView`.
///
/// - `lines`: the diff.
/// - `selected`: the hunk to mark, if any.
/// - `scroll`: the diff's scroll position, both ways.
/// - `on_hunk`: when set, called with the hunk a tapped row belongs to.
/// - `selection`: the selected lines, kept by the app beside `scroll`.
/// - `actions`: the links, in order, on every hunk header.
/// - Returns: the diff.
pub fn SelectableDiffViewWithActions(lines: []const mod.DiffLine, selected: ?usize, scroll: *views.ScrollState, on_hunk: ?views.IndexCallback, selection: *mod.DiffSelection, actions: []const mod.HunkAction) views.View {
    selection.track(lines);
    return DiffList.rows(lines, selected, scroll, on_hunk, selection, actions);
}

/// A `SelectableDiffViewWithActions` with runs of rows outlined (`DiffBlock`):
/// each block's rows framed in its color, its label in a chip on its first
/// row at the pane's right edge (before a hunk header's links), sized with
/// the rows by the monospaced size and kept inside its row; once `checked`, the chip alone, faded; the
/// frame wider while `emphasized` (a code review's blocks, the one being
/// read). The outline takes no taps, so a row still picks its hunk and starts
/// a selection. Wrap the blocks with the lines (`DiffBlock.wrap`). No blocks
/// draws as `SelectableDiffViewWithActions`.
///
/// - `lines`: the diff.
/// - `selected`: the hunk to mark, if any.
/// - `scroll`: the diff's scroll position, both ways.
/// - `on_hunk`: when set, called with the hunk a tapped row belongs to.
/// - `selection`: the selected lines, kept by the app beside `scroll`.
/// - `actions`: the links, in order, on every hunk header; empty for none.
/// - `blocks`: the runs of rows outlined, in row order, none overlapping.
/// - Returns: the diff.
pub fn SelectableDiffViewWithBlocks(lines: []const mod.DiffLine, selected: ?usize, scroll: *views.ScrollState, on_hunk: ?views.IndexCallback, selection: *mod.DiffSelection, actions: []const mod.HunkAction, blocks: []const mod.DiffBlock) views.View {
    selection.track(lines);
    return DiffList.findable(lines, selected, scroll, on_hunk, selection, actions, null, blocks);
}

/// A diff find attached to a `FindableDiffView`: its state and whether its bar shows.
const DiffFinding = struct {
    const Self = @This();

    /// The find.
    state: *mod.DiffFindState,
    /// Whether its bar shows.
    is_presented: renderer.Binding(bool),
};

/// A `SelectableDiffViewWithActions` with a find (`DiffFindState`, app-owned
/// beside `scroll`): while `is_presented` is true a `FindBar` (match case and
/// whole words, no replace row) shows above the diff and the rows mark every
/// match on the accent's soft ground, the current one on the accent; Next
/// and Previous scroll it into view, sideways too. The app hands the find its
/// keys (`DiffFindState.handleKey`) while the pane or the query has them.
/// Closed, it draws as `SelectableDiffViewWithActions` does.
///
/// - `lines`: the diff.
/// - `selected`: the hunk to mark, if any.
/// - `scroll`: the diff's scroll position, both ways.
/// - `on_hunk`: when set, called with the hunk a tapped row belongs to.
/// - `selection`: the selected lines, kept by the app beside `scroll`.
/// - `actions`: the links, in order, on every hunk header; empty for none.
/// - `find`: the find, kept by the app beside `scroll`.
/// - `is_presented`: whether its bar shows; the find sets it as it opens and closes.
/// - Returns: the diff, with the bar above it while it shows.
pub fn FindableDiffView(lines: []const mod.DiffLine, selected: ?usize, scroll: *views.ScrollState, on_hunk: ?views.IndexCallback, selection: *mod.DiffSelection, actions: []const mod.HunkAction, find: *mod.DiffFindState, is_presented: renderer.Binding(bool)) views.View {
    selection.track(lines);
    const diff = DiffList.findable(lines, selected, scroll, on_hunk, selection, actions, .{ .state = find, .is_presented = is_presented }, &.{});
    if (!is_presented.get()) return diff;
    const bar = views.FindBar("Text", &find.query, find.count(), find.actions());
    return views.StackBuilder.make(.vertical, 0, .leading, .{ bar, diff });
}

/// A selecting diff's keys while it has the keyboard focus, in the build
/// arena: `DiffSelection.handleKey` over the diff's scroll position.
const DiffSelectionKeys = struct {
    const Self = @This();

    /// The selected lines.
    selection: *mod.DiffSelection,
    /// The diff's scroll position.
    scroll: *views.ScrollState,

    /// Moves or extends the selection.
    ///
    /// - `self`: the keys.
    /// - `key`: the key.
    /// - Returns: handled when the selection took it.
    fn press(self: *Self, key: views.Key) views.KeyPressResult {
        return if (self.selection.handleKey(key, self.scroll)) .handled else .ignored;
    }
};

/// The diff's rows, as every diff view builds them.
const DiffList = struct {
    const Self = @This();

    /// The diff's rows over a `VirtualListBoth`, selectable when `selection` is set.
    ///
    /// - `lines`: the diff.
    /// - `selected`: the hunk to mark, if any.
    /// - `scroll`: the diff's scroll position, both ways.
    /// - `on_hunk`: the hunk tap handler, if any.
    /// - `selection`: the selected lines, or null for none.
    /// - `actions`: the links on every hunk header; empty for none.
    /// - Returns: the diff.
    fn rows(lines: []const mod.DiffLine, selected: ?usize, scroll: *views.ScrollState, on_hunk: ?views.IndexCallback, selection: ?*mod.DiffSelection, actions: []const mod.HunkAction) views.View {
        return Self.findable(lines, selected, scroll, on_hunk, selection, actions, null, &.{});
    }

    /// The diff's rows over a `VirtualListBoth`, selectable when `selection` is
    /// set, a find's matches marked when `find` is set and shows.
    ///
    /// - `lines`: the diff.
    /// - `selected`: the hunk to mark, if any.
    /// - `scroll`: the diff's scroll position, both ways.
    /// - `on_hunk`: the hunk tap handler, if any.
    /// - `selection`: the selected lines, or null for none.
    /// - `actions`: the links on every hunk header; empty for none.
    /// - `find`: the find attached and its presented flag, or null for none.
    /// - `blocks`: the runs of rows outlined, in row order; empty for none.
    /// - Returns: the diff.
    fn findable(lines: []const mod.DiffLine, selected: ?usize, scroll: *views.ScrollState, on_hunk: ?views.IndexCallback, selection: ?*mod.DiffSelection, actions: []const mod.HunkAction, find: ?DiffFinding, blocks: []const mod.DiffBlock) views.View {
        const index = DiffIndex.shared();
        index.update(lines);
        const metrics = mod.DiffMetrics.current();
        // The offset in this frame's row height before anything reads it as rows (the find, the rows
        // in view): the list would follow only as it builds, a frame late for them.
        scroll.followRowHeight(metrics.row_height);
        // Attached before the rows in view are read: a match chosen as the query is typed scrolls to it.
        if (find) |finding| {
            // A match on a header is revealed clear of the links that cover the pane's right edge.
            finding.state.header_reserve = mod.HunkAction.groupWidth(actions);
            finding.state.attach(lines, index.key, index.digits, scroll, finding.is_presented);
        }
        const model = views.BuildScope.shared().allocator().create(DiffModel) catch @panic("oom");
        model.* = .{ .lines = lines, .selected = selected, .on_hunk = on_hunk, .selection = selection, .actions = actions, .find = if (find) |finding| finding.state else null, .blocks = blocks, .tokens = views.BuildScope.shared().tokens(), .metrics = metrics };
        // The chip ends at the pane's right edge, in the row's coordinates, clear of the scroll bar.
        if (blocks.len > 0 and scroll.viewport_width > 0) model.chip_pin = @max(0, scroll.offset_x + scroll.viewport_width - mod.HunkAction.trailing);
        if (actions.len > 0 and scroll.viewport_width > 0) {
            // The pane's right edge, in the row's coordinates, less the links and the row's bar.
            const edge = scroll.offset_x + scroll.viewport_width - mod.HunkAction.groupWidth(actions);
            model.pin = @max(0, edge - mod.DiffLayout.bar_width - mod.DiffLayout.bar_spacing);
        }
        model.indexRows(views.RowRange.visible(lines.len, model.metrics.row_height, scroll));
        const list = views.VirtualListBoth(DiffModel, model, lines.len, model.metrics.row_height, scroll, DiffModel.row, if (lines.len > 0) model.widest else null, .{});
        // A selecting diff takes the keyboard on a press or Tab: its arrows move the selection, ⇧ with them extends it.
        const owned = selection orelse return list;
        const keys = views.BuildScope.shared().allocator().create(DiffSelectionKeys) catch @panic("oom");
        keys.* = .{ .selection = owned, .scroll = scroll };
        return list.focusable(true).focusEffectDisabled(true).id(@intFromPtr(owned)).onKeyPress(views.KeyPressCallback.init(DiffSelectionKeys, keys, DiffSelectionKeys.press));
    }
};

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    // Nothing here does I/O to trace.
    _ = log;
}

test "a DiffView builds only the rows in view, and taps name the hunk" {
    const window = try views.TestWindow.create(std.testing.allocator);
    defer window.destroy();
    const lines = try std.testing.allocator.alloc(mod.DiffLine, 5000);
    defer std.testing.allocator.free(lines);
    for (lines, 0..) |*line, index| line.* = if (index % 50 == 0)
        .{ .kind = .hunkHeader, .text = "@@ -1 +1 @@" }
    else
        .{ .kind = if (index % 2 == 0) .added else .removed, .text = "x\ty", .old = @intCast(index), .new = @intCast(index) };
    const Probe = struct {
        const Self = @This();
        hunk: ?usize = null,
        /// Notes the hunk.
        ///
        /// - `self`: the probe.
        /// - `index`: the hunk's index.
        fn onHunk(self: *Self, index: usize) void {
            self.hunk = index;
        }
    };
    var probe: Probe = .{};
    var scroll: views.ScrollState = .{ .offset = 60 * mod.diff_row_height, .viewport_height = 10 * mod.diff_row_height };
    window.begin(renderer.MacosTheme.light);
    const view = DiffView(lines, 1, &scroll, views.IndexCallback.init(Probe, &probe, Probe.onHunk));
    window.end();
    var frame = try window.render(view, 300, @intFromFloat(10 * mod.diff_row_height));
    defer frame.deinit();
    try std.testing.expectEqual(@as(f32, 5000) * mod.diff_row_height, scroll.content_height);
    // Row 60 is at the top, in hunk 1 (rows 50..99).
    try std.testing.expect(window.tap(.{ .x = 150, .y = 5 }));
    try std.testing.expectEqual(@as(?usize, 1), probe.hunk);
}

test "a FindableDiffView marks its find's matches while the bar shows, and draws as before while it does not" {
    const window = try views.TestWindow.create(std.testing.allocator);
    defer window.destroy();
    const lines = [_]mod.DiffLine{
        .{ .kind = .hunkHeader, .text = "@@ -1,2 +1,2 @@" },
        .{ .kind = .removed, .text = "\tneedle = 1;", .old = 1 },
        .{ .kind = .added, .text = "\tneedle = needle;", .new = 1 },
    };
    var selection: mod.DiffSelection = .{};
    defer selection.clear();
    var scroll: views.ScrollState = .{ .viewport_height = 4 * mod.diff_row_height };
    var find = mod.DiffFindState.init(std.testing.allocator);
    defer find.deinit();
    var presented = renderer.State(bool).init(std.testing.allocator, false);
    defer presented.deinit();
    defer views.Focus.shared().clear();
    try find.query.setText("needle");

    // Closed: the diff alone, no row marked.
    window.begin(renderer.MacosTheme.light);
    const closed = FindableDiffView(&lines, 0, &scroll, null, &selection, &.{}, &find, presented.binding());
    const model: DiffModel = .{ .lines = &lines, .selected = null, .on_hunk = null, .find = &find, .tokens = views.BuildScope.shared().tokens() };
    try std.testing.expect(model.lineText(1, lines[1], null).kind == .text);
    window.end();
    try std.testing.expect(closed.kind != .stack);

    // Open: the bar above, the query typed choosing the first match.
    find.open();
    try std.testing.expect(views.Focus.shared().focused() == &find.query);
    window.begin(renderer.MacosTheme.light);
    const open = FindableDiffView(&lines, 0, &scroll, null, &selection, &.{}, &find, presented.binding());
    // Row 2 holds two matches, the tab before them expanded: text, match, text, match, text.
    const marked = model.lineText(2, lines[2], null);
    window.end();
    try std.testing.expect(open.kind == .stack);
    try std.testing.expectEqual(@as(?views.FindCount, .{ .current = 0, .total = 3 }), find.count());
    const spans = marked.kind.richText.spans;
    try std.testing.expectEqual(@as(usize, 5), spans.len);
    try std.testing.expectEqualStrings("    ", spans[0].text);
    try std.testing.expectEqualStrings("needle", spans[1].text);
    try std.testing.expect(spans[1].background != null and spans[3].background != null and spans[2].background == null);
    var frame = try window.render(open, 400, 200);
    defer frame.deinit();
    // The current match is row 1's, on the accent.
    find.findNext();
    try std.testing.expectEqual(@as(?usize, 1), find.current);
}

test "a SelectableDiffView's press picks the hunk and selects the line; a drag and a shift-press extend it" {
    const window = try views.TestWindow.create(std.testing.allocator);
    defer window.destroy();
    const lines = [_]mod.DiffLine{
        .{ .kind = .hunkHeader, .text = "@@ -1,3 +1,3 @@" },
        .{ .kind = .removed, .text = "one", .old = 1 },
        .{ .kind = .added, .text = "two", .new = 1 },
        .{ .kind = .context, .text = "three", .old = 2, .new = 2 },
    };
    const Probe = struct {
        const Self = @This();
        hunk: ?usize = null,
        /// Notes the hunk.
        ///
        /// - `self`: the probe.
        /// - `index`: the hunk's index.
        fn onHunk(self: *Self, index: usize) void {
            self.hunk = index;
        }
    };
    var probe: Probe = .{};
    var selection: mod.DiffSelection = .{};
    defer selection.clear();
    var scroll: views.ScrollState = .{ .viewport_height = 4 * mod.diff_row_height };
    window.begin(renderer.MacosTheme.light);
    const view = SelectableDiffView(&lines, 0, &scroll, views.IndexCallback.init(Probe, &probe, Probe.onHunk), &selection);
    window.end();
    var frame = try window.render(view, 300, @intFromFloat(4 * mod.diff_row_height));
    defer frame.deinit();
    const pointer = views.PointerInput.shared();
    // A press on row 1: its hunk, and the line.
    try std.testing.expect(window.tap(.{ .x = 150, .y = 1.5 * mod.diff_row_height }));
    try std.testing.expectEqual(@as(?usize, 0), probe.hunk);
    try std.testing.expect(selection.contains(1) and !selection.contains(2));
    // Dragged a row down, then let go: two lines, copied whole.
    pointer.drag(window.hits.items, .{ .x = 150, .y = 2.5 * mod.diff_row_height });
    pointer.endDrag();
    try std.testing.expect(selection.contains(2));
    try std.testing.expectEqualStrings("one\ntwo\n", views.TextSelection.shared().selectedText().?);
    // A shift-press on row 3 extends from row 1.
    pointer.setClickModifiers(true, false);
    defer pointer.setClickModifiers(false, false);
    try std.testing.expect(window.tap(.{ .x = 150, .y = 3.5 * mod.diff_row_height }));
    pointer.endDrag();
    try std.testing.expectEqualStrings("one\ntwo\nthree\n", views.TextSelection.shared().selectedText().?);
    // A selected row's ground stands in for its kind's on purpose: no background counted as lost.
    const replaced = views.View.replaced_backgrounds.load(.monotonic);
    window.begin(renderer.MacosTheme.light);
    const selected_view = SelectableDiffView(&lines, 0, &scroll, null, &selection);
    window.end();
    var selected_frame = try window.render(selected_view, 300, @intFromFloat(4 * mod.diff_row_height));
    selected_frame.deinit();
    try std.testing.expectEqual(replaced, views.View.replaced_backgrounds.load(.monotonic));
    // A plain DiffView selects nothing.
    selection.clear();
    window.begin(renderer.MacosTheme.light);
    const plain = DiffView(&lines, 0, &scroll, null);
    window.end();
    var plain_frame = try window.render(plain, 300, @intFromFloat(4 * mod.diff_row_height));
    defer plain_frame.deinit();
    _ = window.tap(.{ .x = 150, .y = 1.5 * mod.diff_row_height });
    pointer.endDrag();
    try std.testing.expect(views.TextSelection.shared().selectedText() == null);
}

test "a SelectableDiffViewWithBlocks outlines its blocks, and a tap inside one still picks the row's hunk and line" {
    const window = try views.TestWindow.create(std.testing.allocator);
    defer window.destroy();
    const lines = [_]mod.DiffLine{
        .{ .kind = .hunkHeader, .text = "@@ -1,3 +1,3 @@" },
        .{ .kind = .removed, .text = "one", .old = 1 },
        .{ .kind = .added, .text = "two", .new = 1 },
        .{ .kind = .context, .text = "three", .old = 2, .new = 2 },
    };
    const Probe = struct {
        const Self = @This();
        hunk: ?usize = null,
        /// Notes the hunk.
        ///
        /// - `self`: the probe.
        /// - `index`: the hunk's index.
        fn onHunk(self: *Self, index: usize) void {
            self.hunk = index;
        }
    };
    var probe: Probe = .{};
    var selection: mod.DiffSelection = .{};
    defer selection.clear();
    var scroll: views.ScrollState = .{ .viewport_height = 4 * mod.diff_row_height, .viewport_width = 300 };
    const blocks = [_]mod.DiffBlock{.{ .first_row = 1, .last_row = 2, .color = renderer.Color.fromRgb8(255, 0, 0), .label = "Edit · High", .emphasized = true }};
    window.begin(renderer.MacosTheme.light);
    const view = SelectableDiffViewWithBlocks(&lines, null, &scroll, views.IndexCallback.init(Probe, &probe, Probe.onHunk), &selection, &.{}, &blocks);
    window.end();
    var frame = try window.render(view, 300, @intFromFloat(4 * mod.diff_row_height));
    defer frame.deinit();
    try std.testing.expect(window.tap(.{ .x = 150, .y = 2.5 * mod.diff_row_height }));
    views.PointerInput.shared().endDrag();
    try std.testing.expectEqual(@as(?usize, 0), probe.hunk);
    try std.testing.expect(selection.contains(2));
}

/// A hunk action's target for tests whose links are only drawn or built.
const TestIdleAction = struct {
    const Self = @This();

    /// Does nothing: the link is never tapped.
    ///
    /// - `self`: the target.
    /// - `index`: the hunk.
    fn nothing(self: *Self, index: usize) void {
        _ = self;
        _ = index;
    }
};

/// A `SelectableDiffViewWithBlocks` drawn for the block tests, under the
/// app's fonts as an app draws it.
const TestBlockFrame = struct {
    const Self = @This();

    /// Draws `lines` with `blocks` and `actions` twice, the pane's width
    /// known from the first, and returns the second frame.
    ///
    /// - `window`: the test window.
    /// - `lines`: the diff.
    /// - `blocks`: the blocks outlined; empty for none.
    /// - `actions`: the links on every hunk header; empty for none.
    /// - `width`: the pane's width, in pixels.
    /// - `height`: the pane's height, in pixels.
    /// - Returns: the frame; propagates a render failure.
    fn draw(window: *views.TestWindow, lines: []const mod.DiffLine, blocks: []const mod.DiffBlock, actions: []const mod.HunkAction, width: u32, height: u32) !renderer.Framebuffer {
        var selection: mod.DiffSelection = .{};
        defer selection.clear();
        var scroll: views.ScrollState = .{ .viewport_height = @floatFromInt(height), .viewport_width = @floatFromInt(width) };
        var first = try Self.drawOnce(window, lines, blocks, actions, &scroll, &selection, width, height);
        defer first.deinit();
        return Self.drawOnce(window, lines, blocks, actions, &scroll, &selection, width, height);
    }

    /// Draws one frame of the diff.
    ///
    /// - `window`: the test window.
    /// - `lines`: the diff.
    /// - `blocks`: the blocks outlined; empty for none.
    /// - `actions`: the links on every hunk header; empty for none.
    /// - `scroll`: the diff's scroll position.
    /// - `selection`: the selected lines.
    /// - `width`: the pane's width, in pixels.
    /// - `height`: the pane's height, in pixels.
    /// - Returns: the frame; propagates a render failure.
    fn drawOnce(window: *views.TestWindow, lines: []const mod.DiffLine, blocks: []const mod.DiffBlock, actions: []const mod.HunkAction, scroll: *views.ScrollState, selection: *mod.DiffSelection, width: u32, height: u32) !renderer.Framebuffer {
        window.begin(renderer.MacosTheme.light);
        const view = SelectableDiffViewWithBlocks(lines, null, scroll, null, selection, actions, blocks).appFonts();
        window.end();
        return window.render(view, width, height);
    }

    /// Whether two frames agree over a rectangle of pixels.
    ///
    /// - `first`: one frame.
    /// - `second`: the other, as large.
    /// - `x_range`: the columns compared.
    /// - `y_range`: the rows compared.
    /// - Returns: true when every pixel there is the same.
    fn agree(first: *const renderer.Framebuffer, second: *const renderer.Framebuffer, x_range: [2]u32, y_range: [2]u32) bool {
        for (y_range[0]..y_range[1]) |y| {
            for (x_range[0]..x_range[1]) |x| {
                const pixel = y * first.width + x;
                if (!std.meta.eql(first.pixels[pixel], second.pixels[pixel])) return false;
            }
        }
        return true;
    }
};

test "a block's chip stays in its row at any interface size: the row below draws as without the block" {
    const window = try views.TestWindow.create(std.testing.allocator);
    defer window.destroy();
    const scope = views.BuildScope.shared();
    defer scope.setFonts(.{});
    const lines = [_]mod.DiffLine{
        .{ .kind = .context, .text = "one", .old = 1, .new = 1 },
        .{ .kind = .context, .text = "two", .old = 2, .new = 2 },
    };
    const blocks = [_]mod.DiffBlock{.{ .first_row = 0, .last_row = 0, .color = renderer.Color.fromRgb8(255, 0, 0), .label = "Edit · High", .emphasized = true }};
    const width: u32 = 300;
    const height: u32 = @intFromFloat(2 * mod.diff_row_height);
    for ([_]f32{ views.FontSettings.default_ui_size, 2 * views.FontSettings.default_ui_size }) |ui_size| {
        scope.setFonts(.{ .ui_size = ui_size });
        var outlined = try TestBlockFrame.draw(window, &lines, &blocks, &.{}, width, height);
        defer outlined.deinit();
        var plain = try TestBlockFrame.draw(window, &lines, &.{}, &.{}, width, height);
        defer plain.deinit();
        // The chip is drawn on the first row,
        try std.testing.expect(!TestBlockFrame.agree(&outlined, &plain, .{ width / 2, width }, .{ 4, @intFromFloat(mod.diff_row_height - 2) }));
        // and none of it on the second.
        try std.testing.expect(TestBlockFrame.agree(&outlined, &plain, .{ 0, width }, .{ @intFromFloat(mod.diff_row_height), height }));
    }
}

test "a block's chip on a hunk header sits clear of the header's links" {
    const window = try views.TestWindow.create(std.testing.allocator);
    defer window.destroy();
    var idle: TestIdleAction = .{};
    const long: [120]u8 = @splat('x');
    const lines = [_]mod.DiffLine{
        .{ .kind = .hunkHeader, .text = "@@ -1 +1 @@ " ++ long },
        .{ .kind = .added, .text = "one", .new = 1 },
    };
    const actions = [_]mod.HunkAction{.{ .label = "Stage", .callback = views.IndexCallback.init(TestIdleAction, &idle, TestIdleAction.nothing) }};
    const blocks = [_]mod.DiffBlock{.{ .first_row = 0, .last_row = 1, .color = renderer.Color.fromRgb8(255, 0, 0), .label = "Moved · Low" }};
    const width: u32 = 300;
    const height: u32 = @intFromFloat(2 * mod.diff_row_height);
    var outlined = try TestBlockFrame.draw(window, &lines, &blocks, &actions, width, height);
    defer outlined.deinit();
    var plain = try TestBlockFrame.draw(window, &lines, &.{}, &actions, width, height);
    defer plain.deinit();
    // The links' span, below the block's top edge: as drawn without the block.
    const links_start: u32 = @intFromFloat(@floor(@as(f32, @floatFromInt(width)) - mod.HunkAction.groupWidth(&actions)));
    try std.testing.expect(TestBlockFrame.agree(&outlined, &plain, .{ links_start, width }, .{ 3, @intFromFloat(mod.diff_row_height - 1) }));
    // The chip is drawn, left of them.
    try std.testing.expect(!TestBlockFrame.agree(&outlined, &plain, .{ width / 3, links_start }, .{ 3, @intFromFloat(mod.diff_row_height - 1) }));
}

test "a SelectableDiffViewWithActions pins its links to the pane's right edge, and a tap calls the header's hunk" {
    const window = try views.TestWindow.create(std.testing.allocator);
    defer window.destroy();
    const long: [120]u8 = @splat('x');
    const lines = [_]mod.DiffLine{
        .{ .kind = .hunkHeader, .text = "@@ -1 +1 @@" },
        .{ .kind = .added, .text = "one", .new = 1 },
        .{ .kind = .hunkHeader, .text = "@@ -9 +9 @@ " ++ long },
        .{ .kind = .removed, .text = "two", .old = 9 },
    };
    const Probe = struct {
        const Self = @This();
        hunk: ?usize = null,
        staged: ?usize = null,
        discarded: ?usize = null,
        /// Notes the hunk a row tap names.
        ///
        /// - `self`: the probe.
        /// - `index`: the hunk.
        fn onHunk(self: *Self, index: usize) void {
            self.hunk = index;
        }
        /// Notes the hunk Stage was tapped on.
        ///
        /// - `self`: the probe.
        /// - `index`: the hunk.
        fn onStage(self: *Self, index: usize) void {
            self.staged = index;
        }
        /// Notes the hunk Discard was tapped on.
        ///
        /// - `self`: the probe.
        /// - `index`: the hunk.
        fn onDiscard(self: *Self, index: usize) void {
            self.discarded = index;
        }
    };
    var probe: Probe = .{};
    var selection: mod.DiffSelection = .{};
    defer selection.clear();
    const on_hunk = views.IndexCallback.init(Probe, &probe, Probe.onHunk);
    var actions = [_]mod.HunkAction{
        .{ .label = "Stage", .callback = views.IndexCallback.init(Probe, &probe, Probe.onStage) },
        .{ .label = "Discard", .callback = views.IndexCallback.init(Probe, &probe, Probe.onDiscard) },
    };
    const width: u32 = 300;
    const height: u32 = @intFromFloat(4 * mod.diff_row_height);
    var scroll: views.ScrollState = .{ .viewport_height = 4 * mod.diff_row_height };
    // Discard's middle and Stage's, from the pane's right edge.
    const discard_x: f32 = 300 - mod.HunkAction.trailing - 25;
    const stage_x: f32 = discard_x - 55;
    const pointer = views.PointerInput.shared();

    // The first frame learns the pane's width; the second pins the links.
    for (0..2) |_| {
        window.begin(renderer.MacosTheme.light);
        const view = SelectableDiffViewWithActions(&lines, 0, &scroll, on_hunk, &selection, &actions);
        window.end();
        var frame = try window.render(view, width, height);
        frame.deinit();
    }
    const content_width = scroll.content_width;
    try std.testing.expect(content_width > 300);
    // Discard on the second header: hunk 1, and no line selected.
    try std.testing.expect(window.tap(.{ .x = discard_x, .y = 2.5 * mod.diff_row_height }));
    pointer.endDrag();
    try std.testing.expectEqual(@as(?usize, 1), probe.discarded);
    try std.testing.expectEqual(@as(?usize, null), probe.hunk);
    try std.testing.expect(!selection.contains(2));
    try std.testing.expect(window.tap(.{ .x = stage_x, .y = 0.5 * mod.diff_row_height }));
    pointer.endDrag();
    try std.testing.expectEqual(@as(?usize, 0), probe.staged);

    // Scrolled sideways, the links stay at the pane's right edge, and the
    // diff is as wide as before: the long header still sets it.
    scroll.offset_x = 200;
    probe = .{};
    window.begin(renderer.MacosTheme.light);
    const scrolled = SelectableDiffViewWithActions(&lines, 0, &scroll, on_hunk, &selection, &actions);
    window.end();
    var scrolled_frame = try window.render(scrolled, width, height);
    defer scrolled_frame.deinit();
    try std.testing.expectEqual(content_width, scroll.content_width);
    try std.testing.expect(window.tap(.{ .x = discard_x, .y = 2.5 * mod.diff_row_height }));
    pointer.endDrag();
    try std.testing.expectEqual(@as(?usize, 1), probe.discarded);

    // A disabled link takes no tap: the row beneath does.
    for (&actions) |*action| action.disabled = true;
    probe = .{};
    window.begin(renderer.MacosTheme.light);
    const disabled = SelectableDiffViewWithActions(&lines, 0, &scroll, on_hunk, &selection, &actions);
    window.end();
    var disabled_frame = try window.render(disabled, width, height);
    defer disabled_frame.deinit();
    try std.testing.expect(window.tap(.{ .x = discard_x, .y = 2.5 * mod.diff_row_height }));
    pointer.endDrag();
    try std.testing.expectEqual(@as(?usize, null), probe.discarded);
    try std.testing.expectEqual(@as(?usize, 1), probe.hunk);
}

test "a wrapped hunk header carries its links on its first row only, and a narrow pane cuts its text" {
    const window = try views.TestWindow.create(std.testing.allocator);
    defer window.destroy();
    const long: [80]u8 = @splat('x');
    const lines = [_]mod.DiffLine{
        .{ .kind = .hunkHeader, .text = "@@ -1 +1 @@ " ++ long },
        .{ .kind = .hunkHeader, .text = &long, .continued = true },
        .{ .kind = .added, .text = "one", .new = 1 },
    };
    const Probe = struct {
        const Self = @This();
        hunk: ?usize = null,
        acted: ?usize = null,
        /// Notes the hunk a row tap names.
        ///
        /// - `self`: the probe.
        /// - `index`: the hunk.
        fn onHunk(self: *Self, index: usize) void {
            self.hunk = index;
        }
        /// Notes the hunk the link was tapped on.
        ///
        /// - `self`: the probe.
        /// - `index`: the hunk.
        fn onAction(self: *Self, index: usize) void {
            self.acted = index;
        }
    };
    var probe: Probe = .{};
    var selection: mod.DiffSelection = .{};
    defer selection.clear();
    const actions = [_]mod.HunkAction{.{ .label = "Stage", .callback = views.IndexCallback.init(Probe, &probe, Probe.onAction) }};
    const width: u32 = 200;
    const height: u32 = @intFromFloat(3 * mod.diff_row_height);
    var scroll: views.ScrollState = .{ .viewport_height = 3 * mod.diff_row_height };
    for (0..2) |_| {
        window.begin(renderer.MacosTheme.light);
        const view = SelectableDiffViewWithActions(&lines, null, &scroll, views.IndexCallback.init(Probe, &probe, Probe.onHunk), &selection, &actions);
        window.end();
        var frame = try window.render(view, width, height);
        frame.deinit();
    }
    const link_x: f32 = 200 - mod.HunkAction.trailing - 10;
    // The continued row has no link: a tap there is the row's.
    try std.testing.expect(window.tap(.{ .x = link_x, .y = 1.5 * mod.diff_row_height }));
    views.PointerInput.shared().endDrag();
    try std.testing.expectEqual(@as(?usize, null), probe.acted);
    try std.testing.expectEqual(@as(?usize, 0), probe.hunk);
    try std.testing.expect(window.tap(.{ .x = link_x, .y = 0.5 * mod.diff_row_height }));
    views.PointerInput.shared().endDrag();
    try std.testing.expectEqual(@as(?usize, 0), probe.acted);

    // The header's text is drawn cut a cell before the link, inside the pane.
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    views.BuildScope.shared().begin(arena.allocator());
    defer views.BuildScope.shared().end();
    const model: DiffModel = .{ .lines = &lines, .selected = null, .on_hunk = null, .actions = &actions, .pin = 100, .tokens = views.BuildScope.shared().tokens() };
    const body = model.withActions(views.Text(lines[0].text), 0);
    const shown = body.kind.stack.children[0].kind.stack.children[0];
    try std.testing.expectEqual(@as(?f32, 100 - mod.DiffLayout.cell_width), shown.modifiers.frame.?.width);
    // The whole text again, at zero height, keeps the row as wide.
    try std.testing.expectEqual(@as(?f32, 0), body.kind.stack.children[1].modifiers.frame.?.height);
}

test "a SelectableDiffViewWithActions with no actions draws as a SelectableDiffView" {
    const window = try views.TestWindow.create(std.testing.allocator);
    defer window.destroy();
    const lines = [_]mod.DiffLine{
        .{ .kind = .hunkHeader, .text = "@@ -1 +1 @@" },
        .{ .kind = .added, .text = "one", .new = 1 },
    };
    var selection: mod.DiffSelection = .{};
    defer selection.clear();
    var scroll: views.ScrollState = .{ .viewport_height = 2 * mod.diff_row_height, .viewport_width = 200 };
    const height: u32 = @intFromFloat(2 * mod.diff_row_height);
    window.begin(renderer.MacosTheme.light);
    const plain = SelectableDiffView(&lines, 0, &scroll, null, &selection);
    window.end();
    var plain_frame = try window.render(plain, 200, height);
    defer plain_frame.deinit();
    window.begin(renderer.MacosTheme.light);
    const bare = SelectableDiffViewWithActions(&lines, 0, &scroll, null, &selection, &.{});
    window.end();
    var bare_frame = try window.render(bare, 200, height);
    defer bare_frame.deinit();
    try std.testing.expectEqualSlices(u8, std.mem.sliceAsBytes(plain_frame.pixels), std.mem.sliceAsBytes(bare_frame.pixels));
}

test "a DiffView runs long lines on and scrolls sideways as far as the widest" {
    const window = try views.TestWindow.create(std.testing.allocator);
    defer window.destroy();
    const long: [400]u8 = @splat('x');
    var lines: [200]mod.DiffLine = undefined;
    for (&lines, 0..) |*line, index| line.* = .{ .kind = .context, .text = if (index == 150) &long else "x", .old = @intCast(index), .new = @intCast(index) };
    var scroll: views.ScrollState = .{ .viewport_height = 10 * mod.diff_row_height };
    const height: u32 = @intFromFloat(10 * mod.diff_row_height);

    // The long line is far below the rows in view, yet it sets the width.
    window.begin(renderer.MacosTheme.light);
    var view = DiffView(&lines, null, &scroll, null);
    window.end();
    var first = try window.render(view, 300, height);
    first.deinit();
    try std.testing.expect(scroll.content_width > 1000);
    try std.testing.expectEqual(@as(f32, 300), scroll.viewport_width);

    // Scrolled past the end, it clamps to the long line's end.
    scroll.offset_x = 1_000_000;
    window.begin(renderer.MacosTheme.light);
    view = DiffView(&lines, null, &scroll, null);
    window.end();
    var second = try window.render(view, 300, height);
    second.deinit();
    try std.testing.expectEqual(scroll.content_width - 300, scroll.offset_x);

    // Short lines only: nothing to scroll across.
    var short: [3]mod.DiffLine = .{
        .{ .kind = .context, .text = "a", .old = 1, .new = 1 },
        .{ .kind = .added, .text = "b", .new = 2 },
        .{ .kind = .removed, .text = "c", .old = 2 },
    };
    var fits: views.ScrollState = .{};
    window.begin(renderer.MacosTheme.light);
    view = DiffView(&short, null, &fits, null);
    window.end();
    var third = try window.render(view, 300, height);
    third.deinit();
    try std.testing.expectEqual(@as(f32, 0), fits.maxOffsetX());
}

test "a DiffView over lines wrapped to its width has nothing to scroll across" {
    const window = try views.TestWindow.create(std.testing.allocator);
    defer window.destroy();
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    const long: [400]u8 = @splat('x');
    const lines = [_]mod.DiffLine{
        .{ .kind = .hunkHeader, .text = "@@ -1200,2 +1200,2 @@" },
        .{ .kind = .removed, .text = &long, .old = 1234 },
        .{ .kind = .added, .text = "y", .new = 1234 },
    };
    const Probe = struct {
        const Self = @This();
        hunk: ?usize = null,
        /// Notes the hunk.
        ///
        /// - `self`: the probe.
        /// - `index`: the hunk's index.
        fn onHunk(self: *Self, index: usize) void {
            self.hunk = index;
        }
    };
    var probe: Probe = .{};
    const width: u32 = 300;
    const height: u32 = @intFromFloat(20 * mod.diff_row_height);

    // Run on, the long line scrolls across.
    var scroll: views.ScrollState = .{ .viewport_height = 20 * mod.diff_row_height };
    window.begin(renderer.MacosTheme.light);
    var view = DiffView(&lines, null, &scroll, null);
    window.end();
    var first = try window.render(view, width, height);
    first.deinit();
    try std.testing.expect(scroll.maxOffsetX() > 0);

    // Wrapped to the width the last frame measured, it does not.
    const columns = mod.DiffLine.wrapColumns(mod.DiffLayout.digitsOf(&lines), scroll.viewport_width);
    try std.testing.expect(columns > 1);
    const rows = try mod.DiffLine.wrap(arena.allocator(), &lines, columns);
    try std.testing.expect(rows.len > lines.len);
    var wrapped: views.ScrollState = .{ .viewport_height = 20 * mod.diff_row_height };
    for (0..2) |_| {
        window.begin(renderer.MacosTheme.light);
        view = DiffView(rows, 0, &wrapped, views.IndexCallback.init(Probe, &probe, Probe.onHunk));
        window.end();
        var frame = try window.render(view, width, height);
        frame.deinit();
    }
    try std.testing.expectEqual(@as(f32, 0), wrapped.maxOffsetX());
    try std.testing.expectEqual(@as(f32, @floatFromInt(rows.len)) * mod.diff_row_height, wrapped.content_height);
    // A continued row taps as its line's hunk.
    try std.testing.expect(rows[2].continued);
    try std.testing.expect(window.tap(.{ .x = 150, .y = 2.5 * mod.diff_row_height }));
    try std.testing.expectEqual(@as(?usize, 0), probe.hunk);
}

test "a DiffView finds each row's hunk as a pass over the whole diff does" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    views.BuildScope.shared().begin(arena.allocator());
    defer views.BuildScope.shared().end();
    var lines: [437]mod.DiffLine = undefined;
    for (&lines, 0..) |*line, index| line.* = if (index == 300)
        .{ .kind = .context, .text = "\t\tthe longest line of all", .old = 1, .new = 1 }
    else switch (index * 7919 % 23) {
        0 => .{ .kind = .fileHeader, .text = "diff --git a/f b/f" },
        1, 2 => .{ .kind = .hunkHeader, .text = "@@ -1 +1 @@" },
        3 => .{ .kind = .note, .text = "\\ No newline at end of file" },
        else => .{ .kind = .added, .text = "x", .new = @intCast(index * 3) },
    };
    // Each row's hunk as a pass over every line finds it.
    var expected: [437]?usize = undefined;
    var current: ?usize = null;
    var next: usize = 0;
    for (lines, &expected) |line, *hunk| {
        switch (line.kind) {
            .hunkHeader => {
                current = next;
                next += 1;
            },
            .fileHeader => current = null,
            else => {},
        }
        hunk.* = current;
    }
    var model: DiffModel = .{ .lines = &lines, .selected = null, .on_hunk = null, .tokens = &.{} };
    var start: usize = 0;
    while (start <= lines.len) : (start += 13) {
        const range: views.RowRange = .{ .start = start, .end = @min(lines.len, start + 40) };
        model.indexHunks(range);
        try std.testing.expectEqualSlices(?usize, expected[range.start..range.end], model.hunk_of);
    }
    try std.testing.expectEqual(@as(usize, 300), model.widest);
    try std.testing.expectEqual(@as(usize, 4), model.digits); // 436 * 3 = 1308
}

test "a DiffView reads a diff whole once, until the diff changes" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    views.BuildScope.shared().begin(arena.allocator());
    defer views.BuildScope.shared().end();
    var lines: [11]mod.DiffLine = undefined;
    for (&lines, 0..) |*line, index| line.* = .{ .kind = .context, .text = "a", .old = @intCast(index), .new = @intCast(index) };
    lines[0] = .{ .kind = .hunkHeader, .text = "@@ -1,9 +1,9 @@" };
    var model: DiffModel = .{ .lines = &lines, .selected = null, .on_hunk = null, .tokens = &.{} };
    model.indexHunks(.{ .start = 0, .end = lines.len });
    try std.testing.expectEqual(@as(usize, 0), model.widest);

    // The same diff next frame is not read again: the index keeps its key.
    const key = DiffIndex.shared().key;
    model.indexHunks(.{ .start = 0, .end = lines.len });
    try std.testing.expectEqual(key, DiffIndex.shared().key);

    // A line changed in place is seen.
    lines[5].text = "a line longer than the header";
    model.indexHunks(.{ .start = 0, .end = lines.len });
    try std.testing.expectEqual(@as(usize, 5), model.widest);

    // So is another diff at the same address and length (an arena reused).
    lines[5].text = "a";
    lines[8].text = "the longest line of the rebuilt diff";
    model.indexHunks(.{ .start = 0, .end = lines.len });
    try std.testing.expectEqual(@as(usize, 8), model.widest);
}

test "a FindableDiffView keeps a match chosen as its bar appears inside the rows left under the bar" {
    const window = try views.TestWindow.create(std.testing.allocator);
    defer window.destroy();
    var lines: [200]mod.DiffLine = undefined;
    for (&lines, 0..) |*line, index| line.* = .{ .kind = .context, .text = if (index == 40) "needle" else "hay", .old = @intCast(index + 1), .new = @intCast(index + 1) };
    var selection: mod.DiffSelection = .{};
    defer selection.clear();
    var scroll: views.ScrollState = .{};
    var find = mod.DiffFindState.init(std.testing.allocator);
    defer find.deinit();
    var presented = renderer.State(bool).init(std.testing.allocator, false);
    defer presented.deinit();
    defer views.Focus.shared().clear();

    // A frame without the bar measures the whole pane.
    window.begin(renderer.MacosTheme.light);
    const closed = FindableDiffView(&lines, null, &scroll, null, &selection, &.{}, &find, presented.binding());
    window.end();
    var first = try window.render(closed, 400, 300);
    first.deinit();
    const whole = scroll.viewport_height;

    // The bar opens with a query in the same frame: the match is chosen before the rows' viewport shrinks.
    find.open();
    try find.query.setText("needle");
    window.begin(renderer.MacosTheme.light);
    const open = FindableDiffView(&lines, null, &scroll, null, &selection, &.{}, &find, presented.binding());
    window.end();
    var second = try window.render(open, 400, 300);
    second.deinit();
    try std.testing.expect(scroll.viewport_height < whole);
    try std.testing.expectEqual(@as(?usize, 0), find.current);
    try std.testing.expect(41 * mod.diff_row_height <= scroll.offset + scroll.viewport_height);
    try std.testing.expect(40 * mod.diff_row_height >= scroll.offset);
}

test "a DiffView's rows follow the app's monospaced size: taller rows, wider cells, fewer wrap columns" {
    const window = try views.TestWindow.create(std.testing.allocator);
    defer window.destroy();
    const scope = views.BuildScope.shared();
    defer scope.setFonts(.{});
    var lines: [40]mod.DiffLine = undefined;
    for (&lines, 0..) |*line, index| line.* = .{ .kind = .context, .text = "a line of text", .old = @intCast(index + 1), .new = @intCast(index + 1) };
    const narrow = mod.DiffLine.wrapColumns(2, 300);
    // Scrolled ten rows down at the default size, it stays ten rows down at the larger one.
    var scroll: views.ScrollState = .{ .viewport_height = 200 };
    window.begin(renderer.MacosTheme.light);
    const before = DiffView(&lines, null, &scroll, null);
    window.end();
    var before_frame = try window.render(before, 300, 200);
    defer before_frame.deinit();
    scroll.offset = 10 * mod.diff_row_height;
    scope.setFonts(.{ .mono_size = 16 });
    window.begin(renderer.MacosTheme.light);
    const view = DiffView(&lines, null, &scroll, null);
    window.end();
    var frame = try window.render(view, 300, 200);
    defer frame.deinit();
    try std.testing.expectEqual(@as(f32, 40 * 24), scroll.content_height);
    try std.testing.expectEqual(@as(f32, 10 * 24), scroll.offset);
    try std.testing.expect(mod.DiffLine.wrapColumns(2, 300) < narrow);
    var revealed: views.ScrollState = .{};
    const hunks = [_]mod.DiffLine{ .{ .kind = .context, .text = "a" }, .{ .kind = .hunkHeader, .text = "@@ -1 +1 @@" } };
    mod.DiffLine.revealHunk(&revealed, &hunks, 0);
    try std.testing.expectEqual(@as(f32, 24), revealed.offset);
}

test "a DiffView whose rows just grew keeps every row in view on its hunk, the bottom ones included" {
    const window = try views.TestWindow.create(std.testing.allocator);
    defer window.destroy();
    const scope = views.BuildScope.shared();
    defer scope.setFonts(.{});
    // A hunk header every five rows.
    var lines: [200]mod.DiffLine = undefined;
    for (&lines, 0..) |*line, index| line.* = if (index % 5 == 0)
        .{ .kind = .hunkHeader, .text = "@@ -1 +1 @@" }
    else
        .{ .kind = .context, .text = "x", .old = @intCast(index), .new = @intCast(index) };
    const Probe = struct {
        const Self = @This();

        /// The hunk tapped last.
        hunk: ?usize = null,

        /// Notes the hunk tapped.
        ///
        /// - `self`: the probe.
        /// - `index`: the hunk's index.
        fn onHunk(self: *Self, index: usize) void {
            self.hunk = index;
        }
    };
    var probe: Probe = .{};
    // Laid out at 18 pt rows, scrolled to row 100; then the text grows to 16 pt (24 pt rows).
    var scroll: views.ScrollState = .{ .offset = 1800, .viewport_height = 240, .row_height = 18 };
    scope.setFonts(.{ .mono_size = 16 });
    window.begin(renderer.MacosTheme.light);
    const view = DiffView(&lines, null, &scroll, views.IndexCallback.init(Probe, &probe, Probe.onHunk));
    window.end();
    var frame = try window.render(view, 300, 240);
    defer frame.deinit();
    // Row 100 stays at the top, once: 100 rows of 24 pt.
    try std.testing.expectEqual(@as(f32, 2400), scroll.offset);
    // The last row in view, 109, is in hunk 21 (rows 105..109): a tap names it.
    try std.testing.expect(window.tap(.{ .x = 150, .y = 240 - 12 }));
    try std.testing.expectEqual(@as(?usize, 21), probe.hunk);
}

test "a disabled hunk action takes the theme's disabled color when it sets one, high contrast's grey" {
    var idle: TestIdleAction = .{};
    const window = try views.TestWindow.create(std.testing.allocator);
    defer window.destroy();
    window.begin(renderer.MacosTheme.light);
    defer window.end();
    const grey = renderer.Color.fromRgb8(128, 128, 128);
    var tokens = views.BuildScope.shared().tokens().*;
    const action: mod.HunkAction = .{ .label = "Stage", .callback = views.IndexCallback.init(TestIdleAction, &idle, TestIdleAction.nothing), .disabled = true };
    try std.testing.expectEqual(@as(?renderer.Color, tokens.secondary_label), DiffModel.actionLink(action, 0, &tokens, mod.DiffMetrics.default).modifiers.foreground);
    tokens.disabled_label = grey;
    try std.testing.expectEqual(@as(?renderer.Color, grey), DiffModel.actionLink(action, 0, &tokens, mod.DiffMetrics.default).modifiers.foreground);
}
