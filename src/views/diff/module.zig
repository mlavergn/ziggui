//! The unified diff: `DiffView` and its selectable, actionable and findable
//! variants, over the lines, layout, selection, hunk actions and find state
//! they take.

const std = @import("std");
const log = std.log.scoped(.ziggui_diff_module);

/// A diff's find, kept by the app: the query, the options, the matches and the current one.
pub const DiffFindState = @import("diff_find_state.zig").DiffFindState;
/// One match of a diff find: a row and a byte range of its text.
pub const DiffMatch = @import("diff_find_state.zig").DiffMatch;
/// How a `DiffView` lays out a row (text size, cells, tabs, gutter), shared with `DiffLine.wrap`.
pub const DiffLayout = @import("diff_layout.zig").DiffLayout;
/// A diff row's measures in the monospaced face and size the app chose (`current`, `forFace`).
pub const DiffMetrics = @import("diff_metrics.zig").DiffMetrics;
/// The height of one diff row at the default size, in points (`DiffMetrics.current().row_height` at the app's).
pub const diff_row_height = @import("diff_line.zig").diff_row_height;
/// What a `DiffLine` is.
pub const DiffLineKind = @import("diff_line.zig").DiffLineKind;
/// One row of a `DiffView` (`hunkCount`, `hunkRow` and `revealHunk` work on a diff; `wrap` and `wrapColumns` wrap one to a width, `anchorAt` and `offsetAt` keep a scroll position across a re-wrap).
pub const DiffLine = @import("diff_line.zig").DiffLine;
/// Where a scroll offset over a diff's rows falls, kept across a re-wrap (`DiffLine.anchorAt`, `DiffLine.offsetAt`).
pub const DiffAnchor = @import("diff_line.zig").DiffAnchor;
/// The lines selected in a `SelectableDiffView`, kept by the app.
pub const DiffSelection = @import("diff_selection.zig").DiffSelection;
/// A link on a `SelectableDiffViewWithActions`' hunk headers, called with its hunk's index.
pub const HunkAction = @import("hunk_action.zig").HunkAction;
/// A unified diff over a `VirtualList`.
pub const DiffView = @import("diff_view.zig").DiffView;
/// A `DiffView` whose lines can be selected and copied (`DiffSelection`).
pub const SelectableDiffView = @import("diff_view.zig").SelectableDiffView;
/// A `SelectableDiffView` with links on every hunk header, pinned to the pane's right edge (`HunkAction`).
pub const SelectableDiffViewWithActions = @import("diff_view.zig").SelectableDiffViewWithActions;
/// A `SelectableDiffViewWithActions` with a find bar and its matches marked (`DiffFindState`).
pub const FindableDiffView = @import("diff_view.zig").FindableDiffView;

// -----------------------------------------------------------------------------
// From the views module

/// A read/write handle on a `State` (from the views module).
pub const Binding = @import("../module.zig").Binding;
/// The build arena, published theme and tokens, viewport, wrap cache and link handler (`BuildScope.shared()`) (from the views module).
pub const BuildScope = @import("../module.zig").BuildScope;
/// The build-time theme colors, `label`, `separator`, `added` and `removed` included (from the views module).
pub const BuildTokens = @import("../module.zig").BuildTokens;
/// A tap handler (`init` wraps a method, `action` a function, `select` a selection) (from the views module).
pub const Callback = @import("../module.zig").Callback;
/// Text made safe to draw: each invalid UTF-8 byte becomes U+FFFD (from the views module).
pub const DisplayText = @import("../module.zig").DisplayText;
/// What `View.onDrag` calls (from the views module).
pub const DragCallback = @import("../module.zig").DragCallback;
/// What a `FindBar`'s field, buttons and keys do (`handleKey`) (from the views module).
pub const FindActions = @import("../module.zig").FindActions;
/// A find bar: a search field, the count, and Previous, Next and Done (from the views module).
pub const FindBar = @import("../module.zig").FindBar;
/// Where a find stands: which match is current, of how many (from the views module).
pub const FindCount = @import("../module.zig").FindCount;
/// A find's matches, kept until what was searched, the query or the options change (from the views module).
pub const FindMatches = @import("../module.zig").FindMatches;
/// What a find's matches were found for: the source, its version, the query and the options (from the views module).
pub const FindMatchesKey = @import("../module.zig").FindMatchesKey;
/// The keyboard focus and the caret's blink (`Focus.shared()`) (from the views module).
pub const Focus = @import("../module.zig").Focus;
/// Which window's frame drew a view (`BuildScope.stamp`, `isLatest`) (from the views module).
pub const FrameStamp = @import("../module.zig").FrameStamp;
/// Children side by side (from the views module).
pub const HStack = @import("../module.zig").HStack;
/// A line with byte ranges marked, as preformatted spans (`HighlightedText`, a diff find's rows) (from the views module).
pub const HighlightSpans = @import("../module.zig").HighlightSpans;
/// A callback that takes a row index (`init` wraps a method, `bind` fixes the index) (from the views module).
pub const IndexCallback = @import("../module.zig").IndexCallback;
/// One key press as an app's screens read it (from the views module).
pub const Key = @import("../module.zig").Key;
/// Routes pointer events to a frame's regions (`PointerInput.shared()`) (from the views module).
pub const PointerInput = @import("../module.zig").PointerInput;
/// A filled rectangle (from the views module).
pub const Rectangle = @import("../module.zig").Rectangle;
/// The rows a `VirtualList` builds (`visible` says which are in view) (from the views module).
pub const RowRange = @import("../module.zig").RowRange;
/// A scroll view's app-owned offset and extents (from the views module).
pub const ScrollState = @import("../module.zig").ScrollState;
/// Builds stack views from tuples or slices (`fromSlice` keeps its slice) (from the views module).
pub const StackBuilder = @import("../module.zig").StackBuilder;
/// A headless window for the unit tests (from the views module).
pub const TestWindow = @import("../module.zig").TestWindow;
/// One line of text (from the views module).
pub const Text = @import("../module.zig").Text;
/// A text field's buffer, caret and selection (from the views module).
pub const TextFieldState = @import("../module.zig").TextFieldState;
/// Line and column geometry over a UTF-8 buffer (from the views module).
pub const TextLines = @import("../module.zig").TextLines;
/// A run of a text's bytes, as `HighlightedText` marks them (from the views module).
pub const TextRange = @import("../module.zig").TextRange;
/// How a text search matches: case, whole words (from the views module).
pub const TextSearchOptions = @import("../module.zig").TextSearchOptions;
/// The live selection in selectable rich text (`TextSelection.shared()`) (from the views module).
pub const TextSelection = @import("../module.zig").TextSelection;
/// A node of the view tree (from the views module).
pub const View = @import("../module.zig").View;
/// A `VirtualList` that also scrolls sideways, as wide as its widest row (from the views module).
pub const VirtualListBoth = @import("../module.zig").VirtualListBoth;

/// Where a list's selection goes for a motion key (from the views module).
pub const RowMotion = @import("../module.zig").RowMotion;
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
    _ = @import("diff_find_state.zig");
    _ = @import("diff_layout.zig");
    _ = @import("diff_metrics.zig");
    _ = @import("diff_line.zig");
    _ = @import("diff_selection.zig");
    _ = @import("hunk_action.zig");
    _ = @import("diff_view.zig");
}
