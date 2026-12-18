//! What a pane shows in place of content that is not there yet, as SwiftUI's
//! `ContentUnavailableView` draws it on macOS: a large glyph, a bold title, a
//! wrapped description, and the actions that would fill the pane, centered.

// View constructors are PascalCase functions, as in SwiftUI.
// zlint-disable case-convention

const std = @import("std");
const log = std.log.scoped(.ziggui_content_unavailable_view);
const views = @import("../module.zig");
const renderer = @import("renderer");

/// SwiftUI's `ContentUnavailableView(title, systemImage:, description:)`
/// with its `actions:`: `icon` large in the secondary label color, `title` in
/// the headline style, `description` wrapped and centered in the secondary
/// label color, and `actions` (usually one prominent button) below, the whole
/// centered in the space it is given. Text is cleaned for drawing.
///
/// - `title`: what is missing ("No plans yet").
/// - `icon`: the glyph above it.
/// - `description`: what would fill it, or empty for none.
/// - `actions`: the views below it (a tuple or slice), or `.{}` for none.
/// - Returns: the view, filling the space it is given.
pub fn ContentUnavailableView(title: []const u8, icon: renderer.IconName, description: []const u8, actions: anytype) views.View {
    const tokens = views.BuildScope.shared().tokens();
    const allocator = views.BuildScope.shared().allocator();
    const buttons = views.StackBuilder.toViews(actions);
    return views.VStack(.{
        views.Spacer(),
        views.Icon(icon, 26, tokens.secondary_label).padding(4),
        views.Text(views.DisplayText.clean(allocator, title)).font(.headline).fontWeight(.bold).foregroundStyle(tokens.label),
        if (description.len > 0) views.WrappedText(views.DisplayText.clean(allocator, description)).font(.callout).foregroundStyle(tokens.secondary_label).multilineTextAlignment(.center).frameCap(420) else views.Empty(),
        if (buttons.len > 0) views.StackBuilder.fromSlice(.vertical, 8, .center, buttons).paddingInsets(.{ .top = 10 }) else views.Empty(),
        views.Spacer(),
    }).spacing(6).padding(16).frameMaxWidth().frameMaxHeight();
}

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    // Nothing here does I/O to trace.
    _ = log;
}

test "content unavailable stacks its glyph, title, description and actions, and drops what is empty" {
    const Idle = struct {
        const Self = @This();
        /// Does nothing: the action is only drawn.
        fn nothing() void {}
    };
    const window = try views.TestWindow.create(std.testing.allocator);
    defer window.destroy();
    window.begin(renderer.MacosTheme.light);
    const full = ContentUnavailableView("No plans yet", .map, "Describe what you want to build.", .{views.ButtonRoled("New Plan", .prominent, views.Callback.action(Idle.nothing))});
    const bare = ContentUnavailableView("No plans yet", .map, "", .{});
    window.end();
    // Spacer, glyph, title, description, actions, spacer.
    try std.testing.expectEqual(@as(usize, 6), full.kind.stack.children.len);
    try std.testing.expect(full.kind.stack.children[4].kind != .empty);
    try std.testing.expect(bare.kind.stack.children[3].kind == .empty);
    try std.testing.expect(bare.kind.stack.children[4].kind == .empty);
}
