//! Windows: the windows opened at run time and the painter every window shares,
//! the popover window, the menu-bar extra and status item, and the window's
//! frame, hit test, icon and resize settling.

const std = @import("std");
const log = std.log.scoped(.ziggui_window_module);
const mod = @import("../module.zig");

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
// From the sdl module

/// The running app: its window, loop flag, handlers, and `run`, from the sdl module.
pub const App = mod.App;
/// How `App.run` opens the window and renders, from the sdl module.
pub const AppConfig = mod.AppConfig;
/// Why the runtime could not start, from the sdl module.
pub const AppError = mod.AppError;
/// The rolling frame-time log (`App.setFrameLog`), from the sdl module.
pub const FrameStatistics = mod.FrameStatistics;
/// A mouse event in the main window, in points, from the sdl module.
pub const MouseEvent = mod.MouseEvent;
/// The on-screen keyboard where it is the only one (tvOS), from the sdl module.
pub const ScreenKeyboard = mod.ScreenKeyboard;
/// The OS this runtime is built for (a compile-time invariant), from the sdl module.
pub const os_tag = mod.os_tag;
/// The platform backends (`VideoBackend`, `NativeBackend`, `WebOrigin`, …), from the sdl module.
pub const backends = mod.backends;
/// The GPU code (`Gpu`, `SceneRenderer`, the ray tracers' scene types, …), from the sdl module.
pub const gpu = mod.gpu;
/// The Linux code (`Gtk`, `StatusNotifier`, `GstreamerPlayer`, …), from the sdl module.
pub const linux = mod.linux;
/// The macOS code (`Cocoa`, `AppKitNativeHost`, `AvFoundationPlayer`, …), from the sdl module.
pub const macos = mod.macos;
/// The Windows code (`Win32`, `Win32NativeHost`, `D3d12Interop`, …), from the sdl module.
pub const windows = mod.windows;

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    // Nothing here does I/O to trace.
    _ = log;
    _ = @import("app_window.zig");
    _ = @import("window_painter.zig");
    _ = @import("window_resources.zig");
    _ = @import("window_specification.zig");
    _ = @import("window_frame.zig");
    _ = @import("window.zig");
    _ = @import("window_hit_test.zig");
    _ = @import("window_icon.zig");
    _ = @import("popover_window.zig");
    _ = @import("popover_window_specification.zig");
    _ = @import("resize_settle.zig");
    _ = @import("menu_bar_extra.zig");
    _ = @import("status_item.zig");
}
