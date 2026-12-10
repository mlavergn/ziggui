//! Who wrote a `ChatMessage`.

const std = @import("std");
const log = std.log.scoped(.ziggui_chat_role);

/// Who wrote a `ChatMessage`: the person, the assistant, or the app's own note.
pub const ChatRole = enum {
    const Self = @This();

    /// The person: a bubble at the transcript's trailing edge, on the accent tint.
    user,

    /// The assistant: a bubble at the leading edge, on the control fill.
    assistant,

    /// The app's own note (a model switched, a session resumed): a centred caption.
    system,
};

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    // Nothing here does I/O to trace.
    _ = log;
}
