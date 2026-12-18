//! Pieces for a chat transcript and the list beside it: a status mark for a
//! conversation's row, a capsule chip for a mode or an attachment, and a
//! message bubble. All pure composition over ziggui's stacks, shapes and
//! text; none knows what a chat is about. A reply's code blocks and quotes
//! are `CodeBlock` and `Quote`; the chat component's `ChatTranscript`
//! assembles them all.

// View constructors are PascalCase functions, as in SwiftUI.
// zlint-disable case-convention

const std = @import("std");
const log = std.log.scoped(.ziggui_chat);
const mod = @import("module.zig");
const views = @import("../module.zig");
const renderer = @import("renderer");

/// The orange a waiting mark is drawn in: it asks for attention whatever the theme.
const waiting_orange = renderer.Color.fromRgb8(255, 149, 0);

/// A round mark for a row's state: green idle, accent busy, orange waiting,
/// a faint dot starting, a hollow ring stopped.
///
/// - `mark`: the state to show.
/// - `size`: the mark's diameter, in points.
/// - Returns: the mark.
pub fn StatusMark(mark: mod.StatusMarkState, size: f32) views.View {
    const tokens = views.BuildScope.shared().tokens();
    return switch (mark) {
        .idle => views.Circle(tokens.added).frame(size, size),
        .busy => views.Circle(tokens.accent).frame(size, size),
        .waiting => views.Circle(waiting_orange).frame(size, size),
        .starting => views.Circle(tokens.secondary_label.withAlpha(0.45)).frame(size, size),
        .stopped => views.Circle(renderer.Color.transparent).frame(size, size).border(tokens.secondary_label, 1.25).cornerRadius(size / 2),
    };
}

/// A small capsule with an optional leading icon: a mode, a model, an
/// attachment. Tappable when `on_tap` is set, with a hover fill.
///
/// - `label`: the text.
/// - `icon`: the leading icon, if any.
/// - `on_tap`: called when the chip is tapped; null makes it static.
/// - Returns: the chip.
pub fn Chip(label: []const u8, icon: ?renderer.IconName, on_tap: ?views.Callback) views.View {
    const tokens = views.BuildScope.shared().tokens();
    const text = mod.Text(label).font(.footnote).foregroundStyle(tokens.label).truncated();
    const inner = if (icon) |glyph| views.HStack(.{ views.Icon(glyph, 12, tokens.secondary_label), text }).spacing(5) else text;
    const chip = inner
        .paddingInsets(.{ .top = 4, .leading = 10, .bottom = 4, .trailing = 10 })
        .background(tokens.quaternary_fill)
        .cornerRadius(12);
    const callback = on_tap orelse return chip;
    return chip.hoverFill(tokens.hover).onTapGesture(callback);
}

/// A message bubble: `content` padded on a rounded fill.
///
/// - `content`: the message.
/// - `fill`: the bubble's color.
/// - Returns: the bubble.
pub fn Bubble(content: views.View, fill: renderer.Color) views.View {
    return content
        .paddingInsets(.{ .top = 8, .leading = 12, .bottom = 8, .trailing = 12 })
        .background(fill)
        .cornerRadius(14);
}

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    // Nothing here does I/O to trace.
    _ = log;
}

test "a status mark paints its state's color, and a stopped one only a ring" {
    const window = try views.TestWindow.create(std.testing.allocator);
    defer window.destroy();

    window.begin(renderer.MacosTheme.light);
    const idle_view = StatusMark(.idle, 20);
    window.end();
    var idle = try window.render(idle_view, 20, 20);
    defer idle.deinit();
    const centre = idle.at(10, 10);
    try std.testing.expect(centre.g > centre.r and centre.g > centre.b);

    window.begin(renderer.MacosTheme.light);
    const stopped_view = StatusMark(.stopped, 20);
    window.end();
    var stopped = try window.render(stopped_view, 20, 20);
    defer stopped.deinit();
    // The middle of a ring is the background.
    try std.testing.expect(stopped.at(10, 10).r > 0.95 and stopped.at(10, 10).b > 0.95);
}

test "a chip is tappable only with a callback" {
    const window = try views.TestWindow.create(std.testing.allocator);
    defer window.destroy();
    const Probe = struct {
        const Self = @This();
        /// A tap that does nothing.
        fn noop(_: ?*anyopaque) void {}
    };
    window.begin(renderer.MacosTheme.light);
    const plain = Chip("Ask", null, null);
    const tappable = Chip("Ask", .sparkles, .{ .function = Probe.noop });
    window.end();
    try std.testing.expect(plain.modifiers.on_tap == null);
    try std.testing.expect(tappable.modifiers.on_tap != null);
}
