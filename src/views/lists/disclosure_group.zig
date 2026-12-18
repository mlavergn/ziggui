//! A header with a chevron that folds content away under it, as SwiftUI's
//! `DisclosureGroup`: a tool call or a thought in a transcript, a section of
//! settings, a group in a list.

// View constructors are PascalCase functions, as in SwiftUI.
// zlint-disable case-convention

const std = @import("std");
const log = std.log.scoped(.ziggui_disclosure_group);
const views = @import("../module.zig");
const renderer = @import("renderer");

/// A disclosure group's keys while its header has the keyboard focus, in
/// the build arena: → unfolds it, ← folds it, Space folds or unfolds it.
const DisclosureKeys = struct {
    const Self = @This();

    /// Whether the content shows.
    expanded: bool,
    /// What folds or unfolds it.
    on_toggle: views.Callback,

    /// Folds or unfolds the group for →, ← or Space.
    ///
    /// - `self`: the keys.
    /// - `key`: the key.
    /// - Returns: handled for those keys.
    fn press(self: *Self, key: views.Key) views.KeyPressResult {
        if (key.command or key.alt or key.control or key.shift) return .ignored;
        const name = key.name orelse return .ignored;
        const toggles = switch (name) {
            .right => !self.expanded,
            .left => self.expanded,
            .space => true,
            else => return .ignored,
        };
        if (toggles) {
            self.on_toggle.call();
            // A second key before the next frame sees the group as this one left it.
            self.expanded = !self.expanded;
        }
        return .handled;
    }
};

/// The one header row and fold both disclosure groups are built from.
const Disclosure = struct {
    const Self = @This();

    /// A disclosure group: its tappable header row (chevron, header, space,
    /// and the accessory when there is one), with the content under it while
    /// expanded. A press on the header gives it the keyboard focus, its
    /// chevron in the accent then: → unfolds the group, ← folds it, Space
    /// does either (`DisclosureKeys`).
    ///
    /// - `header`: the always-shown label.
    /// - `accessory`: what sits at the row's trailing edge, or null for none.
    /// - `expanded`: whether `content` shows.
    /// - `on_toggle`: called when the header row is tapped.
    /// - `content`: what unfolds under the row.
    /// - Returns: the row alone, or the row over the content.
    fn group(header: views.View, accessory: ?views.View, expanded: bool, on_toggle: views.Callback, content: views.View) views.View {
        const scope = views.BuildScope.shared();
        const tokens = scope.tokens();
        // Named by its toggle, so two groups over one app's state stay apart.
        // Its toggle names it: a `Callback.tagged` one by its tag, made again each frame.
        const id = on_toggle.stableId();
        const focused = views.Focus.shared().isFocusedView(id, scope.window);
        const chevron = views.Icon(if (expanded) .chevronDown else .chevronRight, 12, if (focused) tokens.accent else tokens.secondary_label);
        const row_stack = if (accessory) |trailing|
            views.HStack(.{ chevron, header, views.Spacer(), trailing })
        else
            views.HStack(.{ chevron, header, views.Spacer() });
        const keys = scope.allocator().create(DisclosureKeys) catch @panic("oom");
        keys.* = .{ .expanded = expanded, .on_toggle = on_toggle };
        const row = row_stack.spacing(6).frameMaxWidth().onTapGesture(on_toggle)
            .focusable(true)
            .focusEffectDisabled(true)
            .id(id)
            .onKeyPress(views.KeyPressCallback.init(DisclosureKeys, keys, DisclosureKeys.press));
        if (!expanded) return row;
        return views.VStack(.{
            row,
            content.paddingInsets(.{ .leading = 18 }).frameMaxWidth().frameAlign(.leading),
        }).spacing(4).alignment(.leading).frameMaxWidth();
    }
};

/// A header with a chevron that shows `content` under it while `expanded`,
/// like SwiftUI's `DisclosureGroup`.
///
/// Tapping the header calls `on_toggle`, and the app flips what it keeps
/// (app-owned, like a `ScrollState`, so a list of them costs no `State`).
///
/// - `header`: the always-shown label.
/// - `expanded`: whether `content` shows.
/// - `on_toggle`: called when the header is tapped.
/// - `content`: what unfolds under the header.
/// - Returns: the group.
pub fn DisclosureGroup(header: views.View, expanded: bool, on_toggle: views.Callback, content: views.View) views.View {
    return Disclosure.group(header, null, expanded, on_toggle, content);
}

/// A `DisclosureGroup` with an accessory at the trailing end of its header
/// row, past the space the header leaves: a count, a badge, a status mark,
/// right-aligned however long the header is. A tap on it folds the group, as
/// one on the header does.
///
/// - `header`: the always-shown label.
/// - `accessory`: what sits at the row's trailing edge.
/// - `expanded`: whether `content` shows.
/// - `on_toggle`: called when the header row is tapped.
/// - `content`: what unfolds under the header.
/// - Returns: the group.
pub fn DisclosureGroupAccessory(header: views.View, accessory: views.View, expanded: bool, on_toggle: views.Callback, content: views.View) views.View {
    return Disclosure.group(header, accessory, expanded, on_toggle, content);
}

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    // Nothing here does I/O to trace.
    _ = log;
}

test "a disclosure group shows its content only while expanded" {
    const window = try views.TestWindow.create(std.testing.allocator);
    defer window.destroy();
    const Probe = struct {
        const Self = @This();
        /// A tap that does nothing.
        fn noop(_: ?*anyopaque) void {}
    };
    const callback: views.Callback = .{ .function = Probe.noop };
    window.begin(renderer.MacosTheme.light);
    defer window.end();
    const closed = DisclosureGroup(views.Text("ls"), false, callback, views.Text("a.txt"));
    const open = DisclosureGroup(views.Text("ls"), true, callback, views.Text("a.txt"));
    // Closed is the header row alone; open stacks the content under it.
    try std.testing.expect(closed.kind == .stack and closed.kind.stack.direction == .horizontal);
    try std.testing.expect(open.kind == .stack and open.kind.stack.direction == .vertical);
    try std.testing.expectEqual(@as(usize, 2), open.kind.stack.children.len);
}

test "a disclosure group's accessory sits at the trailing edge of its row" {
    const window = try views.TestWindow.create(std.testing.allocator);
    defer window.destroy();
    const Probe = struct {
        const Self = @This();
        /// A tap that does nothing.
        fn noop(_: ?*anyopaque) void {}
    };
    const callback: views.Callback = .{ .function = Probe.noop };
    window.begin(renderer.MacosTheme.light);
    const group = DisclosureGroupAccessory(views.Text("Steps"), views.Rectangle(renderer.Color.red).frame(10, 10), true, callback, views.Text("one"));
    window.end();
    // Open, it is the row over the content; the row ends with the accessory, past a spacer.
    try std.testing.expect(group.kind == .stack and group.kind.stack.direction == .vertical);
    var shot = try window.render(group, 200, 60);
    defer shot.deinit();
    // The accessory's red reaches the row's trailing edge, well clear of the header.
    var least_x: u32 = 200;
    var most_x: u32 = 0;
    for (0..60) |y| for (0..200) |x| {
        const pixel = shot.at(@intCast(x), @intCast(y));
        if (pixel.r > 0.9 and pixel.g < 0.1 and pixel.b < 0.1) {
            least_x = @min(least_x, @as(u32, @intCast(x)));
            most_x = @max(most_x, @as(u32, @intCast(x)));
        }
    };
    try std.testing.expect(most_x >= 195);
    try std.testing.expect(least_x >= 185);
}

test "a disclosure group's header takes the keys on a press: → unfolds, ← folds, Space does either" {
    const Probe = struct {
        const Self = @This();

        /// Whether the group is open.
        open: bool = false,

        /// Folds or unfolds it.
        ///
        /// - `self`: the probe.
        fn toggle(self: *Self) void {
            self.open = !self.open;
        }
    };
    const window = try views.TestWindow.create(std.testing.allocator);
    defer window.destroy();
    const focus = views.Focus.shared();
    defer focus.clear();
    var probe: Probe = .{};
    for (0..2) |round| {
        window.begin(renderer.MacosTheme.light);
        const view = DisclosureGroup(views.Text("Advanced"), probe.open, views.Callback.init(Probe, &probe, Probe.toggle), views.Text("More"));
        window.end();
        var frame = try window.render(view, 300, 100);
        frame.deinit();
        if (round == 0) {
            // The press opens it (its tap) and gives it the keys; ← folds it.
            const header = window.hits.items[0].rect;
            _ = window.press(.{ .x = header.midX(), .y = header.midY() });
            try std.testing.expect(probe.open);
            continue;
        }
        try std.testing.expect(window.key(.{ .name = .left }));
        try std.testing.expect(!probe.open);
        // A second ← before the next frame leaves it folded.
        try std.testing.expect(window.key(.{ .name = .left }));
        try std.testing.expect(!probe.open);
        try std.testing.expect(window.key(.{ .name = .space }));
        try std.testing.expect(probe.open);
    }
}
