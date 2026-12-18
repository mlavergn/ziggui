//! An app's look: the appearance (light, dark, as the system), the theme family
//! and accent, the fonts, the values an app saves them in, and the pickers and
//! Settings pages that choose them.

const std = @import("std");
const log = std.log.scoped(.ziggui_appearance_module);

/// An app's accent, a setting: the brand's orange or one of macOS's (`theme` applies it, the macOS Liquid Glass dark on black; `themeForLook` for a chosen `MacosLook`).
pub const Accent = @import("accent.zig").Accent;
/// An app's appearance setting: follow the system, light or dark.
pub const Appearance = @import("appearance.zig").Appearance;
/// An app's look as one plain value it keeps and saves: appearance, high contrast, theme family, accent and macOS look.
pub const AppearanceSettings = @import("appearance_settings.zig").AppearanceSettings;
/// A settings page's appearance choice: Auto, Light and Dark as little windows.
pub const AppearancePicker = @import("appearance_picker.zig").AppearancePicker;
/// The theme families alone, as mini renderings with their names as hover hints.
pub const ThemeFamilyPicker = @import("theme_picker.zig").ThemeFamilyPicker;
/// A settings page's theme family choice: the settings component's `ThemePicker`'s titled little windows without the accent swatches.
pub const ThemeFamilyChoices = @import("theme_picker.zig").ThemeFamilyChoices;
/// `ThemeFamilyChoices` drawn in high contrast while the app draws in it.
pub const ThemeFamilyChoicesWithContrast = @import("theme_picker.zig").ThemeFamilyChoicesWithContrast;
/// A settings page's accent choice: a swatch for the theme family's own accent, then one per `Accent`, and the chosen one's name.
pub const AccentPicker = @import("theme_picker.zig").AccentPicker;
/// An app's fonts as one plain value it keeps and saves: the interface's family and size, the monospaced family and size.
pub const FontSettings = @import("font_settings.zig").FontSettings;
/// Which of `FontSettings`' two faces a size belongs to.
pub const FontKind = @import("font_settings.zig").FontKind;
/// The frame both settings pickers draw a choice in (internal to the controls).
pub const ThumbnailChoice = @import("thumbnail_choice.zig").ThumbnailChoice;
/// An editor's settings as one plain value an app keeps and saves.
pub const TextEditorSettings = @import("text_editor_settings.zig").TextEditorSettings;

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    // Nothing here does I/O to trace.
    _ = log;
}
