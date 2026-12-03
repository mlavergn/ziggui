//! A field's clear (×) button, as a search field and a find bar's query show
//! it: it empties the field, gives it the keyboard, and tells the app.

const std = @import("std");
const log = std.log.scoped(.ziggui_field_clear);
const mod = @import("module.zig");
const renderer = @import("renderer");

/// A field's clear button: what its tap does, made in the build arena, which
/// outlives the frame until the next rebuild.
pub const FieldClear = struct {
    const Self = @This();

    /// The field.
    state: *mod.TextFieldState,
    /// Called once the field is empty, or null.
    on_clear: ?mod.Callback,

    /// The × for a field (13pt, `secondary_label`, padded 4pt), or nothing
    /// while the field is empty.
    ///
    /// - `state`: the field.
    /// - `on_clear`: what to call once the field is empty, or null.
    /// - Returns: the button, or `Empty`.
    pub fn button(state: *mod.TextFieldState, on_clear: ?mod.Callback) mod.View {
        if (state.text().len == 0) return mod.Empty();
        const action = mod.BuildScope.shared().allocator().create(Self) catch @panic("oom");
        action.* = .{ .state = state, .on_clear = on_clear };
        return mod.Icon(.circleX, 13, mod.BuildScope.shared().tokens().secondary_label)
            .paddingInsets(.{ .top = 4, .leading = 4, .bottom = 4, .trailing = 4 })
            .onTapGesture(mod.Callback.init(Self, action, Self.apply))
            .accessibilityLabel("Clear");
    }

    /// Empties the field, focuses it, then tells the app.
    ///
    /// - `self`: the clear.
    fn apply(self: *Self) void {
        self.state.setText("") catch |err| log.warn("field not cleared: {s}", .{@errorName(err)});
        mod.Focus.shared().set(self.state);
        if (self.on_clear) |callback| callback.call();
    }
};

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
}

test "a clear button shows only with text, and empties and focuses its field" {
    const window = try mod.TestWindow.create(std.testing.allocator);
    defer window.destroy();
    var state = mod.TextFieldState.init(std.testing.allocator);
    defer state.deinit();
    defer mod.Focus.shared().clear();

    window.begin(renderer.MacosTheme.light);
    const none = FieldClear.button(&state, null);
    window.end();
    try std.testing.expect(none.kind == .empty);

    try state.setText("photos");
    var clear: FieldClear = .{ .state = &state, .on_clear = null };
    clear.apply();
    try std.testing.expectEqualStrings("", state.text());
    try std.testing.expect(mod.Focus.shared().focused() == &state);
}
