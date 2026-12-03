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
// From the views module

/// The build arena (from the views module).
pub const BuildScope = @import("../module.zig").BuildScope;
/// A push button (from the views module).
pub const Button = @import("../module.zig").Button;
/// A type-erased tap handler (from the views module).
pub const Callback = @import("../module.zig").Callback;
/// Text made safe to draw: each invalid UTF-8 byte becomes U+FFFD (from the views module).
pub const DisplayText = @import("../module.zig").DisplayText;
/// A full-width rule (from the views module).
pub const Divider = @import("../module.zig").Divider;
/// Children side by side (from the views module).
pub const HStack = @import("../module.zig").HStack;
/// An icon from the icon font (from the views module).
pub const Icon = @import("../module.zig").Icon;
/// The icon font's glyph names (from the views module).
pub const IconName = @import("../module.zig").IconName;
/// A key typed, for an outline's arrow keys (from the views module).
pub const Key = @import("../module.zig").Key;
/// SDL3 keycodes and modifier bits as named constants (from the views module).
pub const SdlKey = @import("../module.zig").SdlKey;
/// Flexible space in a stack (from the views module).
pub const Spacer = @import("../module.zig").Spacer;
/// Builds stack views (from the views module).
pub const StackBuilder = @import("../module.zig").StackBuilder;
/// One line of text (from the views module).
pub const Text = @import("../module.zig").Text;
/// A node of the view tree (from the views module).
pub const View = @import("../module.zig").View;
/// Children stacked vertically (from the views module).
pub const VStack = @import("../module.zig").VStack;
/// A window's frame and how its menu bar spells a key (from the views module).
pub const WindowChrome = @import("../module.zig").WindowChrome;
/// The system clipboard the context menu falls back to (from the views module).
pub const Clipboard = @import("../module.zig").Clipboard;
/// What a frame is painted with (from the views module).
pub const Context = @import("../module.zig").Context;
/// The built-in controls' geometry (from the views module).
pub const ControlMetrics = @import("../module.zig").ControlMetrics;
/// A view of no size (from the views module).
pub const Empty = @import("../module.zig").Empty;
/// The keyboard focus (from the views module).
pub const Focus = @import("../module.zig").Focus;
/// The font a view draws in (SwiftUI's `Font`): a semantic size or `.custom(name, size)` (from the views module).
pub const Font = @import("../module.zig").Font;
/// A tap region registered while painting (from the views module).
pub const HitRegion = @import("../module.zig").HitRegion;
/// A picker's payload (from the views module).
pub const PickerData = @import("../module.zig").PickerData;
/// A fake clipboard backend for the context menu's tests (from the views module).
pub const TestClipboard = @import("../module.zig").TestClipboard;
/// A headless frame for the view engine's unit tests (from the views module).
pub const TestEnvironment = @import("../module.zig").TestEnvironment;
/// A one-line text field (from the views module).
pub const TextField = @import("../module.zig").TextField;
/// A text field's buffer, caret and selection (from the views module).
pub const TextFieldState = @import("../module.zig").TextFieldState;
/// Measures and renders view trees, drawing their overlays (`render`, `renderScaled`, `measure`) (from the views module).
pub const ViewRenderer = @import("../module.zig").ViewRenderer;

// -----------------------------------------------------------------------------
// Test Fixtures

/// A headless window for the unit tests (from the views module).
pub const TestWindow = @import("../module.zig").TestWindow;
/// Two menus for the menu bar's unit tests, counting their choices.
pub const TestMenus = @import("test_menus.zig").TestMenus;

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    // Nothing here does I/O to trace.
    _ = log;
    _ = @import("command_menu.zig");
    _ = @import("enabled_callback.zig");
    _ = @import("menu.zig");
    _ = @import("menu_bar.zig");
    _ = @import("menu_bar_menu.zig");
    _ = @import("menu_bar_menus.zig");
    _ = @import("menu_bar_options.zig");
    _ = @import("menu_bar_state.zig");
    _ = @import("menu_table.zig");
    _ = @import("test_menus.zig");
    _ = @import("picker_menu.zig");
    _ = @import("text_context_menu.zig");
}
