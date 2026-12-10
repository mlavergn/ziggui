//! The window: the frame around an app's content and what belongs to the
//! window, one level above the views and beside the components. The drawn
//! title bar and its window buttons, a browser's or an editor's tab bar, the
//! notice and status bars along a window's edges, the window's frame every
//! app draws alike assembled from them (`WindowChrome`), and an app's
//! Settings window. `ziggui` re-exports every name flat; `ziggui.window` is
//! this module, for tooling (the gallery's coverage test).

const std = @import("std");
const log = std.log.scoped(.ziggui_window_module);

/// An app-drawn title bar: leading content, a centered middle, trailing content.
pub const TitleBar = @import("title_bar.zig").TitleBar;
/// Minimize, maximize or restore, and close, in the platform's look.
pub const WindowButtons = @import("title_bar.zig").WindowButtons;
/// Which platform's window buttons `WindowButtons` draws.
pub const WindowButtonStyle = @import("window_button_style.zig").WindowButtonStyle;
/// A browser's tab bar: a tab per document, close buttons, a new-tab button.
pub const TabBar = @import("tab_bar.zig").TabBar;
/// What a `TabBar` keeps across frames to reorder its tabs by dragging.
pub const TabBarState = @import("tab_bar_state.zig").TabBarState;
/// One tab of a `TabBar`.
pub const TabBarItem = @import("tab_bar_item.zig").TabBarItem;
/// The notice strip: a busy mark, the last notice, and an optional action.
pub const NoticeBar = @import("notice_bar.zig").NoticeBar;
/// A window's status line: the keys that work now, as `key action` pairs.
pub const StatusLine = @import("status_line.zig").StatusLine;
/// One `key action` pair of a `StatusLine`.
pub const KeyHint = @import("key_hint.zig").KeyHint;

/// A `TitleBar`'s height, in points.
pub const title_bar_height = @import("title_bar.zig").title_bar_height;
/// A `StatusLine`'s height, in points.
pub const status_line_height = @import("status_line.zig").status_line_height;
/// What a window's top bar holds besides its title: views at either side, and the drawers' toggles.
pub const TopBarOptions = @import("window_chrome.zig").TopBarOptions;
/// The window's frame: the macOS top band and the drawn title bar, their measures and the views that make them.
pub const WindowChrome = @import("window_chrome.zig").WindowChrome;
/// A Settings window's tab, sheet and width; app-owned.
pub const SettingsWindowState = @import("settings_window_state.zig").SettingsWindowState;
/// An app's Settings window: `Settings` over panes' and the app's tabs, at its width.
pub const SettingsWindow = @import("settings_window.zig").SettingsWindow;
/// A view presenting the Settings window in a sheet with Done.
pub const SettingsSheet = @import("settings_window.zig").SettingsSheet;

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    // Nothing here does I/O to trace.
    _ = log;
    _ = @import("key_hint.zig");
    _ = @import("notice_bar.zig");
    _ = @import("status_line.zig");
    _ = @import("tab_bar.zig");
    _ = @import("tab_bar_item.zig");
    _ = @import("tab_bar_state.zig");
    _ = @import("title_bar.zig");
    _ = @import("window_button_style.zig");
    _ = @import("window_chrome.zig");
    _ = @import("settings_window_state.zig");
    _ = @import("settings_window.zig");
}
