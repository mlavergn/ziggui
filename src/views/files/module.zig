//! Files: `FileBrowser`, an in-window file-or-folder picker, and its state.

const std = @import("std");
const log = std.log.scoped(.ziggui_files_module);

/// What a `FileNode` is: a folder or a file.
pub const FileNodeKind = @import("file_browser_state.zig").FileNodeKind;
/// One entry of a `FileBrowser`'s folder.
pub const FileNode = @import("file_browser_state.zig").FileNode;
/// What a `FileBrowser` picks: a path and what it is.
pub const FilePick = @import("file_browser_state.zig").FilePick;
/// What a `FileBrowser` shows (`open`, `up`, `enter`, `move`, `select`, `pickAlloc`).
pub const FileBrowserState = @import("file_browser_state.zig").FileBrowserState;
/// A local file and folder picker drawn in the window.
pub const FileBrowser = @import("file_browser.zig").FileBrowser;

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    // Nothing here does I/O to trace.
    _ = log;
}
