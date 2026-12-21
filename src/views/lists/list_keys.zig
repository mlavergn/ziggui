//! What a selecting list does with its keys and its rows' taps (`List`,
//! `VirtualList`): one row (`.selection`) or several (`.selections`, ⇧
//! extending a run and ⌘ toggling, as SwiftUI's lists over a `Set` do).

const std = @import("std");
const log = std.log.scoped(.ziggui_list_keys);
const mod = @import("module.zig");
const views = @import("../module.zig");
const renderer = @import("renderer");

/// A row's tap, in the build arena: the list's keys and the row they hand it to.
///
/// - `T`: the context the keys' `id_fn` and `selectable_fn` read.
/// - Returns: the tap type.
fn ListKeysRowTap(comptime T: type) type {
    return struct {
        const Self = @This();

        /// The list's keys.
        keys: *ListKeys(T),
        /// The row's position.
        index: usize,

        /// Hands the tap to the keys.
        ///
        /// - `context`: the tap.
        fn fire(context: ?*anyopaque) void {
            const self: *Self = @ptrCast(@alignCast(context.?));
            self.keys.tapRow(self.index);
        }
    };
}

/// A selecting list's keys and taps, made in the build arena by the list
/// each frame. The arrows, Page Up and Down, Home and End move the
/// selection (`RowMotion`), scrolling the row into view, and Return calls
/// `on_activate`. Over `selections` ⇧ with a motion key extends the run
/// from the anchor and ⌘A selects every row; a tap selects a row, ⇧-tap
/// extends to it, ⌘-tap toggles it, a double click activates it. Rows are
/// named by `id_fn`, else by their position; the keys, taps and runs pass
/// over a row `selectable_fn` refuses (a section's header, a control's row).
///
/// - `T`: the context `id_fn` and `selectable_fn` read.
/// - Returns: the handler type.
pub fn ListKeys(comptime T: type) type {
    return struct {
        const Self = @This();

        /// What `id_fn` reads.
        context: *const T,
        /// How many rows.
        count: usize,
        /// Names row `index`; null names each by its position.
        id_fn: ?*const fn (context: *const T, index: usize) u64 = null,
        /// Whether row `index` can be selected; null for every row.
        selectable_fn: ?*const fn (context: *const T, index: usize) bool = null,
        /// The one selected row's ID, app-owned; null when `selections` is used.
        selection: ?renderer.Binding(?u64) = null,
        /// The selected rows, app-owned; null for a list selecting one row.
        selections: ?*mod.ListSelection = null,
        /// What Return and a double click call with the row's position; null for nothing.
        on_activate: ?views.IndexCallback = null,
        /// Whether `on_activate` gets the row's ID in place of its position
        /// (an outline's rows, named by their node's index).
        activates_by_id: bool = false,
        /// The list's scroll position, revealed to the row moved to; null for none.
        scroll: ?*views.ScrollState = null,
        /// Each row's height, for revealing and for a page.
        row_height: f32 = 0,
        /// The list's focus identity, when it reveals the row moved to
        /// through `ScrollTarget` (rows of their own heights) in place of `scroll`.
        reveals_in: ?u64 = null,
        /// Where the selected row was last found, app-owned (a
        /// `VirtualList`'s `ScrollState.selected_row_hint`): looked at first,
        /// so a key on a long list does not ask every row its ID; null to look through them all.
        head_hint: ?*usize = null,
        /// Where the run's anchor was last found, app-owned (`ScrollState.anchor_row_hint`), as `head_hint`.
        anchor_hint: ?*usize = null,

        /// The keys kept in the build arena, for this frame's handlers.
        ///
        /// - `keys`: what they hold.
        /// - Returns: the kept keys.
        pub fn kept(keys: ListKeys(T)) *ListKeys(T) {
            const copy = views.BuildScope.shared().allocator().create(ListKeys(T)) catch @panic("oom");
            copy.* = keys;
            return copy;
        }

        /// A handler in the build arena, for this frame's `.onKeyPress`.
        ///
        /// - `keys`: what it holds.
        /// - Returns: the callback.
        pub fn callback(keys: ListKeys(T)) views.KeyPressCallback {
            return views.KeyPressCallback.init(ListKeys(T), ListKeys(T).kept(keys), ListKeys(T).press);
        }

        /// The tap a row hands the pointer, in the build arena.
        ///
        /// - `self`: the kept keys (`kept`).
        /// - `index`: the row's position.
        /// - Returns: the callback.
        pub fn rowTap(self: *ListKeys(T), index: usize) views.Callback {
            const tap = views.BuildScope.shared().allocator().create(ListKeysRowTap(T)) catch @panic("oom");
            tap.* = .{ .keys = self, .index = index };
            return .{ .context = tap, .function = ListKeysRowTap(T).fire };
        }

        /// Row `index`'s ID.
        ///
        /// - `self`: the keys.
        /// - `index`: the row.
        /// - Returns: its ID.
        pub fn idAt(self: *const ListKeys(T), index: usize) u64 {
            return if (self.id_fn) |name| name(self.context, index) else index;
        }

        /// Whether row `index` can be selected: not one `selectable_fn` refuses.
        ///
        /// - `self`: the keys.
        /// - `index`: the row.
        /// - Returns: true when a tap or a key may select it.
        pub fn isSelectable(self: *const ListKeys(T), index: usize) bool {
            return if (self.selectable_fn) |selectable| selectable(self.context, index) else true;
        }

        /// Where the row named `id` is.
        ///
        /// - `self`: the keys.
        /// - `id`: the ID, or null for none.
        /// - Returns: its position, or null when no row has it.
        pub fn indexOf(self: *const ListKeys(T), id: ?u64) ?usize {
            const wanted = id orelse return null;
            for (0..self.count) |index| {
                if (self.idAt(index) == wanted) return index;
            }
            return null;
        }

        /// Whether row `index` is selected.
        ///
        /// - `self`: the keys.
        /// - `index`: the row.
        /// - Returns: true when it is.
        pub fn isSelected(self: *const ListKeys(T), index: usize) bool {
            const id = self.idAt(index);
            if (self.selections) |set| return set.contains(id);
            const selection = self.selection orelse return false;
            const selected = selection.get() orelse return false;
            return selected == id;
        }

        /// Takes a key: Return activates the head row, ⌘A selects every row
        /// (several selected), a motion key moves the selection or, with ⇧
        /// over several, extends the run, and reveals the row.
        ///
        /// - `self`: the keys.
        /// - `key`: the key.
        /// - Returns: handled when the key was the list's.
        pub fn press(self: *ListKeys(T), key: views.Key) views.KeyPressResult {
            const current = self.headIndex();
            if (key.name == .enter and !key.command and !key.alt) {
                const handler = self.on_activate orelse return .ignored;
                self.activateRow(handler, current orelse return .ignored);
                return .handled;
            }
            if (self.selections != null and key.command and !key.alt and (key.char == 'a' or key.char == 'A')) {
                if (self.count == 0) return .ignored;
                const last = self.nearestSelectable(self.count - 1, false) orelse return .ignored;
                self.selectSpan(0, self.count - 1, last);
                return .handled;
            }
            const page = if (self.scroll) |scroll| views.RowMotion.pageOf(scroll.viewport_height, self.row_height) else 10;
            const moved = views.RowMotion.target(key, current, self.count, page) orelse return .ignored;
            // A row the selection passes over gives way to the next one the key's way, else the one back.
            const forward = key.name == .down or key.name == .pageDown or key.name == .home;
            const next = self.nearestSelectable(moved, forward) orelse return .ignored;
            if (key.shift and self.selections != null and current != null) self.extendTo(next) else self.selectAt(next);
            if (self.scroll) |scroll| {
                scroll.reveal(next, self.row_height);
            } else if (self.reveals_in) |list| views.ScrollTarget.shared().request(list, self.idAt(next));
            return .handled;
        }

        /// A tap on row `index`: a double click activates it; over several,
        /// ⌘ toggles it and ⇧ extends the run to it; else it is selected alone.
        ///
        /// - `self`: the keys.
        /// - `index`: the row's position.
        pub fn tapRow(self: *ListKeys(T), index: usize) void {
            if (!self.isSelectable(index)) return;
            const pointer = views.PointerInput.shared();
            if (pointer.isDoubleClick()) if (self.on_activate) |handler| return self.activateRow(handler, index);
            if (self.selections) |set| {
                if (pointer.clickCommand()) return set.toggle(self.idAt(index));
                if (pointer.clickShift() and set.anchor != null) return self.extendTo(index);
            }
            self.selectAt(index);
        }

        /// Activates row `index`: calls `on_activate` with its position, or
        /// its ID with `activates_by_id` (an outline's node).
        ///
        /// - `self`: the keys.
        /// - `handler`: `on_activate`.
        /// - `index`: the row's position.
        fn activateRow(self: *const ListKeys(T), handler: views.IndexCallback, index: usize) void {
            handler.call(if (self.activates_by_id) @intCast(self.idAt(index)) else index);
        }

        /// The selectable row nearest row `index`: it, else the first one
        /// `forward` of it, else the first one the other way.
        ///
        /// - `self`: the keys.
        /// - `index`: the row to start from.
        /// - `forward`: look down first, else up.
        /// - Returns: the row, or null when no row can be selected.
        fn nearestSelectable(self: *const ListKeys(T), index: usize, forward: bool) ?usize {
            if (self.selectable_fn == null) return index;
            return self.scanSelectable(index, forward) orelse self.scanSelectable(index, !forward);
        }

        /// The first selectable row from row `index` one way.
        ///
        /// - `self`: the keys.
        /// - `index`: the row to start from, itself looked at first.
        /// - `forward`: down, else up.
        /// - Returns: the row, or null when none that way can be selected.
        fn scanSelectable(self: *const ListKeys(T), index: usize, forward: bool) ?usize {
            var at = @min(index, self.count -| 1);
            while (at < self.count) {
                if (self.isSelectable(at)) return at;
                if (forward) at += 1 else at = std.math.sub(usize, at, 1) catch return null;
            }
            return null;
        }

        /// The head row: the one selected, or (several) the last reached.
        ///
        /// - `self`: the keys.
        /// - Returns: its position, or null for none.
        fn headIndex(self: *const ListKeys(T)) ?usize {
            const head = if (self.selections) |set| set.head else if (self.selection) |selection| selection.get() else null;
            return self.hintedIndex(head, self.head_hint);
        }

        /// A row's position by its ID, looked for first where `hint` says,
        /// and `hint` set to where it was found.
        ///
        /// - `self`: the keys.
        /// - `id`: the row's ID, or null.
        /// - `hint`: where it was last found, or null to look through every row.
        /// - Returns: its position, or null when no row has it.
        fn hintedIndex(self: *const ListKeys(T), id: ?u64, hint: ?*usize) ?usize {
            const wanted = id orelse return null;
            if (hint) |place| if (place.* < self.count and self.idAt(place.*) == wanted) return place.*;
            const found = self.indexOf(wanted) orelse return null;
            if (hint) |place| place.* = found;
            return found;
        }

        /// Selects row `index` alone.
        ///
        /// - `self`: the keys.
        /// - `index`: the row.
        fn selectAt(self: *ListKeys(T), index: usize) void {
            if (self.head_hint) |hint| hint.* = index;
            if (self.anchor_hint) |hint| hint.* = index;
            const id = self.idAt(index);
            if (self.selections) |set| return set.select(id);
            if (self.selection) |selection| selection.set(id);
        }

        /// Selects the run from the anchor to row `index`.
        ///
        /// - `self`: the keys.
        /// - `index`: the row the run reaches.
        fn extendTo(self: *ListKeys(T), index: usize) void {
            const set = self.selections orelse return self.selectAt(index);
            const anchored = self.hintedIndex(set.anchor, self.anchor_hint);
            const from = anchored orelse self.headIndex() orelse index;
            // An anchor no row has any more (removed, filtered out) gives way to where the run starts now.
            if (anchored == null) set.anchor = self.idAt(from);
            self.selectSpan(from, index, index);
        }

        /// Selects the rows between two positions, either way round, but the
        /// ones `selectable_fn` refuses, the head at `head`.
        ///
        /// - `self`: the keys.
        /// - `from`: one end.
        /// - `to`: the other end.
        /// - `head`: the row the keys move from next.
        fn selectSpan(self: *ListKeys(T), from: usize, to: usize, head: usize) void {
            const set = self.selections orelse return;
            const first = @min(from, to);
            const last = @max(from, to);
            const run = set.allocator.alloc(u64, last - first + 1) catch |err| {
                log.warn("rows not selected: {s}", .{@errorName(err)});
                return;
            };
            defer set.allocator.free(run);
            var taken: usize = 0;
            for (first..last + 1) |index| {
                if (!self.isSelectable(index)) continue;
                run[taken] = self.idAt(index);
                taken += 1;
            }
            if (self.head_hint) |hint| hint.* = head;
            set.selectRun(run[0..taken], self.idAt(head));
        }
    };
}

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    // Nothing here does I/O to trace.
    _ = log;
}

test "list keys move the selection by ID, reveal it, and activate it on Return" {
    const Rows = struct {
        const Self = @This();

        /// The rows' IDs.
        ids: [4]u64 = .{ 10, 20, 30, 40 },
        /// The row Return activated.
        activated: ?usize = null,

        /// Row `index`'s ID.
        ///
        /// - `self`: the rows.
        /// - `index`: the row.
        /// - Returns: its ID.
        fn id(self: *const Self, index: usize) u64 {
            return self.ids[index];
        }

        /// Records the activated row.
        ///
        /// - `self`: the rows.
        /// - `index`: the row.
        fn activate(self: *Self, index: usize) void {
            self.activated = index;
        }
    };
    var rows: Rows = .{};
    var selected = renderer.State(?u64).init(std.testing.allocator, null);
    defer selected.deinit();
    var scroll: views.ScrollState = .{ .viewport_height = 40 };
    var keys: ListKeys(Rows) = .{ .context = &rows, .count = 4, .id_fn = Rows.id, .selection = selected.binding(), .on_activate = views.IndexCallback.init(Rows, &rows, Rows.activate), .scroll = &scroll, .row_height = 20 };
    try std.testing.expectEqual(views.KeyPressResult.ignored, keys.press(.{ .name = .enter }));
    try std.testing.expectEqual(views.KeyPressResult.handled, keys.press(.{ .name = .down }));
    try std.testing.expectEqual(@as(?u64, 10), selected.get());
    _ = keys.press(.{ .name = .end });
    try std.testing.expectEqual(@as(?u64, 40), selected.get());
    // The last row revealed: a 40-point viewport over 20-point rows.
    try std.testing.expectEqual(@as(f32, 40), scroll.offset);
    _ = keys.press(.{ .name = .pageUp });
    try std.testing.expectEqual(@as(?u64, 20), selected.get());
    try std.testing.expectEqual(views.KeyPressResult.handled, keys.press(.{ .name = .enter }));
    try std.testing.expectEqual(@as(?usize, 1), rows.activated);
    try std.testing.expectEqual(views.KeyPressResult.ignored, keys.press(.{ .char = 'x' }));
}

test "list keys over several rows: ⇧ extends a run from the anchor, ⌘A selects all, ⌘-tap toggles" {
    var selections = mod.ListSelection.init(std.testing.allocator);
    defer selections.deinit();
    const Rows = struct {
        const Self = @This();
    };
    const rows: Rows = .{};
    var keys: ListKeys(Rows) = .{ .context = &rows, .count = 6, .selections = &selections };
    try std.testing.expectEqual(views.KeyPressResult.handled, keys.press(.{ .name = .down }));
    try std.testing.expect(selections.contains(0) and selections.count() == 1);
    _ = keys.press(.{ .name = .down, .shift = true });
    _ = keys.press(.{ .name = .down, .shift = true });
    try std.testing.expect(selections.contains(0) and selections.contains(2) and selections.count() == 3);
    // Back past the anchor: the run flips.
    _ = keys.press(.{ .name = .home });
    _ = keys.press(.{ .name = .down });
    _ = keys.press(.{ .name = .down });
    _ = keys.press(.{ .name = .up, .shift = true });
    _ = keys.press(.{ .name = .up, .shift = true });
    try std.testing.expect(selections.contains(0) and selections.contains(2) and !selections.contains(3) and selections.count() == 3);
    try std.testing.expectEqual(views.KeyPressResult.handled, keys.press(.{ .char = 'a', .command = true }));
    try std.testing.expectEqual(@as(usize, 6), selections.count());
    // A key without ⇧ collapses to one row.
    _ = keys.press(.{ .name = .home });
    try std.testing.expectEqual(@as(usize, 1), selections.count());
    // ⌘-tap toggles a row in; ⇧-tap extends to one.
    const pointer = views.PointerInput.shared();
    defer pointer.setClickModifiers(false, false);
    pointer.setClickModifiers(false, true);
    keys.tapRow(5);
    try std.testing.expect(selections.contains(5) and selections.count() == 2);
    pointer.setClickModifiers(true, false);
    keys.tapRow(3);
    try std.testing.expect(selections.contains(3) and selections.contains(4) and selections.contains(5) and selections.count() == 3);
}

test "list keys pass over the rows selectable_fn refuses: a motion, a ⇧ run, ⌘A and a tap" {
    var selections = mod.ListSelection.init(std.testing.allocator);
    defer selections.deinit();
    const Rows = struct {
        const Self = @This();

        /// Whether row `index` can be selected: rows 0 and 3 are headers.
        ///
        /// - `self`: the rows.
        /// - `index`: the row.
        /// - Returns: false for a header.
        fn selectable(self: *const Self, index: usize) bool {
            _ = self;
            return index != 0 and index != 3;
        }
    };
    const rows: Rows = .{};
    var keys: ListKeys(Rows) = .{ .context = &rows, .count = 6, .selectable_fn = Rows.selectable, .selections = &selections };
    // Home lands past the first header; ↓ steps over the second.
    _ = keys.press(.{ .name = .home });
    try std.testing.expect(selections.contains(1) and selections.count() == 1);
    _ = keys.press(.{ .name = .down });
    _ = keys.press(.{ .name = .down });
    try std.testing.expect(selections.contains(4) and selections.count() == 1);
    // ↑ steps back over it; ↑ again at the top row stays put.
    _ = keys.press(.{ .name = .up });
    try std.testing.expect(selections.contains(2));
    _ = keys.press(.{ .name = .up });
    _ = keys.press(.{ .name = .up });
    try std.testing.expect(selections.contains(1) and selections.count() == 1);
    // A ⇧ run and ⌘A leave the headers out.
    _ = keys.press(.{ .name = .end, .shift = true });
    try std.testing.expect(!selections.contains(3) and selections.contains(5) and selections.count() == 4);
    _ = keys.press(.{ .char = 'a', .command = true });
    try std.testing.expect(!selections.contains(0) and !selections.contains(3) and selections.count() == 4);
    // A tap on a header selects nothing.
    selections.select(2);
    keys.tapRow(0);
    try std.testing.expect(selections.contains(2) and selections.count() == 1);
}

test "list keys refusing every row move nothing" {
    var selected = renderer.State(?u64).init(std.testing.allocator, null);
    defer selected.deinit();
    const Rows = struct {
        const Self = @This();

        /// Refuses every row.
        ///
        /// - `self`: the rows.
        /// - `index`: the row.
        /// - Returns: false.
        fn selectable(self: *const Self, index: usize) bool {
            _ = self;
            _ = index;
            return false;
        }
    };
    const rows: Rows = .{};
    var keys: ListKeys(Rows) = .{ .context = &rows, .count = 3, .selectable_fn = Rows.selectable, .selection = selected.binding() };
    try std.testing.expectEqual(views.KeyPressResult.ignored, keys.press(.{ .name = .down }));
    try std.testing.expectEqual(@as(?u64, null), selected.get());
}
