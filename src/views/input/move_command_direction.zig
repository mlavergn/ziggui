//! The arrow a move command is (SwiftUI's `MoveCommandDirection`).

const std = @import("std");
const log = std.log.scoped(.ziggui_move_command_direction);
const mod = @import("module.zig");

/// Which arrow a move command is (SwiftUI's `MoveCommandDirection`): what
/// `View.onMoveCommand` hears from an arrow pressed alone while the view, or
/// one inside it, has the keyboard focus.
pub const MoveCommandDirection = enum {
    const Self = @This();

    /// ↑.
    up,
    /// ↓.
    down,
    /// ←.
    left,
    /// →.
    right,

    /// The move command an arrow pressed alone is.
    ///
    /// - `key`: the key.
    /// - Returns: its direction; null for any other key, or an arrow with a modifier.
    pub fn fromKey(key: mod.Key) ?Self {
        if (key.shift or key.alt or key.command or key.control) return null;
        const name = key.name orelse return null;
        return switch (name) {
            .up => .up,
            .down => .down,
            .left => .left,
            .right => .right,
            else => null,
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

test "an arrow alone is a move command; with a modifier, or another key, it is none" {
    try std.testing.expectEqual(@as(?MoveCommandDirection, .up), MoveCommandDirection.fromKey(.{ .name = .up }));
    try std.testing.expectEqual(@as(?MoveCommandDirection, .right), MoveCommandDirection.fromKey(.{ .name = .right }));
    try std.testing.expectEqual(@as(?MoveCommandDirection, null), MoveCommandDirection.fromKey(.{ .name = .down, .shift = true }));
    try std.testing.expectEqual(@as(?MoveCommandDirection, null), MoveCommandDirection.fromKey(.{ .name = .tab }));
    try std.testing.expectEqual(@as(?MoveCommandDirection, null), MoveCommandDirection.fromKey(.{ .char = 'j' }));
}
