//! Forms and their editors: `Form`, `Section` and `LabeledContent`, the grouped
//! form, `Settings` and its rows, labeled fields in their chrome, name/value
//! rows (`KeyValueEditor`), token fields, a local file and folder picker
//! (`FileBrowser`), a search field and the find bar around one, composed from
//! text fields, buttons, rows and stacks.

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
/// What a `FileNode` is: a folder or a file.
pub const FileNodeKind = @import("file_browser_state.zig").FileNodeKind;
/// One entry of a `FileBrowser`'s folder.
pub const FileNode = @import("file_browser_state.zig").FileNode;
/// What a `FileBrowser` picks: a path and what it is.
pub const FilePick = @import("file_browser_state.zig").FilePick;
/// What a `FileBrowser` shows (`open`, `up`, `enter`, `move`, `select`, `pickAlloc`).
pub const FileBrowserState = @import("file_browser_state.zig").FileBrowserState;
/// A local file and folder picker drawn in the window.
pub const FileBrowser = @import("file_browser.zig").FileBrowser;
/// A search field: a magnifying glass, the text, and a clear button.
pub const SearchField = @import("search_field.zig").SearchField;
/// Where a find stands: which match is current, of how many.
pub const FindCount = @import("find_count.zig").FindCount;
/// What a `FindBar`'s field, buttons and keys do (`handleKey`).
pub const FindActions = @import("find_actions.zig").FindActions;
/// A find bar's replace row: its field and its buttons.
pub const FindReplace = @import("find_actions.zig").FindReplace;
/// What a find's matches were found for: the source, its version, the query and the options.
pub const FindMatchesKey = @import("find_matches.zig").FindMatchesKey;
/// A find's matches, kept until what was searched, the query or the options change.
pub const FindMatches = @import("find_matches.zig").FindMatches;
/// A text editor's find and replace, which `View.findNavigator` attaches.
pub const TextFindState = @import("text_find_state.zig").TextFindState;
/// A find bar: a search field, the count, and Previous, Next and Done.
pub const FindBar = @import("find_bar.zig").FindBar;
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

/// The build arena, published theme and tokens, viewport, wrap cache and link handler (`BuildScope.shared()`), from the views module.
pub const BuildScope = @import("../module.zig").BuildScope;
/// A tap handler (`init` wraps a method, `action` a function, `select` a selection), from the views module.
pub const Callback = @import("../module.zig").Callback;
/// The frame clock, and the wake a worker asks for a frame with (`FrameClock.shared()`), from the views module.
pub const FrameClock = @import("../module.zig").FrameClock;
/// The keyboard focus (`Focus.shared()`), from the views module.
pub const Focus = @import("../module.zig").Focus;
/// A push button with a role (from the views module).
pub const ButtonRoled = @import("../module.zig").ButtonRoled;
/// A key press, platform-neutral (from the views module).
pub const Key = @import("../module.zig").Key;
/// A push button with a leading glyph and a role (from the views module).
pub const ButtonIconRoled = @import("../module.zig").ButtonIconRoled;
/// A borderless tappable glyph (from the views module).
pub const IconButton = @import("../module.zig").IconButton;
/// A glyph from the icon font (from the views module).
pub const Icon = @import("../module.zig").Icon;
/// Flexible space in a stack (from the views module).
pub const Spacer = @import("../module.zig").Spacer;
/// Builds stack views from tuples or slices (`fromSlice` keeps its slice), from the views module.
pub const StackBuilder = @import("../module.zig").StackBuilder;
/// A headless window for the unit tests (from the views module).
pub const TestWindow = @import("../module.zig").TestWindow;
/// One line of text (from the views module).
pub const Text = @import("../module.zig").Text;
/// A one-line text field (from the views module).
pub const TextField = @import("../module.zig").TextField;
/// A text field's buffer, caret and selection (from the views module).
pub const TextFieldState = @import("../module.zig").TextFieldState;
/// The right-click menu of text fields (from the views module).
pub const TextContextMenu = @import("../module.zig").TextContextMenu;
/// Nothing, taking no room (from the views module).
pub const Empty = @import("../module.zig").Empty;
/// A full-width rule (from the views module).
pub const Divider = @import("../module.zig").Divider;
/// Taps, drags and the click count of the tap being dispatched (`PointerInput.shared()`), from the views module.
pub const PointerInput = @import("../module.zig").PointerInput;
/// A scroll offset kept across frames (from the views module).
pub const ScrollState = @import("../module.zig").ScrollState;
/// SDL3 keycodes and modifier bits as named constants (from the views module).
pub const SdlKey = @import("../module.zig").SdlKey;
/// A vertical list of equal rows that builds only the rows in view (from the views module).
pub const VirtualList = @import("../module.zig").VirtualList;
/// The build-time theme colors (from the views module).
pub const BuildTokens = @import("../module.zig").BuildTokens;
/// Shared control measures (from the views module).
pub const ControlMetrics = @import("../module.zig").ControlMetrics;
/// A list row that shows its selection (from the views module).
pub const SelectableRow = @import("../module.zig").SelectableRow;
/// The colors a `SelectableRow`'s content is drawn in (from the views module).
pub const SelectableRowStyle = @import("../module.zig").SelectableRowStyle;
/// A switch over a `Binding(bool)` (from the views module).
pub const Toggle = @import("../module.zig").Toggle;
/// A node of the view tree (from the views module).
pub const View = @import("../module.zig").View;
/// Children stacked vertically (from the views module).
pub const VStack = @import("../module.zig").VStack;

/// How a text search matches (from the views module).
pub const TextSearchOptions = @import("../module.zig").TextSearchOptions;
/// A text search (from the views module).
pub const TextSearch = @import("../module.zig").TextSearch;
/// A run of a text's bytes (from the views module).
pub const TextRange = @import("../module.zig").TextRange;
/// A frame of one window (from the views module).
pub const FrameStamp = @import("../module.zig").FrameStamp;
/// A read/write handle on a value (from the views module).
pub const Binding = @import("../module.zig").Binding;
/// A button's role (from the views module).
pub const ButtonRole = @import("../module.zig").ButtonRole;
/// A multi-line editor (from the views module).
pub const TextEditor = @import("../module.zig").TextEditor;
/// What a frame is painted with (from the views module).
pub const Context = @import("../module.zig").Context;
/// Text made safe to draw: each invalid UTF-8 byte becomes U+FFFD (from the views module).
pub const DisplayText = @import("../module.zig").DisplayText;
/// A slice mapped to views, spliced into the enclosing stack (from the views module).
pub const ForEach = @import("../module.zig").ForEach;
/// Children side by side (from the views module).
pub const HStack = @import("../module.zig").HStack;
/// The hover hint a view's `.help(text)` shows (`HelpTip.shared()`) (from the views module).
pub const HelpTip = @import("../module.zig").HelpTip;
/// A filled rectangle (from the views module).
pub const Rectangle = @import("../module.zig").Rectangle;
/// A scrolling viewport at the top (from the views module).
pub const ScrollView = @import("../module.zig").ScrollView;
/// One tab of a `TabView` (from the views module).
pub const Tab = @import("../module.zig").Tab;
/// Measures and renders view trees, drawing their overlays (`render`, `renderScaled`, `measure`) (from the views module).
pub const ViewRenderer = @import("../module.zig").ViewRenderer;
/// Text that wraps to the width it is given (from the views module).
pub const WrappedText = @import("../module.zig").WrappedText;

/// What `View.onKeyPress` calls (from the views module).
pub const KeyPressCallback = @import("../module.zig").KeyPressCallback;
/// What a key press handler did with the key (from the views module).
pub const KeyPressResult = @import("../module.zig").KeyPressResult;

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    // Nothing here does I/O to trace.
    _ = log;
    _ = @import("key_value_state.zig");
    _ = @import("key_value_editor.zig");
    _ = @import("token_field_state.zig");
    _ = @import("token_field.zig");
    _ = @import("file_browser_state.zig");
    _ = @import("file_browser.zig");
    _ = @import("search_field.zig");
    _ = @import("field_chrome.zig");
    _ = @import("find_matches.zig");
    _ = @import("text_find_state.zig");
    _ = @import("form.zig");
    _ = @import("grouped_form.zig");
    _ = @import("settings.zig");
    _ = @import("setting_row.zig");
    _ = @import("labeled_field.zig");
}
