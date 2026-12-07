//! What a script `WebPage.evaluate` ran came back with.

const std = @import("std");
const log = std.log.scoped(.ziggui_web_page_script_result);
const mod = @import("module.zig");

/// A script's outcome, borrowed for the callback: its value as JSON text, or
/// why it did not run or threw.
pub const WebPageScriptResult = struct {
    const Self = @This();

    /// The script's value as JSON (`null` for none); empty when it failed.
    json: []const u8 = "",

    /// Why it failed (the exception's message, or why it could not run); empty when it ran.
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
