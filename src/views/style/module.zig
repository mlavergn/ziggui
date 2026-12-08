//! The values view modifiers take: button, toggle, picker, field and editor
//! styles, fonts, fills and materials, frames, alignment and visibility.

const std = @import("std");
const log = std.log.scoped(.ziggui_style_module);
const mod = @import("../module.zig");

/// How a `Button` or `IconButton` draws its chrome (`.buttonStyle()`).
pub const ButtonStyle = @import("button_style.zig").ButtonStyle;
/// How a checkbox `Toggle` draws its box (`.checkboxStyle()`).
pub const CheckboxStyle = @import("checkbox_style.zig").CheckboxStyle;
/// How a `Toggle` draws: a switch or a checkbox (`.toggleStyle()`).
pub const ToggleStyle = @import("toggle_style.zig").ToggleStyle;
/// How a `Picker` draws: segmented or a pop-up menu (`.pickerStyle()`).
pub const PickerStyle = @import("picker_style.zig").PickerStyle;
/// How a `TextField` draws its chrome (`.textFieldStyle()`).
pub const TextFieldStyle = @import("text_field_style.zig").TextFieldStyle;
/// How a `TextEditor` draws its chrome (`.textEditorStyle()`).
pub const TextEditorStyle = @import("text_editor_style.zig").TextEditorStyle;
/// The colors a `TextEditor` draws its caret, selection, gutter and matches in.
pub const TextEditorColors = @import("text_editor_colors.zig").TextEditorColors;
/// How a presented overlay is drawn.
pub const OverlayStyle = @import("overlay_style.zig").OverlayStyle;
/// Where a sheet or alert stands in its window: centred, or its top held still.
pub const PresentationPlacement = @import("presentation_placement.zig").PresentationPlacement;
/// What the pointer looks like over a view (`.pointerStyle()`).
pub const PointerStyle = @import("pointer_style.zig").PointerStyle;
/// Whether scroll views draw their scrollbars (`.scrollIndicators()`).
pub const ScrollIndicatorVisibility = @import("scroll_indicator_visibility.zig").ScrollIndicatorVisibility;
/// Whether a view's text can be selected (`.textSelection()`).
pub const TextSelectability = @import("text_selectability.zig").TextSelectability;
/// How a `WrappedText` lines up its lines (`.multilineTextAlignment()`).
pub const TextAlignment = @import("text_alignment.zig").TextAlignment;
/// Where a `Text` too long for its width is cut (`.truncationMode()`).
pub const TruncationMode = @import("truncation_mode.zig").TruncationMode;
/// Whether a part of a view shows (`.automatic`, `.visible`, `.hidden`), as SwiftUI's `Visibility`.
pub const Visibility = @import("visibility.zig").Visibility;
/// The leading or trailing side of a view, as SwiftUI's `HorizontalEdge`.
pub const HorizontalEdge = @import("horizontal_edge.zig").HorizontalEdge;
/// A drawer column's min, ideal and max widths.
pub const ColumnWidth = @import("column_width.zig").ColumnWidth;
/// The outline a shape view fills.
pub const ShapeKind = @import("shape_kind.zig").ShapeKind;
/// A translucent, blurred background.
pub const Material = @import("material.zig").Material;
/// A material's tint scale and blur.
pub const MaterialSpecification = @import("material.zig").MaterialSpecification;
/// What a background or shape is filled with.
pub const Fill = @import("fill.zig").Fill;
/// A two-color linear gradient fill.
pub const GradientFill = @import("fill.zig").GradientFill;
/// The font a view draws in (SwiftUI's `Font`): a semantic size or `.custom(name, size)`.
pub const Font = @import("font.zig").Font;
/// A family by name at a size.
pub const CustomFont = @import("font.zig").CustomFont;
/// Named typographic styles.
pub const FontToken = @import("font_token.zig").FontToken;
/// A `.frame(...)` modifier's sizes and alignment.
pub const FrameSpecification = @import("frame_specification.zig").FrameSpecification;
/// How a `SceneView` draws its scene and takes gestures.
pub const SceneViewOptions = @import("scene_view_options.zig").SceneViewOptions;
/// How a focusable view takes the keyboard focus (SwiftUI's `FocusInteractions`).
pub const FocusInteractions = @import("focus_interactions.zig").FocusInteractions;

// -----------------------------------------------------------------------------
// From the views module

/// Builds stack views from tuples or slices (`fromSlice` keeps its slice) (from the views module).
pub const StackBuilder = mod.StackBuilder;
/// A headless frame for the view engine's unit tests (from the views module).
pub const TestEnvironment = mod.TestEnvironment;
/// A headless window for the unit tests (from the views module).
pub const TestWindow = mod.TestWindow;
/// One line of text (from the views module).
pub const Text = mod.Text;
/// A one-line text field (from the views module).
pub const TextField = mod.TextField;
/// A text field's buffer, caret and selection (from the views module).
pub const TextFieldState = mod.TextFieldState;
/// A node of the view tree (from the views module).
pub const View = mod.View;

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    // Nothing here does I/O to trace.
    _ = log;
    _ = @import("button_style.zig");
    _ = @import("checkbox_style.zig");
    _ = @import("toggle_style.zig");
    _ = @import("picker_style.zig");
    _ = @import("text_field_style.zig");
    _ = @import("text_editor_style.zig");
    _ = @import("text_editor_colors.zig");
    _ = @import("overlay_style.zig");
    _ = @import("pointer_style.zig");
    _ = @import("scroll_indicator_visibility.zig");
    _ = @import("text_selectability.zig");
    _ = @import("text_alignment.zig");
    _ = @import("visibility.zig");
    _ = @import("horizontal_edge.zig");
    _ = @import("column_width.zig");
    _ = @import("shape_kind.zig");
    _ = @import("material.zig");
    _ = @import("fill.zig");
    _ = @import("font.zig");
    _ = @import("font_token.zig");
    _ = @import("frame_specification.zig");
    _ = @import("scene_view_options.zig");
    _ = @import("focus_interactions.zig");
    _ = @import("truncation_mode.zig");
}
