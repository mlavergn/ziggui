//! A field of short tokens: capsules for the committed ones, then an input.

// View constructors are PascalCase functions, as in SwiftUI.
// zlint-disable case-convention

const std = @import("std");
const log = std.log.scoped(.ziggui_token_field);
const mod = @import("module.zig");
const views = @import("../module.zig");
const renderer = @import("renderer");

/// A token field: the committed tokens as small capsules, each with a
/// trailing × that removes it, in a row followed by the input; Enter in the
/// input commits it (`TokenFieldState.commit`: comma-separated, trimmed,
/// no repeats). Drawn as one field: the `raised` ground, a `line_strong`
/// border, corner radius 6.
///
/// - `state`: the tokens and the input; app-owned.
/// - `placeholder`: the input's hint.
/// - Returns: the field, as wide as it is given.
pub fn TokenField(state: *mod.TokenFieldState, placeholder: []const u8) views.View {
    const tokens = views.BuildScope.shared().tokens();
    const allocator = views.BuildScope.shared().allocator();
    const committed = state.tokens();
    const items = allocator.alloc(views.View, committed.len + 1) catch @panic("oom");
    for (committed, 0..) |token, index| {
        items[index] = views.StackBuilder.make(.horizontal, 2, .center, .{
            views.Text(token).font(views.Font.of(.subheadline)).fontWeight(.medium).foregroundStyle(tokens.label),
            views.Icon(.x, 10, tokens.secondary_label)
                .paddingInsets(.{ .top = 4, .leading = 3, .bottom = 4, .trailing = 6 })
                .onTapGesture(views.Callback.tagged(mod.TokenFieldState, state, mod.TokenFieldState.remove, index))
                .accessibilityLabel("Remove"),
        }).paddingInsets(.{ .leading = 8 })
            .background(tokens.neutral_soft)
            .cornerRadius(9);
    }
    items[committed.len] = views.TextField(placeholder, &state.input)
        .textFieldStyle(.plain)
        .onSubmit(views.Callback.attempt(mod.TokenFieldState, state, mod.TokenFieldState.commit, "tokens not committed"))
        .frameMaxWidth();
    return mod.FieldChrome(views.StackBuilder.fromSlice(.horizontal, 4, .center, items)
        .paddingInsets(.{ .top = 2, .leading = 4, .bottom = 2, .trailing = 4 })
        .frameMaxWidth());
}

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    // Nothing here does I/O to trace.
    _ = log;
}

test "a token field draws a capsule per token, removes on ×, commits on submit" {
    const window = try views.TestWindow.create(std.testing.allocator);
    defer window.destroy();
    var state = mod.TokenFieldState.init(std.testing.allocator);
    defer state.deinit();
    defer views.Focus.shared().clear();
    try state.setTokens(&.{ "repos", "issues" });

    window.begin(renderer.MacosTheme.light);
    const field = TokenField(&state, "Add a toolset");
    window.end();
    try std.testing.expectEqual(@as(usize, 3), field.kind.stack.children.len);
    var frame = try window.render(field, 400, 30);
    defer frame.deinit();
    // The first capsule's × is the first tap target from the left that removes.
    var removed = false;
    var x: f32 = 4;
    while (x < 120 and !removed) : (x += 2) {
        removed = window.tap(.{ .x = x, .y = 15 }) and state.tokens().len == 1;
    }
    try std.testing.expect(removed);
    try std.testing.expectEqualStrings("issues", state.tokens()[0]);

    // Enter in the focused input commits it.
    views.Focus.shared().set(&state.input);
    try state.input.setText("actions, issues");
    window.begin(renderer.MacosTheme.light);
    const again = TokenField(&state, "Add a toolset");
    window.end();
    var second = try window.render(again, 400, 30);
    defer second.deinit();
    views.Focus.shared().submit();
    try std.testing.expectEqual(@as(usize, 2), state.tokens().len);
    try std.testing.expectEqualStrings("actions", state.tokens()[1]);
}
