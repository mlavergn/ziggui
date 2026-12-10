//! One message of a `ChatTranscript`: who wrote it and its blocks.

const std = @import("std");
const log = std.log.scoped(.ziggui_chat_message);
const mod = @import("module.zig");

/// One message of a `ChatTranscript`: its role and its blocks, the app's,
/// borrowed for the frame. A streaming reply grows its last block, and the
/// transcript measures it again as its key changes (`contentKey`).
pub const ChatMessage = struct {
    const Self = @This();

    /// Who wrote it.
    role: mod.ChatRole,

    /// What it says, top to bottom.
    blocks: []const mod.ChatBlock,

    /// A key for what the message holds: its role, its blocks' address and
    /// count, and each block's kind, address and length, not its bytes, so a
    /// transcript keys every message each frame at no cost per character. A
    /// streaming reply growing its text, or blocks reallocated or replaced,
    /// changes it; text rewritten in place at the same address and length
    /// does not, so an app gives a changed message a new slice.
    ///
    /// - `self`: the message.
    /// - Returns: the key.
    pub fn contentKey(self: *const Self) u64 {
        var hasher = std.hash.Wyhash.init(0);
        hasher.update(@tagName(self.role));
        hasher.update(std.mem.asBytes(&@intFromPtr(self.blocks.ptr)));
        hasher.update(std.mem.asBytes(&self.blocks.len));
        for (self.blocks) |block| {
            const text = block.content();
            hasher.update(@tagName(block));
            hasher.update(std.mem.asBytes(&@intFromPtr(text.ptr)));
            hasher.update(std.mem.asBytes(&text.len));
        }
        return hasher.final();
    }
};

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    // Nothing here does I/O to trace.
    _ = log;
}

test "a message's key changes as its text grows, with its role and with new blocks, but not otherwise" {
    var buffer = "Hello, there".*;
    const short = [_]mod.ChatBlock{.{ .text = buffer[0..5] }};
    const longer = [_]mod.ChatBlock{.{ .text = buffer[0..] }};
    const first: ChatMessage = .{ .role = .assistant, .blocks = &short };
    const grown: ChatMessage = .{ .role = .assistant, .blocks = &longer };
    const user: ChatMessage = .{ .role = .user, .blocks = &short };
    try std.testing.expect(first.contentKey() != grown.contentKey());
    try std.testing.expect(first.contentKey() != user.contentKey());
    try std.testing.expectEqual(first.contentKey(), (ChatMessage{ .role = .assistant, .blocks = &short }).contentKey());
    // The same words in another message's blocks are another message.
    const twin = [_]mod.ChatBlock{.{ .text = buffer[0..5] }};
    try std.testing.expect(first.contentKey() != (ChatMessage{ .role = .assistant, .blocks = &twin }).contentKey());
}
