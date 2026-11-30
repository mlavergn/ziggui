//! Which row a list's keys moved to, for the list to scroll into sight as it builds next.

const std = @import("std");
const log = std.log.scoped(.ziggui_scroll_target);

/// The row the keys last moved a list's selection to, waiting for the next
/// frame: the list marks that row (`Modifiers.scroll_target`), and the scroll
/// view holding it scrolls it into sight. One at a time, as one list has the keys.
pub const ScrollTarget = struct {
    const Self = @This();

    /// The list's focus identity, or null with nothing waiting.
    list: ?u64 = null,
    /// The row's ID.
    row: u64 = 0,

    /// The current thread's request.
    threadlocal var shared_target: Self = .{};

    /// The current thread's request.
    ///
    /// - Returns: the shared request.
    pub fn shared() *Self {
        return &shared_target;
    }

    /// Asks that a list's row be scrolled into sight as the list builds next.
    ///
    /// - `self`: the request.
    /// - `list`: the list's focus identity.
    /// - `row`: the row's ID.
    pub fn request(self: *Self, list: u64, row: u64) void {
        self.* = .{ .list = list, .row = row };
    }

    /// Takes the row waiting for a list, if any: the list marks it.
    ///
    /// - `self`: the request.
    /// - `list`: the list's focus identity.
    /// - Returns: the row's ID, or null when none waits for this list.
    pub fn take(self: *Self, list: u64) ?u64 {
        const waiting = self.list orelse return null;
        if (waiting != list) return null;
        self.list = null;
        return self.row;
    }
};

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    // Nothing here does I/O to trace.
    _ = log;
}

test "a scroll target waits for its own list, once" {
    const target = ScrollTarget.shared();
    target.request(7, 42);
    try std.testing.expect(target.take(8) == null);
    try std.testing.expectEqual(@as(?u64, 42), target.take(7));
    try std.testing.expect(target.take(7) == null);
}
