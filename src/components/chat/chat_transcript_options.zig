//! What a `ChatTranscript` shows besides its messages.

const std = @import("std");
const log = std.log.scoped(.ziggui_chat_transcript_options);

/// What a `ChatTranscript` shows besides its messages.
pub const ChatTranscriptOptions = struct {
    const Self = @This();

    /// The assistant is working: a busy `StatusMark` beside its newest message.
    busy: bool = false,
};

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    // Nothing here does I/O to trace.
    _ = log;
}
