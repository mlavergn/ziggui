//! Which platform's window buttons `WindowButtons` draws.

const std = @import("std");
const log = std.log.scoped(.ziggui_window_button_style);

/// Which platform's window buttons `WindowButtons` draws: they follow the
/// system the app runs on, never the theme.
pub const WindowButtonStyle = enum {
    const Self = @This();

    /// Windows 11's caption buttons: 46 pt wide glyphs across the bar's
    /// height, a wash on hover, red behind close.
    windows,

    /// GNOME's (Adwaita): small glyphs on faint circles, the circle darker on hover.
    gnome,
};

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    // Nothing here does I/O to trace.
    _ = log;
}
