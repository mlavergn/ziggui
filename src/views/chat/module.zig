//! The chat pieces: a conversation's status mark, chips, code blocks,
//! quotes and message bubbles.

const std = @import("std");
const log = std.log.scoped(.ziggui_chat_module);
const mod = @import("../module.zig");

/// A round mark for a row's state.
pub const StatusMark = @import("chat.zig").StatusMark;
/// A small capsule: a mode, a model, an attachment.
pub const Chip = @import("chat.zig").Chip;
/// Preformatted text on a tinted panel.
pub const CodeBlock = @import("chat.zig").CodeBlock;
/// A quoted block behind a bar.
pub const Quote = @import("chat.zig").Quote;
/// A message bubble.
pub const Bubble = @import("chat.zig").Bubble;
/// Where the thing a `StatusMark` stands for is.
pub const StatusMarkState = @import("status_mark_state.zig").StatusMarkState;

// -----------------------------------------------------------------------------
// From the views module

/// The build arena (from the views module).
pub const BuildScope = mod.BuildScope;
/// A type-erased tap handler (from the views module).
pub const Callback = mod.Callback;
/// A filled circle (from the views module).
pub const Circle = mod.Circle;
/// Children side by side (from the views module).
pub const HStack = mod.HStack;
/// An icon from the icon font (from the views module).
pub const Icon = mod.Icon;
/// The icon font's glyph names (from the views module).
pub const IconName = mod.IconName;
/// A filled rectangle (from the views module).
pub const Rectangle = mod.Rectangle;
/// A headless window for the unit tests (from the views module).
pub const TestWindow = mod.TestWindow;
/// One line of text (from the views module).
pub const Text = mod.Text;
/// A node of the view tree (from the views module).
pub const View = mod.View;
/// Text that wraps to the width it is given (from the views module).
pub const WrappedText = mod.WrappedText;

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    // Nothing here does I/O to trace.
    _ = log;
    _ = @import("chat.zig");
    _ = @import("status_mark_state.zig");
}
