//! The chat component: a transcript of messages as bubbles, assembled from
//! the views' `Bubble`, `CodeBlock`, `Quote` and `StatusMark`, over the
//! messages and state the app owns.

const std = @import("std");
const log = std.log.scoped(.ziggui_chat_module);

/// Who wrote a `ChatMessage`: the person, the assistant, or the app's own note.
pub const ChatRole = @import("chat_role.zig").ChatRole;
/// One block of a `ChatMessage`: prose, code or a quote.
pub const ChatBlock = @import("chat_block.zig").ChatBlock;
/// One message of a `ChatTranscript`: its role and its blocks.
pub const ChatMessage = @import("chat_message.zig").ChatMessage;
/// What a `ChatTranscript` shows besides its messages (`busy`).
pub const ChatTranscriptOptions = @import("chat_transcript_options.zig").ChatTranscriptOptions;
/// One message's measured height, and the content it was measured for.
pub const ChatMeasure = @import("chat_transcript_state.zig").ChatMeasure;
/// A `ChatTranscript`'s scroll position and measures; app-owned.
pub const ChatTranscriptState = @import("chat_transcript_state.zig").ChatTranscriptState;
/// A chat transcript: bubbles at either side, scrolling itself, building only the messages in view.
pub const ChatTranscript = @import("chat_transcript.zig").ChatTranscript;

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    // Nothing here does I/O to trace.
    _ = log;
    _ = @import("chat_role.zig");
    _ = @import("chat_block.zig");
    _ = @import("chat_message.zig");
    _ = @import("chat_transcript_options.zig");
    _ = @import("chat_transcript_state.zig");
    _ = @import("chat_transcript.zig");
}
