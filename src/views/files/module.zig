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
// From the views module

/// The build arena, published theme and tokens, viewport, wrap cache and link handler (`BuildScope.shared()`) (from the views module).
pub const BuildScope = @import("../module.zig").BuildScope;
/// The build-time theme colors (from the views module).
pub const BuildTokens = @import("../module.zig").BuildTokens;
/// A tap handler (`init` wraps a method, `action` a function, `select` a selection) (from the views module).
pub const Callback = @import("../module.zig").Callback;
/// The built-in controls' geometry (from the views module).
pub const ControlMetrics = @import("../module.zig").ControlMetrics;
/// A hairline across a stack (from the views module).
pub const Divider = @import("../module.zig").Divider;
/// A view of no size (from the views module).
pub const Empty = @import("../module.zig").Empty;
/// A composed field's look: the raised ground, a strong hairline border, a 6pt corner (from the views module).
pub const FieldChrome = @import("../module.zig").FieldChrome;
/// The keyboard focus (from the views module).
pub const Focus = @import("../module.zig").Focus;
/// The frame clock the recorder and the clip player ask frames of (from the views module).
pub const FrameClock = @import("../module.zig").FrameClock;
/// An icon from the icon font (from the views module).
pub const Icon = @import("../module.zig").Icon;
/// One key press as an app's screens read it (from the views module).
pub const Key = @import("../module.zig").Key;
/// What `View.onKeyPress` calls (from the views module).
pub const KeyPressCallback = @import("../module.zig").KeyPressCallback;
/// What a key press handler did with the key (from the views module).
pub const KeyPressResult = @import("../module.zig").KeyPressResult;
/// Taps, drags and click counts (from the views module).
pub const PointerInput = @import("../module.zig").PointerInput;
/// A scroll view's app-owned offset and extents (from the views module).
pub const ScrollState = @import("../module.zig").ScrollState;
/// SDL3 keycodes and modifier bits as named constants (from the views module).
pub const SdlKey = @import("../module.zig").SdlKey;
/// A list row that shows its selection (from the views module).
pub const SelectableRow = @import("../module.zig").SelectableRow;
/// The colors a `SelectableRow`'s content is drawn in (from the views module).
pub const SelectableRowStyle = @import("../module.zig").SelectableRowStyle;
/// Flexible space in a stack (from the views module).
pub const Spacer = @import("../module.zig").Spacer;
/// Builds stack views from tuples or slices (`fromSlice` keeps its slice) (from the views module).
pub const StackBuilder = @import("../module.zig").StackBuilder;
/// A headless window for the unit tests (from the views module).
pub const TestWindow = @import("../module.zig").TestWindow;
/// One line of text (from the views module).
pub const Text = @import("../module.zig").Text;
/// A one-line text field (from the views module).
pub const TextField = @import("../module.zig").TextField;
/// A text field's buffer, caret and selection (from the views module).
pub const TextFieldState = @import("../module.zig").TextFieldState;
/// A labeled on/off switch or checkbox (from the views module).
pub const Toggle = @import("../module.zig").Toggle;
/// A node of the view tree (from the views module).
pub const View = @import("../module.zig").View;
/// A vertical list of equal rows that builds only the rows in view (from the views module).
pub const VirtualList = @import("../module.zig").VirtualList;

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    // Nothing here does I/O to trace.
    _ = log;
    _ = @import("file_browser_state.zig");
    _ = @import("file_browser.zig");
}
