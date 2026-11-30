//! One tab of a `TabBar`.

const std = @import("std");
const log = std.log.scoped(.ziggui_tab_bar_item);
const mod = @import("module.zig");
const renderer = @import("renderer");

/// One tab of a `TabBar`: its title, an optional symbol before it, and what
/// its close button does (none, no button).
pub const TabBarItem = struct {
    const Self = @This();

    /// The tab's title; cut off with "…" when the tab is narrower.
    title: []const u8,

    /// A symbol before the title; null for none.
    icon: ?renderer.Icon = null,

    /// What the tab's close button does; null shows no button.
    on_close: ?mod.Callback = null,

    /// The hover hint on the tab; empty uses the title.
    help: []const u8 = "",
};

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    // Nothing here does I/O to trace.
    _ = log;
}
