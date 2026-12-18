//! The keys a focused control takes, as macOS's take them with keyboard
//! navigation on: Space presses a button and flips a toggle, the arrows step
//! a slider, a stepper and a segmented picker, and ↓ or Space opens a
//! pop-up picker.

const std = @import("std");
const log = std.log.scoped(.ziggui_control_keys);
const mod = @import("module.zig");
const views = @import("../module.zig");
const renderer = @import("renderer");

/// A button's keys: Space presses it.
const ButtonKeys = struct {
    const Self = @This();

    /// What a press calls.
    action: views.Callback,

    /// Presses the button on Space.
    ///
    /// - `self`: the keys.
    /// - `key`: the key.
    /// - Returns: handled for Space.
    fn press(self: *Self, key: views.Key) views.KeyPressResult {
        if (!ControlKeys.isSpace(key)) return .ignored;
        self.action.call();
        return .handled;
    }
};

/// A toggle's keys: Space flips it.
const ToggleKeys = struct {
    const Self = @This();

    /// What it shows and flips.
    value: renderer.Binding(bool),

    /// Flips the toggle on Space.
    ///
    /// - `self`: the keys.
    /// - `key`: the key.
    /// - Returns: handled for Space.
    fn press(self: *Self, key: views.Key) views.KeyPressResult {
        if (!ControlKeys.isSpace(key)) return .ignored;
        self.value.set(!self.value.get());
        return .handled;
    }
};

/// A slider's keys: ← and ↓ step it down a twentieth of its range, → and ↑
/// up, Home and End to its ends.
const SliderKeys = struct {
    const Self = @This();

    /// What it shows and sets.
    value: renderer.Binding(f32),
    /// The leading end's value.
    min: f32,
    /// The trailing end's value.
    max: f32,

    /// How many steps cross the range.
    const steps: f32 = 20;

    /// Steps the slider for an arrow, Home or End.
    ///
    /// - `self`: the keys.
    /// - `key`: the key.
    /// - Returns: handled for those keys.
    fn press(self: *Self, key: views.Key) views.KeyPressResult {
        if (key.command or key.alt or key.control) return .ignored;
        const step = (self.max - self.min) / steps;
        const now = self.value.get();
        const next = switch (key.name orelse return .ignored) {
            .left, .down => now - step,
            .right, .up => now + step,
            .home => self.min,
            .end => self.max,
            else => return .ignored,
        };
        self.value.set(std.math.clamp(next, @min(self.min, self.max), @max(self.min, self.max)));
        return .handled;
    }
};

/// A stepper's keys: ↓ and ← step it down, ↑ and → up.
const StepperKeys = struct {
    const Self = @This();

    /// What it steps.
    value: renderer.Binding(i64),
    /// The least value.
    min: i64,
    /// The greatest value.
    max: i64,
    /// How far a step moves it.
    step: i64,

    /// Steps the value for an arrow.
    ///
    /// - `self`: the keys.
    /// - `key`: the key.
    /// - Returns: handled for an arrow.
    fn press(self: *Self, key: views.Key) views.KeyPressResult {
        const direction = views.MoveCommandDirection.fromKey(key) orelse return .ignored;
        const delta: i64 = switch (direction) {
            .down, .left => -self.step,
            .up, .right => self.step,
        };
        self.value.set(std.math.clamp(self.value.get() +| delta, self.min, self.max));
        return .handled;
    }
};

/// A picker's keys: drawn as a pop-up menu, ↓, ↑ or Space opens it;
/// drawn as segments or radio buttons, the arrows choose the option before
/// or after, Home and End the first and last.
const PickerKeys = struct {
    const Self = @This();

    /// The chosen option's index.
    selection: renderer.Binding(i64),
    /// How many options.
    count: usize,

    /// Opens the menu or steps the choice.
    ///
    /// - `self`: the keys.
    /// - `key`: the key.
    /// - Returns: handled for those keys.
    fn press(self: *Self, key: views.Key) views.KeyPressResult {
        if (views.PickerMenu.shared().paintedAsMenu(self.selection)) {
            const opens = ControlKeys.isSpace(key) or (views.MoveCommandDirection.fromKey(key) != null and (key.name == .down or key.name == .up));
            if (!opens) return .ignored;
            views.PickerMenu.shared().open(self.selection);
            return .handled;
        }
        if (self.count == 0 or key.command or key.alt or key.control) return .ignored;
        const last: i64 = @intCast(self.count - 1);
        const now = std.math.clamp(self.selection.get(), 0, last);
        const next: i64 = switch (key.name orelse return .ignored) {
            .left, .up => @max(now - 1, 0),
            .right, .down => @min(now + 1, last),
            .home => 0,
            .end => last,
            else => return .ignored,
        };
        self.selection.set(next);
        return .handled;
    }
};

/// Makes ziggui's controls focusable as macOS's are with keyboard navigation
/// on: Tab reaches them, a press leaves the focus where it was
/// (`FocusInteractions.activate`), the focus ring shows only when Tab gave
/// them the focus, and their keys (made in the build arena) are those above.
/// Internal to the controls' constructors.
pub const ControlKeys = struct {
    const Self = @This();

    /// A button, its keys pressing it.
    ///
    /// - `view`: the button.
    /// - `action`: what a press calls.
    /// - Returns: the focusable button.
    pub fn button(view: views.View, action: views.Callback) views.View {
        const keys = Self.make(ButtonKeys, .{ .action = action });
        return Self.focusable(view, views.KeyPressCallback.init(ButtonKeys, keys, ButtonKeys.press));
    }

    /// A toggle or a checkbox, its keys flipping it.
    ///
    /// - `view`: the toggle.
    /// - `value`: what it flips.
    /// - Returns: the focusable toggle.
    pub fn toggle(view: views.View, value: renderer.Binding(bool)) views.View {
        const keys = Self.make(ToggleKeys, .{ .value = value });
        return Self.focusable(view, views.KeyPressCallback.init(ToggleKeys, keys, ToggleKeys.press));
    }

    /// A slider, its keys stepping it.
    ///
    /// - `view`: the slider.
    /// - `value`: what it sets.
    /// - `min`: the leading end's value.
    /// - `max`: the trailing end's value.
    /// - Returns: the focusable slider.
    pub fn slider(view: views.View, value: renderer.Binding(f32), min: f32, max: f32) views.View {
        const keys = Self.make(SliderKeys, .{ .value = value, .min = min, .max = max });
        return Self.focusable(view, views.KeyPressCallback.init(SliderKeys, keys, SliderKeys.press));
    }

    /// A stepper, its keys stepping it.
    ///
    /// - `view`: the stepper.
    /// - `value`: what it steps.
    /// - `min`: the least value.
    /// - `max`: the greatest value.
    /// - `step`: how far a step moves it.
    /// - Returns: the focusable stepper.
    pub fn stepper(view: views.View, value: renderer.Binding(i64), min: i64, max: i64, step: i64) views.View {
        const keys = Self.make(StepperKeys, .{ .value = value, .min = min, .max = max, .step = step });
        return Self.focusable(view, views.KeyPressCallback.init(StepperKeys, keys, StepperKeys.press));
    }

    /// A picker (a menu, segments or radio buttons), its keys opening it or stepping its choice.
    ///
    /// - `view`: the picker.
    /// - `selection`: the chosen option's index.
    /// - `count`: how many options.
    /// - Returns: the focusable picker.
    pub fn picker(view: views.View, selection: renderer.Binding(i64), count: usize) views.View {
        const keys = Self.make(PickerKeys, .{ .selection = selection, .count = count });
        return Self.focusable(view, views.KeyPressCallback.init(PickerKeys, keys, PickerKeys.press));
    }

    /// Whether a key is Space alone.
    ///
    /// - `key`: the key.
    /// - Returns: true for Space with no ⌘, ⌥ or ⌃.
    fn isSpace(key: views.Key) bool {
        return key.name == .space and !key.command and !key.alt and !key.control;
    }

    /// A control's keys in the build arena, which lasts until the next frame's build.
    ///
    /// - `T`: the keys' type.
    /// - `keys`: what they hold.
    /// - Returns: the kept keys.
    fn make(comptime T: type, keys: T) *T {
        const kept = views.BuildScope.shared().allocator().create(T) catch @panic("oom");
        kept.* = keys;
        return kept;
    }

    /// A control made focusable by Tab, its ring showing only from the
    /// keyboard, its keys its own (`FocusModifiers.control_key_press`), so
    /// an app's `.onKeyPress` on it hears a key first without replacing them.
    ///
    /// - `view`: the control.
    /// - `callback`: its keys.
    /// - Returns: the focusable control.
    fn focusable(view: views.View, callback: views.KeyPressCallback) views.View {
        var control = view;
        // One bundle for all three, in place of a copy per modifier.
        const focus = views.BuildScope.shared().allocator().create(views.FocusModifiers) catch @panic("oom");
        focus.* = if (view.modifiers.focus) |existing| existing.* else .{};
        focus.focusable = true;
        focus.interactions = .activate;
        focus.control_key_press = callback;
        control.modifiers.focus = focus;
        return control;
    }
};

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    // Nothing here does I/O to trace.
    _ = log;
}

test "a focused control's keys press, flip and step it" {
    const window = try views.TestWindow.create(std.testing.allocator);
    defer window.destroy();
    const focus = views.Focus.shared();
    defer focus.clear();
    const Probe = struct {
        const Self = @This();

        /// Presses.
        pressed: u32 = 0,

        /// Counts a press.
        ///
        /// - `self`: the probe.
        fn press(self: *Self) void {
            self.pressed += 1;
        }
    };
    var probe: Probe = .{};
    var on = renderer.State(bool).init(std.testing.allocator, false);
    defer on.deinit();
    var level = renderer.State(f32).init(std.testing.allocator, 0.5);
    defer level.deinit();
    var count = renderer.State(i64).init(std.testing.allocator, 3);
    defer count.deinit();
    var choice = renderer.State(i64).init(std.testing.allocator, 0);
    defer choice.deinit();
    window.begin(renderer.MacosTheme.light);
    const view = views.StackBuilder.make(.vertical, 8, .leading, .{
        mod.Button("Go", views.Callback.init(Probe, &probe, Probe.press)),
        mod.Toggle("On", on.binding()),
        mod.Slider(level.binding(), 0, 1).frameWidth(200),
        mod.Stepper("Count", count.binding(), 0, 5, 1),
        mod.Picker(choice.binding(), &.{ "One", "Two", "Three" }),
    });
    window.end();
    var frame = try window.render(view, 300, 240);
    defer frame.deinit();

    // A press on the button presses it but leaves the focus where it was.
    const button = window.hits.items[0].rect;
    try std.testing.expect(window.press(.{ .x = button.midX(), .y = button.midY() }));
    try std.testing.expect(focus.focusedView() == null);
    // Tab reaches each control in turn: Space presses and flips, the arrows step.
    try std.testing.expect(window.key(.{ .name = .tab }));
    try std.testing.expect(focus.focusedView().?.by_keyboard);
    try std.testing.expect(window.key(.{ .name = .space }));
    try std.testing.expectEqual(@as(u32, 2), probe.pressed);
    _ = window.key(.{ .name = .tab });
    try std.testing.expect(window.key(.{ .name = .space }));
    try std.testing.expect(on.get());
    _ = window.key(.{ .name = .tab });
    try std.testing.expect(window.key(.{ .name = .right }));
    try std.testing.expectApproxEqAbs(@as(f32, 0.55), level.get(), 0.0001);
    try std.testing.expect(window.key(.{ .name = .end }));
    try std.testing.expectEqual(@as(f32, 1), level.get());
    _ = window.key(.{ .name = .tab });
    try std.testing.expect(window.key(.{ .name = .up }));
    try std.testing.expectEqual(@as(i64, 4), count.get());
    _ = window.key(.{ .name = .tab });
    try std.testing.expect(window.key(.{ .name = .right }));
    try std.testing.expectEqual(@as(i64, 1), choice.get());
    try std.testing.expect(window.key(.{ .name = .end }));
    try std.testing.expectEqual(@as(i64, 2), choice.get());
}

test "an app's .onKeyPress on a control hears a key first and leaves it the control's own" {
    const window = try views.TestWindow.create(std.testing.allocator);
    defer window.destroy();
    const focus = views.Focus.shared();
    defer focus.clear();
    const Probe = struct {
        const Self = @This();

        /// Presses of the button.
        pressed: u32 = 0,
        /// Keys the app's handler took.
        taken: u32 = 0,

        /// Counts a press.
        ///
        /// - `self`: the probe.
        fn press(self: *Self) void {
            self.pressed += 1;
        }

        /// Takes `x`, and leaves every other key.
        ///
        /// - `self`: the probe.
        /// - `typed`: the key.
        /// - Returns: handled for `x`.
        fn hear(self: *Self, typed: views.Key) views.KeyPressResult {
            if (typed.char != 'x') return .ignored;
            self.taken += 1;
            return .handled;
        }
    };
    var probe: Probe = .{};
    window.begin(renderer.MacosTheme.light);
    const view = views.StackBuilder.make(.vertical, 8, .leading, .{
        mod.Button("Go", views.Callback.init(Probe, &probe, Probe.press)).onKeyPress(views.KeyPressCallback.init(Probe, &probe, Probe.hear)),
    });
    window.end();
    var frame = try window.render(view, 300, 100);
    defer frame.deinit();
    try std.testing.expect(window.key(.{ .name = .tab }));
    try std.testing.expect(window.key(.{ .char = 'x' }));
    try std.testing.expectEqual(@as(u32, 1), probe.taken);
    // Space, which the app's handler leaves, still presses the button.
    try std.testing.expect(window.key(.{ .name = .space }));
    try std.testing.expectEqual(@as(u32, 1), probe.pressed);
}
