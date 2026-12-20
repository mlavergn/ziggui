//! Navigation views: a master/detail split view and a route-stack push/pop
//! flow. All pure composition over the view primitives: "navigation" is just
//! mutating an app-owned `NavigationPath` that the per-frame body switches on.

// View constructors are PascalCase functions, as in SwiftUI.
// zlint-disable case-convention

const std = @import("std");
const log = std.log.scoped(.ziggui_navigation);
const mod = @import("module.zig");
const views = @import("../module.zig");
const renderer = @import("renderer");

/// What a `NavigationLink` tap pushes: a (NavigationPath, route) pair bound at build
/// time. Allocated in the per-frame build arena, which outlives the frame until
/// the next rebuild, so the hit region's callback can safely read it.
const NavigationPush = struct {
    const Self = @This();

    /// The stack the route is pushed onto.
    navigation: *mod.NavigationPath,

    /// The route pushed.
    route: i64,

    /// Pushes the route; a failed push is logged, the stack left as it was.
    ///
    /// - `context`: the `NavigationPush`.
    fn apply(context: ?*anyopaque) void {
        const self: *Self = @ptrCast(@alignCast(context.?));
        self.navigation.push(self.route) catch |err| log.err("navigation push failed [{any}]", .{err});
    }

    /// A list row that pushes `route` when tapped: the icon (when given) in
    /// the accent, the title, and a chevron at the trailing edge, the whole
    /// row hit-tested and highlighted under the pointer.
    ///
    /// - `icon`: the leading symbol, or null for none.
    /// - `label`: the row's title.
    /// - `route`: the route pushed.
    /// - `navigation`: the route stack; app-owned.
    /// - Returns: the row.
    fn row(icon: ?renderer.IconName, label: []const u8, route: i64, navigation: *mod.NavigationPath) views.View {
        const scope = views.BuildScope.shared();
        const tokens = scope.tokens();
        const push = scope.allocator().create(Self) catch @panic("oom");
        push.* = .{ .navigation = navigation, .route = route };
        return views.HStack(.{
            if (icon) |symbol| views.Icon(symbol, 16, tokens.accent) else views.Empty(),
            views.Text(label).foregroundStyle(tokens.label),
            views.Spacer(),
            views.Icon(.chevronRight, 14, tokens.tertiary_label),
        }).spacing(10)
            .padding(8)
            .frameMaxWidth()
            .hoverFill(tokens.hover)
            .cornerRadius(6)
            .onTapGesture(.{ .context = push, .function = Self.apply });
    }
};

/// The binding of a sidebar given no visibility: always shown.
const Always = struct {
    const Self = @This();

    /// What the binding points at: nothing it reads.
    var anchor: u8 = 0;

    /// A binding that reads true and ignores writes.
    ///
    /// - Returns: the binding.
    fn binding() renderer.Binding(bool) {
        return .{ .context = &anchor, .get_fn = Self.read, .set_fn = Self.write };
    }

    /// The binding's reader.
    ///
    /// - `context`: unused.
    /// - Returns: true.
    fn read(context: *anyopaque) bool {
        _ = context;
        return true;
    }

    /// The binding's writer: the sidebar stays.
    ///
    /// - `context`: unused.
    /// - `value`: unused.
    fn write(context: *anyopaque, value: bool) void {
        _ = context;
        _ = value;
    }
};

/// A two-column master/detail layout (SwiftUI's `NavigationSplitView`): the
/// `sidebar` as a drawer at the leading edge, then the `detail` filling the
/// rest. `options` carries SwiftUI's labeled arguments: `column_visibility`
/// shows and hides the sidebar (a `DrawerState`'s `visibilityBinding` slides
/// it and lets its edge be dragged), `style` draws it as a filled column or
/// an inset glass panel. The sidebar's widths are its
/// `.navigationSplitViewColumnWidth()` (`ColumnWidth.sidebar` without one).
/// For the macOS 26 look, fill the sidebar with a `Material` and put a
/// `List(.{ .style = .sidebar })` inside it; show its `DrawerToggle` in the top bar
/// (`WindowChrome.topBarWith`).
///
/// - `options`: the visibility, style, fill and the detail's minimum width.
/// - `sidebar`: the sidebar pane.
/// - `detail`: the detail pane.
/// - Returns: the split view.
pub fn NavigationSplitView(options: mod.NavigationSplitViewOptions, sidebar: views.View, detail: views.View) views.View {
    const scope = views.BuildScope.shared();
    const shown: renderer.Binding(bool) = if (options.column_visibility) |visibility|
        mod.NavigationSplitViewVisibility.shown(visibility)
    else
        Always.binding();
    const asked = if (sidebar.modifiers.column_width) |width| width.* else views.ColumnWidth.sidebar;
    const colors = scope.theme().colors;
    return mod.DrawerLayout.view(.{
        .content = detail,
        .drawer = sidebar,
        .edge = .leading,
        .shown = shown,
        .widths = asked.filled(views.ColumnWidth.sidebar),
        .content_min_width = options.detail_min_width,
        .inset = options.style == .inset,
        .fill = if (options.style == .inset) null else options.sidebar_fill orelse colors.sidebar_background orelse colors.secondary_background,
        .divider = options.divider,
        .name = "Sidebar",
    });
}

/// A list row that pushes `route` onto `navigation`'s route stack when tapped,
/// as SwiftUI's `NavigationLink` draws in a `List`: the title, then a chevron
/// at the trailing edge. Stack the rows (with `Divider`s between them) and
/// switch the body on `navigation.top()` to show what was pushed.
///
/// - `label`: the row's title.
/// - `route`: the route pushed.
/// - `navigation`: the route stack; app-owned.
/// - Returns: the row.
pub fn NavigationLink(label: []const u8, route: i64, navigation: *mod.NavigationPath) views.View {
    return NavigationPush.row(null, label, route, navigation);
}

/// A `NavigationLink` row led by `icon` in the accent, as a `Label` in a
/// SwiftUI `List` row.
///
/// - `label`: the row's title.
/// - `icon`: the leading symbol.
/// - `route`: the route pushed.
/// - `navigation`: the route stack; app-owned.
/// - Returns: the row.
pub fn NavigationLinkIcon(label: []const u8, icon: renderer.IconName, route: i64, navigation: *mod.NavigationPath) views.View {
    return NavigationPush.row(icon, label, route, navigation);
}

/// A button that pops the top route off `navigation` (the navigation "back"
/// button). Render it in the screen's top bar when `navigation.depth() > 0`.
///
/// - `label`: the button's title.
/// - `navigation`: the route stack; app-owned.
/// - Returns: the button.
pub fn NavigationBackButton(label: []const u8, navigation: *mod.NavigationPath) views.View {
    return views.ButtonRoled(label, .plain, views.Callback.init(mod.NavigationPath, navigation, mod.NavigationPath.pop));
}

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    // Nothing here does I/O to trace.
    _ = log;
}

test "a NavigationLink row pushes from anywhere along it, its chevron included" {
    const window = try views.TestWindow.create(std.testing.allocator);
    defer window.destroy();
    var navigation = mod.NavigationPath.init(std.testing.allocator);
    defer navigation.deinit();
    window.begin(renderer.MacosTheme.light);
    const view = views.VStack(.{
        NavigationLink("Inbox", 1, &navigation),
        NavigationLinkIcon("Archive", .archive, 2, &navigation),
    }).spacing(0);
    window.end();
    var framebuffer = try window.render(view, 300, 80);
    defer framebuffer.deinit();
    // The first row's trailing edge, where its chevron is.
    try std.testing.expect(window.tap(.{ .x = 290, .y = 10 }));
    try std.testing.expectEqual(@as(?i64, 1), navigation.top());
    // The second row, past its title.
    try std.testing.expect(window.tap(.{ .x = 200, .y = 50 }));
    try std.testing.expectEqual(@as(?i64, 2), navigation.top());
    try std.testing.expectEqual(@as(usize, 2), navigation.depth());
}
