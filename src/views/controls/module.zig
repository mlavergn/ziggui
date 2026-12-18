//! The controls: text, buttons, switches, sliders, steppers, progress bars,
//! pickers, segmented controls and radio groups, text fields and editors,
//! labels, badges, key caps, the text blocks a reply or a document is drawn
//! with (a code block, a quote), and a chat's pieces (a status mark, a chip,
//! a bubble). View constructors over the view engine in
//! `core/`; images, shapes, icons and drawings are in `drawing/`.

const std = @import("std");
const log = std.log.scoped(.ziggui_controls_module);

/// One line of text.
pub const Text = @import("text.zig").Text;
/// Text that wraps to the width it is given.
pub const WrappedText = @import("text.zig").WrappedText;
/// A wrapped paragraph of styled spans.
pub const RichText = @import("text.zig").RichText;
/// Preformatted spans: leading spaces survive and lines do not wrap.
pub const RichTextPreformatted = @import("text.zig").RichTextPreformatted;
/// A wrapped paragraph of styled spans at a given line height.
pub const RichTextSpaced = @import("text.zig").RichTextSpaced;
/// One line of text with runs of it marked, as search results mark a match.
pub const HighlightedText = @import("text.zig").HighlightedText;
/// Three bouncing dots.
pub const LoadingDots = @import("loading_dots.zig").LoadingDots;
/// A ring of dots turning: a small indeterminate busy mark.
pub const Spinner = @import("spinner.zig").Spinner;
/// A push button.
pub const Button = @import("button.zig").Button;
/// A push button with a role.
pub const ButtonRoled = @import("button.zig").ButtonRoled;
/// A push button with a leading glyph.
pub const ButtonIcon = @import("button.zig").ButtonIcon;
/// A push button with a leading glyph and a role.
pub const ButtonIconRoled = @import("button.zig").ButtonIconRoled;
/// A switch over a `Binding(bool)`.
pub const Toggle = @import("toggle.zig").Toggle;
/// A slider over a range.
pub const Slider = @import("slider.zig").Slider;
/// A stepper over a range.
pub const Stepper = @import("stepper.zig").Stepper;
/// A progress bar.
pub const ProgressView = @import("progress_view.zig").ProgressView;
/// A picker over a selection binding: segmented or a pop-up menu.
pub const Picker = @import("picker.zig").Picker;
/// A one-line text field.
pub const TextField = @import("text_field.zig").TextField;
/// A one-line field that shows dots instead of its text.
pub const SecureField = @import("text_field.zig").SecureField;
/// A multi-line text editor.
pub const TextEditor = @import("text_editor.zig").TextEditor;
/// A title behind a color swatch.
pub const Label = @import("label.zig").Label;
/// A push button with its keyboard shortcut in a key cap after the label.
pub const ButtonKeyed = @import("button.zig").ButtonKeyed;
/// What a `Badge` says: its soft ground and strong text (`ground`, `text`).
pub const BadgeTone = @import("badge_tone.zig").BadgeTone;
/// A short label on a soft ground in its tone's strong color.
pub const Badge = @import("badge.zig").Badge;
/// A keyboard key's glyph in a small cap.
pub const KeyCap = @import("key_cap.zig").KeyCap;
/// A segmented control of equal segments, a neutral thumb on a track.
pub const SegmentedControl = @import("segmented_control.zig").SegmentedControl;
/// A segmented control of icons, each segment a Lucide icon with a title.
pub const IconSegmentedControl = @import("segmented_control.zig").IconSegmentedControl;
/// One segment of an `IconSegmentedControl`: its icon and title.
pub const IconSegment = @import("icon_segment.zig").IconSegment;
/// A color picker: a title and a row of swatches.
pub const ColorPicker = @import("color_picker.zig").ColorPicker;
/// Preformatted text on a tinted panel, wrapped and selectable.
pub const CodeBlock = @import("text_blocks.zig").CodeBlock;
/// A round mark for a row's state.
pub const StatusMark = @import("chat.zig").StatusMark;
/// Where the thing a `StatusMark` stands for is.
pub const StatusMarkState = @import("status_mark_state.zig").StatusMarkState;
/// A small capsule: a mode, a model, an attachment.
pub const Chip = @import("chat.zig").Chip;
/// A message bubble.
pub const Bubble = @import("chat.zig").Bubble;
/// A quoted block behind a bar.
pub const Quote = @import("text_blocks.zig").Quote;
/// A vertical group of radio buttons.
pub const RadioGroup = @import("radio_group.zig").RadioGroup;
/// A pill around related controls (SwiftUI's `ControlGroup`).
pub const ControlGroup = @import("control_group.zig").ControlGroup;
/// How a `ControlGroup` lays its items out.
pub const ControlGroupOptions = @import("control_group_options.zig").ControlGroupOptions;
/// An icon button in a `ControlGroup`.
pub const ControlButton = @import("control_group.zig").ControlButton;
/// An on/off icon in a `ControlGroup`.
pub const ControlToggle = @import("control_group.zig").ControlToggle;
/// One of several icons in a `ControlGroup`.
pub const ControlChoice = @import("control_group.zig").ControlChoice;

/// The keys a focused control takes (internal to the controls' constructors).
pub const ControlKeys = @import("control_keys.zig").ControlKeys;

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    // Nothing here does I/O to trace.
    _ = log;
}
