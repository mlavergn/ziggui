//! A pane's title and header, and what it shows when empty or unavailable.
//! The notice bar and the status line along a window's edges are the window
//! module's.

const std = @import("std");
const log = std.log.scoped(.ziggui_panes_module);
const mod = @import("../module.zig");

/// An empty pane's message: a quiet title over a wrapped detail, centered.
pub const EmptyState = @import("empty_state.zig").EmptyState;
/// SwiftUI's `ContentUnavailableView`: a glyph, a bold title, a description and actions, centered.
pub const ContentUnavailableView = @import("content_unavailable_view.zig").ContentUnavailableView;
/// A pane's title row over a divider, in the accent while the pane has the keys.
pub const PaneTitle = @import("pane_title.zig").PaneTitle;
/// A pane's title block: a title, a one-line description, an accessory.
pub const PaneHeader = @import("pane_header.zig").PaneHeader;

// -----------------------------------------------------------------------------
// From the views module

/// The build arena (from the views module).
pub const BuildScope = mod.BuildScope;
/// A push button with a role (from the views module).
pub const ButtonRoled = mod.ButtonRoled;
/// A type-erased tap handler (from the views module).
pub const Callback = mod.Callback;
/// Text made safe to draw: each invalid UTF-8 byte becomes U+FFFD (from the views module).
pub const DisplayText = mod.DisplayText;
/// A full-width rule (from the views module).
pub const Divider = mod.Divider;
/// Nothing, taking no room (from the views module).
pub const Empty = mod.Empty;
/// Children side by side (from the views module).
pub const HStack = mod.HStack;
/// An icon from the icon font (from the views module).
pub const Icon = mod.Icon;
/// The icon font's glyph names (from the views module).
pub const IconName = mod.IconName;
/// A filled rectangle (from the views module).
pub const Rectangle = mod.Rectangle;
/// Flexible space in a stack (from the views module).
pub const Spacer = mod.Spacer;
/// Builds stack views (from the views module).
pub const StackBuilder = mod.StackBuilder;
/// A headless window for the unit tests (from the views module).
pub const TestWindow = mod.TestWindow;
/// One line of text (from the views module).
pub const Text = mod.Text;
/// A node of the view tree (from the views module).
pub const View = mod.View;
/// Children stacked vertically (from the views module).
pub const VStack = mod.VStack;
/// Text that wraps to the width it is given (from the views module).
pub const WrappedText = mod.WrappedText;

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
}
