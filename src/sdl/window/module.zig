//! Windows: the windows opened at run time and the painter every window shares,
//! the popover window, the menu-bar extra and status item, and the window's
//! frame, hit test, icon and resize settling.

const std = @import("std");
const log = std.log.scoped(.ziggui_window_module);

/// A window `App.openWindow` opened.
pub const AppWindow = @import("app_window.zig").AppWindow;
/// The app-typed side of an `AppWindow`.
pub const AppWindowBinding = @import("app_window.zig").AppWindowBinding;
/// The calls an `AppWindow` makes on its binding.
pub const AppWindowVtable = @import("app_window.zig").AppWindowVtable;
/// The untyped part of a window's specification.
pub const AppWindowShape = @import("app_window.zig").AppWindowShape;
/// Draws one window's frame (the main window, the popover window, or one `App.openWindow` opened).
pub const WindowPainter = @import("window_painter.zig").WindowPainter;
/// What the running loop lends the windows `App.openWindow` opens.
pub const WindowResources = @import("window_resources.zig").WindowResources;
/// How `App.openWindow` opens a window, and the app's handlers for it.
pub const WindowSpecification = @import("window_specification.zig").WindowSpecification;
/// Where the main window is and how big.
pub const WindowFrame = @import("window_frame.zig").WindowFrame;
/// One of the app's windows, as AppKit's `NSWindow` (`App.mainWindow`, `App.keyWindow`, `App.openWindow`).
pub const Window = @import("window.zig").Window;
/// The window manager's hit test: the drag band and the resize edges.
pub const WindowHitTest = @import("window_hit_test.zig").WindowHitTest;
/// Where a window opens (its remembered place, the unified title bar) and its icon.
pub const WindowPlacement = @import("window_placement.zig").WindowPlacement;
/// A window or tray icon as RGBA8 pixels.
pub const WindowIcon = @import("window_icon.zig").WindowIcon;
/// Lets the click that brings a window forward through to a pop-up menu open in it.
pub const ClickThrough = @import("click_through.zig").ClickThrough;
/// Real windows for tests, on SDL's dummy video driver.
pub const TestWindowResources = @import("test_window_resources.zig").TestWindowResources;
/// The popover window a status-item click opens.
pub const PopoverWindow = @import("popover_window.zig").PopoverWindow;
/// What the popover window shows and how big it is.
pub const PopoverWindowSpecification = @import("popover_window_specification.zig").PopoverWindowSpecification;
/// Asks for frames for a moment after the window's content resizes, so placed views land.
pub const ResizeSettle = @import("resize_settle.zig").ResizeSettle;
/// A system-tray icon with an OS-drawn menu.
pub const MenuBarExtra = @import("menu_bar_extra.zig").MenuBarExtra;
/// A `MenuBarExtra` menu or submenu.
pub const MenuBarExtraMenu = @import("menu_bar_extra.zig").MenuBarExtraMenu;
/// One `MenuBarExtra` menu entry.
pub const MenuBarExtraEntry = @import("menu_bar_extra.zig").MenuBarExtraEntry;
/// A plain status icon whose click runs a callback (no menu).
pub const StatusItem = @import("status_item.zig").StatusItem;

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    // Nothing here does I/O to trace.
    _ = log;
}
