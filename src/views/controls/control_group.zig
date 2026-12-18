//! A group of related controls in one pill (SwiftUI's `ControlGroup`), as a
//! toolbar or a format bar clusters them: icon buttons, toggles and one-of
//! choices, or any other view (a menu `Picker`, a `Stepper`).

// View constructors are PascalCase functions, as in SwiftUI.
// zlint-disable case-convention

const std = @import("std");
const log = std.log.scoped(.ziggui_control_group);
const mod = @import("module.zig");
const views = @import("../module.zig");
const renderer = @import("renderer");

/// What a `ControlToggle`'s tap flips: its binding, kept in the build arena.
const ToggleContext = struct {
    const Self = @This();

    /// The flag the toggle shows and flips.
    binding: renderer.Binding(bool),

    /// Flips the binding; the toggle's callback.
    ///
    /// - `context`: the toggle's `ToggleContext`.
    fn apply(context: ?*anyopaque) void {
        const self: *Self = @ptrCast(@alignCast(context.?));
        self.binding.set(!self.binding.get());
    }
};

/// The cells a group is made of: one icon item, and the pill's shape.
const Cells = struct {
    const Self = @This();

    /// One icon item: a borderless glyph in a fixed cell, its title the hover
    /// hint and accessibility label; on, it sits on the accent.
    ///
    /// - `icon`: the glyph.
    /// - `title`: what the item does.
    /// - `action`: what a tap calls.
    /// - `on`: a toggle that is on, or the selected choice.
    /// - Returns: the item.
    fn item(icon: renderer.IconName, title: []const u8, action: views.Callback, on: bool) views.View {
        const base = views.IconButton(icon, Self.iconSize(), action)
            .buttonStyle(.accessoryBar)
            .frame(Self.itemWidth(), Self.itemHeight())
            .help(title)
            .accessibilityLabel(title);
        if (!on) return base;
        const tokens = views.BuildScope.shared().tokens();
        return base
            .foregroundStyle(tokens.on_accent)
            .background(tokens.accent)
            .cornerRadius(Self.itemRadius())
            .accessibilityAddTraits(.{ .is_selected = true });
    }

    /// An item's corner radius: a capsule in a capsule, else the group's
    /// own, its cells flush with it (`inset`).
    ///
    /// - Returns: the radius, in points.
    fn itemRadius() f32 {
        return views.BuildScope.shared().theme().metrics.control_group_corner_radius orelse views.ControlMetrics.control_item_height / 2;
    }

    /// The room between the pill and its items: `control_group_inset` in a
    /// capsule (Liquid Glass's, a smaller capsule inside it), none in a
    /// rounded rectangle, whose cells reach its edges as TextEdit's format
    /// bar draws them, a chosen one filling its cell.
    ///
    /// - Returns: the inset, in points.
    fn inset() f32 {
        return if (views.BuildScope.shared().theme().metrics.control_group_corner_radius == null) views.ControlMetrics.control_group_inset else 0;
    }

    /// An item's cell height: the theme's group height
    /// (`Metrics.control_group_height`) inside its inset.
    ///
    /// - Returns: the height, in points.
    fn itemHeight() f32 {
        return views.BuildScope.shared().theme().metrics.control_group_height - 2 * Self.inset();
    }

    /// An icon item's cell width: `control_item_width` in a capsule, a square
    /// cell in a rounded rectangle, as TextEdit's are.
    ///
    /// - Returns: the width, in points.
    fn itemWidth() f32 {
        return if (Self.inset() != 0) views.ControlMetrics.control_item_width else Self.itemHeight();
    }

    /// An icon item's glyph: `control_item_icon`, smaller in a cell too
    /// short for it, at six tenths of the cell.
    ///
    /// - Returns: the size, in points.
    fn iconSize() f32 {
        return @min(views.ControlMetrics.control_item_icon, @round(Self.itemHeight() * 0.6));
    }

    /// A divider's height: `control_divider_height`, shorter in a cell too
    /// short for it, at six tenths of the cell.
    ///
    /// - Returns: the height, in points.
    fn dividerHeight() f32 {
        return @min(views.ControlMetrics.control_divider_height, @round(Self.itemHeight() * 0.6));
    }

    /// An item as its cell holds it: an icon item as it is; any other view (a
    /// menu `Picker`, a `Stepper`) in a group with no inset given the inset's
    /// room at its ends twice over, so its title clears the group's edge.
    ///
    /// - `content`: the item.
    /// - Returns: the cell's view.
    fn cell(content: views.View) views.View {
        if (Self.inset() != 0 or content.kind == .iconButton) return content;
        const side = 2 * views.ControlMetrics.control_group_inset;
        return views.StackBuilder.make(.horizontal, 0, .center, .{content}).paddingInsets(.{ .leading = side, .trailing = side });
    }

    /// A number naming a toggle's or choice's callback from frame to frame:
    /// its context is made again each frame, its binding's is not. The title
    /// tells apart items whose bindings share a context (one owner's flags).
    ///
    /// - `binding_context`: the item's binding's context, the same each frame.
    /// - `value`: what a choice sets its binding to; -1 for a toggle.
    /// - `title`: the item's title.
    /// - Returns: the number.
    fn identity(binding_context: *anyopaque, value: i64, title: []const u8) u64 {
        var hasher = std.hash.Wyhash.init(0xc0_6e);
        hasher.update(std.mem.asBytes(&binding_context));
        hasher.update(std.mem.asBytes(&value));
        hasher.update(title);
        return hasher.final();
    }
};

/// A pill around related controls (SwiftUI's `ControlGroup`): the items side by
/// side on the theme's glass — a capsule, its items `control_item_height` tall
/// inside `control_group_inset`, or the family's rounded rectangle
/// (`Metrics.control_group_corner_radius`), its items reaching its edges.
/// A menu `Picker` in a group draws no ground of its own.
///
/// - `options`: dividers between items.
/// - `content`: the items: `ControlButton`, `ControlToggle`, `ControlChoice`, or
///   any view; a tuple literal or a slice.
/// - Returns: the group.
pub fn ControlGroup(options: mod.ControlGroupOptions, content: anytype) views.View {
    const items = views.StackBuilder.toViews(content);
    const count = if (options.dividers and items.len > 1) 2 * items.len - 1 else items.len;
    const cells = views.BuildScope.shared().allocator().alloc(views.View, count) catch @panic("oom");
    var index: usize = 0;
    for (items, 0..) |item, position| {
        if (options.dividers and position > 0) {
            cells[index] = views.VDivider().frameHeight(Cells.dividerHeight());
            index += 1;
        }
        cells[index] = Cells.cell(item).frameHeight(Cells.itemHeight());
        index += 1;
    }

    const group = views.StackBuilder.fromSlice(.horizontal, views.ControlMetrics.control_group_spacing, .center, cells)
        .padding(Cells.inset())
        .buttonStyle(.borderless)
        .glassEffect();
    const radius = views.BuildScope.shared().theme().metrics.control_group_corner_radius orelse return group;
    return group.cornerRadius(radius);
}

/// An icon button in a `ControlGroup`: `action` on a tap; `.disabled()` greys it.
///
/// - `icon`: the glyph.
/// - `title`: what it does: its hover hint and accessibility label.
/// - `action`: what a tap calls.
/// - Returns: the item.
pub fn ControlButton(icon: renderer.IconName, title: []const u8, action: views.Callback) views.View {
    return Cells.item(icon, title, action, false);
}

/// An on/off icon in a `ControlGroup` (TextEdit's bold): a tap flips `binding`,
/// and while it is on the icon sits on the accent.
///
/// - `icon`: the glyph.
/// - `title`: what it turns on: its hover hint and accessibility label.
/// - `binding`: the flag.
/// - Returns: the item.
pub fn ControlToggle(icon: renderer.IconName, title: []const u8, binding: renderer.Binding(bool)) views.View {
    const context = views.BuildScope.shared().allocator().create(ToggleContext) catch @panic("oom");
    context.* = .{ .binding = binding };
    var action = views.Callback{ .context = context, .function = ToggleContext.apply };
    action.identity = Cells.identity(binding.context, -1, title);
    return Cells.item(icon, title, action, binding.get());
}

/// One of several icons in a `ControlGroup` (TextEdit's alignment): a tap sets
/// `binding` to `value`, and the one whose value it holds sits on the accent.
///
/// - `icon`: the glyph.
/// - `title`: what it chooses: its hover hint and accessibility label.
/// - `binding`: the choice.
/// - `value`: what this item sets it to.
/// - Returns: the item.
pub fn ControlChoice(icon: renderer.IconName, title: []const u8, binding: renderer.Binding(i64), value: i64) views.View {
    var action = views.Callback.select(binding, value);
    action.identity = Cells.identity(binding.context, value, title);
    return Cells.item(icon, title, action, binding.get() == value);
}

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    // Nothing here does I/O to trace.
    _ = log;
}

/// Counts the taps a test's buttons get.
const Taps = struct {
    const Self = @This();

    /// How many taps.
    count: usize = 0,

    /// One more tap.
    ///
    /// - `self`: the counter.
    fn tapped(self: *Self) void {
        self.count += 1;
    }
};

test "a control group draws its pill, calls a button's action, and ignores a disabled one" {
    const window = try views.TestWindow.create(std.testing.allocator);
    defer window.destroy();
    var taps = Taps{};

    window.begin(renderer.MacosTheme.light);
    const bar = views.HStack(.{
        ControlGroup(.{}, .{
            ControlButton(.refreshCw, "Refresh", views.Callback.init(Taps, &taps, Taps.tapped)),
            ControlButton(.camera, "Screenshot", views.Callback.init(Taps, &taps, Taps.tapped)).disabled(true),
        }),
        views.Spacer(),
    });
    window.end();
    var frame = try window.render(bar, 300, 40);
    defer frame.deinit();

    // Two 32pt cells, a 2pt gap and the 4pt inset: the pill ends near x = 74;
    // the window's white ground shows beyond it.
    const inset = views.ControlMetrics.control_group_inset;
    const first = inset + views.ControlMetrics.control_item_width / 2;
    const second = first + views.ControlMetrics.control_item_width + views.ControlMetrics.control_group_spacing;
    try std.testing.expect(frame.at(200, 20).r > 0.99);
    try std.testing.expect(frame.at(@intFromFloat(inset + 1), 20).r < 0.99);

    try std.testing.expect(window.tap(.{ .x = first, .y = 20 }));
    try std.testing.expectEqual(@as(usize, 1), taps.count);
    _ = window.tap(.{ .x = second, .y = 20 });
    try std.testing.expectEqual(@as(usize, 1), taps.count);
}

test "a control toggle flips its binding and sits on the accent while on" {
    const window = try views.TestWindow.create(std.testing.allocator);
    defer window.destroy();
    var bold = renderer.State(bool).init(std.testing.allocator, false);
    defer bold.deinit();
    const theme = renderer.MacosTheme.light;
    const center = views.ControlMetrics.control_group_inset + views.ControlMetrics.control_item_width / 2;

    window.begin(theme);
    const off = views.HStack(.{ ControlGroup(.{}, .{ControlToggle(.bold, "Bold", bold.binding())}), views.Spacer() });
    window.end();
    var before = try window.render(off, 200, 40);
    defer before.deinit();
    try std.testing.expect(window.tap(.{ .x = center, .y = 20 }));
    try std.testing.expect(bold.get());

    window.begin(theme);
    const on = views.HStack(.{ ControlGroup(.{}, .{ControlToggle(.bold, "Bold", bold.binding())}), views.Spacer() });
    window.end();
    var after = try window.render(on, 200, 40);
    defer after.deinit();
    // Off the glyph, inside the cell: the glass before, the accent after.
    const corner = after.at(@intFromFloat(center - 10), 12);
    try std.testing.expect(@abs(corner.b - theme.colors.accent.b) < 0.05 and @abs(corner.r - theme.colors.accent.r) < 0.05);
    try std.testing.expect(@abs(before.at(@intFromFloat(center - 10), 12).b - theme.colors.accent.b) > 0.05 or @abs(before.at(@intFromFloat(center - 10), 12).r - theme.colors.accent.r) > 0.05);
}

test "a control choice sets its value and only the chosen one is selected" {
    const window = try views.TestWindow.create(std.testing.allocator);
    defer window.destroy();
    var alignment = renderer.State(i64).init(std.testing.allocator, 0);
    defer alignment.deinit();

    window.begin(renderer.MacosTheme.light);
    const left = ControlChoice(.alignLeft, "Left", alignment.binding(), 0);
    const right = ControlChoice(.alignRight, "Right", alignment.binding(), 1);
    const bar = views.HStack(.{ ControlGroup(.{ .dividers = true }, .{ left, right }), views.Spacer() });
    window.end();
    try std.testing.expect(left.modifiers.a11y_traits.is_selected);
    try std.testing.expect(!right.modifiers.a11y_traits.is_selected);
    try std.testing.expectEqualStrings("Right", right.modifiers.help);

    var frame = try window.render(bar, 200, 40);
    defer frame.deinit();
    // The second cell sits past the first, its divider and two gaps.
    const second = views.ControlMetrics.control_group_inset + views.ControlMetrics.control_item_width * 1.5 + 2 * views.ControlMetrics.control_group_spacing + 1;
    try std.testing.expect(window.tap(.{ .x = second, .y = 20 }));
    try std.testing.expectEqual(@as(i64, 1), alignment.get());
}

test "a control group is a capsule under Liquid Glass and the family's rounded rectangle elsewhere" {
    const window = try views.TestWindow.create(std.testing.allocator);
    defer window.destroy();
    var taps = Taps{};

    window.begin(renderer.MacosTheme.light);
    const glass = ControlGroup(.{}, .{ControlButton(.camera, "Screenshot", views.Callback.init(Taps, &taps, Taps.tapped))});
    window.end();
    try std.testing.expectEqual(@as(f32, 0), glass.modifiers.corner_radius);

    window.begin(renderer.MacosTheme.flat_light);
    const flat = ControlGroup(.{}, .{ControlButton(.camera, "Screenshot", views.Callback.init(Taps, &taps, Taps.tapped))});
    window.end();
    try std.testing.expectEqual(renderer.MacosTheme.flat_light.metrics.control_group_corner_radius.?, flat.modifiers.corner_radius);
}

test "a rounded control group's cells reach its edges, a chosen one filling its cell" {
    const window = try views.TestWindow.create(std.testing.allocator);
    defer window.destroy();
    var alignment = renderer.State(i64).init(std.testing.allocator, 0);
    defer alignment.deinit();
    const theme = renderer.MacosTheme.flat_light;

    window.begin(theme);
    const bar = views.HStack(.{ ControlGroup(.{}, .{ControlChoice(.alignLeft, "Left", alignment.binding(), 0)}), views.Spacer() });
    window.end();
    var frame = try window.render(bar, 200, 40);
    defer frame.deinit();
    // Two points in from the group's leading edge, at mid-height: the accent,
    // where a capsule's inset would leave the glass.
    const height = theme.metrics.control_group_height;
    const top = (40 - height) / 2;
    const edge = frame.at(3, @intFromFloat(top + height / 2));
    try std.testing.expect(@abs(edge.b - theme.colors.accent.b) < 0.05 and @abs(edge.r - theme.colors.accent.r) < 0.05);
}
