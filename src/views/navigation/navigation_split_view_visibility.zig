//! Which of a `NavigationSplitView`'s columns show, as SwiftUI's
//! `NavigationSplitViewVisibility`.

const std = @import("std");
const log = std.log.scoped(.ziggui_navigation_split_view_visibility);
const mod = @import("module.zig");
const views = @import("../module.zig");
const renderer = @import("renderer");

/// Which of a `NavigationSplitView`'s columns show (SwiftUI's
/// `NavigationSplitViewVisibility`), as its `column_visibility` binds it.
pub const NavigationSplitViewVisibility = enum {
    const Self = @This();

    /// As the split view decides: both columns, as a Mac window shows them.
    automatic,
    /// The sidebar and the detail.
    all,
    /// The detail alone: the sidebar hidden.
    detailOnly,

    /// Whether the sidebar shows.
    ///
    /// - `self`: the visibility.
    /// - Returns: true unless `.detailOnly`.
    pub fn showsSidebar(self: *const Self) bool {
        return self.* != .detailOnly;
    }

    /// A `Binding(bool)` on whether the sidebar shows, for its
    /// `DrawerToggle`: true reads `.all` and `.automatic`, and writes `.all`;
    /// false reads and writes `.detailOnly`. A `DrawerState`'s
    /// `visibilityBinding` gives the state's own `binding`, so the toggle
    /// and the split view share its slide.
    ///
    /// - `visibility`: the split view's `column_visibility`.
    /// - Returns: the binding (its context in the build arena otherwise).
    pub fn shown(visibility: renderer.Binding(Self)) renderer.Binding(bool) {
        if (mod.DrawerState.ofVisibility(visibility)) |state| return state.binding();
        const bound = views.BuildScope.shared().allocator().create(renderer.Binding(Self)) catch @panic("oom");
        bound.* = visibility;
        return .{ .context = bound, .get_fn = Self.readShown, .set_fn = Self.writeShown };
    }

    /// `shown`'s reader.
    ///
    /// - `context`: the visibility binding.
    /// - Returns: whether the sidebar shows.
    fn readShown(context: *anyopaque) bool {
        const visibility: *renderer.Binding(Self) = @ptrCast(@alignCast(context));
        return visibility.get().showsSidebar();
    }

    /// `shown`'s writer.
    ///
    /// - `context`: the visibility binding.
    /// - `value`: whether the sidebar shows.
    fn writeShown(context: *anyopaque, value: bool) void {
        const visibility: *renderer.Binding(Self) = @ptrCast(@alignCast(context));
        visibility.set(if (value) .all else .detailOnly);
    }
};

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    std.testing.refAllDecls(NavigationSplitViewVisibility);
    // Nothing here does I/O to trace.
    _ = log;
}

test "a visibility's shown binding reads and writes the sidebar's column" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    const scope = views.BuildScope.shared();
    scope.begin(arena.allocator());
    defer scope.end();
    var visibility = renderer.State(NavigationSplitViewVisibility).init(std.testing.allocator, .automatic);
    defer visibility.deinit();
    const shown = NavigationSplitViewVisibility.shown(visibility.binding());
    try std.testing.expect(shown.get());
    shown.set(false);
    try std.testing.expectEqual(NavigationSplitViewVisibility.detailOnly, visibility.get());
    shown.set(true);
    try std.testing.expectEqual(NavigationSplitViewVisibility.all, visibility.get());
    // A drawer state's binding comes back as the state's own.
    var state: mod.DrawerState = .{};
    try std.testing.expectEqual(&state, mod.DrawerState.of(NavigationSplitViewVisibility.shown(state.visibilityBinding())).?);
}
