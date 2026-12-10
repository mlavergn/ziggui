//! The rows every Settings pane shares: the note under a control, a font's
//! family and size, and the Restore Defaults row a page ends with.

// View constructors are PascalCase functions, as in SwiftUI (see CLAUDE.md).
// zlint-disable case-convention

const std = @import("std");
const log = std.log.scoped(.ziggui_settings_rows);
const mod = @import("module.zig");
const renderer = @import("renderer");
const views = @import("views");

/// The measures and text a `SettingsFontRow` draws with.
const SettingsFontRowLayout = struct {
    const Self = @This();

    /// A size stepper's width: its label and chevrons, kept beside the family's pop-up.
    const stepper_width: f32 = 84;

    /// The line each face's preview draws.
    const preview_text = "The quick brown fox jumps over the lazy dog 0123456789";
};

/// A note under a Settings control, saying what it does or what it draws in
/// now: callout text in the secondary label color, wrapped to the row.
///
/// - `text`: the note.
/// - Returns: the note's view.
pub fn SettingsNote(text: []const u8) views.View {
    return views.WrappedText(text).font(.callout).foregroundStyle(views.BuildScope.shared().tokens().secondary_label);
}

/// The Restore Defaults row a Settings page ends with: the button in the
/// content column of its `Form`, the label column left blank, disabled while
/// the settings are already the defaults.
///
/// - `action`: puts the defaults back (the pane's `restoreDefaults`).
/// - `at_defaults`: whether the settings already are the defaults.
/// - `help`: the button's hint, naming what goes back.
/// - Returns: the `LabeledContent` row.
pub fn SettingsRestoreRow(action: views.Callback, at_defaults: bool, help: []const u8) views.View {
    return views.LabeledContent("", views.Button("Restore Defaults", action).disabled(at_defaults).help(help));
}

/// A font row: its family's pop-up beside its size's stepper (labeled
/// "13 pt"), over a preview line in the face chosen, cut at the row's end
/// rather than wrapped. A Fonts page's Interface and Monospaced rows and an
/// editor's faces are each one.
///
/// - `options`: the label, bindings, hints and preview face.
/// - Returns: the `LabeledContent` row.
pub fn SettingsFontRow(options: mod.SettingsFontRowOptions) views.View {
    const scope = views.BuildScope.shared();
    const size_label = scope.allocator().print("{d} pt", .{@as(i64, @intFromFloat(@round(options.face.size)))}) catch @panic("oom");
    const stepper = views.Stepper(size_label, options.size, @intFromFloat(options.min_size), @intFromFloat(options.max_size), 1).frameWidth(SettingsFontRowLayout.stepper_width);
    var preview = views.Text(SettingsFontRowLayout.preview_text).font(.custom(options.face.name, options.face.size));
    if (options.monospaced) preview = preview.monospaced();
    return views.LabeledContent(options.label, views.VStack(.{
        views.HStack(.{
            views.Picker(options.family, options.names).help(options.family_help),
            stepper.help(options.size_help),
        }).spacing(12),
        preview.lineLimit(1).foregroundStyle(scope.tokens().secondary_label),
    }).spacing(6).alignment(.leading));
}

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    // Nothing here does I/O to trace.
    _ = log;
    _ = mod;
}

/// Helpers for the tests below.
const TestSupport = struct {
    const Self = @This();

    /// How many times Restore Defaults ran.
    restores: u32 = 0,

    /// Counts a restore.
    ///
    /// - `self`: the probe.
    fn restore(self: *Self) void {
        self.restores += 1;
    }
};

test "the restore row's button runs its action, and is disabled at the defaults" {
    var probe: TestSupport = .{};
    const window = try views.TestWindow.create(std.testing.allocator);
    defer window.destroy();
    for ([_]bool{ false, true }) |at_defaults| {
        window.begin(renderer.MacosTheme.light);
        const form = views.Form(.{views.Section(.{SettingsRestoreRow(views.Callback.init(TestSupport, &probe, TestSupport.restore), at_defaults, "Put it back")})});
        window.end();
        var frame = try window.render(form, 400, 80);
        defer frame.deinit();
        try std.testing.expectEqual(@as(usize, 1), window.hits.items.len);
        const hit = window.hits.items[0];
        try std.testing.expectEqual(at_defaults, hit.disabled);
        _ = window.tap(.{ .x = hit.rect.midX(), .y = hit.rect.midY() });
    }
    try std.testing.expectEqual(@as(u32, 1), probe.restores);
}
