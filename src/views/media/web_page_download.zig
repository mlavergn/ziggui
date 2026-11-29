//! One report on a page's download.

const std = @import("std");
const log = std.log.scoped(.ziggui_web_page_download);
const mod = @import("module.zig");

/// What `WebPage.onDownload` hears about a download: which file, and where it stands.
pub const WebPageDownload = struct {
    const Self = @This();

    /// The file's name as saved (the page's suggestion, made unique in the folder).
    filename: []const u8,

    /// The file's full path.
    path: []const u8,

    /// Where it stands.
    state: mod.WebPageDownloadState,

    /// Why it failed; empty otherwise.
    failure: []const u8 = "",
};

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    // Nothing here does I/O to trace.
    _ = log;
}
