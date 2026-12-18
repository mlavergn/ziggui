//! A view that takes part in keyboard focus, as one frame drew it.

const std = @import("std");
const log = std.log.scoped(.ziggui_focus_region);
const mod = @import("module.zig");
const views = @import("../module.zig");
const renderer = @import("renderer");

/// A view carrying focus modifiers (`FocusModifiers.registers`), registered
/// as the frame paints, a parent before what it holds: where it was drawn,
/// who it is, the region around it, and its handlers. `Focus` finds the
/// focused view's region in its window's latest frame for each key, and
/// walks `parent` up the focus chain.
pub const FocusRegion = struct {
    const Self = @This();

    /// Where the view was drawn, cut to any clip around it (empty when clipped away).
    rect: renderer.Rect,

    /// Who the view is: its `.id(…)`, else its place under its parent.
    id: u64,

    /// The region around it, by `id`, or null at the top.
    parent: ?u64 = null,

    /// The window that drew it (`BuildScope.window`, 0 for the main window).
    window: u32 = 0,

    /// Whether it can take the focus.
    focusable: bool = false,

    /// How it takes the focus.
    interactions: views.FocusInteractions = .automatic,

    /// Whether it is disabled: it takes no focus and hears no keys.
    disabled: bool = false,

    /// How many tap regions the frame had registered before it: those after
    /// the last overlay's scrim are the ones Tab reaches.
    hit_mark: usize = 0,

    /// Kept level with whether it has the focus (`.focused`).
    binding: ?renderer.Binding(bool) = null,

    /// Hears a key first (`.onKeyPress`).
    on_key_press: ?views.KeyPressCallback = null,

    /// A control's own keys, heard after `on_key_press`.
    control_key_press: ?views.KeyPressCallback = null,

    /// Hears an arrow pressed alone.
    on_move_command: ?views.MoveCommandCallback = null,

    /// Hears Esc.
    on_exit_command: ?views.Callback = null,

    /// Gives a key to this region's handlers: `on_key_press`, then the
    /// control's own keys (`control_key_press`), then an arrow alone to
    /// `on_move_command`, then Esc to `on_exit_command`.
    ///
    /// - `self`: the region.
    /// - `key`: the key.
    /// - Returns: whether a handler took it.
    pub fn hear(self: *const Self, key: mod.Key) bool {
        if (self.on_key_press) |callback| if (callback.call(key) == .handled) return true;
        if (self.control_key_press) |callback| if (callback.call(key) == .handled) return true;
        if (self.on_move_command) |callback| if (mod.MoveCommandDirection.fromKey(key)) |direction| {
            callback.call(direction);
            return true;
        };
        if (self.on_exit_command) |callback| if (key.name == .escape and !key.command and !key.alt) {
            callback.call();
            return true;
        };
        return false;
    }

    /// The region with `id` drawn in `window`.
    ///
    /// - `regions`: the frame's regions.
    /// - `id`: the view.
    /// - `window`: its window.
    /// - Returns: its index, or null when the frame did not draw it.
    pub fn find(regions: []const Self, id: u64, window: u32) ?usize {
        for (regions, 0..) |region, index| {
            if (region.id == id and region.window == window) return index;
        }
        return null;
    }
};

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    // Nothing here does I/O to trace.
    _ = log;
}

test "a region's handlers hear a key in turn: key press, then an arrow, then Esc" {
    const Probe = struct {
        const Self = @This();

        /// What was heard, in order.
        heard: [4]u8 = @splat(0),
        /// How many.
        count: usize = 0,

        /// Takes `j`.
        ///
        /// - `self`: the probe.
        /// - `key`: the key.
        /// - Returns: handled for `j`.
        fn press(self: *Self, key: mod.Key) mod.KeyPressResult {
            if (key.char != 'j') return .ignored;
            self.note('k');
            return .handled;
        }

        /// Records an arrow.
        ///
        /// - `self`: the probe.
        /// - `direction`: the arrow.
        fn move(self: *Self, direction: mod.MoveCommandDirection) void {
            _ = direction;
            self.note('m');
        }

        /// Records Esc.
        ///
        /// - `self`: the probe.
        fn exit(self: *Self) void {
            self.note('e');
        }

        /// Records one letter.
        ///
        /// - `self`: the probe.
        /// - `letter`: what was heard.
        fn note(self: *Self, letter: u8) void {
            self.heard[self.count] = letter;
            self.count += 1;
        }
    };
    var probe: Probe = .{};
    const region: FocusRegion = .{
        .rect = .{},
        .id = 1,
        .on_key_press = views.KeyPressCallback.init(Probe, &probe, Probe.press),
        .on_move_command = views.MoveCommandCallback.init(Probe, &probe, Probe.move),
        .on_exit_command = views.Callback.init(Probe, &probe, Probe.exit),
    };
    try std.testing.expect(region.hear(.{ .char = 'j' }));
    try std.testing.expect(region.hear(.{ .name = .down }));
    try std.testing.expect(region.hear(.{ .name = .escape }));
    try std.testing.expect(!region.hear(.{ .char = 'x' }));
    try std.testing.expect(!region.hear(.{ .name = .down, .shift = true }));
    try std.testing.expectEqualStrings("kme", probe.heard[0..probe.count]);
    const regions = [_]FocusRegion{ region, .{ .rect = .{}, .id = 2, .window = 3 } };
    try std.testing.expectEqual(@as(?usize, 1), FocusRegion.find(&regions, 2, 3));
    try std.testing.expectEqual(@as(?usize, null), FocusRegion.find(&regions, 2, 0));
}
