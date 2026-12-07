//! A short lock that spins: for state held only long enough to copy or swap
//! a value, by the modules above `events` that any thread touches.

const std = @import("std");
const log = std.log.scoped(.ziggui_spin_lock);

/// A short lock that spins rather than sleeps: for state held only long
/// enough to copy, swap or append (`TaskQueue`'s lists, an `Observable`'s
/// value), never across a wait, a free that can take long, or app code that
/// might.
pub const SpinLock = struct {
    const Self = @This();

    /// The lock.
    mutex: std.atomic.Mutex = .unlocked,

    /// Takes the lock, spinning until it is free.
    ///
    /// - `self`: the lock.
    pub fn acquire(self: *Self) void {
        while (!self.mutex.tryLock()) std.atomic.spinLoopHint();
    }

    /// Lets the lock go.
    ///
    /// - `self`: the lock.
    pub fn release(self: *Self) void {
        self.mutex.unlock();
    }
};

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    // Nothing here does I/O to trace.
    _ = log;
}

/// Threads adding to one count under the lock.
const Adder = struct {
    const Self = @This();

    /// The lock.
    lock: SpinLock = .{},
    /// The count.
    count: u32 = 0,

    /// Adds one a thousand times, under the lock.
    ///
    /// - `self`: the adder.
    fn run(self: *Self) void {
        for (0..1000) |_| {
            self.lock.acquire();
            self.count += 1;
            self.lock.release();
        }
    }
};

test "spin lock: threads adding under it lose nothing" {
    var adder = Adder{};
    var threads: [4]std.Thread = undefined;
    for (&threads) |*thread| thread.* = try std.Thread.spawn(.{}, Adder.run, .{&adder});
    for (threads) |thread| thread.join();
    try std.testing.expectEqual(@as(u32, 4000), adder.count);
}
