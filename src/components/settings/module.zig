//! The Settings components: the panes an app's Settings window is made of,
//! each in one shape (`SettingsPaneShape`) over a value the app saves, the
//! rows they share, and `ThemePicker`. The window that holds them
//! (`SettingsWindow`, `SettingsSheet`) is the window module's.

const std = @import("std");
const log = std.log.scoped(.ziggui_settings_module);

/// The shape every Settings pane takes, checked at compile time (`SettingsPaneShape.check`).
pub const SettingsPaneShape = @import("settings_pane_shape.zig").SettingsPaneShape;
/// A settings page's theme choice: the theme families' little windows over the accent swatches.
pub const ThemePicker = @import("theme_picker.zig").ThemePicker;
/// A Settings pane over an `AppearanceSettings`: appearance, high contrast, theme family, accent and macOS look.
pub const AppearancePane = @import("appearance_pane.zig").AppearancePane;
/// A Settings pane over a `FontSettings`: the interface's and the monospaced families and sizes.
pub const FontsPane = @import("fonts_pane.zig").FontsPane;
/// A Settings pane over a `TextEditorSettings`: the editor's faces, indentation, line endings, gutter, wrapping and colors.
pub const EditingPane = @import("editing_pane.zig").EditingPane;
/// One of the colors an `EditingPane` sets, each the theme's while unset.
pub const EditingColor = @import("editing_pane.zig").EditingColor;
/// A Settings pane over a `PowerSettings`: Allow screensaver and Allow sleep, applied as they change.
pub const PowerPane = @import("power_pane.zig").PowerPane;
/// A note under a Settings control: callout text in the secondary label color, wrapped.
pub const SettingsNote = @import("settings_rows.zig").SettingsNote;
/// The Restore Defaults row a Settings page ends with, disabled at the defaults.
pub const SettingsRestoreRow = @import("settings_rows.zig").SettingsRestoreRow;
/// A font row: a family's pop-up and a size's stepper over a preview line.
pub const SettingsFontRow = @import("settings_rows.zig").SettingsFontRow;
/// Which families a font row's pop-up offers, and a family's index in them.
pub const SettingsFontFamily = @import("settings_font_family.zig").SettingsFontFamily;
/// What a `SettingsFontRow` shows and binds.
pub const SettingsFontRowOptions = @import("settings_font_row_options.zig").SettingsFontRowOptions;

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    // Nothing here does I/O to trace.
    _ = log;
    _ = @import("settings_pane_shape.zig");
    _ = @import("theme_picker.zig");
    _ = @import("appearance_pane.zig");
    _ = @import("fonts_pane.zig");
    _ = @import("editing_pane.zig");
    _ = @import("power_pane.zig");
    _ = @import("settings_rows.zig");
    _ = @import("settings_font_row_options.zig");
}

test "every pane has the Settings pane shape" {
    SettingsPaneShape.check(AppearancePane);
    SettingsPaneShape.check(FontsPane);
    SettingsPaneShape.check(EditingPane);
    SettingsPaneShape.check(PowerPane);
}
