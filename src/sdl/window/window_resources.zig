//! What the running loop lends each window `App.openWindow` opens: its glyph
//! caches, configuration, raster workers and frame log.

const std = @import("std");
const log = std.log.scoped(.ziggui_window_resources);
const sdl = @import("../module.zig");
const renderer = @import("renderer");

/// The loop's resources an `AppWindow` draws with, lent for the duration of
/// `App.run` (`App.window_resources`).
pub const WindowResources = struct {
    const Self = @This();

    /// Owns the windows and their buffers.
    allocator: std.mem.Allocator,
    /// The text glyphs, shared by every window.
    cache: *renderer.GlyphCache,
    /// The icon glyphs, shared by every window.
    icon_cache: *renderer.GlyphCache,
    /// The app's configuration: the theme, supersampling, the icon and the
    /// chrome a window's specification leaves to it.
    config: sdl.AppConfig,
    /// The software path's workers, or null for the UI thread alone.
    raster_pool: ?*renderer.WorkerPool,
    /// SDL's performance counter ticks a second, for timing frames.
    perf_frequency: u64,
    /// Where frame times are recorded (`App.setFrameLog`).
    statistics: *sdl.FrameStatistics,
    /// Whether windows draw on the GPU (the main window does), else in software.
    gpu: bool,
};

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    // Nothing here does I/O to trace.
    _ = log;
}
