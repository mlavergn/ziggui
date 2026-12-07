//! An app's look: the appearance (light, dark, as the system), the theme family
//! and accent, the fonts, the values an app saves them in, and the pickers and
//! Settings pages that choose them.

const std = @import("std");
const log = std.log.scoped(.ziggui_appearance_module);
const mod = @import("../module.zig");

/// An app's accent, a setting: the brand's orange or one of macOS's (`theme` applies it, the macOS Liquid Glass dark on black; `themeForLook` for a chosen `MacosLook`).
pub const Accent = @import("accent.zig").Accent;
/// An app's appearance setting: follow the system, light or dark.
pub const Appearance = @import("appearance.zig").Appearance;
/// An app's look as one plain value it keeps and saves: appearance, high contrast, theme family, accent and macOS look.
pub const AppearanceSettings = @import("appearance_settings.zig").AppearanceSettings;
/// A Settings sheet's Appearance section and page (`page`, `tab`), its pickers and High contrast bound to an `AppearanceSettings`.
pub const AppearanceControls = @import("appearance_controls.zig").AppearanceControls;
/// A settings page's appearance choice: Auto, Light and Dark as little windows.
pub const AppearancePicker = @import("appearance_picker.zig").AppearancePicker;
/// A settings page's theme choice: a little window per theme family, then the accent swatches.
pub const ThemePicker = @import("theme_picker.zig").ThemePicker;
/// The theme families alone, as mini renderings with their names as hover hints.
pub const ThemeFamilyPicker = @import("theme_picker.zig").ThemeFamilyPicker;
/// A settings page's theme family choice: `ThemePicker`'s titled little windows without the accent swatches.
pub const ThemeFamilyChoices = @import("theme_picker.zig").ThemeFamilyChoices;
/// `ThemeFamilyChoices` drawn in high contrast while the app draws in it.
pub const ThemeFamilyChoicesWithContrast = @import("theme_picker.zig").ThemeFamilyChoicesWithContrast;
/// A settings page's accent choice: a swatch for the theme family's own accent, then one per `Accent`, and the chosen one's name.
pub const AccentPicker = @import("theme_picker.zig").AccentPicker;
/// An app's fonts as one plain value it keeps and saves: the interface's family and size, the monospaced family and size.
pub const FontSettings = @import("font_settings.zig").FontSettings;
/// Which of `FontSettings`' two faces a size belongs to.
pub const FontKind = @import("font_settings.zig").FontKind;
/// A Settings page of fonts, its controls bound to a `FontSettings`.
pub const FontControls = @import("font_controls.zig").FontControls;
/// The frame both settings pickers draw a choice in (internal to the controls).
pub const ThumbnailChoice = @import("thumbnail_choice.zig").ThumbnailChoice;
/// An editor's settings as one plain value an app keeps and saves.
pub const TextEditorSettings = @import("text_editor_settings.zig").TextEditorSettings;

// -----------------------------------------------------------------------------
// From the views module

/// A read/write handle on a `State` (from the views module).
pub const Binding = mod.Binding;
/// The build arena, published theme and tokens, viewport, wrap cache and link handler (`BuildScope.shared()`) (from the views module).
pub const BuildScope = mod.BuildScope;
/// A tap handler (`init` wraps a method, `action` a function, `select` a selection) (from the views module).
pub const Callback = mod.Callback;
/// A view that paints itself through a callback (from the views module).
pub const Canvas = mod.Canvas;
/// A filled circle (from the views module).
pub const Circle = mod.Circle;
/// A family by name at a size (from the views module).
pub const CustomFont = mod.CustomFont;
/// Named typographic styles (from the views module).
pub const FontToken = mod.FontToken;
/// A settings form in columns: labels right-aligned in one column, sections divided (from the views module).
pub const Form = mod.Form;
/// What a `Canvas` draws with (SwiftUI's `GraphicsContext`) (from the views module).
pub const GraphicsContext = mod.GraphicsContext;
/// What Tab inserts: spaces or a tab character (from the views module).
pub const IndentationStyle = mod.IndentationStyle;
/// A `Form` row: a label in the form's label column, its controls beside it (from the views module).
pub const LabeledContent = mod.LabeledContent;
/// How a document's lines end on disk: LF or CRLF (from the views module).
pub const LineEnding = mod.LineEnding;
/// A picker over a selection binding: segmented or a pop-up menu (`.pickerStyle()`) (from the views module).
pub const Picker = mod.Picker;
/// A filled rectangle (from the views module).
pub const Rectangle = mod.Rectangle;
/// A scroll view's app-owned offset and extents (from the views module).
pub const ScrollState = mod.ScrollState;
/// A group of a `Form`'s rows (from the views module).
pub const Section = mod.Section;
/// Builds stack views from tuples or slices (`fromSlice` keeps its slice) (from the views module).
pub const StackBuilder = mod.StackBuilder;
/// A headless window for the unit tests (from the views module).
pub const TestWindow = mod.TestWindow;
/// One line of text (from the views module).
pub const Text = mod.Text;
/// A multi-line text editor (from the views module).
pub const TextEditor = mod.TextEditor;
/// The colors a `TextEditor` draws its caret, selection, gutter and matches in (from the views module).
pub const TextEditorColors = mod.TextEditorColors;
/// A text field's buffer, caret and selection (from the views module).
pub const TextFieldState = mod.TextFieldState;
/// How an editor indents: tabs or spaces, and a level's width (from the views module).
pub const TextIndentation = mod.TextIndentation;
/// Children stacked vertically (from the views module).
pub const VStack = mod.VStack;
/// A node of the view tree (from the views module).
pub const View = mod.View;
/// Text that wraps to the width it is given (from the views module).
pub const WrappedText = mod.WrappedText;
/// A push button (from the views module).
pub const Button = mod.Button;
/// How a `DiffView` lays out a row, its default text size among its measures (from the views module).
pub const DiffLayout = mod.DiffLayout;
/// Children side by side (from the views module).
pub const HStack = mod.HStack;
/// A stepper over a `Binding(i64)` (from the views module).
pub const Stepper = mod.Stepper;
/// One page of a `TabView` or a `Settings` toolbar (from the views module).
pub const Tab = mod.Tab;
/// A labeled on/off switch or checkbox (from the views module).
pub const Toggle = mod.Toggle;

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    // Nothing here does I/O to trace.
    _ = log;
    _ = @import("accent.zig");
    _ = @import("appearance.zig");
    _ = @import("appearance_settings.zig");
    _ = @import("appearance_controls.zig");
    _ = @import("appearance_picker.zig");
    _ = @import("theme_picker.zig");
    _ = @import("thumbnail_choice.zig");
    _ = @import("text_editor_settings.zig");
    _ = @import("font_settings.zig");
    _ = @import("font_controls.zig");
}
