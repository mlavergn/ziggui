//! How the buttons in a subtree draw their chrome, as `.buttonStyle()` sets it.

const std = @import("std");
const log = std.log.scoped(.ziggui_button_style);

/// How a `Button` or `IconButton` draws its chrome (SwiftUI's
/// `ButtonStyle`): set for a subtree and inherited, as `.textFieldStyle()` is.
pub const ButtonStyle = enum {
    const Self = @This();

    /// The theme's button: its ground, rim and shadow.
    automatic,

    /// No ground of its own: an `IconButton`'s glyph alone in the secondary
    /// label color, lit under the pointer (a sidebar's `+`, a composer's
    /// paperclip); a `Button`'s title alone in the accent (or its
    /// `.foregroundStyle()`), as macOS draws a borderless button. Disabled,
    /// either is the tertiary label color; a prominent or destructive button
    /// keeps its chrome.
    borderless,

    /// No chrome at rest: the glyph or title alone in the label color (or
    /// its `.foregroundStyle()`), on a rounded fill only under the pointer
    /// and darker pressed, as macOS draws a toolbar's items and SwiftUI's
    /// `.accessoryBar` buttons. Disabled, the tertiary label color.
    accessoryBar,

    /// A link (SwiftUI's `.link`): a `Button`'s title alone, in the accent (or
    /// its `.foregroundStyle()`) and the font around it, with no ground and no
    /// padding, so it sits in a line of text as a word does. Disabled, the
    /// disabled label color; a prominent or destructive button keeps its chrome.
    link,
};

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    // Nothing here does I/O to trace.
    _ = log;
}
