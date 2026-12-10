//! The components: several views assembled into a reusable piece of an app's
//! content (a diff view, a television guide's grid, Settings panes, a
//! name/value editor, a System Info sheet), one level above the views and
//! beside the window. Each group is a directory with a barrel of its own,
//! exposed here as a namespace (`components.settings`); `ziggui` re-exports
//! every name flat, and `ziggui.components` is this module, for tooling (the
//! gallery's coverage test).

const std = @import("std");
const log = std.log.scoped(.ziggui_components_module);

/// The chat component: a transcript of messages as bubbles (`ChatTranscript`).
pub const chat = @import("chat/module.zig");
/// The diff component: `DiffView` and its selectable, actionable and findable variants.
pub const diff = @import("diff/module.zig");
/// The Settings components: the panes, the rows they share, and `ThemePicker`.
pub const settings = @import("settings/module.zig");
/// The system-info component: a `SystemReport` as forms, an app's System Info sheet.
pub const systeminfo = @import("systeminfo/module.zig");
/// The key-value component: an editor of name/value rows and the state it edits.
pub const keyvalue = @import("keyvalue/module.zig");
/// The time grid component: a television guide's grid and the state that scrolls and steers it.
pub const timegrid = @import("timegrid/module.zig");

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    std.testing.refAllDecls(chat);
    std.testing.refAllDecls(diff);
    std.testing.refAllDecls(settings);
    std.testing.refAllDecls(systeminfo);
    std.testing.refAllDecls(keyvalue);
    std.testing.refAllDecls(timegrid);
    // Nothing here does I/O to trace.
    _ = log;
}
