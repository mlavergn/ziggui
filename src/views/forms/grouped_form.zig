//! A settings form in grouped sections, as SwiftUI's `Form` with
//! `.formStyle(.grouped)` draws it on macOS: each section's header in bold
//! over a rounded card a step above the window, a hairline between its rows.

// View constructors are PascalCase functions, as in SwiftUI.
// zlint-disable case-convention

const std = @import("std");
const log = std.log.scoped(.ziggui_grouped_form);
const views = @import("../module.zig");
const renderer = @import("renderer");

/// The card's corner radius, the rows' inset from its edges, and the gaps.
const Metrics = struct {
    const Self = @This();

    /// The card's corner radius.
    const radius: f32 = 10;
    /// A row's inset from the card's sides.
    const inset_x: f32 = 10;
    /// A row's inset above and below its content.
    const inset_y: f32 = 10;
    /// A row's least height: a one-line caption is as tall as a control's row.
    const row_height: f32 = 36.5;
    /// Between a header and its card.
    const header_gap: f32 = 9.5;
    /// Between a card and its footer.
    const footer_gap: f32 = 6;
    /// Between a card and the next section's header (sampled: a card's
    /// bottom to the next card's top is 57 points).
    const section_gap: f32 = 30;
    /// The widest the form's column grows, centered beyond it (macOS's
    /// grouped form keeps a readable column in a wide window).
    const column: f32 = 704;
};

/// A grouped form of `sections` (a tuple or slice of `GroupedSection`s), one
/// above the other, as SwiftUI's `Form { … }.formStyle(.grouped)`: a column
/// at most 704 points wide, centered in a wider space; its pickers are pop-up
/// buttons and its toggles switches, at each row's trailing edge.
///
/// - `sections`: the sections.
/// - Returns: the form, as wide as it is given.
pub fn GroupedForm(sections: anytype) views.View {
    const section_views = views.StackBuilder.flattenGroups(views.StackBuilder.toViews(sections));
    const column = views.StackBuilder.fromSlice(.vertical, Metrics.section_gap, .leading, section_views).frameMaxWidth().frameCap(Metrics.column);
    return views.HStack(.{ views.Spacer(), column, views.Spacer() }).spacing(0).alignment(.top).frameMaxWidth().pickerStyle(.menu);
}

/// One section of a `GroupedForm`, as SwiftUI's `Section(header) { rows }`:
/// `header` in the headline style (none when empty), over a card of `rows`
/// (a tuple or slice; usually `SettingRow`s) with a hairline between each
/// two, each row's content at its leading edge. A row that is a `ForEach`
/// group counts as its rows; an `Empty` row is left out.
///
/// - `header`: the section's title, or empty for none.
/// - `rows`: the rows.
/// - Returns: the section, as wide as it is given.
pub fn GroupedSection(header: []const u8, rows: anytype) views.View {
    const scope = views.BuildScope.shared();
    const tokens = scope.tokens();
    const allocator = scope.allocator();
    const all = views.StackBuilder.flattenGroups(views.StackBuilder.toViews(rows));
    var shown: std.ArrayList(views.View) = .empty;
    for (all) |row| if (row.kind != .empty) shown.append(allocator, row) catch @panic("oom");
    const row_views = shown.items;
    const cells = allocator.alloc(views.View, if (row_views.len == 0) 0 else row_views.len * 2 - 1) catch @panic("oom");
    for (row_views, 0..) |row, index| {
        // A row's hairline is half the separator's strength (sampled from
        // macOS 27, light and dark: 5% where a window's divider is 10%).
        if (index > 0) cells[index * 2 - 1] = views.Divider().opacity(0.5).paddingInsets(.{ .leading = Metrics.inset_x, .trailing = Metrics.inset_x });
        // The row is wrapped, not framed itself: one `Modifiers` bundle per
        // view, so framing it would replace its own frame or `.fixedSize()`.
        const leading = views.StackBuilder.make(.vertical, 0, .leading, .{row}).frameMaxWidth().frameAlign(.leading);
        cells[index * 2] = views.StackBuilder.make(.vertical, 0, .leading, .{leading})
            .paddingInsets(.{ .top = Metrics.inset_y, .bottom = Metrics.inset_y, .leading = Metrics.inset_x, .trailing = Metrics.inset_x })
            .frameMaxWidth()
            .frameMinHeight(Metrics.row_height);
    }
    const card = views.StackBuilder.fromSlice(.vertical, 0, .leading, cells)
        .frameMaxWidth()
        .background(tokens.sunken)
        .cornerRadius(Metrics.radius);
    if (header.len == 0) return card;
    return views.VStack(.{
        views.Text(views.DisplayText.clean(allocator, header)).font(.headline).foregroundStyle(tokens.label).paddingInsets(.{ .leading = Metrics.inset_x }),
        card,
    }).spacing(Metrics.header_gap).alignment(.leading).frameMaxWidth();
}

/// A `GroupedSection` with a footer, as SwiftUI's `Section { rows } footer:
/// { Text(…) }`: `footer` in the caption style and the secondary label color,
/// wrapped below the card, in line with its rows.
///
/// - `header`: the section's title, or empty for none.
/// - `rows`: the rows.
/// - `footer`: the note below the card.
/// - Returns: the section, as wide as it is given.
pub fn GroupedSectionFooter(header: []const u8, rows: anytype, footer: []const u8) views.View {
    const scope = views.BuildScope.shared();
    const tokens = scope.tokens();
    return views.VStack(.{
        GroupedSection(header, rows),
        views.WrappedText(views.DisplayText.clean(scope.allocator(), footer)).font(.caption).multilineTextAlignment(.leading).foregroundStyle(tokens.secondary_label).paddingInsets(.{ .leading = Metrics.inset_x, .trailing = Metrics.inset_x }).frameMaxWidth().frameAlign(.leading),
    }).spacing(Metrics.footer_gap).alignment(.leading).frameMaxWidth();
}

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    // Nothing here does I/O to trace.
    _ = log;
}

test "a grouped section heads a card of its rows, a hairline between each two" {
    const window = try views.TestWindow.create(std.testing.allocator);
    defer window.destroy();
    window.begin(renderer.MacosTheme.light);
    const titled = GroupedSection("General", .{ views.Text("one"), views.Text("two"), views.Empty(), views.Text("three") });
    const bare = GroupedSection("", .{views.Text("only")});
    const form = GroupedForm(.{ titled, bare });
    window.end();
    // Header over card; the card holds three rows (the `Empty` left out) and two hairlines.
    try std.testing.expectEqual(@as(usize, 2), titled.kind.stack.children.len);
    const card = titled.kind.stack.children[1];
    try std.testing.expectEqual(@as(usize, 5), card.kind.stack.children.len);
    try std.testing.expect(card.kind.stack.children[1].kind == .divider);
    // No header: the card alone, one row and no hairline.
    try std.testing.expectEqual(@as(usize, 1), bare.kind.stack.children.len);
    // The form: its column of two sections, centered between two spacers.
    try std.testing.expectEqual(@as(usize, 3), form.kind.stack.children.len);
    try std.testing.expectEqual(@as(usize, 2), form.kind.stack.children[1].kind.stack.children.len);
    var frame = try window.render(form, 400, 300);
    frame.deinit();
}

test "a grouped section leaves a row's own frame and fixed size alone" {
    const window = try views.TestWindow.create(std.testing.allocator);
    defer window.destroy();
    window.begin(renderer.MacosTheme.light);
    const capped = views.Text("capped").frameCap(100);
    const fixed = views.Text("fixed").fixedSize();
    const section = GroupedSection("", .{ capped, fixed });
    window.end();
    // No header: the section is its card.
    const card = section;
    // Each row sits, as it was given, inside a cell's leading wrapper.
    for ([_]views.View{ capped, fixed }, [_]usize{ 0, 2 }) |given, at| {
        const shown = card.kind.stack.children[at].kind.stack.children[0].kind.stack.children[0];
        try std.testing.expectEqual(given.modifiers.fixed_width, shown.modifiers.fixed_width);
        try std.testing.expectEqual(given.modifiers.frame, shown.modifiers.frame);
    }
}

test "a grouped section's footer sits below its card" {
    const window = try views.TestWindow.create(std.testing.allocator);
    defer window.destroy();
    window.begin(renderer.MacosTheme.light);
    const section = GroupedSectionFooter("", .{views.Text("row")}, "Changes apply to new terminals.");
    window.end();
    // The card, then the footer.
    try std.testing.expectEqual(@as(usize, 2), section.kind.stack.children.len);
}
