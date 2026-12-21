//! A main-window mouse event, as `App.mousePublisher` sends it.

const std = @import("std");
const log = std.log.scoped(.ziggui_mouse_input_event);
const mod = @import("module.zig");
const events = @import("events");

/// A main-window mouse event (`App.mousePublisher`), heard before the
/// window's own hit-testing. `reply.handle()` consumes it: a terminal view
/// uses it for selection, the wheel and the program's own mouse reporting.
pub const MouseInputEvent = struct {
    const Self = @This();

    /// The press, release, motion or wheel, in points.
    mouse: mod.MouseEvent,
    /// The answer: `handle()` consumes the event.
    reply: events.EventReply = .{},
};

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    // Nothing here does I/O to trace.
    _ = log;
}
