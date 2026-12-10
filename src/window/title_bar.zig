//! An app-drawn title bar, for a window with ziggui's `custom_titlebar`: one
//! row over the theme family's own bar (`renderer.Theme.drawTitleBar`), its
//! leading content (macOS's traffic lights, an icon, a `MenuBar`), a centered
//! middle (a path) that truncates and then hides, and its trailing content
//! (Windows' or GNOME's `WindowButtons`).
//! The row's empty space is the window's drag band. Pure composition over
//! ziggui's `Canvas`, `GeometryReader` and stacks.

// View constructors are PascalCase functions, as in SwiftUI (see CLAUDE.md).
// zlint-disable case-convention

const std = @import("std");
const log = std.log.scoped(.ziggui_title_bar);
const mod = @import("module.zig");
const renderer = @import("renderer");
const views = @import("views");

/// The title bar's height, in points (Windows 11's caption height).
pub const title_bar_height: f32 = 32;

/// The middle's text and color, in the build arena: what its
/// `GeometryReader` builds from at paint time.
const Middle = struct {
    const Self = @This();

    /// The narrowest the middle may be and still show; narrower, it hides.
    const min_width: f32 = 80;

    /// The text.
    text: []const u8,

    /// Its color.
    color: renderer.Color,

    /// The middle at the width it is given: the text, centered and
    /// truncated to fit, or nothing when there is too little room.
    ///
    /// - `self`: the middle.
    /// - `size`: the room it has.
    /// - Returns: the view.
    fn build(self: *const Self, size: renderer.Size) views.View {
        if (size.width < Self.min_width) return views.Empty();
        return views.Text(self.text).font(.footnote).monospaced().foregroundStyle(self.color).truncated()
            .frame(size.width, size.height);
    }
};

/// The bar's background: the theme family's title bar.
const Backdrop = struct {
    const Self = @This();

    /// Draws `renderer.Theme.drawTitleBar` across the bar.
    ///
    /// - `self`: unused; the theme comes from the frame.
    /// - `graphics`: what it draws with.
    /// - `rect`: the bar.
    /// - Returns: nothing; propagates allocation failure.
    fn draw(self: *const Self, graphics: *views.GraphicsContext, rect: renderer.Rect) std.mem.Allocator.Error!void {
        _ = self;
        try graphics.context.theme.drawTitleBar(graphics.context.surface(graphics.display_list), rect);
    }
};

/// Which window button.
const ButtonKind = enum {
    const Self = @This();

    /// Minimizes the window: a dash.
    minimize,

    /// Maximizes the window: a square.
    maximize,

    /// Restores a maximized window: two overlapping squares.
    restore,

    /// Closes the window: a cross.
    close,
};

/// One window button, in the build arena: drawn at paint time, so it can
/// read the pointer for its hover look.
const Button = struct {
    const Self = @This();

    /// The red behind Windows 11's close button under the pointer.
    const close_red = renderer.Color.fromRgb8(196, 43, 28);

    /// macOS's traffic lights' diameter, in points.
    const light_diameter: f32 = 12;

    /// macOS's close light.
    const light_red = renderer.Color.fromRgb8(255, 95, 87);

    /// macOS's minimize light.
    const light_yellow = renderer.Color.fromRgb8(254, 188, 46);

    /// macOS's zoom light.
    const light_green = renderer.Color.fromRgb8(40, 200, 64);

    /// The glyphs on a traffic light under the pointer: dark, over any of the three.
    const light_glyph = renderer.Color.black.withAlpha(0.55);

    /// The platform's look.
    style: mod.WindowButtonStyle,

    /// Which button.
    kind: ButtonKind,

    /// The glyph's color (the bar's text color).
    color: renderer.Color,

    /// Draws the button: its hover wash (red behind close on Windows),
    /// GNOME's circle or macOS's light, then its glyph (macOS's only under
    /// the pointer).
    ///
    /// - `self`: the button.
    /// - `graphics`: what it draws with.
    /// - `rect`: the button's frame.
    /// - Returns: nothing; propagates allocation failure.
    fn draw(self: *const Self, graphics: *views.GraphicsContext, rect: renderer.Rect) std.mem.Allocator.Error!void {
        const hovered = if (graphics.context.hover_point) |point| rect.contains(point) else false;
        var glyph = self.color;
        var half: f32 = 5;
        switch (self.style) {
            .windows => if (hovered) {
                if (self.kind == .close) {
                    try graphics.fill(rect, 0, Self.close_red);
                    glyph = renderer.Color.white;
                } else try graphics.fill(rect, 0, self.color.withAlpha(0.1));
            },
            .gnome => {
                const diameter: f32 = 24;
                const circle: renderer.Rect = .{ .x = rect.x + (rect.width - diameter) / 2, .y = rect.y + (rect.height - diameter) / 2, .width = diameter, .height = diameter };
                try graphics.fill(circle, diameter / 2, self.color.withAlpha(if (hovered) 0.2 else 0.1));
                half = 4;
            },
            .macos => {
                const diameter = Self.light_diameter;
                const light: renderer.Rect = .{ .x = rect.x + (rect.width - diameter) / 2, .y = rect.y + (rect.height - diameter) / 2, .width = diameter, .height = diameter };
                try graphics.fill(light, diameter / 2, switch (self.kind) {
                    .close => Self.light_red,
                    .minimize => Self.light_yellow,
                    .maximize, .restore => Self.light_green,
                });
                if (!hovered) return;
                glyph = Self.light_glyph;
                half = 2.5;
            },
        }
        const center_x = @round(rect.x + rect.width / 2) + 0.5;
        const center_y = @round(rect.y + rect.height / 2) + 0.5;
        const line_width: f32 = if (self.style == .gnome) 1.5 else 1;
        // macOS's zoom light shows a plus, restored or not.
        if (self.style == .macos and self.kind != .close and self.kind != .minimize) {
            try graphics.line(.{ .x = center_x - half, .y = center_y }, .{ .x = center_x + half, .y = center_y }, line_width, glyph);
            try graphics.line(.{ .x = center_x, .y = center_y - half }, .{ .x = center_x, .y = center_y + half }, line_width, glyph);
            return;
        }
        switch (self.kind) {
            .minimize => try graphics.line(.{ .x = center_x - half, .y = center_y }, .{ .x = center_x + half, .y = center_y }, line_width, glyph),
            .maximize => try Self.square(graphics, center_x - half, center_y - half, 2 * half, line_width, glyph),
            .restore => {
                try Self.square(graphics, center_x - half, center_y - half + 2, 2 * half - 2, line_width, glyph);
                try graphics.line(.{ .x = center_x - half + 2, .y = center_y - half }, .{ .x = center_x + half, .y = center_y - half }, line_width, glyph);
                try graphics.line(.{ .x = center_x + half, .y = center_y - half }, .{ .x = center_x + half, .y = center_y + half - 2 }, line_width, glyph);
            },
            .close => {
                try graphics.line(.{ .x = center_x - half, .y = center_y - half }, .{ .x = center_x + half, .y = center_y + half }, line_width, glyph);
                try graphics.line(.{ .x = center_x - half, .y = center_y + half }, .{ .x = center_x + half, .y = center_y - half }, line_width, glyph);
            },
        }
    }

    /// The outline of a square.
    ///
    /// - `graphics`: what it draws with.
    /// - `x`: its left.
    /// - `y`: its top.
    /// - `side`: its side.
    /// - `line_width`: the line width.
    /// - `color`: the line color.
    /// - Returns: nothing; propagates allocation failure.
    fn square(graphics: *views.GraphicsContext, x: f32, y: f32, side: f32, line_width: f32, color: renderer.Color) std.mem.Allocator.Error!void {
        try graphics.line(.{ .x = x, .y = y }, .{ .x = x + side, .y = y }, line_width, color);
        try graphics.line(.{ .x = x + side, .y = y }, .{ .x = x + side, .y = y + side }, line_width, color);
        try graphics.line(.{ .x = x + side, .y = y + side }, .{ .x = x, .y = y + side }, line_width, color);
        try graphics.line(.{ .x = x, .y = y + side }, .{ .x = x, .y = y }, line_width, color);
    }
};

/// A title bar: `leading` (an icon, a `MenuBar`), then `middle` centered
/// between it and `trailing` (`WindowButtons`), truncated to fit and hidden
/// when there is too little room, over the theme family's own bar. Its text
/// takes `renderer.Theme.titleBarForeground`; give the `MenuBar` the same
/// color and `.fill = false`, so it keeps its titles' width and the middle
/// gets the rest. The empty space is left to the window's drag band.
///
/// - `leading`: what sits at the left.
/// - `middle`: the centered text (a path); empty for none.
/// - `trailing`: what sits at the right.
/// - Returns: the bar, `title_bar_height` tall and as wide as it is given.
pub fn TitleBar(leading: views.View, middle: []const u8, trailing: views.View) views.View {
    const allocator = views.BuildScope.shared().allocator();
    const theme = views.BuildScope.shared().theme();
    const backdrop = allocator.create(Backdrop) catch @panic("oom");
    backdrop.* = .{};
    const center = allocator.create(Middle) catch @panic("oom");
    center.* = .{ .text = middle, .color = theme.titleBarForeground().withAlpha(0.8) };
    return views.ZStack(.{
        views.Canvas(Backdrop, backdrop, Backdrop.draw).frameMaxWidth().frameHeight(title_bar_height),
        views.HStack(.{
            leading,
            views.GeometryReader(Middle, center, Middle.build).frameMaxWidth().frameHeight(title_bar_height),
            trailing,
        }).spacing(8).frameMaxWidth().frameHeight(title_bar_height),
    }).frameMaxWidth().frameHeight(title_bar_height);
}

/// The window buttons: minimize, maximize (restore when `maximized`) and
/// close, in the platform's look and order (macOS's close, minimize, zoom;
/// the others' minimize, maximize, close). Put them where `style.leads()`
/// says: at the title bar's leading edge for macOS, its trailing edge
/// otherwise. They stay live with a popover or a modal open
/// (`popoverPassthrough`, `modalPassthrough`), so a window can be minimized
/// or closed under a dialog.
///
/// - `style`: the platform's look (`WindowButtonStyle.forFamily` for a theme family's).
/// - `maximized`: the window is maximized, so the middle button restores it.
/// - `actions`: what they do.
/// - Returns: the buttons, `title_bar_height` tall.
pub fn WindowButtons(style: mod.WindowButtonStyle, maximized: bool, actions: views.WindowActions) views.View {
    const allocator = views.BuildScope.shared().allocator();
    const color = views.BuildScope.shared().theme().titleBarForeground();
    const width: f32 = switch (style) {
        .windows => 46,
        .gnome => 30,
        // A 12 pt light every 20 pt, 8 pt apart, as macOS spaces them.
        .macos => 20,
    };
    const middle_kind: ButtonKind = if (maximized) .restore else .maximize;
    const kinds = if (style == .macos) [_]ButtonKind{ .close, .minimize, middle_kind } else [_]ButtonKind{ .minimize, middle_kind, .close };
    const calls = if (style == .macos) [_]views.Callback{ actions.close, actions.minimize, actions.maximize } else [_]views.Callback{ actions.minimize, actions.maximize, actions.close };
    const button_views = allocator.alloc(views.View, kinds.len) catch @panic("oom");
    for (button_views, kinds, calls) |*view, kind, call| {
        const button = allocator.create(Button) catch @panic("oom");
        button.* = .{ .style = style, .kind = kind, .color = color };
        view.* = views.Canvas(Button, button, Button.draw).frame(width, title_bar_height)
            .onTapGesture(call)
            .popoverPassthrough()
            .modalPassthrough()
            .accessibilityLabel(@tagName(kind));
    }
    const buttons = views.StackBuilder.fromSlice(.horizontal, 0, .center, button_views);
    return switch (style) {
        .windows => buttons,
        .gnome => buttons.paddingInsets(.{ .trailing = 4 }),
        // The first light's edge 8 pt in from the bar's.
        .macos => buttons.paddingInsets(.{ .leading = 4 }),
    };
}

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    // Nothing here does I/O to trace.
    _ = log;
}

const TestWindow = struct {
    const Self = @This();

    var minimized: u32 = 0;
    var maximized: u32 = 0;
    var closed: u32 = 0;

    /// Counts a minimize.
    fn minimize(_: ?*anyopaque) void {
        minimized += 1;
    }
    /// Counts a maximize.
    fn maximize(_: ?*anyopaque) void {
        maximized += 1;
    }
    /// Counts a close.
    fn close(_: ?*anyopaque) void {
        closed += 1;
    }

    const actions: views.WindowActions = .{
        .minimize = .{ .function = Self.minimize },
        .maximize = .{ .function = Self.maximize },
        .close = .{ .function = Self.close },
    };
};

test "the window buttons sit at the right and do what they say, under a modal too" {
    const window = try views.TestWindow.create(std.testing.allocator);
    defer window.destroy();
    var modal = renderer.State(bool).init(std.testing.allocator, true);
    defer modal.deinit();
    TestWindow.minimized = 0;
    TestWindow.maximized = 0;
    TestWindow.closed = 0;

    window.begin(renderer.MacosTheme.light);
    const bar = TitleBar(views.Text("File"), "/src/app", WindowButtons(.windows, false, TestWindow.actions));
    const view = views.VStack(.{ bar, views.Spacer() }).frameMaxWidth().frameMaxHeight()
        .alert(modal.binding(), views.Rectangle(renderer.Color.blue).frame(80, 80));
    window.end();
    var frame = try window.render(view, 600, 300);
    frame.deinit();
    // Windows: three 46 pt buttons flush right; close is the last.
    try std.testing.expect(window.tap(.{ .x = 600 - 23, .y = title_bar_height / 2 }));
    try std.testing.expect(window.tap(.{ .x = 600 - 46 - 23, .y = title_bar_height / 2 }));
    try std.testing.expect(window.tap(.{ .x = 600 - 92 - 23, .y = title_bar_height / 2 }));
    try std.testing.expectEqual(@as(u32, 1), TestWindow.closed);
    try std.testing.expectEqual(@as(u32, 1), TestWindow.maximized);
    try std.testing.expectEqual(@as(u32, 1), TestWindow.minimized);
    try std.testing.expect(modal.get());
    // Anywhere else, the alert's scrim takes the tap.
    try std.testing.expect(window.tap(.{ .x = 20, .y = title_bar_height / 2 }));
    try std.testing.expect(!modal.get());
}

test "close turns red under the pointer on Windows, and the middle hides when there is no room" {
    const window = try views.TestWindow.create(std.testing.allocator);
    defer window.destroy();

    window.begin(renderer.MacosTheme.light);
    const wide = TitleBar(views.Text("File"), "/src/app", WindowButtons(.windows, true, TestWindow.actions));
    window.end();
    var plain = try window.render(wide, 600, 32);
    defer plain.deinit();
    try std.testing.expect(plain.at(600 - 4, 4).r > 0.9 and plain.at(600 - 4, 4).g > 0.9);
    // The path is drawn somewhere in the middle.
    var inked = false;
    for (200..400) |x| inked = inked or plain.at(@intCast(x), 16).luminance() < 0.6;
    try std.testing.expect(inked);

    window.begin(renderer.MacosTheme.light);
    const narrow = TitleBar(views.Text("File"), "/src/app", WindowButtons(.gnome, false, TestWindow.actions));
    window.end();
    var tight = try window.render(narrow, 160, 32);
    defer tight.deinit();
    // 160 pt: File and three 30 pt GNOME buttons leave under 80 pt, so no path.
    var any = false;
    for (50..60) |x| any = any or tight.at(@intCast(x), 16).luminance() < 0.6;
    try std.testing.expect(!any);
}

test "a menu bar that does not fill keeps its titles clear of what is before it, near the narrowest" {
    const window = try views.TestWindow.create(std.testing.allocator);
    defer window.destroy();
    var state: views.MenuBarState = .{};
    const menus = [_]views.MenuBarMenu{
        .{ .title = "File", .items = &.{} },       .{ .title = "View", .items = &.{} },
        .{ .title = "Repository", .items = &.{} }, .{ .title = "Actions", .items = &.{} },
        .{ .title = "Help", .items = &.{} },
    };
    for ([_]f32{ 460, 640, 900 }) |width| {
        window.begin(renderer.MacosTheme.light);
        const bar = TitleBar(
            views.HStack(.{ views.Rectangle(renderer.Color.black).frame(16, 16), views.MenuBar(&state, &menus, .{ .fill = false }) }).spacing(4).paddingInsets(.{ .leading = 10 }),
            "/a/rather/long/path/to/some/repository",
            WindowButtons(.windows, false, TestWindow.actions),
        );
        window.end();
        var frame = try window.render(bar, @intFromFloat(width), 32);
        frame.deinit();
        // The first title starts after the 16 pt mark (10 + 16 + 4), and the
        // last ends before the buttons, at every width.
        const first = window.hits.items[0].rect;
        const last = window.hits.items[menus.len - 1].rect;
        try std.testing.expect(first.x >= 30);
        try std.testing.expect(last.maxX() <= width - 3 * 46);
    }
}

test "macOS's lights lead in close, minimize, zoom order, each a colored disc" {
    const window = try views.TestWindow.create(std.testing.allocator);
    defer window.destroy();
    TestWindow.minimized = 0;
    TestWindow.maximized = 0;
    TestWindow.closed = 0;
    window.begin(renderer.MacosTheme.light);
    const bar = TitleBar(WindowButtons(.macos, false, TestWindow.actions), "/src/app", views.Empty());
    window.end();
    var frame = try window.render(bar, 400, title_bar_height);
    defer frame.deinit();
    // The first light is red, centred 14 pt in (4 pt padding, half of 20).
    const red = frame.at(14, @intFromFloat(title_bar_height / 2));
    try std.testing.expect(red.r > 0.9 and red.g < 0.5);
    const green = frame.at(54, @intFromFloat(title_bar_height / 2));
    try std.testing.expect(green.g > 0.7 and green.r < 0.3);
    try std.testing.expect(window.tap(.{ .x = 14, .y = title_bar_height / 2 }));
    try std.testing.expectEqual(@as(u32, 1), TestWindow.closed);
    try std.testing.expect(window.tap(.{ .x = 34, .y = title_bar_height / 2 }));
    try std.testing.expectEqual(@as(u32, 1), TestWindow.minimized);
    try std.testing.expect(window.tap(.{ .x = 54, .y = title_bar_height / 2 }));
    try std.testing.expectEqual(@as(u32, 1), TestWindow.maximized);
}
