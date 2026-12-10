//! One block of a `ChatMessage`: prose, code or a quote.

const std = @import("std");
const log = std.log.scoped(.ziggui_chat_block);

/// One block of a `ChatMessage`, as an app maps its own parsed reply onto
/// them; the text is the app's, borrowed for the frame.
pub const ChatBlock = union(enum) {
    const Self = @This();

    /// Prose: wrapped to the bubble and selectable.
    text: []const u8,

    /// Preformatted code, in a `CodeBlock`.
    code: []const u8,

    /// Quoted prose, behind a `Quote`'s bar.
    quote: []const u8,

    /// The block's text, whatever it is.
    ///
    /// - `self`: the block.
    /// - Returns: the text.
    pub fn content(self: *const Self) []const u8 {
        return switch (self.*) {
            inline else => |text| text,
        };
    }
};

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    // Nothing here does I/O to trace.
    _ = log;
}

test "a block's content is its text, whatever it is" {
    const code: ChatBlock = .{ .code = "zig build" };
    try std.testing.expectEqualStrings("zig build", code.content());
}
