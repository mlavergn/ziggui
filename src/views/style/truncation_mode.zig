//! Where a one-line text that runs past its width is cut, as `.truncationMode()` sets it.

const std = @import("std");
const log = std.log.scoped(.ziggui_truncation_mode);

/// Where a `Text` that runs past its width loses characters for the
/// ellipsis (SwiftUI's `Text.TruncationMode`).
pub const TruncationMode = enum {
    const Self = @This();

    /// The end goes: "A long na…".
    tail,

    /// The middle goes, keeping both ends: "/Users/…/settings.json", as a path shows.
    middle,

    /// The start goes, keeping the end: "…/Settings/settings.json:12", as a file's place shows.
    head,
};

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    // Nothing here does I/O to trace.
    _ = log;
}
