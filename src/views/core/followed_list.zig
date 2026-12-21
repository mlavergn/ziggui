//! The values a platform signal from another thread is fanned out to on the
//! UI thread (the players, capture sessions and authentication contexts an
//! app follows), as an intrusive list a walk survives changes to.

const std = @import("std");
const log = std.log.scoped(.ziggui_followed_list);
const task = @import("task");

/// The link a value on a `FollowedList` carries, as a field of its own.
///
/// - `T`: the value's type.
/// - Returns: the link type.
pub fn FollowedLink(comptime T: type) type {
    return struct {
        const Self = @This();

        /// The next value on the list.
        next: ?*T = null,
        /// Whether the value is on the list.
        linked: bool = false,
    };
}

/// The walk a `FollowedList` queues on zigtask (`requestWalk`), as a
/// payload: run, it walks; dropped unrun (the loop's queue discarded as it
/// ends), it clears the request, so the next signal asks again rather than
/// wait on a walk that will never come.
///
/// - `List`: the list type.
/// - Returns: the walk type.
pub fn FollowedWalk(comptime List: type) type {
    return struct {
        const Self = @This();

        /// The list it walks.
        list: *List,

        /// Clears the request, as the walk will not come.
        ///
        /// - `self`: the walk.
        pub fn deinit(self: *Self) void {
            self.list.queued.store(false, .release);
        }

        /// Walks the list on the UI thread.
        ///
        /// - `self`: the walk.
        pub fn run(self: *Self) void {
            self.list.queued.store(false, .release);
            self.list.walk();
        }
    };
}

/// The values a platform signal is fanned out to, on the UI thread: an
/// intrusive list through each value's `FollowedLink` field, which a signal
/// from any thread asks to walk (`requestWalk`, once per burst, run at the
/// next pass through zigtask, which wakes the loop). A walk calls `visit` on
/// each value, and survives `visit` (or what it sends to) removing any value,
/// the one visited or another: a value going is passed over, so a freed one
/// is never reached. A value added during a walk waits for the next.
///
/// - `T`: the value's type.
/// - `link_field`: the name of `T`'s `FollowedLink(T)` field.
/// - `visit`: what a walk does to each value, on the UI thread.
/// - Returns: the list type.
pub fn FollowedList(comptime T: type, comptime link_field: []const u8, comptime visit: fn (*T) void) type {
    return struct {
        const Self = @This();

        /// The first value; the UI thread's alone.
        first: ?*T = null,
        /// The value a walk under way visits next, moved on as it leaves.
        cursor: ?*T = null,
        /// Whether a walk is under way.
        walking: bool = false,
        /// Whether a walk is queued on zigtask and not yet run.
        queued: std.atomic.Value(bool) = std.atomic.Value(bool).init(false),
        /// The walk queued (`requestWalk`).
        request: FollowedWalk(Self) = undefined,

        /// Puts `item` on the list, once: the UI thread.
        ///
        /// - `self`: the list.
        /// - `item`: the value, at a stable address until it leaves.
        pub fn add(self: *Self, item: *T) void {
            const link = &@field(item, link_field);
            if (link.linked) return;
            link.linked = true;
            link.next = self.first;
            self.first = item;
        }

        /// Takes `item` off the list, if on it: the UI thread, a walk under
        /// way passing it over.
        ///
        /// - `self`: the list.
        /// - `item`: the value.
        pub fn remove(self: *Self, item: *T) void {
            const link = &@field(item, link_field);
            if (!link.linked) return;
            if (self.cursor == item) self.cursor = link.next;
            var at = &self.first;
            while (at.*) |value| : (at = &@field(value, link_field).next) {
                if (value != item) continue;
                at.* = link.next;
                break;
            }
            link.* = .{};
        }

        /// Whether `item` is on the list.
        ///
        /// - `self`: the list.
        /// - `item`: the value.
        /// - Returns: true while on it.
        pub fn contains(self: *const Self, item: *const T) bool {
            _ = self;
            return @field(item, link_field).linked;
        }

        /// Asks for a walk on the UI thread at the next pass, from any
        /// thread; a burst asks once. The request belongs to no task, so a
        /// canceled task never takes it with it.
        ///
        /// - `self`: the list.
        pub fn requestWalk(self: *Self) void {
            if (self.queued.swap(true, .acq_rel)) return;
            self.request = .{ .list = self };
            task.Task.main(.{ .payload = &self.request, .function = FollowedWalk(Self).run, .task = task.Task{} });
        }

        /// Calls `visit` on each value now, on the UI thread. A walk asked
        /// for from inside one is the one under way.
        ///
        /// - `self`: the list.
        pub fn walk(self: *Self) void {
            if (self.walking) return;
            self.walking = true;
            defer {
                self.walking = false;
                self.cursor = null;
            }
            var next = self.first;
            while (next) |item| {
                self.cursor = @field(item, link_field).next;
                visit(item);
                next = self.cursor;
            }
        }
    };
}

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    std.testing.refAllDecls(Probes);
    // Nothing here does I/O to trace.
    _ = log;
}

/// A value for the tests: visiting one may remove another.
const Probe = struct {
    const Self = @This();

    /// The link.
    followed: FollowedLink(Self) = .{},
    /// How often it was visited.
    visits: usize = 0,
    /// A value to take off the list as this one is visited.
    drops: ?*Self = null,

    /// Counts the visit and drops `drops`.
    ///
    /// - `self`: the probe.
    fn visit(self: *Self) void {
        self.visits += 1;
        if (self.drops) |other| Probes.list.remove(other);
    }
};

/// The tests' list.
const Probes = struct {
    const Self = @This();

    /// The list.
    var list: FollowedList(Probe, "followed", Probe.visit) = .{};
};

test "followed list: a value removed during a walk, the one visited or the next, is passed over" {
    var first: Probe = .{};
    var second: Probe = .{};
    var third: Probe = .{};
    Probes.list.add(&third);
    Probes.list.add(&second);
    Probes.list.add(&first);
    Probes.list.add(&first);
    // Visiting the first drops the second, which is never reached.
    first.drops = &second;
    Probes.list.walk();
    try std.testing.expectEqual(@as(usize, 1), first.visits);
    try std.testing.expectEqual(@as(usize, 0), second.visits);
    try std.testing.expectEqual(@as(usize, 1), third.visits);
    try std.testing.expect(!Probes.list.contains(&second));
    // A value dropping itself ends nothing.
    third.drops = &third;
    first.drops = null;
    Probes.list.walk();
    try std.testing.expectEqual(@as(usize, 2), first.visits);
    try std.testing.expectEqual(@as(usize, 2), third.visits);
    try std.testing.expect(!Probes.list.contains(&third));
    Probes.list.remove(&first);
    try std.testing.expectEqual(@as(?*Probe, null), Probes.list.first);
}

test "followed list: a walk dropped with zigtask's queue does not stop later walks" {
    var probe: Probe = .{};
    Probes.list.add(&probe);
    defer Probes.list.remove(&probe);
    Probes.list.requestWalk();
    task.Task.discardQueued();
    Probes.list.requestWalk();
    task.Task.drain();
    try std.testing.expectEqual(@as(usize, 1), probe.visits);
}
