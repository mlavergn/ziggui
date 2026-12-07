//! The platform web view a `WebPage` drives, as function pointers: the SDL
//! runtime installs its own (WebKit on macOS) as its loop starts, so the
//! views stay free of any platform code, and tests install a fake.

const std = @import("std");
const log = std.log.scoped(.ziggui_web_page_backend);
const mod = @import("module.zig");

/// One platform web view's operations. Every function runs on the UI thread
/// and takes the native handle `create` returned. The native page reports
/// back through the `WebPage` it was made for: `WebPage.update` on a change
/// of address, title, history or failure, `WebPage.receive` for a bridge
/// message.
pub const WebPageBackend = struct {
    const Self = @This();

    /// Why this platform cannot show a web page yet, or null when it can. A
    /// backend that sets it never has `create` called: its pages report this
    /// text as their failure.
    unsupported: ?[]const u8 = null,

    /// Makes a native page with nothing loaded, which reports to `page`, or
    /// returns null when the platform refuses.
    ///
    /// - `page`: the page the native one reports to.
    /// - Returns: the native page, or null when the platform refuses.
    create: *const fn (page: *mod.WebPage) ?*anyopaque,

    /// Takes the page's view out of the window and frees the native page.
    ///
    /// - `handle`: the native page.
    destroy: *const fn (handle: *anyopaque) void,

    /// The platform view to place (an `NSView` on macOS), owned by the handle.
    ///
    /// - `handle`: the native page.
    /// - Returns: the platform view, or null when it has none.
    view: *const fn (handle: *anyopaque) ?*anyopaque,

    /// Sets the origin the bridges hear: the main frame of `url`'s origin
    /// only (for a URL with no host, `url` itself). Before it, they hear none.
    ///
    /// - `handle`: the native page.
    /// - `url`: the address whose origin the bridges hear.
    trust: *const fn (handle: *anyopaque, url: [:0]const u8) void,

    /// Loads `url`; false when it is not an address the platform can parse.
    ///
    /// - `handle`: the native page.
    /// - `url`: the address.
    /// - Returns: false when the platform cannot parse it.
    load: *const fn (handle: *anyopaque, url: [:0]const u8) bool,

    /// Goes back one page in the history, if it can.
    ///
    /// - `handle`: the native page.
    go_back: *const fn (handle: *anyopaque) void,

    /// Goes forward one page in the history, if it can.
    ///
    /// - `handle`: the native page.
    go_forward: *const fn (handle: *anyopaque) void,

    /// Loads the page showing again.
    ///
    /// - `handle`: the native page.
    reload: *const fn (handle: *anyopaque) void,

    /// Lets the page post messages under `name` (replacing one of that name).
    ///
    /// - `handle`: the native page.
    /// - `name`: the bridge's name.
    add_bridge: *const fn (handle: *anyopaque, name: [:0]const u8) void,
    /// Sets the page's media playback volume (0 to 1), apart from the
    /// system's; null where the platform has no way. On macOS this is
    /// WebKit's INTERNAL API, present only when the app opted in
    /// (`AppOptions.webkit_private_api`): never in a Mac App Store build. A
    /// Linux or Windows backend fills it its own way (their web views mute
    /// natively but set no level).
    ///
    /// - `handle`: the native page.
    /// - `volume`: the level, 0 (silent) to 1 (as the page plays it).
    set_media_volume: ?*const fn (handle: *anyopaque, volume: f32) void = null,
    /// Lets the platform's developer tools attach to the page (Safari's Web
    /// Inspector on macOS, `isInspectable`); null where the platform has none.
    ///
    /// - `handle`: the native page.
    /// - `inspectable`: whether they may.
    set_inspectable: ?*const fn (handle: *anyopaque, inspectable: bool) void = null,
    /// Turns the page's own developer tools on or off (on macOS WebKit's
    /// INTERNAL `developerExtrasEnabled`: Inspect Element, the in-app Web
    /// Inspector); null where they cannot be.
    ///
    /// - `handle`: the native page.
    /// - `enabled`: whether they are on.
    set_developer_tools: ?*const fn (handle: *anyopaque, enabled: bool) void = null,
    /// Shows the page's Web Inspector, in a window of the app's own; null where it cannot.
    ///
    /// - `handle`: the native page.
    show_inspector: ?*const fn (handle: *anyopaque) void = null,
    /// Runs `script` as the body of an async function in the main frame, in
    /// a script world of the app's own that the page's scripts cannot see,
    /// and calls `callback` once with the string it returns (`WebPage.evaluate`
    /// wraps a script so it returns its value as JSON); null where scripts cannot run.
    ///
    /// - `handle`: the native page.
    /// - `script`: the function body.
    /// - `callback`: called once, on the UI thread, by the time `destroy` frees the page at the latest.
    evaluate_script: ?*const fn (handle: *anyopaque, script: [:0]const u8, callback: mod.WebPageScriptCallback) void = null,
    /// Pictures the page as it shows, at most `max_width` pixels wide (0 for
    /// its own size), and calls `callback` once with it as PNG; null where it cannot.
    ///
    /// - `handle`: the native page.
    /// - `max_width`: the widest picture wanted, in pixels; 0 for no limit.
    /// - `callback`: called once, on the UI thread, by the time `destroy` frees the page at the latest.
    take_snapshot: ?*const fn (handle: *anyopaque, max_width: u32, callback: mod.WebPageSnapshotCallback) void = null,
};

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    // Nothing here does I/O to trace.
    _ = log;
}
