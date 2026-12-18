//! Find: the find bar and its actions, count and matches, a document's
//! find state, and the search field.

const std = @import("std");
const log = std.log.scoped(.ziggui_find_module);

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
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    // Nothing here does I/O to trace.
    _ = log;
}
