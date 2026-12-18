//! The platform plumbing that needs no SDL: the app's key-up and quit hooks,
//! the window manager's hit test, and desktop-entry values, which the SDL
//! runtime (`src/sdl`) maps to SDL so what they decide is tested headless;
//! what an app saves of its window; and `NativeView`, a platform view the app
//! owns, placed in the window where layout puts it. State and hit-testing,
//! not UI: the window's frame and what belongs to it are the window module's.

const std = @import("std");
const log = std.log.scoped(.ziggui_platform_module);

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
/// Where a window was and how big: what an app saves to reopen it there.
pub const WindowPlace = @import("window_place.zig").WindowPlace;
/// Which of an app's windows: the main one, or one opened at run time.
pub const WindowId = @import("window_id.zig").WindowId;
/// Holds a window's place and its dragged dividers for the app to save once they rest.
pub const WindowMemory = @import("window_memory.zig").WindowMemory;
/// What `WindowButtons` do: minimize, maximize or restore, close.
pub const WindowActions = @import("window_actions.zig").WindowActions;

/// A platform view the app owns, placed where layout puts it.
pub const NativeView = @import("native_view.zig").NativeView;

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    // Nothing here does I/O to trace.
    _ = log;
}
