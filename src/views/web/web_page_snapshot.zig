//! What `WebPage.snapshot` came back with.

const std = @import("std");
const log = std.log.scoped(.ziggui_web_page_snapshot);
const mod = @import("module.zig");

/// A picture of the page as it shows, borrowed for the callback: PNG bytes,
/// or why there is none.
pub const WebPageSnapshot = struct {
    const Self = @This();

    /// The picture, PNG-encoded; empty when it failed.
    png: []const u8 = "",

    /// Why there is no picture; empty when there is one.
    failure: []const u8 = "",
};

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    // Nothing here does I/O to trace.
    _ = log;
    _ = mod;
}
