//! Files: `FileBrowser`, an in-window file-or-folder picker, and its state.

const std = @import("std");
const log = std.log.scoped(.ziggui_files_module);
const mod = @import("../module.zig");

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
pub const BuildScope = mod.BuildScope;
/// The build-time theme colors (from the views module).
pub const BuildTokens = mod.BuildTokens;
/// A tap handler (`init` wraps a method, `action` a function, `select` a selection) (from the views module).
pub const Callback = mod.Callback;
/// The built-in controls' geometry (from the views module).
pub const ControlMetrics = mod.ControlMetrics;
/// A hairline across a stack (from the views module).
pub const Divider = mod.Divider;
/// A view of no size (from the views module).
pub const Empty = mod.Empty;
/// A composed field's look: the raised ground, a strong hairline border, a 6pt corner (from the views module).
pub const FieldChrome = mod.FieldChrome;
/// The keyboard focus (from the views module).
pub const Focus = mod.Focus;
/// The frame clock the recorder and the clip player ask frames of (from the views module).
pub const FrameClock = mod.FrameClock;
/// An icon from the icon font (from the views module).
pub const Icon = mod.Icon;
/// One key press as an app's screens read it (from the views module).
pub const Key = mod.Key;
/// What `View.onKeyPress` calls (from the views module).
pub const KeyPressCallback = mod.KeyPressCallback;
/// What a key press handler did with the key (from the views module).
pub const KeyPressResult = mod.KeyPressResult;
/// Taps, drags and click counts (from the views module).
pub const PointerInput = mod.PointerInput;
/// A scroll view's app-owned offset and extents (from the views module).
pub const ScrollState = mod.ScrollState;
/// SDL3 keycodes and modifier bits as named constants (from the views module).
pub const SdlKey = mod.SdlKey;
/// A list row that shows its selection (from the views module).
pub const SelectableRow = mod.SelectableRow;
/// The colors a `SelectableRow`'s content is drawn in (from the views module).
pub const SelectableRowStyle = mod.SelectableRowStyle;
/// Flexible space in a stack (from the views module).
pub const Spacer = mod.Spacer;
/// Builds stack views from tuples or slices (`fromSlice` keeps its slice) (from the views module).
pub const StackBuilder = mod.StackBuilder;
/// A headless window for the unit tests (from the views module).
pub const TestWindow = mod.TestWindow;
/// One line of text (from the views module).
pub const Text = mod.Text;
/// A one-line text field (from the views module).
pub const TextField = mod.TextField;
/// A text field's buffer, caret and selection (from the views module).
pub const TextFieldState = mod.TextFieldState;
/// A labeled on/off switch or checkbox (from the views module).
pub const Toggle = mod.Toggle;
/// A node of the view tree (from the views module).
pub const View = mod.View;
/// A vertical list of equal rows that builds only the rows in view (from the views module).
pub const VirtualList = mod.VirtualList;

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    // Nothing here does I/O to trace.
    _ = log;
    _ = @import("file_browser_state.zig");
    _ = @import("file_browser.zig");
}
