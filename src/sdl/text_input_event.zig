//! Text typed into one of the app's windows, as `App.textPublisher` sends it.

const std = @import("std");
const log = std.log.scoped(.ziggui_text_input_event);
const events = @import("events");

/// Text typed into one of the app's windows, after IME composition
/// (`App.textPublisher`), heard before the focused field gets it.
/// `reply.handle()` consumes it: a terminal view takes typing this way while
/// it has the keyboard.
pub const TextInputEvent = struct {
    const Self = @This();

    /// The UTF-8 text, borrowed for the delivery only.
    text: []const u8,
    /// The answer: `handle()` consumes the text.
    reply: events.EventReply = .{},
};

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    // Nothing here does I/O to trace.
    _ = log;
}
