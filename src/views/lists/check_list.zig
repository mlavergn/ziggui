//! A choice drawn as macOS draws one in a grouped list (a Wi-Fi network, a
//! setting's options): rows in a rounded group, hairlines between them, and a
//! checkmark in a leading column on the chosen row. The rows say what each
//! option is; the app keeps which is chosen and moves the mark on a tap.

// View constructors are PascalCase functions, as in SwiftUI.
// zlint-disable case-convention

const std = @import("std");
const log = std.log.scoped(.ziggui_check_list);
const views = @import("../module.zig");
const renderer = @import("renderer");

/// The keys a `CheckList` takes while it has the focus, in the build arena:
/// the arrows, Home and End choose the option above, below, first or last,
/// as a macOS radio group's arrows do, through that row's own tap.
const CheckListKeys = struct {
    const Self = @This();

    /// The rows (`CheckRow`s), in order.
    rows: []const views.View,

    /// Chooses another option for a motion key.
    ///
    /// - `self`: the keys.
    /// - `key`: the key.
    /// - Returns: handled for a motion key.
    fn press(self: *Self, key: views.Key) views.KeyPressResult {
        var current: ?usize = null;
        for (self.rows, 0..) |row, index| {
            if (row.modifiers.a11y_traits.is_selected) current = index;
        }
        const next = views.RowMotion.target(key, current, self.rows.len, self.rows.len) orelse return .ignored;
        if (current == null or next != current.?) if (self.rows[next].modifiers.on_tap) |tap| tap.call();
        return .handled;
    }
};

/// The checkmark's column: its glyph's size and the room it leaves before
/// the content, so every row's content lines up whether checked or not.
const check_size: f32 = 13;

/// The column's width.
const check_column: f32 = 20;

/// The row's side padding.
const side_inset: f32 = 12;

/// The row's padding above and below its content.
const row_inset: f32 = 9;

/// One option of a `CheckList`: `content` (a title, or a title over a line
/// of detail) after a checkmark column, the mark drawn while `checked`, the
/// whole row's width filled under the pointer, a tap anywhere on it calling
/// `on_tap`.
///
/// - `content`: what the option is.
/// - `checked`: it is the chosen one.
/// - `on_tap`: what choosing it does (the app moves the mark).
/// - Returns: the row.
pub fn CheckRow(content: views.View, checked: bool, on_tap: views.Callback) views.View {
    const tokens = views.BuildScope.shared().tokens();
    const mark = if (checked) views.Icon(.check, check_size, tokens.label) else views.Empty();
    const row = views.HStack(.{ mark.frameWidth(check_column).frameAlign(.leading), content, views.Spacer() })
        .spacing(0)
        .paddingInsets(.{ .top = row_inset, .leading = side_inset, .bottom = row_inset, .trailing = side_inset })
        .frameMaxWidth()
        .hoverFill(tokens.hover)
        .onTapGesture(on_tap);
    return if (checked) row.accessibilityAddTraits(.{ .is_selected = true }) else row;
}

/// The group a choice's `CheckRow`s sit in: rounded, on a ground a shade off
/// the panel's, a hairline between each two rows, inset past the checkmark
/// column as macOS insets it. It takes the keyboard focus on a press or
/// Tab, and the arrows, Home and End then choose an option.
///
/// - `rows`: the options (`CheckRow`s), in order.
/// - Returns: the group, as wide as it is given.
pub fn CheckList(rows: []const views.View) views.View {
    const tokens = views.BuildScope.shared().tokens();
    const allocator = views.BuildScope.shared().allocator();
    const row_views = allocator.alloc(views.View, if (rows.len == 0) 0 else rows.len * 2 - 1) catch @panic("oom");
    for (rows, 0..) |row, index| {
        if (index > 0) row_views[index * 2 - 1] = views.Divider().paddingInsets(.{ .leading = side_inset + check_column });
        row_views[index * 2] = row;
    }
    const keys = allocator.create(CheckListKeys) catch @panic("oom");
    keys.* = .{ .rows = allocator.dupe(views.View, rows) catch @panic("oom") };
    return views.StackBuilder.fromSlice(.vertical, 0, .leading, row_views)
        .frameMaxWidth()
        .background(tokens.hover)
        .cornerRadius(8)
        .clipped()
        .focusable(true)
        .focusEffectDisabled(true)
        .onKeyPress(views.KeyPressCallback.init(CheckListKeys, keys, CheckListKeys.press));
}

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    // Nothing here does I/O to trace.
    _ = log;
}

test "a check list marks the chosen row and takes a tap anywhere across a row" {
    const window = try views.TestWindow.create(std.testing.allocator);
    defer window.destroy();
    const Probe = struct {
        const Self = @This();
        chosen: usize = 1,
        /// Moves the mark.
        ///
        /// - `self`: the probe.
        /// - `index`: the row tapped.
        fn choose(self: *Self, index: usize) void {
            self.chosen = index;
        }
    };
    var probe: Probe = .{};
    for (0..2) |_| {
        window.begin(renderer.MacosTheme.light);
        const rows = [_]views.View{
            CheckRow(views.Text("SSH"), probe.chosen == 0, views.Callback.tagged(Probe, &probe, Probe.choose, 0)),
            CheckRow(views.Text("HTTPS"), probe.chosen == 1, views.Callback.tagged(Probe, &probe, Probe.choose, 1)),
        };
        const view = CheckList(&rows);
        window.end();
        var frame = try window.render(view, 300, 100);
        defer frame.deinit();
        // The rows' tap regions, in order; only the chosen one carries the
        // mark: dark ink in its checkmark column.
        try std.testing.expectEqual(2, window.hits.items.len);
        for (window.hits.items, 0..) |region, index| {
            var dark = false;
            const top: usize = @intFromFloat(region.rect.y);
            const bottom: usize = @intFromFloat(region.rect.maxY());
            for (14..30) |x| for (top..bottom) |y| if (frame.at(@intCast(x), @intCast(y)).r < 0.5) {
                dark = true;
            };
            try std.testing.expectEqual(index == probe.chosen, dark);
        }
        // A tap at the far right of the first row, past its text, chooses it.
        const first = window.hits.items[0].rect;
        if (probe.chosen == 1) try std.testing.expect(window.tap(.{ .x = first.maxX() - 4, .y = first.midY() }));
    }
    try std.testing.expectEqual(0, probe.chosen);
    // A press gives it the keys: ↓ chooses the next option, Home the first.
    const focus = views.Focus.shared();
    defer focus.clear();
    _ = window.press(.{ .x = 100, .y = 10 });
    try std.testing.expect(window.key(.{ .name = .down }));
    try std.testing.expectEqual(1, probe.chosen);
}
