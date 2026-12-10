//! An app's Settings window: `Settings` over its panes' tabs at the width
//! the app chose, drawn in place or presented in a sheet with Done.

// View constructors are PascalCase functions, as in SwiftUI (see CLAUDE.md).
// zlint-disable case-convention

const std = @import("std");
const log = std.log.scoped(.ziggui_settings_window);
const mod = @import("module.zig");
const renderer = @import("renderer");
const views = @import("views");

/// An app's Settings window, as SwiftUI's `Settings { TabView { … } }`
/// draws on macOS: `Settings` over `tabs`, the selected one `state`'s, framed
/// to `state.width`. The tabs are any panes' (`AppearancePane.tab`,
/// `FontsPane.tab`, `EditingPane.tab`, `PowerPane.tab`) and the app's own
/// `Tab`s, in the order given.
///
/// - `state`: the selected tab and the width; app-owned, at a stable address.
/// - `tabs`: the pages.
/// - Returns: the settings view.
pub fn SettingsWindow(state: *mod.SettingsWindowState, tabs: []const views.Tab) views.View {
    return views.Settings(state.selectionBinding(), tabs).frameWidth(state.width);
}

/// `trigger` presenting the Settings window in a sheet while
/// `state.presented`: `SettingsWindow` over `tabs` with a Done button under
/// it, which dismisses the sheet (every change is kept as it is made, so
/// there is nothing to cancel). The sheet is built only while presented. As
/// `.sheet` on `trigger`, it replaces any sheet `trigger` already had (a
/// modifier is a slot): wrap `trigger` in a stack first to keep both.
///
/// - `trigger`: the view the sheet is attached to, usually the button that presents it (`SettingsWindowState.present`).
/// - `state`: the selected tab, whether the sheet is presented, and the width; app-owned, at a stable address.
/// - `tabs`: the pages.
/// - Returns: `trigger` with the sheet.
pub fn SettingsSheet(trigger: views.View, state: *mod.SettingsWindowState, tabs: []const views.Tab) views.View {
    const sheet = if (state.presented) views.VStack(.{
        views.Settings(state.selectionBinding(), tabs),
        views.HStack(.{
            views.Spacer(),
            views.ButtonRoled("Done", .prominent, views.Callback.init(mod.SettingsWindowState, state, mod.SettingsWindowState.dismiss)).help("Close the settings; every change is already kept"),
        }).paddingInsets(.{ .leading = 20, .bottom = 16, .trailing = 20 }),
    }).spacing(0).frameWidth(state.width) else views.Empty();
    return trigger.sheet(state.presentedBinding(), sheet);
}

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    // Nothing here does I/O to trace.
    _ = log;
}

test "the settings window draws the selected tab's page at its width" {
    var state: mod.SettingsWindowState = .{ .selection = 1, .width = 420 };
    var first = renderer.State(bool).init(std.testing.allocator, false);
    defer first.deinit();
    var second = renderer.State(bool).init(std.testing.allocator, false);
    defer second.deinit();
    const window = try views.TestWindow.create(std.testing.allocator);
    defer window.destroy();
    window.begin(renderer.MacosTheme.light);
    const tabs = views.BuildScope.shared().allocator().dupe(views.Tab, &.{
        .{ .label = "One", .content = views.Form(.{views.Section(.{views.LabeledContent("First:", views.Toggle("On", first.binding()))})}) },
        .{ .label = "Two", .content = views.Form(.{views.Section(.{views.LabeledContent("Second:", views.Toggle("On", second.binding()))})}) },
    }) catch @panic("oom");
    const view = SettingsWindow(&state, tabs);
    window.end();
    var frame = try window.render(view, 600, 400);
    defer frame.deinit();
    // The second page's toggle: a tap sets the second state, not the first.
    for (window.hits.items) |hit| {
        try std.testing.expect(hit.rect.maxX() <= 420 + 0.5);
        if (hit.action != .toggle) continue;
        try std.testing.expect(window.tap(.{ .x = hit.rect.midX(), .y = hit.rect.midY() }));
    }
    try std.testing.expect(second.get());
    try std.testing.expect(!first.get());
}

test "the settings sheet is built only while presented, and Done dismisses it" {
    var state: mod.SettingsWindowState = .{};
    var on = renderer.State(bool).init(std.testing.allocator, false);
    defer on.deinit();
    const window = try views.TestWindow.create(std.testing.allocator);
    defer window.destroy();
    var counts: [2]usize = undefined;
    for ([_]bool{ false, true }, &counts) |presented, *count| {
        state.presented = presented;
        window.begin(renderer.MacosTheme.light);
        const tabs = views.BuildScope.shared().allocator().dupe(views.Tab, &.{
            .{ .label = "One", .content = views.Form(.{views.Section(.{views.LabeledContent("First:", views.Toggle("On", on.binding()))})}) },
        }) catch @panic("oom");
        const view = SettingsSheet(views.Button("Settings…", views.Callback.init(mod.SettingsWindowState, &state, mod.SettingsWindowState.present)), &state, tabs);
        window.end();
        var frame = try window.render(view, 700, 500);
        defer frame.deinit();
        count.* = window.hits.items.len;
    }
    // Presented, the sheet adds its tab, its toggle and Done.
    try std.testing.expect(counts[1] > counts[0]);
    // Done is the lowest tap in the sheet.
    var lowest = window.hits.items[0].rect;
    for (window.hits.items) |hit| if (hit.rect.y > lowest.y) {
        lowest = hit.rect;
    };
    try std.testing.expect(window.tap(.{ .x = lowest.midX(), .y = lowest.midY() }));
    try std.testing.expect(!state.presented);
}
