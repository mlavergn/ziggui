//! A pane's title block: a title, a one-line description, an accessory.

// View constructors are PascalCase functions, as in SwiftUI.
// zlint-disable case-convention

const std = @import("std");
const log = std.log.scoped(.ziggui_pane_header);
const views = @import("../module.zig");
const renderer = @import("renderer");

/// A pane's title block: the title (the theme's `.title`, semibold) with `accessory` (buttons,
/// a state badge) right-aligned beside it, and the one-line description
/// (`.callout`, `secondary_label`) under it, omitted when empty. 20pt of padding,
/// full width.
///
/// - `title`: the pane's title.
/// - `description`: one line under it; empty for none.
/// - `accessory`: what sits right of the title (`Empty()` for nothing).
/// - Returns: the header.
pub fn PaneHeader(title: []const u8, description: []const u8, accessory: views.View) views.View {
    const tokens = views.BuildScope.shared().tokens();
    const title_row = views.StackBuilder.make(.horizontal, 8, .center, .{
        views.Text(title).font(views.Font.of(.title)).fontWeight(.semibold).foregroundStyle(tokens.label).truncated(),
        views.Spacer(),
        accessory,
    }).frameMaxWidth();
    const block = if (description.len == 0) views.StackBuilder.make(.vertical, 0, .leading, .{title_row}) else views.StackBuilder.make(.vertical, 4, .leading, .{
        title_row,
        views.Text(description).font(views.Font.of(.callout)).foregroundStyle(tokens.secondary_label).truncated(),
    });
    return block.padding(20).frameMaxWidth();
}

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    // Nothing here does I/O to trace.
    _ = log;
}

test "a pane header drops an empty description and draws its accessory at the far edge" {
    const window = try views.TestWindow.create(std.testing.allocator);
    defer window.destroy();
    window.begin(renderer.MacosTheme.light);
    const bare = PaneHeader("Servers", "", views.Empty());
    const full = PaneHeader("Servers", "Every endpoint this workspace knows.", views.Rectangle(renderer.Color.black).frame(20, 20));
    const pinned = views.VStack(.{ full, views.Spacer() });
    window.end();
    try std.testing.expectEqual(@as(usize, 1), bare.kind.stack.children.len);
    try std.testing.expectEqual(@as(usize, 2), full.kind.stack.children.len);

    var frame = try window.render(pinned, 400, 100);
    defer frame.deinit();
    // The accessory sits inside the trailing padding, beside the title.
    try std.testing.expect(frame.at(370, 33).r < 0.1);
    try std.testing.expect(frame.at(390, 33).r > 0.99);
}
