//! Find: the find bar and its actions, count and matches, a document's
//! find state, and the search field.

const std = @import("std");
const log = std.log.scoped(.ziggui_find_module);
const mod = @import("../module.zig");

/// A field's clear (×) button, shared by `SearchField` and `FindBar`.
pub const FieldClear = @import("field_clear.zig").FieldClear;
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

// -----------------------------------------------------------------------------
// From the views module

/// A read/write handle on a `State` (from the views module).
pub const Binding = mod.Binding;
/// The build arena (from the views module).
pub const BuildScope = mod.BuildScope;
/// The colors a view is built with (from the views module).
pub const BuildTokens = mod.BuildTokens;
/// A button's role (from the views module).
pub const ButtonRole = mod.ButtonRole;
/// A push button with a role (from the views module).
pub const ButtonRoled = mod.ButtonRoled;
/// A type-erased tap handler (from the views module).
pub const Callback = mod.Callback;
/// The controls' shared measures (from the views module).
pub const ControlMetrics = mod.ControlMetrics;
/// Nothing, taking no room (from the views module).
pub const Empty = mod.Empty;
/// A composed field's look: the raised ground, a strong hairline border, a 6pt corner (from the views module).
pub const FieldChrome = mod.FieldChrome;
/// The keyboard focus (from the views module).
pub const Focus = mod.Focus;
/// A frame of one window (from the views module).
pub const FrameStamp = mod.FrameStamp;
/// An icon from the icon font (from the views module).
pub const Icon = mod.Icon;
/// A key typed, for an outline's arrow keys (from the views module).
pub const Key = mod.Key;
/// A picker over a selected index (from the views module).
pub const Picker = mod.Picker;
/// A scroll view's app-owned offsets (from the views module).
pub const ScrollState = mod.ScrollState;
/// Flexible space in a stack (from the views module).
pub const Spacer = mod.Spacer;
/// Builds stack views (from the views module).
pub const StackBuilder = mod.StackBuilder;
/// A headless window for the unit tests (from the views module).
pub const TestWindow = mod.TestWindow;
/// One line of text (from the views module).
pub const Text = mod.Text;
/// The right-click menu of text fields (from the views module).
pub const TextContextMenu = mod.TextContextMenu;
/// A multi-line editor (from the views module).
pub const TextEditor = mod.TextEditor;
/// A one-line text field (from the views module).
pub const TextField = mod.TextField;
/// A text field's buffer, caret and selection (from the views module).
pub const TextFieldState = mod.TextFieldState;
/// Where a search's match must stand against the words around it (from the views module).
pub const TextMatch = mod.TextMatch;
/// A run of a text's bytes (from the views module).
pub const TextRange = mod.TextRange;
/// A text search (from the views module).
pub const TextSearch = mod.TextSearch;
/// How a text search matches (from the views module).
pub const TextSearchOptions = mod.TextSearchOptions;
/// A vertical hairline (from the views module).
pub const VDivider = mod.VDivider;
/// A node of the view tree (from the views module).
pub const View = mod.View;

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    // Nothing here does I/O to trace.
    _ = log;
    _ = @import("find_bar.zig");
    _ = @import("find_actions.zig");
    _ = @import("find_count.zig");
    _ = @import("find_matches.zig");
    _ = @import("text_find_state.zig");
    _ = @import("search_field.zig");
    _ = @import("field_clear.zig");
}
