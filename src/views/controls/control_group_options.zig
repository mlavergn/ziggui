//! How a `ControlGroup` lays its items out.

const std = @import("std");
const log = std.log.scoped(.ziggui_control_group_options);

/// How a `ControlGroup` lays its items out.
pub const ControlGroupOptions = struct {
    const Self = @This();

    /// A hairline between items, as TextEdit's B|I|U|S group draws one.
    dividers: bool = false,
};

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    // Nothing here does I/O to trace.
    _ = log;
}

test "control group options: no dividers by default" {
    const options = ControlGroupOptions{};
    try std.testing.expect(!options.dividers);
}
