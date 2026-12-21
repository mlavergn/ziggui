//! The unified diff: `DiffView` and its selectable, actionable and findable
//! variants, over the lines, layout, selection, hunk actions and find state
//! they take: a diff's rows, gutter, selection, hunk links and find bar,
//! assembled. `ziggui` re-exports its names flat.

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
/// A run of a diff's rows a `SelectableDiffViewWithBlocks` outlines, with a label chip (`at`, `wrap`).
pub const DiffBlock = @import("diff_block.zig").DiffBlock;
/// A unified diff over a `VirtualList`.
pub const DiffView = @import("diff_view.zig").DiffView;
/// A `DiffView` whose lines can be selected and copied (`DiffSelection`).
pub const SelectableDiffView = @import("diff_view.zig").SelectableDiffView;
/// A `SelectableDiffView` with links on every hunk header, pinned to the pane's right edge (`HunkAction`).
pub const SelectableDiffViewWithActions = @import("diff_view.zig").SelectableDiffViewWithActions;
/// A `SelectableDiffViewWithActions` with runs of rows outlined, each with a label chip (`DiffBlock`).
pub const SelectableDiffViewWithBlocks = @import("diff_view.zig").SelectableDiffViewWithBlocks;
/// A `SelectableDiffViewWithActions` with a find bar and its matches marked (`DiffFindState`).
pub const FindableDiffView = @import("diff_view.zig").FindableDiffView;

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    // Nothing here does I/O to trace.
    _ = log;
}
