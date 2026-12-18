//! What a `.draggable` view carries and a `.dropDestination` takes.

const std = @import("std");
const log = std.log.scoped(.ziggui_transferable);

/// What a `.draggable` cell carries and a `.dropDestination` cell takes, after
/// SwiftUI's `Transferable`: what it holds and where. A drag targets only a
/// cell of its own kind (as SwiftUI's `dropDestination(for:)` takes only its
/// type), or one that takes any kind (a folder a cell drops into). Packed
/// into 64 bits, so it rides whole in a `DragCallback.tag`, a `usize`, which
/// is 64 bits on every target ziggui builds for.
pub const Transferable = packed struct(u64) {
    const Self = @This();

    comptime {
        if (@bitSizeOf(usize) < @bitSizeOf(Self)) @compileError("a Transferable rides in a usize drag tag, which is narrower on this target");
    }

    /// The cell's place among its kind's (`at` checks one given as a `usize`).
    index: u32,
    /// What it holds: cells of one kind swap with each other.
    kind: u31 = 0,
    /// It takes a drop of any kind, rather than only its own.
    takes_any: bool = false,

    /// The cell at `index` among `kind`'s, as an app counts its cells.
    ///
    /// - `index`: the cell's place; at most `std.math.maxInt(u32)`, which a
    ///   grid never reaches: past it the build panics rather than wrapping.
    /// - `kind`: what it holds.
    /// - Returns: the transferable.
    pub fn at(index: usize, kind: u31) Self {
        const place = std.math.cast(u32, index) orelse @panic("a Transferable's index is past 4294967295");
        const self = Self{ .index = place, .kind = kind };
        return self;
    }

    /// Whether a cell dragged from `from` may drop on this one.
    ///
    /// - `self`: the target.
    /// - `from`: the dragged cell.
    /// - Returns: true for another cell of `from`'s kind, or one that takes any.
    pub fn accepts(self: *const Self, from: Self) bool {
        if (self.* == from) return false;
        return self.takes_any or self.kind == from.kind;
    }

    /// Its bits as a drag's tag (`DragCallback.tag`), which `fromTag` reads back.
    ///
    /// - `self`: the transferable.
    /// - Returns: the tag.
    pub fn tag(self: *const Self) usize {
        return @as(u64, @bitCast(self.*));
    }

    /// The transferable a drag's tag holds (`tag`).
    ///
    /// - `bits`: the tag.
    /// - Returns: the transferable.
    pub fn fromTag(bits: usize) Self {
        return @bitCast(@as(u64, bits));
    }
};

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    // Nothing here does I/O to trace.
    _ = log;
}

test "a transferable is taken by its own kind or one that takes any, never by itself" {
    const key0 = Transferable{ .index = 0 };
    const key1 = Transferable{ .index = 1 };
    const knob = Transferable{ .index = 0, .kind = 1 };
    const folder = Transferable{ .index = 2, .kind = 2, .takes_any = true };
    try std.testing.expect(key1.accepts(key0));
    try std.testing.expect(!key0.accepts(key0));
    try std.testing.expect(!knob.accepts(key0));
    try std.testing.expect(folder.accepts(knob));
}

test "a transferable rides in a drag's tag and comes back whole" {
    const transferable = Transferable{ .index = std.math.maxInt(u32), .kind = std.math.maxInt(u31), .takes_any = true };
    try std.testing.expectEqual(transferable, Transferable.fromTag(transferable.tag()));
    try std.testing.expectEqual(Transferable{ .index = 70_000, .kind = 3 }, Transferable.at(70_000, 3));
}
