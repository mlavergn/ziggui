//! A find bar, laid out as Xcode's: one field holding the Find/Replace menu,
//! the query with its count and clear button, the Aa toggle and the match
//! menu; then ‹ | › and Done; and in replace mode a With row and Replace | All.

// View constructors are PascalCase functions, as in SwiftUI.
// zlint-disable case-convention

const std = @import("std");
const log = std.log.scoped(.ziggui_find_bar);
const mod = @import("module.zig");
const views = @import("../module.zig");
const renderer = @import("renderer");

/// The leading cell's width, the same in both rows: the Find/Replace menu, and With.
const mode_width: f32 = 132;

/// The match menu's width, the same whichever match is chosen.
const match_width: f32 = 132;

/// A row's height inside its field.
const row_height: f32 = 24;

/// The least the find field shrinks to in a bar too narrow for it and the buttons.
const min_field_width: f32 = 240;

/// The height of a pair of joined buttons (‹ | ›, Replace | All).
const pair_height: f32 = 22;

/// The glyphs' size in the leading cells and the pairs.
const glyph_size: f32 = 14;

/// The Find/Replace menu's titles, in index order: Find (0), Replace (1).
const mode_titles = [_][]const u8{ "Find", "Replace" };

/// A picker's selected index over an app-owned value: a flag (0 false, 1
/// true: the replace mode) or an enum (its tags in order: a `TextMatch`).
///
/// - `T`: `bool` or an enum.
/// - Returns: the binding's namespace.
fn IndexBinding(comptime T: type) type {
    return struct {
        const Self = @This();

        /// The binding over a value; its address keeps the picker's menu open across frames.
        ///
        /// - `value`: the value.
        /// - Returns: the binding.
        fn of(value: *T) renderer.Binding(i64) {
            return .{ .context = value, .get_fn = Self.get, .set_fn = Self.set };
        }

        /// The chosen index.
        ///
        /// - `context`: the value.
        /// - Returns: 1 for true, 0 for false, or the enum tag's index.
        fn get(context: *anyopaque) i64 {
            const value: *T = @ptrCast(@alignCast(context));
            return if (T == bool) @intFromBool(value.*) else @backingInt(value.*);
        }

        /// Chooses an index; for an enum, one naming no tag is ignored.
        ///
        /// - `context`: the value.
        /// - `index`: 1 for true (anything else false), or the enum tag's index.
        fn set(context: *anyopaque, index: i64) void {
            const value: *T = @ptrCast(@alignCast(context));
            if (T == bool) {
                value.* = index == 1;
                return;
            }
            if (index < 0 or index >= std.enums.values(T).len) return;
            value.* = @fromBackingInt(@intCast(index));
        }
    };
}

/// The Aa toggle's tap, made in the build arena.
const CaseToggle = struct {
    const Self = @This();

    /// The option flipped.
    flag: *bool,

    /// Flips the option.
    ///
    /// - `self`: the toggle.
    fn flip(self: *Self) void {
        self.flag.* = !self.flag.*;
    }
};

/// The find bar's cells, each a part of one of its fields.
const FindCells = struct {
    const Self = @This();

    /// The leading cell: the magnifying glass and the Find/Replace menu (a
    /// borderless pop-up, its title where With's is, its chevrons after it),
    /// or "Find" alone for a bar with no replace mode.
    ///
    /// - `replace`: the replace mode, or null.
    /// - `tokens`: the frame's colors.
    /// - Returns: the cell, `mode_width` wide.
    fn mode(replace: ?mod.FindReplace, tokens: *const views.BuildTokens) views.View {
        const title: views.View = if (replace) |chosen|
            views.StackBuilder.make(.horizontal, 0, .center, .{
                views.Picker(IndexBinding(bool).of(chosen.shown), &mode_titles)
                    .pickerStyle(.menu)
                    .buttonStyle(.borderless)
                    .accessibilityLabel("Find Mode"),
                views.Spacer(),
            })
        else
            views.Text("Find").frameMaxWidth().frameAlign(.leading);
        return Self.leading(.search, title, tokens);
    }

    /// The replace row's leading cell: a pencil and "With".
    ///
    /// - `tokens`: the frame's colors.
    /// - Returns: the cell, `mode_width` wide.
    fn with(tokens: *const views.BuildTokens) views.View {
        return Self.leading(.pencil, views.Text("With").frameMaxWidth().frameAlign(.leading), tokens);
    }

    /// A leading cell: its glyph, then its title.
    ///
    /// - `icon`: the glyph.
    /// - `title`: the title, stretched to the cell.
    /// - `tokens`: the frame's colors.
    /// - Returns: the cell.
    fn leading(icon: renderer.IconName, title: views.View, tokens: *const views.BuildTokens) views.View {
        return views.StackBuilder.make(.horizontal, 6, .center, .{ views.Icon(icon, glyph_size, tokens.secondary_label), title })
            .paddingInsets(.{ .leading = 8, .trailing = 2 })
            .frameWidth(mode_width);
    }

    /// The query: its field, the count, and a × that empties it.
    ///
    /// - `placeholder`: the field's hint while it is empty.
    /// - `field`: the query.
    /// - `status`: the count in words, or empty before a find has run.
    /// - `on_submit`: what Enter calls.
    /// - `tokens`: the frame's colors.
    /// - Returns: the cell, stretched.
    fn query(placeholder: []const u8, field: *views.TextFieldState, status: []const u8, on_submit: views.Callback, tokens: *const views.BuildTokens) views.View {
        const input = views.TextField(placeholder, field).textFieldStyle(.plain).onSubmit(on_submit).frameMaxWidth();
        const count: views.View = if (status.len == 0) views.Empty() else views.Text(status).font(.footnote).foregroundStyle(tokens.secondary_label);
        return views.StackBuilder.make(.horizontal, 6, .center, .{ input, count, mod.FieldClear.button(field, null) })
            .paddingInsets(.{ .leading = 8, .trailing = 4 })
            .frameMaxWidth();
    }

    /// The replacement's field; Enter in it replaces.
    ///
    /// - `replace`: the replace mode.
    /// - Returns: the cell, stretched.
    fn replacement(replace: mod.FindReplace) views.View {
        return views.TextField("Text", replace.field)
            .textFieldStyle(.plain)
            .onSubmit(replace.on_replace)
            .paddingInsets(.{ .leading = 8, .trailing = 8 })
            .frameMaxWidth();
    }

    /// The Aa toggle: match case, its title in the accent while on.
    ///
    /// - `flag`: the option it flips.
    /// - `tokens`: the frame's colors.
    /// - Returns: the cell.
    fn matchCase(flag: *bool, tokens: *const views.BuildTokens) views.View {
        const toggle = views.BuildScope.shared().allocator().create(CaseToggle) catch @panic("oom");
        toggle.* = .{ .flag = flag };
        return views.Text("Aa")
            .foregroundStyle(if (flag.*) tokens.accent else tokens.label)
            .paddingInsets(.{ .leading = 10, .trailing = 10 })
            .frameHeight(row_height)
            .hoverFill(tokens.hover)
            .onTapGesture(views.Callback.init(CaseToggle, toggle, CaseToggle.flip))
            .help("Match Case")
            .accessibilityLabel("Match Case")
            .accessibilityAddTraits(.{ .is_button = true, .is_selected = flag.* });
    }

    /// The match menu: Contains, Matches Word, Starts With, Ends With, as a
    /// borderless pop-up at the cell's trailing edge, as Xcode's.
    ///
    /// - `match_choice`: the options' match.
    /// - Returns: the cell, `match_width` wide.
    fn match(match_choice: *views.TextMatch) views.View {
        const picker = views.Picker(IndexBinding(views.TextMatch).of(match_choice), &views.TextMatch.titles)
            .pickerStyle(.menu)
            .buttonStyle(.borderless)
            .accessibilityLabel("Match");
        return views.StackBuilder.make(.horizontal, 0, .center, .{ views.Spacer(), picker })
            .paddingInsets(.{ .leading = 6, .trailing = 4 })
            .frameWidth(match_width);
    }

    /// Cells joined as one field: hairlines between them, `row_height` tall.
    ///
    /// - `cells`: the cells, in the build arena.
    /// - Returns: the field, stretched.
    fn joined(cells: []const views.View) views.View {
        const allocator = views.BuildScope.shared().allocator();
        const parts = allocator.alloc(views.View, cells.len * 2 - 1) catch @panic("oom");
        for (cells, 0..) |cell, index| {
            parts[index * 2] = cell;
            if (index + 1 < cells.len) parts[index * 2 + 1] = views.VDivider();
        }
        return views.FieldChrome(views.StackBuilder.fromSlice(.horizontal, 0, .center, parts).frameHeight(row_height).frameMaxWidth())
            .frameMaxWidth()
            .frameMinWidth(min_field_width);
    }

    /// One half of a pair of joined buttons.
    ///
    /// - `content`: its glyph or title.
    /// - `on_tap`: what a tap calls.
    /// - `title`: its hover hint and accessibility label.
    /// - `tokens`: the frame's colors.
    /// - Returns: the half.
    fn half(content: views.View, on_tap: views.Callback, title: []const u8, tokens: *const views.BuildTokens) views.View {
        return content
            .paddingInsets(.{ .leading = 10, .trailing = 10 })
            .frameHeight(pair_height)
            .hoverFill(tokens.hover)
            .onTapGesture(on_tap)
            .help(title)
            .accessibilityLabel(title)
            .accessibilityAddTraits(.{ .is_button = true });
    }

    /// Two buttons joined as one control, as Xcode's ‹ | › and Replace | All:
    /// on a `quaternary_fill` track, radius 6, a hairline between them; faded
    /// and taking no tap while disabled.
    ///
    /// - `first`: the leading half.
    /// - `second`: the trailing half.
    /// - `disabled`: whether neither can be pressed.
    /// - `tokens`: the frame's colors.
    /// - Returns: the pair, at its ideal width.
    fn pair(first: views.View, second: views.View, disabled: bool, tokens: *const views.BuildTokens) views.View {
        const both = views.StackBuilder.make(.horizontal, 0, .center, .{ first, views.VDivider().frameHeight(pair_height - 8), second })
            .background(tokens.quaternary_fill)
            .cornerRadius(6)
            .fixedSize()
            .disabled(disabled);
        return if (disabled) both.opacity(views.ControlMetrics.disabled_opacity) else both;
    }
};

/// A find bar, laid out as Xcode's. The find row is one field: the
/// magnifying glass and a Find/Replace menu (with `actions.replace`; "Find"
/// alone without), the query with the count ("3 of 40", "0 matches") and a
/// clear button, then with `actions.search_options` the Aa toggle (match
/// case, in the accent while on) and the match menu (Contains, Matches Word,
/// Starts With, Ends With), each part a hairline from the next; then ‹ | ›
/// (Previous, Next; faded while nothing matches) and Done. In replace mode
/// (`actions.replace.shown`) a second row holds a pencil and "With", the
/// replacement (Enter replaces), and Replace | All. On the bar ground. Pass
/// the app's keys through `actions.handleKey(key, field)` while it shows.
///
/// - `placeholder`: the query's hint while it is empty.
/// - `field`: the query; app-owned.
/// - `count`: where the find stands, or null before one has run.
/// - `actions`: what Enter, the buttons, the menus and the keys do.
/// - Returns: the bar, as wide as it is given; narrower than its fields
///   (240pt at least) and buttons need, it keeps its leading edge and cuts
///   what does not fit.
pub fn FindBar(placeholder: []const u8, field: *views.TextFieldState, count: ?mod.FindCount, actions: mod.FindActions) views.View {
    const scope = views.BuildScope.shared();
    const tokens = scope.tokens();
    const allocator = scope.allocator();
    const status: []const u8 = if (count) |found| found.textAlloc(allocator) catch @panic("oom") else "";
    const nothing_found = if (count) |found| found.total == 0 else true;

    var cells: std.ArrayList(views.View) = .empty;
    cells.append(allocator, FindCells.mode(actions.replace, tokens)) catch @panic("oom");
    cells.append(allocator, FindCells.query(placeholder, field, status, actions.on_submit, tokens)) catch @panic("oom");
    if (actions.search_options) |options| {
        cells.append(allocator, FindCells.matchCase(&options.case_sensitive, tokens)) catch @panic("oom");
        cells.append(allocator, FindCells.match(&options.match)) catch @panic("oom");
    }
    const steps = FindCells.pair(
        FindCells.half(views.Icon(.chevronLeft, glyph_size, tokens.label), actions.on_previous, "Previous", tokens),
        FindCells.half(views.Icon(.chevronRight, glyph_size, tokens.label), actions.on_next, "Next", tokens),
        nothing_found,
        tokens,
    );
    const find_row = views.StackBuilder.make(.horizontal, 8, .center, .{
        FindCells.joined(cells.items),
        steps,
        views.ButtonRoled("Done", .normal, actions.on_done),
    });

    const rows: views.View = if (actions.replace) |replace| if (replace.shown.*) views.StackBuilder.make(.vertical, 6, .leading, .{
        find_row,
        views.StackBuilder.make(.horizontal, 8, .center, .{
            FindCells.joined(allocator.dupe(views.View, &.{ FindCells.with(tokens), FindCells.replacement(replace) }) catch @panic("oom")),
            FindCells.pair(
                FindCells.half(views.Text("Replace"), replace.on_replace, "Replace", tokens),
                FindCells.half(views.Text("All"), replace.on_replace_all, "Replace All", tokens),
                nothing_found,
                tokens,
            ),
        }),
    }) else find_row else find_row;
    // Too narrow for even the shrunk fields, it keeps its leading edge and cuts the trailing buttons (their keys still work).
    return rows.paddingInsets(.{ .top = 6, .leading = 10, .bottom = 6, .trailing = 10 }).frameMaxWidth().frameAlign(.leading).clipped().background(tokens.bar_background);
}

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    // Nothing here does I/O to trace.
    _ = log;
}

/// Counts what a `FindBar`'s actions did, for the tests.
const BarProbe = struct {
    const Self = @This();

    /// How many times the bar was closed.
    done: usize = 0,
    /// How many times it stepped to the previous match.
    previous: usize = 0,
    /// How many times it stepped to the next match.
    next: usize = 0,
    /// How many times Replace All ran.
    replaced_all: usize = 0,

    /// Ignores an action.
    ///
    /// - `self`: the probe.
    fn ignore(self: *Self) void {
        _ = self;
    }

    /// Counts a close.
    ///
    /// - `self`: the probe.
    fn close(self: *Self) void {
        self.done += 1;
    }

    /// Counts a step back.
    ///
    /// - `self`: the probe.
    fn back(self: *Self) void {
        self.previous += 1;
    }

    /// Counts a step on.
    ///
    /// - `self`: the probe.
    fn forward(self: *Self) void {
        self.next += 1;
    }

    /// Counts a Replace All.
    ///
    /// - `self`: the probe.
    fn all(self: *Self) void {
        self.replaced_all += 1;
    }

    /// The actions, each counted in the probe.
    ///
    /// - `self`: the probe.
    /// - Returns: the actions.
    fn actions(self: *Self) mod.FindActions {
        return .{
            .on_submit = views.Callback.init(Self, self, Self.ignore),
            .on_next = views.Callback.init(Self, self, Self.forward),
            .on_previous = views.Callback.init(Self, self, Self.back),
            .on_done = views.Callback.init(Self, self, Self.close),
        };
    }

    /// Taps along a row from the trailing edge leftwards until `counter` moves.
    ///
    /// - `window`: the window the bar was rendered in.
    /// - `y`: the row's middle.
    /// - `counter`: what the tap should move.
    /// - Returns: whether a tap moved it.
    fn sweep(window: *views.TestWindow, y: f32, counter: *const usize) bool {
        const before = counter.*;
        var x: f32 = 796;
        while (x > 300 and counter.* == before) : (x -= 2) _ = window.tap(.{ .x = x, .y = y });
        return counter.* != before;
    }
};

test "a find bar's Done closes it, and ‹ | › step only while something matches" {
    const window = try views.TestWindow.create(std.testing.allocator);
    defer window.destroy();
    var field = views.TextFieldState.init(std.testing.allocator);
    defer field.deinit();
    defer views.Focus.shared().clear();
    var probe: BarProbe = .{};

    {
        window.begin(renderer.MacosTheme.light);
        const bar = FindBar("Text", &field, .{ .current = 2, .total = 40 }, probe.actions());
        window.end();
        var frame = try window.render(bar, 800, 40);
        defer frame.deinit();
        // Done is the trailing button; the pair before it steps.
        try std.testing.expect(BarProbe.sweep(window, 20, &probe.done));
        try std.testing.expect(BarProbe.sweep(window, 20, &probe.next));
        try std.testing.expect(BarProbe.sweep(window, 20, &probe.previous));
    }

    // Nothing matches: the pair takes no tap, Done still does.
    probe = .{};
    window.begin(renderer.MacosTheme.light);
    const bar = FindBar("Text", &field, .{ .total = 0 }, probe.actions());
    window.end();
    var frame = try window.render(bar, 800, 40);
    defer frame.deinit();
    try std.testing.expect(BarProbe.sweep(window, 20, &probe.done));
    try std.testing.expect(!BarProbe.sweep(window, 20, &probe.next));
    try std.testing.expect(!BarProbe.sweep(window, 20, &probe.previous));
}

test "a find bar shows its With row only in replace mode, and Replace | All runs there" {
    const window = try views.TestWindow.create(std.testing.allocator);
    defer window.destroy();
    var field = views.TextFieldState.init(std.testing.allocator);
    defer field.deinit();
    var replacement = views.TextFieldState.init(std.testing.allocator);
    defer replacement.deinit();
    defer views.Focus.shared().clear();
    var probe: BarProbe = .{};
    var options: views.TextSearchOptions = .{};
    var shown = false;
    var actions = probe.actions();
    actions.search_options = &options;
    actions.replace = .{
        .shown = &shown,
        .field = &replacement,
        .on_replace = views.Callback.init(BarProbe, &probe, BarProbe.ignore),
        .on_replace_all = views.Callback.init(BarProbe, &probe, BarProbe.all),
    };

    {
        window.begin(renderer.MacosTheme.light);
        const find_only = FindBar("Text", &field, .{ .total = 3 }, actions);
        window.end();
        var frame = try window.render(find_only, 800, 80);
        defer frame.deinit();
        // Where the With field would be, nothing takes the tap.
        _ = window.tap(.{ .x = 300, .y = 54 });
        try std.testing.expect(views.Focus.shared().focused() != &replacement);
        try std.testing.expect(!BarProbe.sweep(window, 54, &probe.replaced_all));
    }

    // The Find/Replace menu's binding is the flag: choosing Replace shows the row.
    IndexBinding(bool).of(&shown).set(1);
    try std.testing.expect(shown);
    try std.testing.expectEqual(@as(i64, 1), IndexBinding(bool).of(&shown).get());
    window.begin(renderer.MacosTheme.light);
    const with_replace = FindBar("Text", &field, .{ .total = 3 }, actions);
    window.end();
    var frame = try window.render(with_replace, 800, 80);
    defer frame.deinit();
    // The With field is there now: a tap gives it the keyboard.
    _ = window.tap(.{ .x = 300, .y = 54 });
    try std.testing.expect(views.Focus.shared().focused() == &replacement);
    try std.testing.expect(BarProbe.sweep(window, 54, &probe.replaced_all));
}

test "a find bar's match menu and Aa set the search's options" {
    var options: views.TextSearchOptions = .{};
    const match = IndexBinding(views.TextMatch).of(&options.match);
    match.set(2);
    try std.testing.expectEqual(views.TextMatch.startsWith, options.match);
    try std.testing.expectEqual(@as(i64, 2), match.get());
    // An index naming no match is ignored.
    match.set(9);
    match.set(-1);
    try std.testing.expectEqual(views.TextMatch.startsWith, options.match);
    var toggle: CaseToggle = .{ .flag = &options.case_sensitive };
    toggle.flip();
    try std.testing.expect(options.case_sensitive);
}
