//! The window plumbing that needs no SDL: the app's key-up and quit hooks,
//! the window manager's hit test, and desktop-entry values, which
//! the SDL runtime (`src/sdl`) maps to SDL so what they decide is tested headless; and
//! an app-drawn title bar with its window buttons, for a custom-titlebar window;
//! and `NativeView`, a platform view the app owns, placed in the window where
//! layout puts it.

const std = @import("std");
const log = std.log.scoped(.ziggui_window_module);
const mod = @import("../module.zig");

/// The key-up and quit handlers the SDL runtime's `App` forwards SDL's events to.
pub const AppHooks = @import("app_hooks.zig").AppHooks;
/// What a press in a window does for the window manager.
pub const WindowHit = @import("window_hit.zig").WindowHit;
/// The window state a `WindowHit` is found from.
pub const WindowHitArea = @import("window_hit_area.zig").WindowHitArea;
/// Escaped values for a freedesktop desktop entry (`.desktop`).
pub const DesktopEntry = @import("desktop_entry.zig").DesktopEntry;
/// Where the running executable's freedesktop entry stands.
pub const DesktopEntryState = @import("desktop_entry_state.zig").DesktopEntryState;
/// What an app's platform layer answers with no window: tests and headless runs.
pub const HeadlessPlatform = @import("headless_platform.zig").HeadlessPlatform;
/// A window's frame: its measures, its top band and drawn title bar, and how its menu bar spells a key.
pub const WindowChrome = @import("window_chrome.zig").WindowChrome;
/// What a window's top bar holds besides its title: side views and drawer toggles.
pub const TopBarOptions = @import("window_chrome.zig").TopBarOptions;
/// Where a window was and how big: what an app saves to reopen it there.
pub const WindowPlace = @import("window_place.zig").WindowPlace;
/// Which of an app's windows: the main one, or one opened at run time.
pub const WindowId = @import("window_id.zig").WindowId;
/// Holds a window's place and its dragged dividers for the app to save once they rest.
pub const WindowMemory = @import("window_memory.zig").WindowMemory;
/// What `WindowButtons` do: minimize, maximize or restore, close.
pub const WindowActions = @import("window_actions.zig").WindowActions;
/// A `TitleBar`'s height, in points.
pub const title_bar_height = @import("title_bar.zig").title_bar_height;
/// Which platform's window buttons `WindowButtons` draws.
pub const WindowButtonStyle = @import("window_button_style.zig").WindowButtonStyle;
/// An app-drawn title bar: leading content, a centered middle, trailing content.
pub const TitleBar = @import("title_bar.zig").TitleBar;
/// Minimize, maximize or restore, and close, in the platform's look.
pub const WindowButtons = @import("title_bar.zig").WindowButtons;

/// Where a split view's divider sits (from the views module).
pub const SplitState = mod.SplitState;
/// The frame clock `WindowMemory` asks for the frame a change falls due in (from the views module).
pub const FrameClock = mod.FrameClock;
/// A tap region registered while painting (from the views module).
pub const HitRegion = mod.HitRegion;
/// A read/write handle on a `State` (from the views module).
pub const Binding = mod.Binding;
/// The round button that shows and hides a drawer (from the views module).
pub const DrawerToggle = mod.DrawerToggle;
/// The leading or trailing side of a view (from the views module).
pub const HorizontalEdge = mod.HorizontalEdge;
/// The measures every control shares (from the views module).
pub const ControlMetrics = mod.ControlMetrics;
/// The build arena, published theme and tokens (from the views module).
pub const BuildScope = mod.BuildScope;
/// A tap handler (from the views module).
pub const Callback = mod.Callback;
/// A view that paints itself through a callback (from the views module).
pub const Canvas = mod.Canvas;
/// A view that draws nothing (from the views module).
pub const Empty = mod.Empty;
/// An image view of pixels (from the views module).
pub const Image = mod.Image;
/// Text made safe to draw (from the views module).
pub const DisplayText = mod.DisplayText;
/// Content built from the size it is laid out at (from the views module).
pub const GeometryReader = mod.GeometryReader;
/// Children side by side (from the views module).
pub const HStack = mod.HStack;
/// A segmented control of icons (from the views module).
pub const IconSegmentedControl = mod.IconSegmentedControl;
/// One segment of an `IconSegmentedControl` (from the views module).
pub const IconSegment = mod.IconSegment;
/// A menu bar drawn in the window (from the views module).
pub const MenuBar = mod.MenuBar;
/// One menu of a `MenuBar` (from the views module).
pub const MenuBarMenu = mod.MenuBarMenu;
/// A `MenuBar`'s state (from the views module).
pub const MenuBarState = mod.MenuBarState;
/// What a `Canvas` draws with (from the views module).
pub const GraphicsContext = mod.GraphicsContext;
/// A filled rectangle (from the views module).
pub const Rectangle = mod.Rectangle;
/// Flexible space in a stack (from the views module).
pub const Spacer = mod.Spacer;
/// Builds stack views from tuples or slices (from the views module).
pub const StackBuilder = mod.StackBuilder;
/// A headless window for the unit tests (from the views module).
pub const TestWindow = mod.TestWindow;
/// One line of text (from the views module).
pub const Text = mod.Text;
/// A node of the view tree (from the views module).
pub const View = mod.View;
/// Children stacked vertically (from the views module).
pub const VStack = mod.VStack;
/// Children layered front to back (from the views module).
pub const ZStack = mod.ZStack;
/// A platform view the app owns, placed where layout puts it.
pub const NativeView = @import("native_view.zig").NativeView;

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    // Nothing here does I/O to trace.
    _ = log;
    _ = @import("app_hooks.zig");
    _ = @import("window_memory.zig");
    _ = @import("window_place.zig");
    _ = @import("window_hit.zig");
    _ = @import("window_hit_area.zig");
    _ = @import("desktop_entry.zig");
    _ = @import("window_actions.zig");
    _ = @import("title_bar.zig");
    _ = @import("window_button_style.zig");
    _ = @import("desktop_entry_state.zig");
    _ = @import("headless_platform.zig");
    _ = @import("window_chrome.zig");
    _ = @import("native_view.zig");
    _ = @import("window_id.zig");
}
