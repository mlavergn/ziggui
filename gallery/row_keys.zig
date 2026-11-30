//! The arrow keys of a gallery card's own list of rows: a list the card
//! draws itself (`SelectableRow`s, `ReorderableRow`s) made to take the
//! keyboard focus the way ziggui's lists do.

const std = @import("std");
const log = std.log.scoped(.ziggui_gallery_row_keys);
const ziggui = @import("ziggui");

/// A card's list's keys, made in the build arena each frame: the list takes
/// the keyboard focus on a press or Tab (`attach`), and while it has it ↑
/// and ↓, Page Up and Down, Home and End move its selection
/// (`ziggui.RowMotion`), Return calls `on_enter`, Delete (or ⌫) `on_delete`. The selection holds a row's
/// item (`order[position]`), or its position when there is no `order`.
pub const RowKeys = struct {
    const Self = @This();

    /// The selected row's item (or position), app-owned.
    selection: ziggui.Binding(i64),
    /// How many rows.
    count: usize,
    /// Each position's item, when the rows are not in item order; null for none.
    order: ?[]const usize = null,
    /// What Return calls, if anything.
    on_enter: ?ziggui.Callback = null,
    /// What Delete or ⌫ calls, if anything.
    on_delete: ?ziggui.Callback = null,

    /// A card's list made to take the keys: focusable, no ring (its rows
    /// show the focus), named by `id`, its keys these.
    ///
    /// - `list`: the list.
    /// - `id`: its identity, which `Focus.isFocusedView` knows it by.
    /// - `keys`: what its keys move.
    /// - Returns: the list.
    pub fn attach(list: ziggui.View, id: u64, keys: Self) ziggui.View {
        const kept = ziggui.BuildScope.shared().allocator().create(Self) catch @panic("oom");
        kept.* = keys;
        return list.focusable(true).focusEffectDisabled(true).id(id).onKeyPress(ziggui.KeyPressCallback.init(Self, kept, Self.press));
    }

    /// Whether the list named `id` has the keyboard focus in the window being built.
    ///
    /// - `id`: the list's identity.
    /// - Returns: true when it does.
    pub fn holds(id: u64) bool {
        return ziggui.Focus.shared().isFocusedView(id, ziggui.BuildScope.shared().window);
    }

    /// Moves the selection for a motion key, or calls `on_enter` on Return
    /// and `on_delete` on Delete or ⌫.
    ///
    /// - `self`: the keys.
    /// - `key`: the key.
    /// - Returns: handled when the key was the list's.
    fn press(self: *Self, key: ziggui.Key) ziggui.KeyPressResult {
        if (key.name == .enter and !key.command and !key.alt) {
            const enter = self.on_enter orelse return .ignored;
            enter.call();
            return .handled;
        }
        if ((key.name == .delete or key.name == .backspace) and !key.command and !key.alt) {
            const delete = self.on_delete orelse return .ignored;
            delete.call();
            return .handled;
        }
        const next = ziggui.RowMotion.target(key, self.position(), self.count, self.count) orelse return .ignored;
        self.selection.set(@intCast(if (self.order) |items| items[next] else next));
        return .handled;
    }

    /// Where the selected row is.
    ///
    /// - `self`: the keys.
    /// - Returns: its position, or null when no row is selected.
    fn position(self: *const Self) ?usize {
        const selected = self.selection.get();
        if (selected < 0) return null;
        const items = self.order orelse return if (selected < self.count) @intCast(selected) else null;
        for (items, 0..) |item, at| {
            if (item == selected) return at;
        }
        return null;
    }
};

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    // Nothing here does I/O to trace.
    _ = log;
}

test "row keys move a selection kept by item through the rows' order" {
    var selection = ziggui.State(i64).init(std.testing.allocator, 2);
    defer selection.deinit();
    var keys: RowKeys = .{ .selection = selection.binding(), .count = 3, .order = &.{ 2, 0, 1 } };
    try std.testing.expectEqual(ziggui.KeyPressResult.handled, keys.press(.{ .name = .down }));
    try std.testing.expectEqual(@as(i64, 0), selection.get());
    _ = keys.press(.{ .name = .end });
    try std.testing.expectEqual(@as(i64, 1), selection.get());
    try std.testing.expectEqual(ziggui.KeyPressResult.ignored, keys.press(.{ .name = .enter }));
    try std.testing.expectEqual(ziggui.KeyPressResult.ignored, keys.press(.{ .char = 'x' }));
}
