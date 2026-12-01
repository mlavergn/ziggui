//! Forms and their editors: `Form`, `Section` and `LabeledContent`, the grouped
//! form, `Settings` and its rows, labeled fields in their chrome, name/value
//! rows (`KeyValueEditor`) and token fields, composed from text fields,
//! buttons, rows and stacks.

const std = @import("std");
const log = std.log.scoped(.ziggui_forms_module);

/// One row of a `KeyValueEditor`: its name and value fields, on the heap.
pub const KeyValueRow = @import("key_value_state.zig").KeyValueRow;
/// What a `KeyValueEditor` edits: name/value rows (`setPairs`, `pairs`, `add`, `remove`, `count`).
pub const KeyValueState = @import("key_value_state.zig").KeyValueState;
/// An editor of name/value rows with an Add button.
pub const KeyValueEditor = @import("key_value_editor.zig").KeyValueEditor;
/// What a `TokenField` edits: the tokens and their input (`setTokens`, `tokens`, `commit`, `remove`).
pub const TokenFieldState = @import("token_field_state.zig").TokenFieldState;
/// A field of short tokens: capsules, then an input that commits on Enter.
pub const TokenField = @import("token_field.zig").TokenField;
/// A composed field's look: the raised ground, a strong hairline border, a 6pt corner.
pub const FieldChrome = @import("field_chrome.zig").FieldChrome;
/// A settings form in columns: labels right-aligned in one column, sections divided.
pub const Form = @import("form.zig").Form;
/// A group of a `Form`'s rows.
pub const Section = @import("form.zig").Section;
/// A `Form` row: a label in the form's label column, its controls beside it.
pub const LabeledContent = @import("form.zig").LabeledContent;
/// A grouped settings form (`.formStyle(.grouped)`): sections one above the other.
pub const GroupedForm = @import("grouped_form.zig").GroupedForm;
/// A grouped form's section: a bold header over a rounded card of rows.
pub const GroupedSection = @import("grouped_form.zig").GroupedSection;
/// A grouped form's section with a note wrapped below its card.
pub const GroupedSectionFooter = @import("grouped_form.zig").GroupedSectionFooter;
/// An app's settings: a toolbar of tabs over the selected page.
pub const Settings = @import("settings.zig").Settings;
/// A settings row: a label and its description, a control at the far edge.
pub const SettingRow = @import("setting_row.zig").SettingRow;
/// A form field: its label over the control, and a line of help under it.
pub const LabeledField = @import("labeled_field.zig").LabeledField;

// -----------------------------------------------------------------------------
// From the views module

/// A read/write handle on a `State` (from the views module).
pub const Binding = @import("../module.zig").Binding;
/// The build arena (from the views module).
pub const BuildScope = @import("../module.zig").BuildScope;
/// A push button with a leading glyph and a role (from the views module).
pub const ButtonIconRoled = @import("../module.zig").ButtonIconRoled;
/// A type-erased tap handler (from the views module).
pub const Callback = @import("../module.zig").Callback;
/// What a frame is painted with (from the views module).
pub const Context = @import("../module.zig").Context;
/// Text made safe to draw: each invalid UTF-8 byte becomes U+FFFD (from the views module).
pub const DisplayText = @import("../module.zig").DisplayText;
/// A full-width rule (from the views module).
pub const Divider = @import("../module.zig").Divider;
/// Nothing, taking no room (from the views module).
pub const Empty = @import("../module.zig").Empty;
/// The keyboard focus (from the views module).
pub const Focus = @import("../module.zig").Focus;
/// A slice mapped to views, spliced into the enclosing stack (from the views module).
pub const ForEach = @import("../module.zig").ForEach;
/// The hover hint a view's `.help(text)` shows (`HelpTip.shared()`) (from the views module).
pub const HelpTip = @import("../module.zig").HelpTip;
/// Children side by side (from the views module).
pub const HStack = @import("../module.zig").HStack;
/// An icon from the icon font (from the views module).
pub const Icon = @import("../module.zig").Icon;
/// A borderless tappable glyph (from the views module).
pub const IconButton = @import("../module.zig").IconButton;
/// A filled rectangle (from the views module).
pub const Rectangle = @import("../module.zig").Rectangle;
/// A scrolling viewport at the top (from the views module).
pub const ScrollView = @import("../module.zig").ScrollView;
/// Flexible space in a stack (from the views module).
pub const Spacer = @import("../module.zig").Spacer;
/// Builds stack views (from the views module).
pub const StackBuilder = @import("../module.zig").StackBuilder;
/// One tab of a `TabView` (from the views module).
pub const Tab = @import("../module.zig").Tab;
/// A headless window for the unit tests (from the views module).
pub const TestWindow = @import("../module.zig").TestWindow;
/// One line of text (from the views module).
pub const Text = @import("../module.zig").Text;
/// A one-line text field (from the views module).
pub const TextField = @import("../module.zig").TextField;
/// A text field's buffer, caret and selection (from the views module).
pub const TextFieldState = @import("../module.zig").TextFieldState;
/// A switch over a `Binding(bool)` (from the views module).
pub const Toggle = @import("../module.zig").Toggle;
/// A node of the view tree (from the views module).
pub const View = @import("../module.zig").View;
/// Measures and renders view trees, drawing their overlays (`render`, `renderScaled`, `measure`) (from the views module).
pub const ViewRenderer = @import("../module.zig").ViewRenderer;
/// Children stacked vertically (from the views module).
pub const VStack = @import("../module.zig").VStack;
/// Text that wraps to the width it is given (from the views module).
pub const WrappedText = @import("../module.zig").WrappedText;

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    // Nothing here does I/O to trace.
    _ = log;
    _ = @import("field_chrome.zig");
    _ = @import("form.zig");
    _ = @import("grouped_form.zig");
    _ = @import("key_value_editor.zig");
    _ = @import("key_value_state.zig");
    _ = @import("labeled_field.zig");
    _ = @import("setting_row.zig");
    _ = @import("settings.zig");
    _ = @import("token_field.zig");
    _ = @import("token_field_state.zig");
}
