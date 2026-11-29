//! Where a page's download stands.

const std = @import("std");
const log = std.log.scoped(.ziggui_web_page_download_state);

/// A download's progress, as `WebPage.onDownload` reports it.
pub const WebPageDownloadState = enum {
    const Self = @This();

    /// It has a file and is filling it.
    started,
    /// The file is complete.
    finished,
    /// It stopped short; the reason is in the report.
    failed,
};

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    // Nothing here does I/O to trace.
    _ = log;
}
