//! What tests open real windows with: SDL on its dummy video driver, and the
//! resources `App.run` lends `App.openWindow`, so no window shows.

const std = @import("std");
const log = std.log.scoped(.ziggui_test_window_resources);
const mod = @import("module.zig");
const sdl = @import("../module.zig");
const renderer = @import("renderer");
const sdl_c = @import("sdl_c");

/// `App.window_resources` lent for one test: software-drawn windows over the
/// bundled fonts, on SDL's dummy video driver. Heap-allocated, as the
/// resources point into it. A test that starts the shared zigrx runtime
/// starts it first, so it outlives the windows.
pub const TestWindowResources = struct {
    const Self = @This();

    /// Owns this, the glyphs and the windows opened.
    allocator: std.mem.Allocator,
    /// The bundled text face.
    font: renderer.FontFile,
    /// The bundled icon face.
    icon_font: renderer.FontFile,
    /// Glyphs of `font`.
    cache: renderer.GlyphCache = undefined,
    /// Glyphs of `icon_font`.
    icon_cache: renderer.GlyphCache = undefined,
    /// Where the windows' frame times go.
    statistics: sdl.FrameStatistics = .{},
    /// What `App.openWindow` draws with.
    resources: mod.WindowResources = undefined,

    /// Starts SDL on its dummy video driver and lends `App` the resources.
    ///
    /// - `allocator`: owns the fixture and the windows opened while it lives.
    /// - Returns: the fixture, which `destroy` frees; `error.SkipZigTest`
    ///   where SDL has no dummy driver; propagates allocation failure.
    pub fn create(allocator: std.mem.Allocator) !*Self {
        log.debug("{s}:{d} :: {s}", .{ @src().file, @src().line, @src().fn_name });
        const self = try allocator.create(Self);
        errdefer allocator.destroy(self);
        if (!sdl_c.SDL_SetHint(sdl_c.SDL_HINT_VIDEO_DRIVER, "dummy")) return error.SkipZigTest;
        errdefer _ = sdl_c.SDL_ResetHint(sdl_c.SDL_HINT_VIDEO_DRIVER);
        if (!sdl_c.SDL_Init(sdl_c.SDL_INIT_VIDEO)) return error.SkipZigTest;
        self.* = .{ .allocator = allocator, .font = renderer.FontFile.default(), .icon_font = renderer.FontFile.icons() };
        self.cache = renderer.GlyphCache.init(allocator, &self.font.face);
        self.icon_cache = renderer.GlyphCache.init(allocator, &self.icon_font.face);
        self.resources = .{
            .allocator = allocator,
            .cache = &self.cache,
            .icon_cache = &self.icon_cache,
            .config = .{ .gpu = false },
            .raster_pool = null,
            .perf_frequency = sdl_c.SDL_GetPerformanceFrequency(),
            .statistics = &self.statistics,
            .gpu = false,
        };
        sdl.App.shared().window_resources = &self.resources;
        return self;
    }

    /// Closes the windows still open, takes the resources back, ends SDL and
    /// frees the fixture.
    ///
    /// - `self`: the fixture.
    pub fn destroy(self: *Self) void {
        log.debug("{s}:{d} :: {s}", .{ @src().file, @src().line, @src().fn_name });
        const allocator = self.allocator;
        sdl.App.shared().closeAllWindows(allocator);
        self.icon_cache.deinit();
        self.cache.deinit();
        sdl_c.SDL_Quit();
        _ = sdl_c.SDL_ResetHint(sdl_c.SDL_HINT_VIDEO_DRIVER);
        allocator.destroy(self);
    }
};

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
}

test "the resources are lent while the fixture lives, and taken back" {
    const app = sdl.App.shared();
    const test_resources = try TestWindowResources.create(std.testing.allocator);
    try std.testing.expectEqual(&test_resources.resources, app.window_resources.?);
    test_resources.destroy();
    try std.testing.expectEqual(null, app.window_resources);
}
