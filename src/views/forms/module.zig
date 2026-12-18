//! Forms and their editors: `Form`, `Section` and `LabeledContent`, the grouped
//! form, `Settings` and its rows, labeled fields in their chrome and token
//! fields, composed from text fields, buttons, rows and stacks. The name/value
//! rows editor (`KeyValueEditor`) is a component.

const std = @import("std");
const log = std.log.scoped(.ziggui_forms_module);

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
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    // Nothing here does I/O to trace.
    _ = log;
}
