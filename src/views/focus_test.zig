//! Keyboard focus through the view engine: views made focusable, pressed,
//! tabbed to and typed at in a `TestWindow`, as an app runs them.

const std = @import("std");
const log = std.log.scoped(.ziggui_focus_test);
const mod = @import("module.zig");
const renderer = @import("renderer");

/// What the focus tests' views heard.
const Probe = struct {
    const Self = @This();

    /// The keys `onKeyPress` heard, as letters, and the arrows and Esc as `↑`-like marks.
    heard: [32]u8 = @splat(0),
    /// How many.
    count: usize = 0,
    /// Whether the inner view takes `j` (else it ignores everything).
    takes_j: bool = true,

    /// The inner view's key handler: takes `j`, ignores the rest.
    ///
    /// - `self`: the probe.
    /// - `key`: the key.
    /// - Returns: handled for `j` while `takes_j`.
    fn innerKey(self: *Self, key: mod.Key) mod.KeyPressResult {
        if (!self.takes_j or key.char != 'j') return .ignored;
        self.note('i');
        return .handled;
    }

    /// The outer view's key handler: takes `k`.
    ///
    /// - `self`: the probe.
    /// - `key`: the key.
    /// - Returns: handled for `k`.
    fn outerKey(self: *Self, key: mod.Key) mod.KeyPressResult {
        if (key.char != 'k') return .ignored;
        self.note('o');
        return .handled;
    }

    /// The inner view's arrows.
    ///
    /// - `self`: the probe.
    /// - `direction`: the arrow.
    fn move(self: *Self, direction: mod.MoveCommandDirection) void {
        self.note(switch (direction) {
            .up => 'u',
            .down => 'd',
            .left => 'l',
            .right => 'r',
        });
    }

    /// The inner view's Esc.
    ///
    /// - `self`: the probe.
    fn exit(self: *Self) void {
        self.note('e');
    }

    /// Records one mark.
    ///
    /// - `self`: the probe.
    /// - `mark`: what was heard.
    fn note(self: *Self, mark: u8) void {
        self.heard[self.count] = mark;
        self.count += 1;
    }

    /// What was heard, in order.
    ///
    /// - `self`: the probe.
    /// - Returns: the marks.
    fn marks(self: *const Self) []const u8 {
        return self.heard[0..self.count];
    }
};

/// The tests' tree: an outer view listening for `k`, holding a focusable
/// inner view (100 by 40 at the top left) and an activating button beside it.
const Scene = struct {
    const Self = @This();

    /// Builds the tree.
    ///
    /// - `probe`: what hears the keys.
    /// - `shown`: whether the inner view is drawn.
    /// - `flag`: the inner view's `.focused` binding, if any.
    /// - Returns: the tree.
    fn tree(probe: *Probe, shown: bool, flag: ?renderer.Binding(bool)) mod.View {
        var inner = mod.Text("inner").frame(100, 40)
            .focusable(true)
            .onKeyPress(mod.KeyPressCallback.init(Probe, probe, Probe.innerKey))
            .onMoveCommand(mod.MoveCommandCallback.init(Probe, probe, Probe.move))
            .onExitCommand(mod.Callback.init(Probe, probe, Probe.exit))
            .id(7);
        if (flag) |binding| inner = inner.focused(binding);
        return mod.HStack(.{
            if (shown) inner else mod.Text("gone").frame(100, 40),
            mod.Text("button").frame(60, 40).focusable(true).focusInteractions(.activate),
        }).spacing(0).alignment(.top).onKeyPress(mod.KeyPressCallback.init(Probe, probe, Probe.outerKey)).frame(300, 100).frameAlign(.topLeading);
    }

    /// Builds and draws the tree.
    ///
    /// - `window`: the window.
    /// - `probe`: what hears the keys.
    /// - `shown`: whether the inner view is drawn.
    /// - `flag`: the inner view's `.focused` binding, if any.
    /// - Returns: nothing; propagates allocation failure.
    fn draw(window: *mod.TestWindow, probe: *Probe, shown: bool, flag: ?renderer.Binding(bool)) !void {
        window.begin(renderer.MacosTheme.light);
        const view = Self.tree(probe, shown, flag);
        window.end();
        var frame = try window.render(view, 300, 100);
        frame.deinit();
    }
};

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    // Nothing here does I/O to trace.
    _ = log;
}

test "focus: a press focuses the view under it, keys go up the chain, a press elsewhere drops it" {
    const window = try mod.TestWindow.create(std.testing.allocator);
    defer window.destroy();
    const focus = mod.Focus.shared();
    defer focus.clear();
    var probe: Probe = .{};
    try Scene.draw(window, &probe, true, null);

    // Nothing has the focus: no view hears keys.
    try std.testing.expect(!window.key(.{ .char = 'j' }));
    _ = window.press(.{ .x = 20, .y = 20 });
    try std.testing.expect(focus.isFocusedView(7, 0));
    try std.testing.expect(!focus.focusedView().?.by_keyboard);
    // The inner view takes `j`, its arrows and Esc; `k` goes up to the outer view.
    try std.testing.expect(window.key(.{ .char = 'j' }));
    try std.testing.expect(window.key(.{ .name = .down }));
    try std.testing.expect(window.key(.{ .name = .escape }));
    try std.testing.expect(window.key(.{ .char = 'k' }));
    // A key no one takes goes on to the app; ⇧↓ is no move command.
    try std.testing.expect(!window.key(.{ .char = 'x' }));
    try std.testing.expect(!window.key(.{ .name = .down, .shift = true }));
    try std.testing.expectEqualStrings("ideo", probe.marks());

    // A press on the activating button leaves no view focused; a press on nothing drops the focus.
    _ = window.press(.{ .x = 120, .y = 20 });
    try std.testing.expect(focus.focusedView() == null);
    _ = window.press(.{ .x = 20, .y = 20 });
    _ = window.press(.{ .x = 250, .y = 90 });
    try std.testing.expect(focus.focusedView() == null);
}

test "focus: a focused view the latest frame did not draw loses the focus and hears no keys" {
    const window = try mod.TestWindow.create(std.testing.allocator);
    defer window.destroy();
    const focus = mod.Focus.shared();
    defer focus.clear();
    var probe: Probe = .{};
    try Scene.draw(window, &probe, true, null);
    _ = window.press(.{ .x = 20, .y = 20 });
    try Scene.draw(window, &probe, false, null);
    try std.testing.expect(!window.key(.{ .char = 'j' }));
    try std.testing.expect(focus.focusedView() == null);
    try std.testing.expectEqualStrings("", probe.marks());
}

test "focus: Tab walks the focusable views and fields in reading order, from the keyboard" {
    const window = try mod.TestWindow.create(std.testing.allocator);
    defer window.destroy();
    const focus = mod.Focus.shared();
    defer focus.clear();
    var probe: Probe = .{};
    var field = mod.TextFieldState.init(std.testing.allocator);
    defer field.deinit();
    window.begin(renderer.MacosTheme.light);
    const view = mod.VStack(.{
        Scene.tree(&probe, true, null),
        mod.TextField("name", &field).frame(200, 24),
    }).spacing(0).alignment(.leading);
    window.end();
    var frame = try window.render(view, 300, 140);
    frame.deinit();

    // The inner view, the button (Tab reaches it, a press does not), then the field, then round again.
    try std.testing.expect(window.key(.{ .name = .tab }));
    try std.testing.expect(focus.isFocusedView(7, 0));
    try std.testing.expect(focus.focusedView().?.by_keyboard);
    try std.testing.expect(window.key(.{ .name = .tab }));
    try std.testing.expect(focus.focusedView() != null and !focus.isFocusedView(7, 0));
    try std.testing.expect(window.key(.{ .name = .tab }));
    try std.testing.expectEqual(&field, focus.focused().?);
    try std.testing.expect(focus.focusedView() == null);
    // ⇧Tab from the field goes back to the button.
    try std.testing.expect(focus.advance(window.hits.items, window.focuses.items, true));
    try std.testing.expect(focus.focusedView() != null and !focus.isFocusedView(7, 0));
}

test "focus: a focused view draws its ring, a focused button only from the keyboard" {
    const window = try mod.TestWindow.create(std.testing.allocator);
    defer window.destroy();
    const focus = mod.Focus.shared();
    defer focus.clear();
    var probe: Probe = .{};
    window.begin(renderer.MacosTheme.light);
    const plain_view = Scene.tree(&probe, true, null);
    window.end();
    var plain = try window.render(plain_view, 300, 100);
    defer plain.deinit();
    _ = window.press(.{ .x = 20, .y = 20 });
    window.begin(renderer.MacosTheme.light);
    const pressed_view = Scene.tree(&probe, true, null);
    window.end();
    var pressed = try window.render(pressed_view, 300, 100);
    defer pressed.deinit();
    // The ring sits just outside the inner view's right edge.
    try std.testing.expect(!std.meta.eql(plain.at(101, 20), pressed.at(101, 20)));

    // Tab to the button: its ring shows. A press on it would not focus it at all.
    _ = window.key(.{ .name = .tab });
    window.begin(renderer.MacosTheme.light);
    const tabbed_view = Scene.tree(&probe, true, null);
    window.end();
    var tabbed = try window.render(tabbed_view, 300, 100);
    defer tabbed.deinit();
    try std.testing.expect(!std.meta.eql(plain.at(161, 20), tabbed.at(161, 20)));
    // With the effect disabled, no ring.
    window.begin(renderer.MacosTheme.light);
    const quiet_view = Scene.tree(&probe, true, null).focusEffectDisabled(true);
    window.end();
    var quiet = try window.render(quiet_view, 300, 100);
    defer quiet.deinit();
    try std.testing.expect(std.meta.eql(plain.at(161, 20), quiet.at(161, 20)));
}

test "focus: a .focused binding follows the focus, and setting it moves the focus" {
    const window = try mod.TestWindow.create(std.testing.allocator);
    defer window.destroy();
    const focus = mod.Focus.shared();
    defer focus.clear();
    var probe: Probe = .{};
    var flag = renderer.State(bool).init(std.testing.allocator, false);
    defer flag.deinit();

    try Scene.draw(window, &probe, true, flag.binding());
    try std.testing.expect(!flag.get());
    // The app sets it: the next frame gives the view the focus.
    flag.set(true);
    try Scene.draw(window, &probe, true, flag.binding());
    try std.testing.expect(focus.isFocusedView(7, 0));
    // A press elsewhere takes the focus: the next frame sets the binding false.
    _ = window.press(.{ .x = 250, .y = 90 });
    try Scene.draw(window, &probe, true, flag.binding());
    try std.testing.expect(!flag.get());
    // A press on it: true again.
    _ = window.press(.{ .x = 20, .y = 20 });
    try Scene.draw(window, &probe, true, flag.binding());
    try std.testing.expect(flag.get());
    // The app clears it: the view loses the focus.
    flag.set(false);
    try Scene.draw(window, &probe, true, flag.binding());
    try std.testing.expect(focus.focusedView() == null);
}

test "focus: each window keeps its focused view while another has the keyboard" {
    const window = try mod.TestWindow.create(std.testing.allocator);
    defer window.destroy();
    const focus = mod.Focus.shared();
    defer focus.clear();
    var probe: Probe = .{};
    try Scene.draw(window, &probe, true, null);
    _ = window.press(.{ .x = 20, .y = 20 });
    focus.park(0);
    try std.testing.expect(focus.focusedView() == null);
    focus.unpark(4);
    focus.park(4);
    focus.unpark(0);
    try std.testing.expect(focus.isFocusedView(7, 0));
}

test "focus: a view shown again with its .focused binding still true takes the focus back" {
    const window = try mod.TestWindow.create(std.testing.allocator);
    defer window.destroy();
    const focus = mod.Focus.shared();
    defer focus.clear();
    var probe: Probe = .{};
    var flag = renderer.State(bool).init(std.testing.allocator, true);
    defer flag.deinit();
    try Scene.draw(window, &probe, true, flag.binding());
    try std.testing.expect(focus.isFocusedView(7, 0));
    // Hidden for a frame: a key then drops its focus; the app keeps the binding true.
    try Scene.draw(window, &probe, false, flag.binding());
    try std.testing.expect(!window.key(.{ .char = 'j' }));
    try std.testing.expect(focus.focusedView() == null);
    try std.testing.expect(flag.get());
    // Shown again: it takes the focus back, and the binding stays true.
    try Scene.draw(window, &probe, true, flag.binding());
    try std.testing.expect(focus.isFocusedView(7, 0));
    try std.testing.expect(flag.get());
}

/// Does nothing, for the scrim test's buttons.
const Ignore = struct {
    const Self = @This();

    /// A tap that does nothing.
    ///
    /// - `context`: unused.
    fn tap(context: ?*anyopaque) void {
        _ = context;
    }
};

test "focus: a view under a sheet's scrim takes no press, though hits before it were clipped away" {
    const window = try mod.TestWindow.create(std.testing.allocator);
    defer window.destroy();
    const focus = mod.Focus.shared();
    defer focus.clear();
    var shown = renderer.State(bool).init(std.testing.allocator, true);
    defer shown.deinit();
    var closed = renderer.State(bool).init(std.testing.allocator, false);
    defer closed.deinit();
    // Twenty rows carrying a popover, scrolled up out of sight: drawn all
    // the same, their taps clipped away, before the target in the same view.
    var scroll: mod.ScrollState = .{ .offset = 560 };
    window.begin(renderer.MacosTheme.light);
    var rows: [21]mod.View = undefined;
    for (rows[0..20]) |*row| row.* = mod.Button("Row", .{ .function = Ignore.tap }).frameHeight(30).popover(closed.binding(), mod.Text("Tip"));
    rows[20] = mod.Rectangle(renderer.Color.red).frame(100, 40).focusable(true).id(77);
    const list = mod.ScrollViewState(&scroll, mod.StackBuilder.fromSlice(.vertical, 0, .leading, &rows)).frameHeight(100);
    const view = mod.VStack(.{ list, mod.Spacer() }).spacing(0).sheet(shown.binding(), mod.Text("Sheet").padding(10));
    window.end();
    var frame = try window.render(view, 300, 400);
    defer frame.deinit();
    const target = for (window.focuses.items) |region| {
        if (region.id == 77) break region;
    } else return error.TestUnexpectedResult;
    // On screen, under the sheet's scrim: no press or Tab reaches it.
    try std.testing.expect(target.rect.height > 0);
    _ = window.press(.{ .x = target.rect.x + 10, .y = target.rect.y + 10 });
    try std.testing.expect(!focus.isFocusedView(77, 0));
    try std.testing.expect(!window.key(.{ .name = .tab }) or !focus.isFocusedView(77, 0));
}

/// Forty rows, each with a `.focused` binding of its own, for the binding tests.
const Rows = struct {
    const Self = @This();

    /// How many rows.
    const count = 40;

    /// Each row's binding's value.
    focused: [count]bool = @splat(false),

    /// Row `index`'s binding.
    ///
    /// - `self`: the rows.
    /// - `index`: the row.
    /// - Returns: the binding.
    fn binding(self: *Self, index: usize) renderer.Binding(bool) {
        return .{ .context = &self.focused[index], .get_fn = Self.read, .set_fn = Self.write };
    }

    /// A row binding's reader.
    ///
    /// - `context`: the row's value.
    /// - Returns: the value.
    fn read(context: *anyopaque) bool {
        const value: *bool = @ptrCast(@alignCast(context));
        return value.*;
    }

    /// A row binding's writer.
    ///
    /// - `context`: the row's value.
    /// - `value`: the new value.
    fn write(context: *anyopaque, value: bool) void {
        const slot: *bool = @ptrCast(@alignCast(context));
        slot.* = value;
    }

    /// Draws the rows, 10 points tall each, from the top.
    ///
    /// - `self`: the rows.
    /// - `window`: the window.
    /// - Returns: nothing; propagates allocation failure.
    fn draw(self: *Self, window: *mod.TestWindow) !void {
        window.begin(renderer.MacosTheme.light);
        var views: [count]mod.View = undefined;
        for (&views, 0..) |*view, index| view.* = mod.Rectangle(renderer.Color.red).frame(100, 10).focusable(true).focused(self.binding(index)).id(1000 + index);
        const stack = mod.StackBuilder.fromSlice(.vertical, 0, .leading, &views);
        window.end();
        var frame = try window.render(stack, 200, 400);
        frame.deinit();
    }
};

test "focus: forty .focused bindings each keep the focus where a press put it" {
    const window = try mod.TestWindow.create(std.testing.allocator);
    defer window.destroy();
    const focus = mod.Focus.shared();
    defer focus.clear();
    var rows: Rows = .{};
    try rows.draw(window);
    // The 34th row, past the 32 the focus used to remember.
    _ = window.press(.{ .x = 50, .y = 335 });
    try std.testing.expect(focus.isFocusedView(1033, 0));
    try rows.draw(window);
    try rows.draw(window);
    try std.testing.expect(focus.isFocusedView(1033, 0));
    try std.testing.expect(rows.focused[33] and !rows.focused[0]);
}

test "focus: a focused view scrolled away while the focus moved does not take it back" {
    const window = try mod.TestWindow.create(std.testing.allocator);
    defer window.destroy();
    const focus = mod.Focus.shared();
    defer focus.clear();
    var probe: Probe = .{};
    var flag = renderer.State(bool).init(std.testing.allocator, false);
    defer flag.deinit();
    try Scene.draw(window, &probe, true, flag.binding());
    _ = window.press(.{ .x = 50, .y = 20 });
    try Scene.draw(window, &probe, true, flag.binding());
    try std.testing.expect(focus.isFocusedView(7, 0) and flag.get());
    // Out of sight, and a press gives another view the focus.
    try Scene.draw(window, &probe, false, flag.binding());
    _ = window.press(.{ .x = 130, .y = 20 });
    try std.testing.expect(!focus.isFocusedView(7, 0));
    // Back: its binding gives way rather than taking the focus.
    try Scene.draw(window, &probe, true, flag.binding());
    try std.testing.expect(!focus.isFocusedView(7, 0));
    try std.testing.expect(!flag.get());
}

test "focus: a .focused binding in a window behind another keeps to that window's focus" {
    const window = try mod.TestWindow.create(std.testing.allocator);
    defer window.destroy();
    const focus = mod.Focus.shared();
    defer {
        focus.unpark(0);
        focus.forgetWindow(5);
        focus.clear();
    }
    var probe: Probe = .{};
    var flag = renderer.State(bool).init(std.testing.allocator, false);
    defer flag.deinit();
    try Scene.draw(window, &probe, true, flag.binding());
    _ = window.press(.{ .x = 50, .y = 20 });
    try Scene.draw(window, &probe, true, flag.binding());
    try std.testing.expect(flag.get());
    // Window 5 comes to the front: the main window's binding stays true.
    focus.park(0);
    focus.unpark(5);
    try Scene.draw(window, &probe, true, flag.binding());
    try std.testing.expect(flag.get());
    try std.testing.expect(focus.focusedView() == null);
    // The app sets it false and true again there: the front window's focus is left alone.
    flag.set(false);
    try Scene.draw(window, &probe, true, flag.binding());
    flag.set(true);
    try Scene.draw(window, &probe, true, flag.binding());
    try std.testing.expect(focus.focusedView() == null);
    // Back at the front, the main window's view has the focus.
    focus.park(5);
    focus.unpark(0);
    try std.testing.expect(focus.isFocusedView(7, 0));
}
