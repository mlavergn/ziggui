//! The app's native menu-bar menus (macOS), SwiftUI's `CommandMenu`: plain
//! data in the core, so a `MenuTable` builds them; the SDL runtime installs them.

const std = @import("std");
const log = std.log.scoped(.ziggui_command_menu);
const mod = @import("module.zig");
const views = @import("../module.zig");

/// One menu-bar entry. An empty title is a separator. `action` runs on the UI
/// thread; `selector` instead sends a standard Cocoa action down the responder
/// chain ("performMiniaturize:"). `key` + modifiers is the key equivalent
/// (Command is implied).
pub const CommandItem = struct {
    const Self = @This();

    /// The entry's title; empty for a separator.
    title: [:0]const u8 = "",

    /// The key equivalent, with Command implied; empty for none.
    key: [:0]const u8 = "",

    /// Shift is part of the key equivalent.
    shift: bool = false,

    /// Control is part of the key equivalent.
    control: bool = false,

    /// Option is part of the key equivalent.
    option: bool = false,

    /// Runs on the UI thread when the entry is chosen.
    action: ?views.Callback = null,

    /// A standard Cocoa action sent down the responder chain instead.
    selector: ?[:0]const u8 = null,

    /// Whether it can be chosen, as built or swapped in (`App.replaceSubmenu`);
    /// false draws it disabled and keeps its key equivalent from firing.
    enabled: bool = true,

    /// Asked as its menu opens (`validateMenuItem:`) and before its action
    /// runs, when it may be chosen only at times (SwiftUI's `.disabled`);
    /// null leaves `enabled` standing. Not asked for a `selector` entry on
    /// macOS, which whoever answers the selector enables.
    enabled_when: ?mod.EnabledCallback = null,

    /// The entries of the submenu it opens (File → Open Recent ▸); none for a
    /// plain entry. An entry with no `action`, no `selector` and no submenu
    /// is drawn disabled.
    submenu: []const CommandItem = &.{},

    /// Its submenu's entries can be swapped while the app runs
    /// (`App.replaceSubmenu`, naming it by `title`), as a recent list changes.
    /// Inside another replaceable submenu it is a plain one, since a swap of
    /// the outer one takes it away.
    replaceable: bool = false,

    /// Whether the entry can be chosen now: `enabled`, then `enabled_when`'s
    /// answer, and something to do (an action, a selector or a submenu).
    ///
    /// - `self`: the entry.
    /// - Returns: true when it can be chosen.
    pub fn isEnabled(self: *const Self) bool {
        if (!self.enabled) return false;
        if (self.action == null and self.selector == null and self.submenu.len == 0 and !self.replaceable) return false;
        return if (self.enabled_when) |query| query.call() else true;
    }
};

/// One menu in the macOS menu bar, after the application menu (see
/// `AppConfig.menus`).
pub const CommandMenu = struct {
    const Self = @This();

    /// The menu's title in the bar.
    title: [:0]const u8,

    /// Its entries, top to bottom.
    items: []const CommandItem,

    /// Whether it shows now, asked as the bar is built and at each pass of
    /// the loop after the frame is drawn: false hides it (`NSMenuItem.hidden`),
    /// and with it its key equivalents (a `MenuTable`'s `menu_shown`); null
    /// always shows it.
    shown_when: ?mod.EnabledCallback = null,
};

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    // Nothing here does I/O to trace.
    _ = log;
}

test "a command item is enabled with something to do, unless it says otherwise" {
    const Probe = struct {
        const Self = @This();

        /// The answer `enabled_when` gives.
        var answer = false;

        /// Does nothing.
        fn pick(_: ?*anyopaque) void {}

        /// Answers.
        ///
        /// - Returns: `answer`.
        fn ask(_: ?*anyopaque) bool {
            return answer;
        }
    };
    const action: views.Callback = .{ .function = Probe.pick };
    try std.testing.expect((CommandItem{ .title = "Open", .action = action }).isEnabled());
    try std.testing.expect(!(CommandItem{ .title = "Open", .action = action, .enabled = false }).isEnabled());
    // Nothing to do: disabled, as AppKit draws an item with no action.
    try std.testing.expect(!(CommandItem{ .title = "None" }).isEnabled());
    try std.testing.expect((CommandItem{ .title = "Minimize", .selector = "performMiniaturize:" }).isEnabled());
    try std.testing.expect((CommandItem{ .title = "Recent", .replaceable = true }).isEnabled());
    // Asked: its answer, under `enabled`.
    const asked: CommandItem = .{ .title = "Close", .action = action, .enabled_when = .{ .function = Probe.ask } };
    try std.testing.expect(!asked.isEnabled());
    Probe.answer = true;
    try std.testing.expect(asked.isEnabled());
    try std.testing.expect(!(CommandItem{ .title = "Close", .action = action, .enabled = false, .enabled_when = .{ .function = Probe.ask } }).isEnabled());
}
