//! An app's settings, as SwiftUI's `Settings` scene draws a `TabView` on
//! macOS: the selected page's title, a toolbar of tabs (a symbol over each
//! title), and the selected page below.

// View constructors are PascalCase functions, as in SwiftUI.
// zlint-disable case-convention

const std = @import("std");
const log = std.log.scoped(.ziggui_settings);
const views = @import("../module.zig");
const renderer = @import("renderer");

/// Builds the settings toolbar's tabs.
const SettingsToolbar = struct {
    const Self = @This();

    /// One tab: its symbol over its title, in the accent while selected on a
    /// rounded ground, lit under the pointer otherwise, with its hint; in an
    /// inactive window (`ToolbarTabLook.follows_key`), dimmed.
    ///
    /// - `tab`: the tab.
    /// - `index`: its index.
    /// - `selected`: whether it is the one shown.
    /// - `selection`: the selected tab's index, set by a tap.
    /// - `active`: whether the band draws its key-window look.
    /// - Returns: the tab's button.
    fn tabButton(tab: views.Tab, index: usize, selected: bool, selection: renderer.Binding(i64), active: bool) views.View {
        const scope = views.BuildScope.shared();
        const tokens = scope.tokens();
        const look = scope.theme().toolbar_tab;
        const color = if (!selected or !active) tokens.secondary_label else if (look.tinted) tokens.accent else tokens.label;
        const title_color = if (!selected and !active) tokens.tertiary_label else color;
        var button = views.VStack(.{
            if (tab.icon) |icon| views.Icon(icon, 22, color) else views.Empty(),
            views.Text(tab.label).font(.subheadline).foregroundStyle(title_color),
        }).spacing(look.icon_label_gap)
            .paddingInsets(.{ .top = look.padding_top, .leading = look.padding_x, .bottom = look.padding_bottom, .trailing = look.padding_x })
            .frameMinWidth(look.min_width)
            .cornerRadius(look.corner_radius)
            .onTapGesture(views.Callback.select(selection, @intCast(index)))
            .help(tab.help);
        // An inactive window's highlight is fainter (sampled: white at 0.03 on dark).
        const highlight = if (active) tokens.quaternary_fill else tokens.quaternary_fill.withAlpha(0.03);
        button = if (selected) button.background(highlight) else button.hoverFill(tokens.hover);
        return button;
    }

    /// A page that scrolls under the toolbar where the window gives the view
    /// a height, and shows whole where nothing does (a sheet sized to its
    /// content, a card).
    ///
    /// - `page`: the page.
    /// - Returns: the scroll view.
    fn scrollingPage(page: views.View) views.View {
        var scroll = views.ScrollView(page);
        scroll.kind.scrollState.fits_content = true;
        return scroll.frameMaxWidth().frameMaxHeight();
    }
};

/// An app's settings, as SwiftUI's `Settings { TabView { … } }` draws on
/// macOS: the selected tab's title over a toolbar of `tabs` (each its `icon`
/// over its `label`, the selected one in the accent), a divider, and the
/// selected tab's content (usually a `Form`) below. A theme whose
/// `ToolbarTabLook.follows_key` draws the band as macOS 26 does: in the
/// window's own color with no divider while the window is key
/// (`BuildScope.isKeyWindow`), dimmed on the bar color otherwise. The view fills its
/// window, the toolbar pinned to the top: a tab's content scrolls under it,
/// or, given `.frameMaxHeight()`, fills the rest of the window itself; a tab
/// marked `edge_to_edge` lays out its own margins. Present it in a sheet
/// (`.sheet`) at the width the app chooses, as SwiftUI's `.frame(width:)`.
///
/// - `selection`: the selected tab's index; app-owned, clamped to the tabs.
/// - `tabs`: the pages.
/// - Returns: the settings view.
pub fn Settings(selection: renderer.Binding(i64), tabs: []const views.Tab) views.View {
    const scope = views.BuildScope.shared();
    const tokens = scope.tokens();
    if (tabs.len == 0) return views.Empty();
    const last: i64 = @intCast(tabs.len - 1);
    const shown: usize = @intCast(std.math.clamp(selection.get(), 0, last));
    const look = scope.theme().toolbar_tab;
    const active = !look.follows_key or scope.isKeyWindow();
    // Key, a `follows_key` band blends into the window, its hairline unseen.
    const blends = look.follows_key and active;
    const buttons = scope.allocator().alloc(views.View, tabs.len) catch @panic("oom");
    for (tabs, buttons, 0..) |tab, *button, index| button.* = SettingsToolbar.tabButton(tab, index, index == shown, selection, active);
    const toolbar = views.VStack(.{
        views.Text(tabs[shown].label).font(.headline).foregroundStyle(if (active) tokens.secondary_label else tokens.tertiary_label),
        views.StackBuilder.fromSlice(.horizontal, look.spacing, .center, buttons),
    }).spacing(look.title_gap)
        .paddingInsets(.{ .top = look.band_top, .bottom = look.band_bottom })
        .frameMaxWidth()
        .background(if (blends) scope.theme().colors.window_background else tokens.bar_background);
    // The page under the toolbar, pinned to it: a page that fills its height
    // (`.frameMaxHeight()`, a split view) takes the rest of the window as it
    // is; any other scrolls from the top, so the toolbar stays put as tabs of
    // different heights are chosen.
    const content = tabs[shown].content;
    const fills = if (content.modifiers.frame) |frame| if (frame.max_height) |max| std.math.isInf(max) else false else false;
    const margins: renderer.EdgeInsets = if (tabs[shown].edge_to_edge) .{} else .{ .top = look.page_top, .leading = 20, .bottom = 20, .trailing = 20 };
    const page = views.StackBuilder.make(.vertical, 0, .leading, .{content}).paddingInsets(margins).frameMaxWidth();
    return views.VStack(.{
        toolbar,
        if (blends) views.Divider().opacity(0) else views.Divider(),
        if (fills) page.frameMaxHeight() else SettingsToolbar.scrollingPage(page),
    }).spacing(0).frameMaxWidth().frameMaxHeight();
}

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    // Nothing here does I/O to trace.
    _ = log;
}

test "settings shows the selected tab's page, and a tap on another tab selects it" {
    const window = try views.TestWindow.create(std.testing.allocator);
    defer window.destroy();
    var selection = renderer.State(i64).init(std.testing.allocator, 0);
    defer selection.deinit();
    window.begin(renderer.MacosTheme.light);
    const tabs = [_]views.Tab{
        .{ .label = "General", .icon = .settings, .content = views.Text("general page") },
        .{ .label = "Advanced", .icon = .slidersHorizontal, .content = views.Text("advanced page") },
    };
    const view = Settings(selection.binding(), &tabs);
    window.end();
    // Title, toolbar, divider, then the first tab's page, scrolling.
    try std.testing.expectEqualStrings("general page", view.kind.stack.children[2].kind.scrollState.content.kind.stack.children[0].kind.text.string);
    var frame = try window.render(view, 400, 200);
    defer frame.deinit();
    // The tab buttons are the only tap regions; the second is the rightmost.
    var second: ?renderer.Rect = null;
    for (window.hits.items) |hit| {
        if (second == null or hit.rect.x > second.?.x) second = hit.rect;
    }
    try std.testing.expect(window.tap(.{ .x = second.?.midX(), .y = second.?.midY() }));
    try std.testing.expectEqual(@as(i64, 1), selection.get());
}

test "a settings tab offers its hint under the pointer" {
    const window = try views.TestWindow.create(std.testing.allocator);
    defer window.destroy();
    var selection = renderer.State(i64).init(std.testing.allocator, 0);
    defer selection.deinit();
    window.begin(renderer.MacosTheme.light);
    const tabs = [_]views.Tab{
        .{ .label = "General", .icon = .settings, .content = views.Text("general page"), .help = "Startup and appearance" },
        .{ .label = "Advanced", .icon = .slidersHorizontal, .content = views.Text("advanced page") },
    };
    const view = Settings(selection.binding(), &tabs);
    window.end();
    var first_frame = try window.render(view, 400, 200);
    first_frame.deinit();
    // The tab buttons are the only tap regions; the first is the leftmost.
    var first: ?renderer.Rect = null;
    for (window.hits.items) |hit| {
        if (first == null or hit.rect.x < first.?.x) first = hit.rect;
    }
    window.hover_point = .{ .x = first.?.midX(), .y = first.?.midY() };
    defer window.hover_point = null;
    var frame = try window.render(view, 400, 200);
    defer frame.deinit();
    try std.testing.expectEqualStrings("Startup and appearance", views.HelpTip.shared().offer_now.?.text);
}

/// The toolbar's place, for the pinning test.
const PinProbe = struct {
    const Self = @This();

    /// The tab buttons' top edge with `selected` shown: the highest tap region.
    ///
    /// - `selected`: the tab shown.
    /// - Returns: the top; propagates allocation failure.
    fn toolbarTop(selected: i64) !f32 {
        const window = try views.TestWindow.create(std.testing.allocator);
        defer window.destroy();
        var selection = renderer.State(i64).init(std.testing.allocator, selected);
        defer selection.deinit();
        window.begin(renderer.MacosTheme.light);
        const tabs = [_]views.Tab{
            .{ .label = "Short", .icon = .settings, .content = views.Text("one line") },
            .{ .label = "Tall", .icon = .slidersHorizontal, .content = views.VStack(.{ views.Text("a"), views.Text("b"), views.Text("c"), views.Text("d"), views.Text("e") }).spacing(20) },
            .{ .label = "Split", .icon = .columns, .content = views.Text("fills").frameMaxHeight() },
        };
        const view = Settings(selection.binding(), &tabs);
        window.end();
        var frame = try window.render(view, 400, 400);
        defer frame.deinit();
        var top: f32 = std.math.inf(f32);
        for (window.hits.items) |hit| top = @min(top, hit.rect.y);
        return top;
    }
};

test "an edge-to-edge settings page reaches the window's sides" {
    const window = try views.TestWindow.create(std.testing.allocator);
    defer window.destroy();
    var selection = renderer.State(i64).init(std.testing.allocator, 0);
    defer selection.deinit();
    for ([_]bool{ false, true }) |edge| {
        window.begin(renderer.MacosTheme.light);
        const tabs = [_]views.Tab{.{ .label = "Split", .icon = .columns, .content = views.Rectangle(renderer.Color.black).frameMaxWidth().frameMaxHeight(), .edge_to_edge = edge }};
        const view = Settings(selection.binding(), &tabs);
        window.end();
        var frame = try window.render(view, 300, 300);
        defer frame.deinit();
        // Inset, the page's margin shows the window; edge to edge, the page itself.
        try std.testing.expectEqual(edge, frame.at(4, 290).r < 0.1);
    }
}

test "settings keeps its toolbar at the top whichever tab is shown" {
    const short = try PinProbe.toolbarTop(0);
    try std.testing.expect(short < 60);
    try std.testing.expectEqual(short, try PinProbe.toolbarTop(1));
    try std.testing.expectEqual(short, try PinProbe.toolbarTop(2));
}

/// The band's top-left pixel and the selected tab's title color, for the key-state test.
const KeyProbe = struct {
    const Self = @This();

    /// The band's ground at its top-left corner with the window `key` or not,
    /// in flat macOS dark.
    ///
    /// - `key`: whether the window takes the keyboard.
    /// - Returns: the pixel; propagates allocation failure.
    fn bandPixel(key: bool) !renderer.Color {
        const window = try views.TestWindow.create(std.testing.allocator);
        defer window.destroy();
        var selection = renderer.State(i64).init(std.testing.allocator, 0);
        defer selection.deinit();
        const theme = renderer.MacosTheme.flat_dark;
        window.begin(theme);
        views.BuildScope.shared().setKeyWindow(key);
        defer views.BuildScope.shared().setKeyWindow(true);
        const tabs = [_]views.Tab{.{ .label = "General", .icon = .settings, .content = views.Text("page") }};
        const view = Settings(selection.binding(), &tabs);
        window.end();
        var frame = try window.render(view, 200, 160);
        defer frame.deinit();
        return frame.at(2, 2);
    }
};

test "a flat macOS settings band blends into a key window and takes the bar color in an inactive one" {
    const key = try KeyProbe.bandPixel(true);
    const inactive = try KeyProbe.bandPixel(false);
    try std.testing.expect(key.approxEql(renderer.MacosTheme.flat_dark.colors.window_background, 0.01));
    try std.testing.expect(!inactive.approxEql(key, 0.01));
}

test "settings offered no height shows its page whole, and fills a height it is given" {
    const window = try views.TestWindow.create(std.testing.allocator);
    defer window.destroy();
    var selection = renderer.State(i64).init(std.testing.allocator, 0);
    defer selection.deinit();
    window.begin(renderer.MacosTheme.light);
    const page = views.VStack(.{ views.Text("a"), views.Text("b"), views.Text("c"), views.Text("d"), views.Text("e"), views.Text("f") }).spacing(40);
    const tabs = [_]views.Tab{.{ .label = "Tall", .icon = .settings, .content = page }};
    const view = Settings(selection.binding(), &tabs);
    window.end();
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    var context = views.Context.init(window.theme, &window.cache, arena.allocator(), &window.hits);
    context.icon_cache = &window.icon_cache;
    // In a sheet or card sized to its content: the toolbar, then the whole
    // page, not a scroll view's 200 points.
    const page_height = (try views.ViewRenderer.measure(&context, page, .{ .width = 400, .height = null })).height;
    try std.testing.expect(page_height > 200);
    const whole = try views.ViewRenderer.measure(&context, view, .{ .width = 400, .height = null });
    try std.testing.expect(whole.height > page_height);
    // In a window: as tall as the window, the page scrolling under the toolbar.
    const filled = try views.ViewRenderer.measure(&context, view, .{ .width = 400, .height = 300 });
    try std.testing.expectEqual(@as(f32, 300), filled.height);
}
