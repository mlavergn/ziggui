//! Frames drawn with no window: `Screenshot` (the gallery's and the apps'
//! `--screenshot`), and the unit tests' `TestWindow` and `TestEnvironment`.

const std = @import("std");
const log = std.log.scoped(.ziggui_headless_module);

/// A body drawn to pixels with no window, and the pixels encoded as a BMP.
pub const Screenshot = @import("screenshot.zig").Screenshot;
/// A headless frame: fonts and caches, `build` (a view tree to draw commands, settled as a window would), `rasterize` (software); under `Screenshot.render`, and the gallery's `--gpu`.
pub const ScreenshotFrame = @import("screenshot_frame.zig").ScreenshotFrame;
/// What `Screenshot.render` draws: the size, the theme, the frames built first.
pub const ScreenshotOptions = @import("screenshot_options.zig").ScreenshotOptions;
/// A headless window for the unit tests: draws a view, collects its overlays and `onHover` regions, replays taps and pointer moves.
pub const TestWindow = @import("test_window.zig").TestWindow;
/// A headless frame for the view engine's unit tests.
pub const TestEnvironment = @import("test_environment.zig").TestEnvironment;
/// Polls an app as its frame hook would, until its background work is done or a condition holds (`settle`, `until`).
pub const AppPoller = @import("app_poller.zig").AppPoller;
/// How `AppPoller` polls: the budget, the wait, a final poll.
pub const AppPollerOptions = @import("app_poller_options.zig").AppPollerOptions;

// -----------------------------------------------------------------------------
// From the views module

/// The build arena, published theme and tokens, viewport, wrap cache and link handler (`BuildScope.shared()`) (from the views module).
pub const BuildScope = @import("../module.zig").BuildScope;
/// A tap handler (`init` wraps a method, `action` a function, `select` a selection) (from the views module).
pub const Callback = @import("../module.zig").Callback;
/// What a frame is painted with (from the views module).
pub const Context = @import("../module.zig").Context;
/// The keyboard focus (from the views module).
pub const Focus = @import("../module.zig").Focus;
/// A view that takes part in keyboard focus, as one frame drew it (from the views module).
pub const FocusRegion = @import("../module.zig").FocusRegion;
/// A tap region registered while painting (from the views module).
pub const HitRegion = @import("../module.zig").HitRegion;
/// An `onHover` region registered while painting (from the views module).
pub const HoverRegion = @import("../module.zig").HoverRegion;
/// Children side by side (from the views module).
pub const HStack = @import("../module.zig").HStack;
/// One key press as an app's screens read it (from the views module).
pub const Key = @import("../module.zig").Key;
/// A popover or sheet waiting to be drawn (from the views module).
pub const OverlayRequest = @import("../module.zig").OverlayRequest;
/// Taps, drags and click counts (from the views module).
pub const PointerInput = @import("../module.zig").PointerInput;
/// A filled rectangle (from the views module).
pub const Rectangle = @import("../module.zig").Rectangle;
/// Where stateless scroll views keep their positions between frames (from the views module).
pub const ScrollMemory = @import("../module.zig").ScrollMemory;
/// A scroll view's frame and state, collected while painting (from the views module).
pub const ScrollRegion = @import("../module.zig").ScrollRegion;
/// Flexible space in a stack (from the views module).
pub const Spacer = @import("../module.zig").Spacer;
/// A node of the view tree (from the views module).
pub const View = @import("../module.zig").View;
/// Measures and renders view trees, drawing their overlays (`render`, `renderScaled`, `measure`) (from the views module).
pub const ViewRenderer = @import("../module.zig").ViewRenderer;
/// Children stacked vertically (from the views module).
pub const VStack = @import("../module.zig").VStack;

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    // Nothing here does I/O to trace.
    _ = log;
    _ = @import("screenshot.zig");
    _ = @import("screenshot_frame.zig");
    _ = @import("screenshot_options.zig");
    _ = @import("test_window.zig");
    _ = @import("test_environment.zig");
}
