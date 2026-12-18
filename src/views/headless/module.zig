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
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    // Nothing here does I/O to trace.
    _ = log;
}
