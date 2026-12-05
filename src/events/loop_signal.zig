//! How anything, on any thread, asks the event loop to run: a source posts,
//! the loop takes what was posted. One atomic word holds the sources; the
//! runtime's poster wakes a sleeping loop once per batch, however many post.

const std = @import("std");
const log = std.log.scoped(.ziggui_loop_signal);
const mod = @import("module.zig");

/// The event loop's signal: `post` from any thread says a source changed;
/// `take`, on the main thread, says which since the last take. A source
/// keeps what changed in its own state (an atomic, a mailbox with its own
/// lock) and the main thread reads it after `take`, so no lock is shared
/// between sources and nothing runs app code on another thread.
///
/// The runtime installs the poster (`setPoster`), which wakes a loop asleep
/// in its wait; headless and in tests there is none and `post` only records.
/// One per process (`shared`).
///
/// Never post from a real-time thread (an audio callback): the poster takes
/// the runtime's event-queue lock. Sources that change continuously (a
/// playback position, recording levels) ask for frames at their rate
/// (`FrameClock.requestFrameAt`) instead.
pub const LoopSignal = struct {
    const Self = @This();

    /// The sources posted since the last `take`, one bit each.
    pending: std.atomic.Value(u32) = .init(0),

    /// What wakes the loop, installed by the runtime while it runs; null
    /// headless and in tests.
    poster: std.atomic.Value(?*const fn () void) = .init(null),

    /// The process's signal.
    var shared_signal: Self = .{};

    /// The process's signal.
    ///
    /// - Returns: the shared signal.
    pub fn shared() *Self {
        return &shared_signal;
    }

    /// Says `source` changed, from any thread: records it, and wakes the
    /// loop when nothing was pending (one wake per batch, as the loop takes
    /// the whole batch at once). Never blocks on another poster.
    ///
    /// - `self`: the signal.
    /// - `source`: what changed.
    pub fn post(self: *Self, source: mod.LoopSignalSource) void {
        const previous = self.pending.fetchOr(source.bit(), .acq_rel);
        if (previous != 0) return;
        if (self.poster.load(.acquire)) |poster| poster();
    }

    /// Takes the sources posted since the last take, leaving none: the main
    /// thread calls it once a pass, before reading what changed. A post that
    /// comes after it wakes the loop again.
    ///
    /// - `self`: the signal.
    /// - Returns: the sources.
    pub fn take(self: *Self) mod.LoopSignalSources {
        return .{ .bits = self.pending.swap(0, .acq_rel) };
    }

    /// Whether anything is posted and not yet taken, without taking it.
    ///
    /// - `self`: the signal.
    /// - Returns: true when a source is pending.
    pub fn isPending(self: *const Self) bool {
        return self.pending.load(.acquire) != 0;
    }

    /// Installs what wakes the loop; the runtime sets it as its loop starts
    /// and clears it as the loop ends.
    ///
    /// - `self`: the signal.
    /// - `poster`: wakes the loop from any thread; null for none.
    pub fn setPoster(self: *Self, poster: ?*const fn () void) void {
        self.poster.store(poster, .release);
    }
};

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    std.testing.refAllDecls(LoopSignal);
    // Nothing here does I/O to trace.
    _ = log;
}

/// Counts the wakes a test's signal posts.
const Wakes = struct {
    const Self = @This();

    /// How many wakes.
    var count: std.atomic.Value(u32) = .init(0);

    /// One wake: the test's poster.
    fn wake() void {
        _ = Self.count.fetchAdd(1, .monotonic);
    }
};

test "loop signal: posts before a take wake once, and a post after it wakes again" {
    var signal = LoopSignal{};
    Wakes.count.store(0, .monotonic);
    signal.setPoster(Wakes.wake);

    signal.post(.player);
    signal.post(.tray);
    signal.post(.player);
    try std.testing.expectEqual(@as(u32, 1), Wakes.count.load(.monotonic));
    try std.testing.expect(signal.isPending());

    const taken = signal.take();
    try std.testing.expect(taken.contains(.player) and taken.contains(.tray) and !taken.contains(.app));
    try std.testing.expect(!signal.isPending() and signal.take().isEmpty());

    // Nothing is lost across a take: the next post wakes again.
    signal.post(.app);
    try std.testing.expectEqual(@as(u32, 2), Wakes.count.load(.monotonic));
    try std.testing.expect(signal.take().contains(.app));
}

test "loop signal: without a poster a post only records" {
    var signal = LoopSignal{};
    signal.post(.notification);
    try std.testing.expect(signal.take().contains(.notification));
}

test "loop signal: threads posting at once lose nothing" {
    var signal = LoopSignal{};
    Wakes.count.store(0, .monotonic);
    signal.setPoster(Wakes.wake);
    const Poster = struct {
        const Self = @This();

        /// Posts `source` a thousand times.
        ///
        /// - `target`: the signal.
        /// - `source`: what it posts.
        fn run(target: *LoopSignal, source: mod.LoopSignalSource) void {
            for (0..1000) |_| target.post(source);
        }
    };
    const sources = [_]mod.LoopSignalSource{ .player, .sound, .web, .window };
    var threads: [sources.len]std.Thread = undefined;
    for (&threads, sources) |*thread, source| thread.* = try std.Thread.spawn(.{}, Poster.run, .{ &signal, source });
    for (threads) |thread| thread.join();

    const taken = signal.take();
    for (sources) |source| try std.testing.expect(taken.contains(source));
    // Never taken meanwhile, so the batch woke the loop once.
    try std.testing.expectEqual(@as(u32, 1), Wakes.count.load(.monotonic));
}
