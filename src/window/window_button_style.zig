//! Which platform's window buttons `WindowButtons` draws.

const std = @import("std");
const log = std.log.scoped(.ziggui_window_button_style);
const renderer = @import("renderer");
const views = @import("views");

/// Which platform's window buttons `WindowButtons` draws. An app drawing its
/// own title bar picks the system's it runs on, or its theme family's
/// (`forFamily`), as the gallery does; `leads` says which side of the bar
/// they go on.
pub const WindowButtonStyle = enum {
    const Self = @This();

    /// Windows 11's caption buttons: 46 pt wide glyphs across the bar's
    /// height, a wash on hover, red behind close.
    windows,

    /// GNOME's (Adwaita): small glyphs on faint circles, the circle darker on hover.
    gnome,

    /// macOS's traffic lights: close, minimize and zoom as red, yellow and
    /// green discs at the bar's leading edge, their glyphs showing under the
    /// pointer.
    macos,

    /// The buttons a theme family's platform draws: macOS's traffic lights
    /// for macOS, Windows' caption buttons for Windows 10 and Windows 2000,
    /// GNOME's for KDE Plasma and Material (round glyphs on faint circles,
    /// nearest Breeze's and a Material shell's).
    ///
    /// - `family`: the theme family.
    /// - Returns: the style.
    pub fn forFamily(family: renderer.ThemeFamily) Self {
        return switch (family) {
            .macos => .macos,
            .windows10, .win2000 => .windows,
            .kde, .mui => .gnome,
        };
    }

    /// A title bar's two sides with the window buttons on the one this style
    /// takes: macOS's lights before `leading`, at the bar's edge (they carry
    /// their own inset); the others' buttons after `trailing`, `leading` then
    /// inset from the bar's edge. Every title bar holding `WindowButtons`
    /// (`WindowChrome.titleBarWith`, an app's own over `TitleBar`) places them
    /// through it.
    ///
    /// - `self`: the style.
    /// - `buttons`: the window buttons (`WindowButtons` in this style).
    /// - `leading`: what else sits at the bar's left (an icon, a menu bar).
    /// - `trailing`: what else sits at its right, or null for nothing.
    /// - Returns: the bar's leading and trailing content (`TitleBar`'s first and last arguments).
    pub fn arrange(self: *const Self, buttons: views.View, leading: views.View, trailing: ?views.View) struct { leading: views.View, trailing: views.View } {
        if (self.leads()) return .{
            .leading = views.HStack(.{ buttons, leading }).spacing(8),
            .trailing = trailing orelse views.Empty(),
        };
        return .{
            .leading = leading.paddingInsets(.{ .leading = 10 }),
            .trailing = if (trailing) |content| views.HStack(.{ content, buttons }).spacing(8) else buttons,
        };
    }

    /// Whether the buttons lead the bar (macOS's, at its left) rather than end it.
    ///
    /// - `self`: the style.
    /// - Returns: true for macOS's.
    pub fn leads(self: *const Self) bool {
        return self.* == .macos;
    }
};

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    // Nothing here does I/O to trace.
    _ = log;
}

test "each theme family picks its platform's buttons, and only macOS's lead the bar" {
    try std.testing.expectEqual(WindowButtonStyle.macos, WindowButtonStyle.forFamily(.macos));
    try std.testing.expectEqual(WindowButtonStyle.windows, WindowButtonStyle.forFamily(.windows10));
    try std.testing.expectEqual(WindowButtonStyle.windows, WindowButtonStyle.forFamily(.win2000));
    try std.testing.expectEqual(WindowButtonStyle.gnome, WindowButtonStyle.forFamily(.kde));
    try std.testing.expectEqual(WindowButtonStyle.gnome, WindowButtonStyle.forFamily(.mui));
    for (renderer.ThemeFamily.all) |family| {
        const style = WindowButtonStyle.forFamily(family);
        try std.testing.expectEqual(family == .macos, style.leads());
    }
}
