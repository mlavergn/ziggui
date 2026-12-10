//! A settings page's theme choice, assembled: the theme families as little
//! windows (`ThemeFamilyChoices`) over the accent swatches (`AccentPicker`).

// View constructors are PascalCase functions, as in SwiftUI (see CLAUDE.md).
// zlint-disable case-convention

const std = @import("std");
const log = std.log.scoped(.ziggui_theme_picker);
const renderer = @import("renderer");
const views = @import("views");

/// A theme picker for a settings page: a little window for each theme
/// family, drawn in that family's colors, title bar and corners in the
/// appearance on show and the accent chosen, over its name, the chosen one
/// ringed in the accent; under them a swatch for the chosen family's own
/// accent, then one for each `Accent`, the chosen one marked, and its name.
/// A tap chooses either. It only records the choices: the app draws in
/// `Accent.atChoice(accent)`'s theme of the family (`Accent.theme`), or the
/// family's own (`ThemeFamily.forScheme`) when that is null. Put it in a
/// `Form` with `LabeledContent("Theme:", …)`; for the accent on a row of its
/// own, `ThemeFamilyChoices` and `AccentPicker`.
///
/// - `family`: the chosen family's index in `ThemeFamily.all`; app-owned.
/// - `accent`: the chosen accent's choice index (`Accent.atChoice`); app-owned.
/// - Returns: the picker, as wide as its five families.
pub fn ThemePicker(family: views.Binding(i64), accent: views.Binding(i64)) views.View {
    return views.StackBuilder.make(.vertical, 12, .leading, .{
        views.ThemeFamilyChoices(family, accent),
        views.AccentPicker(family, accent),
    });
}

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    // Nothing here does I/O to trace.
    _ = log;
}

test "the theme picker takes a tap on each family and each accent swatch" {
    const window = try views.TestWindow.create(std.testing.allocator);
    defer window.destroy();
    var family = renderer.State(i64).init(std.testing.allocator, 0);
    defer family.deinit();
    var accent = renderer.State(i64).init(std.testing.allocator, 0);
    defer accent.deinit();
    window.begin(renderer.MacosTheme.light);
    const picker = ThemePicker(family.binding(), accent.binding());
    window.end();
    var frame = try window.render(picker, 420, 120);
    defer frame.deinit();
    // Five families, the family's own accent and one swatch per `Accent`.
    try std.testing.expectEqual(@as(usize, renderer.ThemeFamily.all.len + views.Accent.all.len + 1), window.hits.items.len);
}
