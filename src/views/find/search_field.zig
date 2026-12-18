//! A search field: a magnifying glass, the text, and a clear (×) button once
//! there is text, drawn as one field.

// View constructors are PascalCase functions, as in SwiftUI.
// zlint-disable case-convention

const std = @import("std");
const log = std.log.scoped(.ziggui_search_field);
const mod = @import("module.zig");
const views = @import("../module.zig");
const renderer = @import("renderer");

/// A search field (SwiftUI's `.searchable` field): a magnifying glass, the
/// text, and, while there is text, a × that empties it, focuses it, and calls
/// `on_clear`. Drawn as one field: the `raised` ground, a `line_strong` border,
/// corner radius 6. Enter calls `on_submit`, as a `TextField`'s `.onSubmit`.
///
/// - `placeholder`: the hint while it is empty.
/// - `state`: the text; app-owned.
/// - `on_submit`: what Enter calls, or null.
/// - `on_clear`: what the × calls once the field is empty, or null.
/// - Returns: the field, as wide as it is given.
pub fn SearchField(placeholder: []const u8, state: *views.TextFieldState, on_submit: ?views.Callback, on_clear: ?views.Callback) views.View {
    const tokens = views.BuildScope.shared().tokens();
    var input = views.TextField(placeholder, state).textFieldStyle(.plain).frameMaxWidth();
    if (on_submit) |callback| input = input.onSubmit(callback);
    return views.FieldChrome(views.StackBuilder.make(.horizontal, 4, .center, .{
        views.Icon(.search, 13, tokens.secondary_label),
        input,
        mod.FieldClear.button(state, on_clear),
    }).paddingInsets(.{ .top = 2, .leading = 8, .bottom = 2, .trailing = 4 })
        .frameMaxWidth());
}

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    // Nothing here does I/O to trace.
    _ = log;
}

test "a search field shows its clear button only with text, and the button empties it and calls back" {
    const window = try views.TestWindow.create(std.testing.allocator);
    defer window.destroy();
    var state = views.TextFieldState.init(std.testing.allocator);
    defer state.deinit();
    defer views.Focus.shared().clear();
    const Probe = struct {
        const Self = @This();
        cleared: usize = 0,
        /// Counts a clear.
        ///
        /// - `self`: the probe.
        fn onClear(self: *Self) void {
            self.cleared += 1;
        }
    };
    var probe: Probe = .{};

    window.begin(renderer.MacosTheme.light);
    const empty = SearchField("Filter", &state, null, views.Callback.init(Probe, &probe, Probe.onClear));
    window.end();
    try std.testing.expectEqual(@as(usize, 3), empty.kind.stack.children.len);
    try std.testing.expect(empty.kind.stack.children[2].kind == .empty);

    try state.setText("photos");
    window.begin(renderer.MacosTheme.light);
    const full = SearchField("Filter", &state, null, views.Callback.init(Probe, &probe, Probe.onClear));
    window.end();
    var frame = try window.render(full, 300, 28);
    defer frame.deinit();
    // The × sits at the field's trailing end.
    var cleared = false;
    var x: f32 = 296;
    while (x > 240 and !cleared) : (x -= 2) {
        cleared = window.tap(.{ .x = x, .y = 14 }) and state.text().len == 0;
    }
    try std.testing.expect(cleared);
    try std.testing.expectEqual(@as(usize, 1), probe.cleared);
    try std.testing.expect(views.Focus.shared().focused() == &state);
}
