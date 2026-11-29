//! Stack space distribution — the pure numeric core of HStack/VStack layout.
//!
//! Given an available length along the main axis, inter-item spacing, and each
//! item's `min`/`max` main length, `distribute` assigns a final length to every
//! item. It follows SwiftUI's algorithm: hand out the remaining space in equal
//! shares, least-flexible item first, so rigid items take exactly what they need
//! and flexible ones (e.g. `Spacer`, `.frame(maxWidth: .infinity)`) absorb the
//! leftover. No allocation beyond the caller's output buffer, which makes the
//! trickiest part of layout trivially testable.

const std = @import("std");
const log = std.log.scoped(.ziggui_space_distributor);
const mod = @import("module.zig");

/// Where a sized item's length starts or stops growing with the fair share:
/// its minimum (+1 to the items growing) or its maximum (-1).
const ShareStep = struct {
    const Self = @This();

    /// The share at which the item starts or stops growing.
    at: f32,
    /// +1 at a minimum, -1 at a maximum.
    change: i32,

    /// Orders steps by their share, for the sweep.
    ///
    /// - `context`: unused.
    /// - `left`: one step.
    /// - `right`: another.
    /// - Returns: whether `left` comes first.
    fn lessThan(context: void, left: Self, right: Self) bool {
        _ = context;
        return left.at < right.at;
    }
};

/// Shares a stack's main-axis length among its children.
pub const SpaceDistributor = struct {
    const Self = @This();

    /// The stack's length along its main axis.
    available: f32,
    /// The gap between neighbouring items.
    spacing: f32,

    /// Fill `lengths` (len == items.len) with each item's assigned main length.
    ///
    /// - `self`: the distributor.
    /// - `items`: each item's bounds.
    /// - `lengths`: receives each item's length.
    pub fn distribute(self: *const Self, items: []const mod.FlexItem, lengths: []f32) void {
        std.debug.assert(lengths.len == items.len);
        const count = items.len;
        if (count == 0) return;

        const total_spacing = self.spacing * @as(f32, @floatFromInt(count - 1));
        var remaining = self.available - total_spacing;

        // Visit indices ordered by ascending flexibility.
        var scratch: mod.Scratch(usize) = .{};
        defer scratch.deinit();
        const order = scratch.get(count);
        for (0..count) |index| order[index] = index;
        Self.sortByFlexibility(order, items);

        // Items with a natural size (a text) are offered the room
        // first, as if the fillers (`Spacer`, a max-width frame) were not
        // there beyond their minimums; the fillers share what is left. So a
        // name beside a spacer shows whole when it fits, and truncates only
        // when it does not, as SwiftUI lays it out. A stack of only one kind
        // shares as before.
        var fillers_min: f32 = 0;
        var sized: f32 = 0;
        for (items) |item| {
            if (item.fills()) fillers_min += item.min else sized += 1;
        }
        // The sized items share their room fairly: each takes one common
        // share clamped to its bounds, the share that uses the room up. One
        // that needs less than an equal share leaves the rest to the others,
        // so items that fit together all get their natural size.
        if (sized > 0) {
            const share = Self.fairShare(items, remaining - fillers_min);
            for (items, lengths) |item, *length| {
                if (item.fills()) continue;
                length.* = std.math.clamp(share, item.min, item.max);
                remaining -= length.*;
            }
        }
        var fillers: f32 = @floatFromInt(count);
        for (items) |item| {
            if (!item.fills()) fillers -= 1;
        }
        for (order) |index| {
            if (!items[index].fills()) continue;
            const share = remaining / fillers;
            const length = std.math.clamp(share, items[index].min, items[index].max);
            lengths[index] = length;
            remaining -= length;
            fillers -= 1;
        }
    }

    /// The one share that, clamped to each sized item's bounds, adds up to
    /// `room`: the largest maximum when they all fit, the smallest minimum
    /// when even their minimums do not.
    ///
    /// - `items`: the items; fillers are passed over.
    /// - `room`: the length the sized items share.
    /// - Returns: the share.
    fn fairShare(items: []const mod.FlexItem, room: f32) f32 {
        var least: f32 = 0;
        var most: f32 = 0;
        var lowest: f32 = std.math.inf(f32);
        var highest: f32 = -std.math.inf(f32);
        var growing: usize = 0;
        for (items) |item| {
            if (item.fills()) continue;
            least += item.min;
            most += item.max;
            lowest = @min(lowest, item.min);
            highest = @max(highest, item.max);
            if (item.max > item.min) growing += 1;
        }
        if (most <= room) return highest;
        if (least >= room or growing == 0) return lowest;
        // Sweep the shares where items start and stop growing: between two,
        // the total grows by the share times the items growing.
        var steps_scratch: mod.Scratch(ShareStep) = .{};
        defer steps_scratch.deinit();
        const steps = steps_scratch.get(growing * 2);
        var next: usize = 0;
        for (items) |item| {
            if (item.fills() or item.max <= item.min) continue;
            steps[next] = .{ .at = item.min, .change = 1 };
            steps[next + 1] = .{ .at = item.max, .change = -1 };
            next += 2;
        }
        std.sort.pdq(ShareStep, steps, {}, ShareStep.lessThan);
        var total = least;
        var previous = steps[0].at;
        var rate: f32 = 0;
        for (steps) |step| {
            const reached = total + rate * (step.at - previous);
            if (reached >= room and rate > 0) return previous + (room - total) / rate;
            total = reached;
            previous = step.at;
            rate += @floatFromInt(step.change);
        }
        return highest;
    }

    /// Sort `order` (indices into `items`) by ascending flexibility.
    ///
    /// - `order`: the indices, sorted in place.
    /// - `items`: the items the indices name.
    fn sortByFlexibility(order: []usize, items: []const mod.FlexItem) void {
        // Simple insertion sort — stable and allocation-free; the count is a
        // stack's children. Keeps original order among equally-flexible items.
        var index: usize = 1;
        while (index < order.len) : (index += 1) {
            const key = order[index];
            const key_flexibility = items[key].flexibility();
            var probe: isize = @as(isize, @intCast(index)) - 1;
            while (probe >= 0 and items[order[@intCast(probe)]].flexibility() > key_flexibility) : (probe -= 1) {
                order[@intCast(probe + 1)] = order[@intCast(probe)];
            }
            order[@intCast(probe + 1)] = key;
        }
    }
};

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    // Nothing here does I/O to trace.
    _ = log;
}

test "distribute: rigid items take exactly their size" {
    const items = [_]mod.FlexItem{ .{ .min = 50, .max = 50 }, .{ .min = 30, .max = 30 } };
    var lengths: [2]f32 = undefined;
    (mod.SpaceDistributor{ .available = 200, .spacing = 0 }).distribute(&items, &lengths);
    try std.testing.expectEqual(@as(f32, 50), lengths[0]);
    try std.testing.expectEqual(@as(f32, 30), lengths[1]);
}

test "distribute: spacing reduces available before allocation" {
    const items = [_]mod.FlexItem{ .{ .min = 50, .max = 50 }, .{ .min = 50, .max = 50 } };
    var lengths: [2]f32 = undefined;
    (mod.SpaceDistributor{ .available = 200, .spacing = 10 }).distribute(&items, &lengths);
    try std.testing.expectEqual(@as(f32, 50), lengths[0]);
    try std.testing.expectEqual(@as(f32, 50), lengths[1]);
}

test "distribute: a truncating text beside a spacer takes what it needs first" {
    // available 300: a rigid 40, a text that would be 200 (min 20), a spacer.
    const items = [_]mod.FlexItem{
        .{ .min = 40, .max = 40 },
        .{ .min = 20, .max = 200 },
        .{ .min = 0, .max = 1_000_000 },
    };
    var lengths: [3]f32 = undefined;
    const distributor = SpaceDistributor{ .available = 300, .spacing = 0 };
    distributor.distribute(&items, &lengths);
    try std.testing.expectEqual(@as(f32, 200), lengths[1]);
    try std.testing.expectEqual(@as(f32, 60), lengths[2]);
    // Too little room: the text takes all the spacer can give, and truncates.
    const tight = SpaceDistributor{ .available = 150, .spacing = 0 };
    tight.distribute(&items, &lengths);
    try std.testing.expectEqual(@as(f32, 110), lengths[1]);
    try std.testing.expectEqual(@as(f32, 0), lengths[2]);
}

test "distribute: sized items that fit together all get their natural size" {
    // A label (needs 22) and a pill (needs 23.1) sharing 45.1: an equal share
    // (22.55) would cut the pill, though the label leaves it room.
    const items = [_]mod.FlexItem{ .{ .min = 8, .max = 22 }, .{ .min = 16, .max = 23.1 } };
    var lengths: [2]f32 = undefined;
    (SpaceDistributor{ .available = 49.1, .spacing = 4 }).distribute(&items, &lengths);
    try std.testing.expectEqual(@as(f32, 22), lengths[0]);
    try std.testing.expectEqual(@as(f32, 23.1), lengths[1]);
    // Short of room, each takes one share clamped to its bounds: the short
    // one whole, the long ones the same, a minimum respected.
    const texts = [_]mod.FlexItem{ .{ .min = 8, .max = 30 }, .{ .min = 8, .max = 200 }, .{ .min = 8, .max = 300 }, .{ .min = 90, .max = 120 } };
    var shares: [4]f32 = undefined;
    (SpaceDistributor{ .available = 250, .spacing = 0 }).distribute(&texts, &shares);
    try std.testing.expectEqual(@as(f32, 30), shares[0]);
    try std.testing.expectEqual(@as(f32, 65), shares[1]);
    try std.testing.expectEqual(@as(f32, 65), shares[2]);
    try std.testing.expectEqual(@as(f32, 90), shares[3]);
}

test "distribute: a flexible spacer absorbs the leftover" {
    // two rigid 50s and one fully-flexible spacer in 200 -> spacer gets 100.
    const big = 1_000_000.0;
    const items = [_]mod.FlexItem{
        .{ .min = 50, .max = 50 },
        .{ .min = 0, .max = big },
        .{ .min = 50, .max = 50 },
    };
    var lengths: [3]f32 = undefined;
    (mod.SpaceDistributor{ .available = 200, .spacing = 0 }).distribute(&items, &lengths);
    try std.testing.expectEqual(@as(f32, 50), lengths[0]);
    try std.testing.expectEqual(@as(f32, 100), lengths[1]);
    try std.testing.expectEqual(@as(f32, 50), lengths[2]);
}

test "distribute: two equal flexible items split remaining evenly" {
    const big = 1_000_000.0;
    const items = [_]mod.FlexItem{ .{ .min = 0, .max = big }, .{ .min = 0, .max = big } };
    var lengths: [2]f32 = undefined;
    (mod.SpaceDistributor{ .available = 200, .spacing = 0 }).distribute(&items, &lengths);
    try std.testing.expectEqual(@as(f32, 100), lengths[0]);
    try std.testing.expectEqual(@as(f32, 100), lengths[1]);
}

test "distribute: least-flexible-first frees space for a stretchy item" {
    // available 100; one rigid 80, one flexible [0,inf]. Flexible gets 20.
    const big = 1_000_000.0;
    const items = [_]mod.FlexItem{ .{ .min = 0, .max = big }, .{ .min = 80, .max = 80 } };
    var lengths: [2]f32 = undefined;
    (mod.SpaceDistributor{ .available = 100, .spacing = 0 }).distribute(&items, &lengths);
    try std.testing.expectEqual(@as(f32, 20), lengths[0]);
    try std.testing.expectEqual(@as(f32, 80), lengths[1]);
}

test "distribute: single item gets all available" {
    const items = [_]mod.FlexItem{.{ .min = 0, .max = 1000 }};
    var lengths: [1]f32 = undefined;
    (mod.SpaceDistributor{ .available = 123, .spacing = 10 }).distribute(&items, &lengths);
    try std.testing.expectEqual(@as(f32, 123), lengths[0]);
}
