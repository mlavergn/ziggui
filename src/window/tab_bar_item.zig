//! One tab of a `TabBar`.

const std = @import("std");
const log = std.log.scoped(.ziggui_tab_bar_item);
const renderer = @import("renderer");
const views = @import("views");

/// One tab of a `TabBar`: its title, an optional symbol before it, what
/// its close button does (none, no button), whether its document has
/// unsaved changes, and whether it is a preview.
pub const TabBarItem = struct {
    const Self = @This();

    /// The tab's title; cut off with "…" when the tab is narrower.
    title: []const u8,

    /// A symbol before the title; null for none.
    icon: ?renderer.IconName = null,

    /// What the tab's close button does; null shows no button.
    on_close: ?views.Callback = null,

    /// The hover hint on the tab; empty uses the title.
    help: []const u8 = "",

    /// The tab's document has unsaved changes: a dot stands in the close
    /// button's place, and closes as the button would; the button shows
    /// in its place while the pointer is on the tab.
    changed: bool = false,

    /// A preview tab, as VS Code's: its title in italics, the tab the app
    /// shows its next preview in rather than opening another.
    preview: bool = false,

    /// What a double click on a preview tab does (the app keeps it as a tab
    /// of its own); null, a double click only selects it.
    on_keep: ?views.Callback = null,
};

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    // Nothing here does I/O to trace.
    _ = log;
}
