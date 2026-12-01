//! A pane's chrome: its title and header, what it shows when empty or
//! unavailable, the notice bar along a window's bottom, and the status line
//! with its key hints.

const std = @import("std");
const log = std.log.scoped(.ziggui_panes_module);

/// An empty pane's message: a quiet title over a wrapped detail, centered.
pub const EmptyState = @import("empty_state.zig").EmptyState;
/// SwiftUI's `ContentUnavailableView`: a glyph, a bold title, a description and actions, centered.
pub const ContentUnavailableView = @import("content_unavailable_view.zig").ContentUnavailableView;
/// The notice strip: a busy mark, the last notice, and an optional action.
pub const NoticeBar = @import("notice_bar.zig").NoticeBar;
/// A pane's title row over a divider, in the accent while the pane has the keys.
pub const PaneTitle = @import("pane_title.zig").PaneTitle;
/// A pane's title block: a title, a one-line description, an accessory.
pub const PaneHeader = @import("pane_header.zig").PaneHeader;
/// One `key action` pair of a `StatusLine`.
pub const KeyHint = @import("key_hint.zig").KeyHint;
/// A `StatusLine`'s height, in points.
pub const status_line_height = @import("status_line.zig").status_line_height;
/// A window's status line: the keys that work now, as `key action` pairs.
pub const StatusLine = @import("status_line.zig").StatusLine;
/// The most hints a `KeyHintBar` shows.
pub const key_hint_bar_limit = @import("key_hint_bar.zig").key_hint_bar_limit;
/// A bar of the keys that work now, each a key cap followed by its action.
pub const KeyHintBar = @import("key_hint_bar.zig").KeyHintBar;

// -----------------------------------------------------------------------------
// From the views module

/// The build arena (from the views module).
pub const BuildScope = @import("../module.zig").BuildScope;
/// A push button (from the views module).
pub const Button = @import("../module.zig").Button;
/// A push button with a role (from the views module).
pub const ButtonRoled = @import("../module.zig").ButtonRoled;
/// A type-erased tap handler (from the views module).
pub const Callback = @import("../module.zig").Callback;
/// Text made safe to draw: each invalid UTF-8 byte becomes U+FFFD (from the views module).
pub const DisplayText = @import("../module.zig").DisplayText;
/// A full-width rule (from the views module).
pub const Divider = @import("../module.zig").Divider;
/// Nothing, taking no room (from the views module).
pub const Empty = @import("../module.zig").Empty;
/// Children side by side (from the views module).
pub const HStack = @import("../module.zig").HStack;
/// An icon from the icon font (from the views module).
pub const Icon = @import("../module.zig").Icon;
/// The icon font's glyph names (from the views module).
pub const IconName = @import("../module.zig").IconName;
/// A filled rectangle (from the views module).
pub const Rectangle = @import("../module.zig").Rectangle;
/// Flexible space in a stack (from the views module).
pub const Spacer = @import("../module.zig").Spacer;
/// Builds stack views (from the views module).
pub const StackBuilder = @import("../module.zig").StackBuilder;
/// A headless window for the unit tests (from the views module).
pub const TestWindow = @import("../module.zig").TestWindow;
/// One line of text (from the views module).
pub const Text = @import("../module.zig").Text;
/// A node of the view tree (from the views module).
pub const View = @import("../module.zig").View;
/// Children stacked vertically (from the views module).
pub const VStack = @import("../module.zig").VStack;
/// Text that wraps to the width it is given (from the views module).
pub const WrappedText = @import("../module.zig").WrappedText;
/// A keyboard key's glyph in a small cap (from the views module).
pub const KeyCap = @import("../module.zig").KeyCap;

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    // Nothing here does I/O to trace.
    _ = log;
    _ = @import("pane_title.zig");
    _ = @import("pane_header.zig");
    _ = @import("empty_state.zig");
    _ = @import("content_unavailable_view.zig");
    _ = @import("notice_bar.zig");
    _ = @import("key_hint.zig");
    _ = @import("status_line.zig");
    _ = @import("key_hint_bar.zig");
}
