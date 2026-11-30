//! How a wrapped paragraph lines up its lines, as `.multilineTextAlignment()` sets it.

const std = @import("std");
const log = std.log.scoped(.ziggui_text_alignment);

/// How the lines of a `WrappedText` line up within its width (SwiftUI's
/// `TextAlignment`): set for a subtree and inherited, as SwiftUI's
/// `.multilineTextAlignment()` is.
pub const TextAlignment = enum {
    const Self = @This();

    /// Each line from the leading edge.
    leading,

    /// Each line centered.
    center,

    /// Each line to the trailing edge.
    trailing,

    /// How far a line `width` wide starts from the leading edge of `room`.
    ///
    /// - `self`: the alignment.
    /// - `room`: the paragraph's width.
    /// - `width`: the line's width.
    /// - Returns: the offset, never negative.
    pub fn offset(self: *const Self, room: f32, width: f32) f32 {
        const spare = @max(room - width, 0);
        return switch (self.*) {
            .leading => 0,
            .center => spare / 2,
            .trailing => spare,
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

test "a line's offset follows the alignment and never goes negative" {
    try std.testing.expectEqual(@as(f32, 0), TextAlignment.leading.offset(100, 40));
    try std.testing.expectEqual(@as(f32, 30), TextAlignment.center.offset(100, 40));
    try std.testing.expectEqual(@as(f32, 60), TextAlignment.trailing.offset(100, 40));
    try std.testing.expectEqual(@as(f32, 0), TextAlignment.center.offset(40, 100));
}
