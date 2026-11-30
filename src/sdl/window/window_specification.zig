//! How `App.openWindow` opens a window: its title, size and place, its
//! chrome, and the app's handlers for its close, focus and dropped files.

const std = @import("std");
const log = std.log.scoped(.ziggui_window_specification);
const views = @import("views");

/// A window the app opens at run time beside the main one (`App.openWindow`):
/// one per document or project, a settings or a usage window. Each draws its
/// own body from its own state, with its own sheets, alerts, popovers, focus,
/// hover, scroll and frames; the theme, the key handlers and (on macOS) the
/// menu bar are the app's. Off macOS a body that draws the app's in-window
/// menu bar (`WindowChrome`, `MenuBar`) gives each window its own.
///
/// - `AppState`: the window's state type, which `body` builds from.
/// - Returns: the specification type.
pub fn WindowSpecification(comptime AppState: type) type {
    return struct {
        const Self = @This();

        /// The window's title (copied).
        title: []const u8 = "ziggui",
        /// Its width in points, when it has no `place`.
        width: u32 = 900,
        /// Its height in points, when it has no `place`.
        height: u32 = 600,
        /// The narrowest it may be made (0 for no minimum).
        min_width: u32 = 0,
        /// The shortest it may be made (0 for no minimum).
        min_height: u32 = 0,
        /// Where it was when last closed (`App.windowPlaceOf`), to reopen it
        /// there: its size (kept at least the minimums), its position while
        /// some display still shows it, and maximized. Null opens it centred
        /// at `width` × `height`.
        place: ?views.WindowPlace = null,
        /// Whether the person may resize it.
        resizable: bool = true,
        /// macOS: the title bar unified with the content (`AppConfig.unified_titlebar`); null as the main window has it.
        unified_titlebar: ?bool = null,
        /// Off macOS: the window draws its own title bar (`AppConfig.custom_titlebar`); null as the main window has it.
        custom_titlebar: ?bool = null,
        /// The height of the strip along the top that drags the window (`AppConfig.drag_band`); null as the main window has it.
        drag_band: ?f32 = null,

        /// Asked when the person closes the window (its close button,
        /// `App.requestWindowClose`): returning false keeps it open, as for
        /// an unsaved-changes question the app then asks in it. Null closes it.
        /// Never asked for `App.dismissWindow` or when the app quits.
        ///
        /// - `state`: the window's state.
        /// - `window`: the window.
        /// - Returns: true to close it.
        should_close: ?*const fn (state: *AppState, window: views.WindowId) bool = null,

        /// Told the window is closing, once, before its frame is gone:
        /// `App.windowPlaceOf` still answers (to save its place) and its
        /// state may be freed once this returns. Also told for each window
        /// open when the app quits.
        ///
        /// - `state`: the window's state.
        /// - `window`: the window.
        closed: ?*const fn (state: *AppState, window: views.WindowId) void = null,

        /// Told the window took the keyboard (true) or lost it (false).
        ///
        /// - `state`: the window's state.
        /// - `window`: the window.
        /// - `gained`: whether it took the keyboard.
        focus_changed: ?*const fn (state: *AppState, window: views.WindowId, gained: bool) void = null,

        /// Told the path of each file dropped onto the window; null hands it
        /// to the app's drop handler (`App.setDropHandler`).
        ///
        /// - `state`: the window's state.
        /// - `window`: the window.
        /// - `path`: the dropped file's path.
        dropped: ?*const fn (state: *AppState, window: views.WindowId, path: []const u8) void = null,
    };
}

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    // Nothing here does I/O to trace.
    _ = log;
}

test "a window opens at its size unless placed, with no handlers" {
    const Project = struct {
        const Self = @This();

        open: bool = true,
    };
    const specification: WindowSpecification(Project) = .{ .title = "Project", .width = 1280, .height = 800, .min_width = 900, .min_height = 560 };
    try std.testing.expectEqual(@as(u32, 1280), specification.width);
    try std.testing.expect(specification.place == null and specification.should_close == null);
    try std.testing.expect(specification.unified_titlebar == null);
}
