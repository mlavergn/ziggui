//! Menus: pop-up and context menus, an app's menus as one table (`MenuTable`),
//! installed natively or drawn as a `MenuBar`, the menu bar's state, and the
//! menus ziggui draws over a frame: a menu-style picker's and a text field's.

const std = @import("std");
const log = std.log.scoped(.ziggui_menus_module);

/// One native (macOS) menu-bar entry.
pub const CommandItem = @import("command_menu.zig").CommandItem;
/// One native (macOS) menu-bar menu.
pub const CommandMenu = @import("command_menu.zig").CommandMenu;
/// Whether a menu entry can be chosen now, asked as its menu opens.
pub const EnabledCallback = @import("enabled_callback.zig").EnabledCallback;
/// Which systems a menu entry shows on.
pub const MenuOnly = @import("menu_table.zig").MenuOnly;
/// One entry a listing menu entry lists (File → Open Recent's repositories).
pub const ListedMenuItem = @import("menu_table.zig").ListedMenuItem;
/// An app's menus as one table, built into either menu bar.
pub const MenuTable = @import("menu_table.zig").MenuTable;
/// One entry of a `MenuBarMenu`.
pub const MenuBarItem = @import("menu_bar_menu.zig").MenuBarItem;
/// One menu of a `MenuBar`: a title and its entries (`fold` makes the narrow bar's `☰`).
pub const MenuBarMenu = @import("menu_bar_menu.zig").MenuBarMenu;
/// How a `MenuBar` is drawn (the titles' color on a colored title bar).
pub const MenuBarOptions = @import("menu_bar_options.zig").MenuBarOptions;
/// A menu bar's menus, every one and folded into one `☰`, picked by width (`MenuBarState.shown`).
pub const MenuBarMenus = @import("menu_bar_menus.zig").MenuBarMenus;
/// A key an open `MenuBar` reads (`fromKeycode` reads an SDL key event, `toKeycode` makes one).
pub const MenuBarKey = @import("menu_bar_state.zig").MenuBarKey;
/// A `MenuBar`'s state: the open menu, the highlighted entry, an Alt tap under way; takes the app's raw key and mouse events.
pub const MenuBarState = @import("menu_bar_state.zig").MenuBarState;
/// A `MenuBar`'s height, in points.
pub const menu_bar_height = @import("menu_bar.zig").menu_bar_height;
/// A menu bar drawn in the window, for systems without a global one.
pub const MenuBar = @import("menu_bar.zig").MenuBar;
/// A button that opens a popover of items.
pub const Menu = @import("menu.zig").Menu;
/// A trigger view that opens a popover of items.
pub const ContextMenu = @import("menu.zig").ContextMenu;
/// One entry of a pop-up menu, filled under the pointer.
pub const MenuItem = @import("menu.zig").MenuItem;
/// A pop-up menu's panel: its entries stacked at a fixed width.
pub const MenuList = @import("menu.zig").MenuList;
/// The open menu of a menu-style `Picker`: one at a time, drawn over everything.
pub const PickerMenu = @import("picker_menu.zig").PickerMenu;
/// The text-field context menu (`TextContextMenu.shared()`).
pub const TextContextMenu = @import("text_context_menu.zig").TextContextMenu;
/// The clipboard the context menu copies to and pastes from.
pub const ClipboardOperations = @import("text_context_menu.zig").ClipboardOperations;

// -----------------------------------------------------------------------------
// Test Fixtures

/// Two menus for the menu bar's unit tests, counting their choices.
pub const TestMenus = @import("test_menus.zig").TestMenus;

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    // Nothing here does I/O to trace.
    _ = log;
}
