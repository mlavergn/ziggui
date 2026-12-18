//! A field's clear (×) button, as a search field and a find bar's query show
//! it: it empties the field, gives it the keyboard, and tells the app.

const std = @import("std");
const log = std.log.scoped(.ziggui_field_clear);
const views = @import("../module.zig");
const renderer = @import("renderer");

/// A field's clear button: what its tap does, made in the build arena, which
/// outlives the frame until the next rebuild.
pub const FieldClear = struct {
    const Self = @This();

    /// The field.
    state: *views.TextFieldState,
    /// Called once the field is empty, or null.
    on_clear: ?views.Callback,

    /// The × for a field (13pt, `secondary_label`, padded 4pt), or nothing
    /// while the field is empty.
    ///
    /// - `state`: the field.
    /// - `on_clear`: what to call once the field is empty, or null.
    /// - Returns: the button, or `Empty`.
    pub fn button(state: *views.TextFieldState, on_clear: ?views.Callback) views.View {
        if (state.text().len == 0) return views.Empty();
        const action = views.BuildScope.shared().allocator().create(Self) catch @panic("oom");
        action.* = .{ .state = state, .on_clear = on_clear };
        return views.Icon(.circleX, 13, views.BuildScope.shared().tokens().secondary_label)
            .paddingInsets(.{ .top = 4, .leading = 4, .bottom = 4, .trailing = 4 })
            .onTapGesture(views.Callback.init(Self, action, Self.apply))
            .accessibilityLabel("Clear");
    }

    /// Empties the field, focuses it, then tells the app.
    ///
    /// - `self`: the clear.
    fn apply(self: *Self) void {
        self.state.setText("") catch |err| log.warn("field not cleared: {s}", .{@errorName(err)});
        views.Focus.shared().set(self.state);
        if (self.on_clear) |callback| callback.call();
    }
};

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
}

test "a clear button shows only with text, and empties and focuses its field" {
    const window = try views.TestWindow.create(std.testing.allocator);
    defer window.destroy();
    var state = views.TextFieldState.init(std.testing.allocator);
    defer state.deinit();
    defer views.Focus.shared().clear();

    window.begin(renderer.MacosTheme.light);
    const none = FieldClear.button(&state, null);
    window.end();
    try std.testing.expect(none.kind == .empty);

    try state.setText("photos");
    var clear: FieldClear = .{ .state = &state, .on_clear = null };
    clear.apply();
    try std.testing.expectEqualStrings("", state.text());
    try std.testing.expect(views.Focus.shared().focused() == &state);
}
