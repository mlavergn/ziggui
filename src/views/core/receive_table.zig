//! The subscriptions `.onReceive` keeps: one per publisher and callback in
//! each window, made the first frame a view asks and ended once a frame of
//! that window no longer does.

const std = @import("std");
const log = std.log.scoped(.ziggui_receive_table);
const mod = @import("module.zig");
const events = @import("events");
const zigrx = @import("zigrx");

/// One subscription a `ReceiveTable` keeps.
const ReceiveTableEntry = struct {
    const Self = @This();

    /// The frame that last asked for it: its window, and whether it still
    /// shows (`BuildScope.isLatest`).
    stamp: mod.FrameStamp,
    /// The subscription.
    subscription: zigrx.Subscription,
    /// The runtime generation it was made on (`Rx.currentGeneration`).
    generation: u64,
    /// The callback's context's address, for `ReceiveTable.forget`.
    context: usize,
};

/// Which of a `ReceiveTable`'s subscriptions a sweep ends: a window's, whose
/// frame is not the latest.
const ReceiveTableStale = struct {
    const Self = @This();

    /// The build scope, for `isLatest`.
    scope: *const mod.BuildScope,
    /// The window's number (0 the main or popover window).
    window: u32,
    /// Whether it is the popover window.
    popover_window: bool,

    /// Whether `entry` is the window's and its frame is not the latest.
    ///
    /// - `self`: the question.
    /// - `entry`: the entry.
    /// - Returns: true to end it.
    fn matches(self: *const Self, entry: *const ReceiveTableEntry) bool {
        const stamp = entry.stamp;
        return stamp.window == self.window and stamp.popover_window == self.popover_window and !self.scope.isLatest(stamp);
    }
};

/// The subscriptions `.onReceive` keeps (SwiftUI's `.onReceive(_:perform:)`),
/// on the UI thread: one per window and key (the publisher with the
/// callback), made the first frame a view asks for it and kept while each
/// frame of that window asks again, so a view drawn every frame subscribes
/// once. As a window's frame is painted, and again as the next one begins
/// (`BuildScope.begin*`), what that frame did not ask for ends (`sweep`), so
/// a view no longer drawn hears nothing at the next pass; a closed window's
/// end with it (`forgetWindow`), a hidden popover window's as it hides; an
/// owner going ends its own (`forget`, from its `deinit`, as `Task.forget`);
/// everything ends before the shared runtime stops (`clear`). A
/// subscription made on a runtime since stopped is made again.
pub const ReceiveTable = struct {
    const Self = @This();

    /// The subscriptions, by key (`key`).
    entries: std.AutoHashMapUnmanaged(u64, ReceiveTableEntry) = .empty,

    /// The UI thread's table, beside its `BuildScope`.
    threadlocal var shared_table: Self = .{};

    /// The UI thread's table.
    ///
    /// - Returns: the singleton.
    pub fn shared() *Self {
        return &shared_table;
    }

    /// A key for a publisher and a callback in a window: the subject or
    /// operator behind the publisher, the callback's context and function.
    ///
    /// - `window`: the window's number (0 the main or popover window).
    /// - `popover_window`: whether it is the popover window.
    /// - `delegate`: the publisher's definition address.
    /// - `context`: the callback's context.
    /// - `function`: the callback's function address.
    /// - Returns: the key.
    pub fn key(window: u32, popover_window: bool, delegate: usize, context: usize, function: usize) u64 {
        var hasher = std.hash.Wyhash.init(0x6f6e5265636569);
        hasher.update(std.mem.asBytes(&window));
        hasher.update(std.mem.asBytes(&popover_window));
        hasher.update(std.mem.asBytes(&delegate));
        hasher.update(std.mem.asBytes(&context));
        hasher.update(std.mem.asBytes(&function));
        return hasher.final();
    }

    /// Marks the subscription under `entry_key` asked for by this frame.
    ///
    /// - `self`: the table.
    /// - `entry_key`: its key.
    /// - `stamp`: the frame asking.
    /// - Returns: true when it is kept and current (nothing to subscribe);
    ///   false when the caller subscribes (`insert`).
    pub fn keep(self: *Self, entry_key: u64, stamp: mod.FrameStamp) bool {
        const entry = self.entries.getPtr(entry_key) orelse return false;
        if (entry.generation != events.Rx.shared().currentGeneration()) {
            // Its runtime stopped since: made again on this one.
            entry.subscription.release();
            _ = self.entries.remove(entry_key);
            return false;
        }
        entry.stamp = stamp;
        return true;
    }

    /// Keeps a new subscription under `entry_key`.
    ///
    /// - `self`: the table.
    /// - `entry_key`: its key.
    /// - `stamp`: the frame asking.
    /// - `context`: the callback's context's address, for `forget`.
    /// - `subscription`: the subscription, now the table's.
    pub fn insert(self: *Self, entry_key: u64, stamp: mod.FrameStamp, context: usize, subscription: zigrx.Subscription) void {
        self.entries.put(std.heap.smp_allocator, entry_key, .{ .stamp = stamp, .subscription = subscription, .generation = events.Rx.shared().currentGeneration(), .context = context }) catch |err| {
            log.warn("onReceive dropped: {s}", .{@errorName(err)});
            var dropped = subscription;
            dropped.unsubscribe();
        };
    }

    /// Ends the subscriptions of a window that its latest frame did not
    /// ask for: as that frame is painted (`WindowPainter`), and as the next
    /// begins (`BuildScope`, before the window's frame number moves).
    ///
    /// - `self`: the table.
    /// - `scope`: the build scope, for `isLatest`.
    /// - `window`: the window's number (0 the main or popover window).
    /// - `popover_window`: whether it is the popover window.
    pub fn sweep(self: *Self, scope: *const mod.BuildScope, window: u32, popover_window: bool) void {
        const stale = ReceiveTableStale{ .scope = scope, .window = window, .popover_window = popover_window };
        self.removeWhere(&stale, ReceiveTableStale.matches);
    }

    /// Ends every subscription of a window that closed.
    ///
    /// - `self`: the table.
    /// - `window`: the window's number.
    pub fn forgetWindow(self: *Self, window: u32) void {
        self.removeWhere(window, Self.inWindow);
    }

    /// Ends every subscription whose callback's context is `owner`: from the
    /// owner's `deinit`, so a value on its way (a hop from another thread, a
    /// send in the same pass) never reaches freed state.
    ///
    /// - `self`: the table.
    /// - `owner`: the dying owner, a pointer.
    pub fn forget(self: *Self, owner: anytype) void {
        if (@typeInfo(@TypeOf(owner)) != .pointer) @compileError("ReceiveTable.forget: the owner is a pointer, not " ++ @typeName(@TypeOf(owner)));
        self.removeWhere(@intFromPtr(owner), Self.ownedBy);
    }

    /// Ends every subscription: before the shared runtime stops, or a test
    /// ends.
    ///
    /// - `self`: the table.
    pub fn clear(self: *Self) void {
        var iterator = self.entries.valueIterator();
        while (iterator.next()) |entry| entry.subscription.unsubscribe();
        self.entries.clearAndFree(std.heap.smp_allocator);
    }

    /// Whether a subscription is kept under `entry_key`.
    ///
    /// - `self`: the table.
    /// - `entry_key`: its key.
    /// - Returns: true while kept.
    pub fn contains(self: *const Self, entry_key: u64) bool {
        return self.entries.contains(entry_key);
    }

    /// How many subscriptions are kept.
    ///
    /// - `self`: the table.
    /// - Returns: the count.
    pub fn count(self: *const Self) usize {
        return self.entries.count();
    }

    /// Ends and drops every subscription `predicate` picks, in one pass
    /// (a removal leaves the iteration where it is).
    ///
    /// - `self`: the table.
    /// - `context`: what `predicate` gets back.
    /// - `predicate`: whether an entry goes.
    fn removeWhere(self: *Self, context: anytype, comptime predicate: fn (@TypeOf(context), *const ReceiveTableEntry) bool) void {
        if (self.entries.count() == 0) return;
        var iterator = self.entries.iterator();
        while (iterator.next()) |item| {
            if (!predicate(context, item.value_ptr)) continue;
            item.value_ptr.subscription.unsubscribe();
            self.entries.removeByPtr(item.key_ptr);
        }
    }

    /// Whether `entry` belongs to `window` (`forgetWindow`).
    ///
    /// - `window`: the window's number.
    /// - `entry`: the entry.
    /// - Returns: true when it does.
    fn inWindow(window: u32, entry: *const ReceiveTableEntry) bool {
        return entry.stamp.window == window;
    }

    /// Whether `entry`'s callback's context is `owner` (`forget`).
    ///
    /// - `owner`: the owner's address.
    /// - `entry`: the entry.
    /// - Returns: true when it is.
    fn ownedBy(owner: usize, entry: *const ReceiveTableEntry) bool {
        return entry.context == owner;
    }
};

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    std.testing.refAllDecls(ReceiveTable);
}
