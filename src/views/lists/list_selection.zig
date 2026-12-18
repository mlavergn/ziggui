//! The rows a list selects several of (SwiftUI's `List(selection:)` over a
//! `Set` of IDs): a set of row IDs, the anchor ⇧ extends from, and the head
//! the keys move.

const std = @import("std");
const log = std.log.scoped(.ziggui_list_selection);
const views = @import("../module.zig");

/// The rows a `List` or `VirtualList` selects several of (`.selections`),
/// app-owned at a stable address, as SwiftUI's `List(selection:)` over a
/// `Set`: a click selects a row, ⇧-click or ⇧↑/⇧↓ extends the run from the
/// anchor, ⌘-click toggles one row, ⌘A selects every row. Rows are named by
/// their IDs, so a selection follows its rows as they move.
pub const ListSelection = struct {
    const Self = @This();

    /// Where the IDs live.
    allocator: std.mem.Allocator,

    /// The selected rows' IDs.
    ids: std.AutoHashMapUnmanaged(u64, void) = .empty,

    /// The row ⇧ extends from: the last one selected alone or toggled.
    anchor: ?u64 = null,

    /// The row the keys move from, and Return activates: the last one reached.
    head: ?u64 = null,

    /// Called after every change of the selection; null for none.
    on_change: ?views.Callback = null,

    /// Makes an empty selection.
    ///
    /// - `allocator`: where the IDs live.
    /// - Returns: the selection.
    pub fn init(allocator: std.mem.Allocator) Self {
        const self = Self{ .allocator = allocator };
        return self;
    }

    /// Frees the IDs.
    ///
    /// - `self`: the selection.
    pub fn deinit(self: *Self) void {
        self.ids.deinit(self.allocator);
    }

    /// Whether a row is selected.
    ///
    /// - `self`: the selection.
    /// - `id`: the row's ID.
    /// - Returns: true when it is.
    pub fn contains(self: *const Self, id: u64) bool {
        return self.ids.contains(id);
    }

    /// How many rows are selected.
    ///
    /// - `self`: the selection.
    /// - Returns: the count.
    pub fn count(self: *const Self) usize {
        return self.ids.count();
    }

    /// Selects one row alone, the anchor and head both.
    ///
    /// - `self`: the selection.
    /// - `id`: the row's ID.
    pub fn select(self: *Self, id: u64) void {
        self.ids.clearRetainingCapacity();
        self.put(id);
        self.anchor = id;
        self.head = id;
        self.changed();
    }

    /// Adds a row or takes it out (⌘-click), the anchor and head moving to it.
    ///
    /// - `self`: the selection.
    /// - `id`: the row's ID.
    pub fn toggle(self: *Self, id: u64) void {
        if (!self.ids.remove(id)) self.put(id);
        self.anchor = id;
        self.head = id;
        self.changed();
    }

    /// Selects a run of rows in place of the selection (⇧-click, ⇧↑, ⇧↓),
    /// the anchor kept, the head moving to `head`.
    ///
    /// - `self`: the selection.
    /// - `run`: the rows' IDs, from the anchor's to the head's.
    /// - `head`: the row the run reaches.
    pub fn selectRun(self: *Self, run: []const u64, head: u64) void {
        self.ids.clearRetainingCapacity();
        for (run) |id| self.put(id);
        if (self.anchor == null) self.anchor = head;
        self.head = head;
        self.changed();
    }

    /// Keeps only the IDs rows still have, as the app's rows change (rows
    /// deleted or filtered out): `count` then says what shows, and an anchor
    /// or head no row has is let go.
    ///
    /// - `self`: the selection.
    /// - `ids`: every row's ID now.
    pub fn retain(self: *Self, ids: []const u64) void {
        var kept: std.AutoHashMapUnmanaged(u64, void) = .empty;
        var anchor_kept = false;
        var head_kept = false;
        for (ids) |id| {
            if (self.anchor == id) anchor_kept = true;
            if (self.head == id) head_kept = true;
            if (!self.ids.contains(id)) continue;
            kept.put(self.allocator, id, {}) catch |err| {
                // Short of memory: the selection stays as it was.
                log.warn("selection not trimmed: {s}", .{@errorName(err)});
                kept.deinit(self.allocator);
                return;
            };
        }
        self.ids.deinit(self.allocator);
        self.ids = kept;
        if (!anchor_kept) self.anchor = null;
        if (!head_kept) self.head = null;
        self.changed();
    }

    /// Ends the selection: no rows, no anchor or head.
    ///
    /// - `self`: the selection.
    pub fn clear(self: *Self) void {
        self.ids.clearRetainingCapacity();
        self.anchor = null;
        self.head = null;
        self.changed();
    }

    /// Adds one ID, logging a failure (the row is then not selected).
    ///
    /// - `self`: the selection.
    /// - `id`: the row's ID.
    fn put(self: *Self, id: u64) void {
        self.ids.put(self.allocator, id, {}) catch |err| log.warn("row not selected: {s}", .{@errorName(err)});
    }

    /// Tells the app the selection changed.
    ///
    /// - `self`: the selection.
    fn changed(self: *const Self) void {
        if (self.on_change) |callback| callback.call();
    }
};

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    // Nothing here does I/O to trace.
    _ = log;
}

test "a list selection selects alone, toggles, takes a run from its anchor, and tells the app" {
    const Probe = struct {
        const Self = @This();

        /// Changes heard.
        changes: u32 = 0,

        /// Counts a change.
        ///
        /// - `self`: the probe.
        fn change(self: *Self) void {
            self.changes += 1;
        }
    };
    var probe: Probe = .{};
    var selection = ListSelection.init(std.testing.allocator);
    defer selection.deinit();
    selection.on_change = views.Callback.init(Probe, &probe, Probe.change);
    selection.select(4);
    selection.toggle(9);
    try std.testing.expect(selection.contains(4) and selection.contains(9) and selection.count() == 2);
    try std.testing.expectEqual(@as(?u64, 9), selection.anchor);
    selection.toggle(4);
    try std.testing.expect(!selection.contains(4));
    // A run keeps the anchor the last toggle left.
    selection.selectRun(&.{ 9, 10, 11 }, 11);
    try std.testing.expectEqual(@as(usize, 3), selection.count());
    try std.testing.expectEqual(@as(?u64, 4), selection.anchor);
    try std.testing.expectEqual(@as(?u64, 11), selection.head);
    selection.clear();
    try std.testing.expectEqual(@as(usize, 0), selection.count());
    try std.testing.expectEqual(@as(u32, 5), probe.changes);
}

test "a list selection lets go of rows deleted" {
    var selection = ListSelection.init(std.testing.allocator);
    defer selection.deinit();
    selection.selectRun(&.{ 1, 2, 3 }, 3);
    selection.retain(&.{ 1, 3, 4 });
    try std.testing.expectEqual(@as(usize, 2), selection.count());
    try std.testing.expect(selection.contains(1) and !selection.contains(2));
    try std.testing.expectEqual(@as(?u64, 3), selection.head);
    selection.retain(&.{4});
    try std.testing.expectEqual(@as(usize, 0), selection.count());
    try std.testing.expect(selection.head == null and selection.anchor == null);
}
