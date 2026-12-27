//! Lets the click that brings a window forward through to the pop-up menu open
//! in it, as a platform menu takes it.

const std = @import("std");
const log = std.log.scoped(.ziggui_click_through);
const mod = @import("module.zig");
const sdl = @import("../module.zig");
const renderer = @import("renderer");
const views = @import("views");
const sdl_c = @import("sdl_c");

/// Whether the press that gives a window the keyboard also acts in it.
///
/// SDL drops that press, so a click meant to bring a window forward presses
/// nothing. A right click reaches a window behind another app without bringing
/// it forward (macOS), so the menu it opens was then deaf to its first click.
/// While the pointer is over a window with a popover on top, the press goes
/// through: it lands on the popover, or outside it, where it only dismisses it
/// (but for the views that stay live beside one, `View.popoverPassthrough`).
/// SDL has one setting for every window, so it follows the pointer's.
pub const ClickThrough = struct {
    const Self = @This();

    /// Whether the setting is on by this struct's doing.
    on: bool = false,

    /// Whether a frame ends with a pop-up over it that takes or dismisses on
    /// any press: a popover (a menu, a picker's menu) or a text field's menu.
    /// A sheet or an alert is not one, nor a popover beneath it: its buttons
    /// act, so a press that only brings the window forward must not reach them.
    /// One the pointer opened by resting (`HoverPopover`) is passed over: what
    /// is beneath it decides.
    ///
    /// - `overlays`: the frame's overlays, the last one on top.
    /// - `text_menu`: a text field's menu is open in the window.
    /// - Returns: true when one is.
    pub fn popsUp(overlays: []const views.OverlayRequest, text_menu: bool) bool {
        if (text_menu) return true;
        var index = overlays.len;
        while (index > 0) {
            index -= 1;
            const overlay = &overlays[index];
            if (overlay.content.modifiers.opened_by_hover) continue;
            return overlay.style == .popover and overlay.dismiss != null;
        }
        return false;
    }

    /// Follows the window under the pointer: call it once a pass has drawn,
    /// and before each wait for the next event.
    ///
    /// - `self`: the click-through.
    /// - `main_pops_up`: the main window's last frame ended with a pop-up (`popsUp`).
    pub fn follow(self: *Self, main_pops_up: bool) void {
        self.set(Self.takesPress(sdl_c.SDL_GetMouseFocus(), main_pops_up));
    }

    /// Turns the setting on, or back to unset. One the app or the user (its
    /// environment variable) gave a value, on or off, is left alone.
    ///
    /// - `self`: the click-through.
    /// - `on`: the press goes through.
    pub fn set(self: *Self, on: bool) void {
        if (on == self.on) return;
        if (on) {
            if (sdl_c.SDL_GetHint(sdl_c.SDL_HINT_MOUSE_FOCUS_CLICKTHROUGH) != null) return;
            if (!sdl_c.SDL_SetHint(sdl_c.SDL_HINT_MOUSE_FOCUS_CLICKTHROUGH, "1")) return log.warn("a menu's first click may only bring its window forward: {s}", .{sdl_c.SDL_GetError()});
        } else _ = sdl_c.SDL_ResetHint(sdl_c.SDL_HINT_MOUSE_FOCUS_CLICKTHROUGH);
        self.on = on;
    }

    /// Whether a press that brings a window forward should act in it too.
    ///
    /// - `pointed`: the window under the pointer; null over none of the app's.
    /// - `main_pops_up`: the main window's last frame ended with a pop-up.
    /// - Returns: true when that window's last frame ended with one.
    fn takesPress(pointed: ?*sdl_c.SDL_Window, main_pops_up: bool) bool {
        const app = sdl.App.shared();
        const pointed_window = pointed orelse return false;
        if (pointed_window == app.window) return main_pops_up;
        const window = app.windowOf(views.WindowId.fromNumber(sdl_c.SDL_GetWindowID(pointed_window))) orelse return false;
        return window.painter.pops_up;
    }
};

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
}

test "a popover on top pops up; one beneath an alert, a sheet or nothing does not" {
    var open = renderer.State(bool).init(std.testing.allocator, true);
    defer open.deinit();
    const popover: views.OverlayRequest = .{ .content = views.Spacer(), .style = .popover, .anchor = .{}, .dismiss = open.binding() };
    var fixed = popover;
    fixed.dismiss = null;
    var alert = popover;
    alert.style = .alert;
    var sheet = popover;
    sheet.style = .sheet;
    try std.testing.expect(!ClickThrough.popsUp(&.{}, false));
    try std.testing.expect(ClickThrough.popsUp(&.{}, true));
    try std.testing.expect(ClickThrough.popsUp(&.{popover}, false));
    // A picker's menu opened in a sheet.
    try std.testing.expect(ClickThrough.popsUp(&.{ sheet, popover }, false));
    try std.testing.expect(!ClickThrough.popsUp(&.{sheet}, false));
    try std.testing.expect(!ClickThrough.popsUp(&.{ popover, alert }, false));
    // Nothing dismisses it: a press beside it would reach what is behind.
    try std.testing.expect(!ClickThrough.popsUp(&.{fixed}, false));
    // Opened by a resting pointer: only what is beneath it counts.
    var hovered = popover;
    hovered.content.modifiers.opened_by_hover = true;
    try std.testing.expect(!ClickThrough.popsUp(&.{hovered}, false));
    try std.testing.expect(!ClickThrough.popsUp(&.{ sheet, hovered }, false));
    try std.testing.expect(ClickThrough.popsUp(&.{ popover, hovered }, false));
    try std.testing.expect(ClickThrough.popsUp(&.{hovered}, true));
}

test "the setting goes on and back, and one given a value already, on or off, is left alone" {
    const hint = sdl_c.SDL_HINT_MOUSE_FOCUS_CLICKTHROUGH;
    if (sdl_c.SDL_GetHint(hint) != null) return error.SkipZigTest;
    defer _ = sdl_c.SDL_ResetHint(hint);
    var click_through: ClickThrough = .{};
    click_through.set(true);
    try std.testing.expect(click_through.on and sdl_c.SDL_GetHintBoolean(hint, false));
    click_through.set(false);
    try std.testing.expect(!click_through.on and sdl_c.SDL_GetHint(hint) == null);
    // The app's own choice, either way.
    for ([_][:0]const u8{ "1", "0" }) |chosen| {
        try std.testing.expect(sdl_c.SDL_SetHint(hint, chosen.ptr));
        click_through.set(true);
        try std.testing.expect(!click_through.on);
        click_through.set(false);
        try std.testing.expectEqualStrings(chosen, std.mem.span(sdl_c.SDL_GetHint(hint)));
    }
}

/// A window's state in tests: a row with a menu.
const TestRow = struct {
    const Self = @This();

    /// The menu is open.
    open: renderer.State(bool),

    /// A row, its menu over it while it is open.
    ///
    /// - `self`: the state.
    /// - Returns: the window's view.
    fn body(self: *Self) views.View {
        return views.Text("Row").popover(self.open.binding(), views.MenuItem("Copy", views.Callback.init(Self, self, Self.choose)));
    }

    /// The menu's entry: closes it.
    ///
    /// - `self`: the state.
    fn choose(self: *Self) void {
        self.open.set(false);
    }
};

test "the press that brings a window forward goes through only while the pointer is over one with a menu open" {
    const allocator = std.testing.allocator;
    // SDL's dummy video: real windows and software renderers, none shown.
    const test_resources = try mod.TestWindowResources.create(allocator);
    defer test_resources.destroy();
    const app = sdl.App.shared();
    var row: TestRow = .{ .open = renderer.State(bool).init(allocator, true) };
    defer row.open.deinit();
    var other: TestRow = .{ .open = renderer.State(bool).init(allocator, false) };
    defer other.open.deinit();
    const menu_window = app.windowOf((try app.openWindow(TestRow, &row, .{ .title = "Menu", .width = 240, .height = 120 }, TestRow.body)).id).?;
    const plain_window = app.windowOf((try app.openWindow(TestRow, &other, .{ .title = "None", .width = 240, .height = 120 }, TestRow.body)).id).?;
    try std.testing.expect(menu_window.draw() and plain_window.draw());
    try std.testing.expect(menu_window.painter.pops_up and !plain_window.painter.pops_up);

    try std.testing.expect(ClickThrough.takesPress(menu_window.window, false));
    // Over the other window, or none, whatever is open elsewhere: a press there only brings it forward.
    try std.testing.expect(!ClickThrough.takesPress(plain_window.window, true));
    try std.testing.expect(!ClickThrough.takesPress(null, true));
    // Its entry chosen, the next frame has no menu.
    row.choose();
    try std.testing.expect(menu_window.draw());
    try std.testing.expect(!ClickThrough.takesPress(menu_window.window, false));
}
