//! Web content: `WebPage` and its backend, downloads and new-window
//! requests, and `WebView`, which shows a page.

const std = @import("std");
const log = std.log.scoped(.ziggui_web_module);

/// What a platform web view reports about its page (`WebPage.update`).
pub const WebPageState = @import("web_page.zig").WebPageState;
/// A message a page posted to a bridge, borrowed for the call.
pub const WebPageMessage = @import("web_page.zig").WebPageMessage;
/// What `WebPage.onMessage` calls with each message.
pub const WebPageMessageCallback = @import("web_page.zig").WebPageMessageCallback;
/// What `WebPage.onOpenRequest` calls with an address the page asked to open in a new window.
pub const WebPageOpenCallback = @import("web_page_open_callback.zig").WebPageOpenCallback;
/// Where a page's download stands.
pub const WebPageDownloadState = @import("web_page_download_state.zig").WebPageDownloadState;
/// One report on a page's download.
pub const WebPageDownload = @import("web_page_download.zig").WebPageDownload;
/// What `WebPage.onDownload` calls with each report.
pub const WebPageDownloadCallback = @import("web_page_download_callback.zig").WebPageDownloadCallback;
/// A web page modeled on SwiftUI's `WebPage` (`load`, navigation, bridges, `onChange`).
pub const WebPage = @import("web_page.zig").WebPage;
/// A platform web view's operations, installed by the SDL runtime.
pub const WebPageBackend = @import("web_page_backend.zig").WebPageBackend;
/// A web page's view in the view tree.
pub const WebView = @import("web_view.zig").WebView;

// -----------------------------------------------------------------------------
// From the views module

/// A type-erased tap handler (from the views module).
pub const Callback = @import("../module.zig").Callback;
/// The app's millisecond clock and scrollbar fade timing (`FrameClock.shared()`) (from the views module).
pub const FrameClock = @import("../module.zig").FrameClock;
/// A platform view the app owns, placed where layout puts it (from the views module).
pub const NativeView = @import("../module.zig").NativeView;
/// A node of the view tree (from the views module).
pub const View = @import("../module.zig").View;

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    // Nothing here does I/O to trace.
    _ = log;
    _ = @import("web_page_backend.zig");
    _ = @import("web_page_open_callback.zig");
    _ = @import("web_page_download_state.zig");
    _ = @import("web_page_download.zig");
    _ = @import("web_page_download_callback.zig");
    _ = @import("web_page.zig");
    _ = @import("web_view.zig");
}
