//! What the sources add to one wait of the `DescriptorWatcher`: their file
//! descriptors, and how soon the soonest of their timers is due.

const std = @import("std");
const log = std.log.scoped(.ziggui_descriptor_set);
const mod = @import("module.zig");

/// The descriptors one wait polls, in `struct pollfd`'s layout (GLib's
/// `GPollFD` has it, so GLib's query writes straight into it), and the
/// wait's timeout. Built on the UI thread before each wait, read by the
/// watcher thread during it.
pub const DescriptorSet = struct {
    const Self = @This();

    /// The most descriptors one wait polls, the watcher's interrupt aside.
    pub const max_descriptors = 64;

    /// `POLLIN`: readable.
    pub const poll_in: c_ushort = 1;

    /// `POLLOUT`: writable.
    pub const poll_out: c_ushort = 4;

    /// The descriptors; the first `count` are set, then the interrupt.
    descriptors: [max_descriptors + 1]mod.GpollFd = undefined,

    /// How many of `descriptors` the sources set.
    count: usize = 0,

    /// How long the wait may last, in milliseconds; -1 for no limit.
    timeout_ms: c_int = -1,

    /// Adds a descriptor to poll; one past `max_descriptors` is dropped, logged.
    ///
    /// - `self`: the set.
    /// - `descriptor`: the file descriptor.
    /// - `events`: what to poll it for (`poll_in`, `poll_out`).
    pub fn add(self: *Self, descriptor: c_int, events: c_ushort) void {
        if (self.count == max_descriptors) return log.warn("descriptor {d} is not watched: {d} are already", .{ descriptor, max_descriptors });
        self.descriptors[self.count] = .{ .fd = descriptor, .events = events, .revents = 0 };
        self.count += 1;
    }

    /// The room left, for a source that writes its descriptors itself
    /// (GLib's `g_main_context_query`); `claim` then counts them.
    ///
    /// - `self`: the set.
    /// - Returns: the free slots.
    pub fn room(self: *Self) []mod.GpollFd {
        return self.descriptors[self.count..max_descriptors];
    }

    /// Counts descriptors a source wrote into `room`; past the room they are
    /// dropped, logged.
    ///
    /// - `self`: the set.
    /// - `written`: how many the source wanted watched.
    pub fn claim(self: *Self, written: usize) void {
        const left = max_descriptors - self.count;
        if (written > left) log.warn("{d} descriptors wanted watching; {d} are", .{ written, left });
        self.count += @min(written, left);
    }

    /// Shortens the wait to `milliseconds` when that is sooner.
    ///
    /// - `self`: the set.
    /// - `milliseconds`: the source's limit; negative for none.
    pub fn limit(self: *Self, milliseconds: c_int) void {
        if (milliseconds < 0) return;
        if (self.timeout_ms < 0 or milliseconds < self.timeout_ms) self.timeout_ms = milliseconds;
    }
};

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    std.testing.refAllDecls(DescriptorSet);
    // Nothing here does I/O to trace.
    _ = log;
}

test "a descriptor set keeps what is added and the soonest limit" {
    var set = DescriptorSet{};
    set.add(5, DescriptorSet.poll_in);
    set.add(6, DescriptorSet.poll_in | DescriptorSet.poll_out);
    try std.testing.expectEqual(@as(usize, 2), set.count);
    try std.testing.expectEqual(@as(c_int, 6), set.descriptors[1].fd);
    try std.testing.expectEqual(DescriptorSet.max_descriptors - 2, set.room().len);
    set.claim(3);
    try std.testing.expectEqual(@as(usize, 5), set.count);

    try std.testing.expectEqual(@as(c_int, -1), set.timeout_ms);
    set.limit(-1);
    try std.testing.expectEqual(@as(c_int, -1), set.timeout_ms);
    set.limit(40);
    set.limit(90);
    set.limit(0);
    try std.testing.expectEqual(@as(c_int, 0), set.timeout_ms);
}
