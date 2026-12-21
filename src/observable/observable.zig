//! A value the UI reads that any thread may set: the latest one kept behind
//! a short lock, a change waking the event loop and sent to its publisher.

const std = @import("std");
const log = std.log.scoped(.ziggui_observable);
const events = @import("events");

/// An `Observable` over a plain value, kept as a copy.
///
/// - `T`: the value's type; copied, so it must not own memory.
/// - Returns: the type.
fn ObservableCopy(comptime T: type) type {
    return struct {
        const Self = @This();

        /// The latest value, behind its own short lock, and each change, for
        /// `publisher`; its zigrx subject made only once one is asked for.
        changes: events.CurrentValueSubject(T),

        /// An observable holding `value`.
        ///
        /// - `value`: the first value.
        /// - Returns: the observable.
        pub fn init(value: T) Self {
            const self = Self{ .changes = events.CurrentValueSubject(T).init(value) };
            return self;
        }

        /// Lets its publisher's subject go (a copy owns no other memory).
        ///
        /// - `self`: the observable.
        pub fn deinit(self: *Self) void {
            self.changes.deinit();
        }

        /// The value, then each change, sent on the thread that set it
        /// (Combine's `$value` projection; `.onReceive` brings it to the UI
        /// thread). Its subject is made on the shared runtime the first time.
        ///
        /// - `self`: the observable.
        /// - Returns: the stream; `error.RuntimeClosed` with no runtime
        ///   (`ziggui.Rx`); `error.OutOfMemory`.
        pub fn publisher(self: *Self) error{ RuntimeClosed, OutOfMemory }!events.CurrentValueSubject(T).Publisher {
            return self.changes.publisher();
        }

        /// Stores `value`, from any thread, and wakes the loop when it changed
        /// (`std.meta.eql`); a burst of sets wakes it once. Floats compare
        /// with `==`: a NaN never equals itself, so setting one wakes the loop
        /// every time (keep a NaN out, or hold a flag beside the number),
        /// and 0.0 and -0.0 count as the same.
        ///
        /// - `self`: the observable.
        /// - `value`: the new value.
        pub fn set(self: *Self, value: T) void {
            if (self.changes.set(value)) events.RunLoop.main.wake();
        }

        /// The latest value, from any thread (the UI reads it as views build).
        ///
        /// - `self`: the observable.
        /// - Returns: a copy.
        pub fn get(self: *Self) T {
            return self.changes.value();
        }

        /// Changes the value in place under the lock, from any thread, and
        /// wakes the loop when it changed (compared before and after).
        ///
        /// - `self`: the observable.
        /// - `context`: what `function` gets back.
        /// - `function`: changes the value; runs under the lock, so kept short.
        pub fn update(self: *Self, context: anytype, comptime function: fn (@TypeOf(context), *T) void) void {
            if (self.changes.update(context, function)) events.RunLoop.main.wake();
        }
    };
}

/// An `Observable` over data that owns memory, handed over as a pointer.
///
/// - `T`: a single-item pointer `*P`, `P` with a `pub fn deinit(*P) void` that
///   frees it and is safe on any thread.
/// - Returns: the type.
fn ObservablePointer(comptime T: type) type {
    const Pointee = @typeInfo(T).pointer.child;
    if (!@hasDecl(Pointee, "deinit")) @compileError("Observable: " ++ @typeName(Pointee) ++ " has no pub deinit, so a value replaced or left held would leak");
    return struct {
        const Self = @This();

        /// Guards `value`; held only to swap it or for a borrow.
        lock: events.SpinLock = .{},
        /// The value held, owned here; null for none.
        value: ?T,
        /// A tick for each change, for `publisher`.
        changes: events.PassthroughSubject(void) = .{},

        /// An observable holding `value`, which it now owns.
        ///
        /// - `value`: the first value, or null for none.
        /// - Returns: the observable.
        pub fn init(value: ?T) Self {
            const self = Self{ .value = value };
            return self;
        }

        /// Frees the value still held and lets its publisher's subject go.
        ///
        /// - `self`: the observable.
        pub fn deinit(self: *Self) void {
            if (self.value) |held| held.deinit();
            self.value = null;
            self.changes.deinit();
        }

        /// A tick for each change (a new value set, or a borrow that changed
        /// it), sent on the thread that changed it; the value itself is read
        /// with `borrow`, as it may be freed by the next set while a tick is
        /// on its way.
        ///
        /// - `self`: the observable.
        /// - Returns: the stream; `error.RuntimeClosed` with no runtime
        ///   (`ziggui.Rx`); `error.OutOfMemory`.
        pub fn publisher(self: *Self) error{ RuntimeClosed, OutOfMemory }!events.PassthroughSubject(void).Publisher {
            return self.changes.publisher();
        }

        /// Hands a new value over, from any thread: swaps it in under the
        /// lock, frees the one it replaces on this thread after the swap, and
        /// wakes the loop when the pointer changed.
        ///
        /// - `self`: the observable.
        /// - `value`: the new value, which it now owns, or null for none.
        pub fn set(self: *Self, value: ?T) void {
            self.lock.acquire();
            const replaced = self.value;
            self.value = value;
            self.lock.release();
            if (Self.address(replaced) == Self.address(value)) return;
            if (replaced) |old| old.deinit();
            self.changes.send({});
            events.RunLoop.main.wake();
        }

        /// Reads or changes the value in place under the lock, from any
        /// thread; it stays held. Wakes the loop when `function` says it
        /// changed it, so a read each frame wakes nothing.
        ///
        /// - `self`: the observable.
        /// - `context`: what `function` gets back.
        /// - `function`: gets the value (null for none) and returns whether it
        ///   changed it; runs under the lock, so kept short (read what is
        ///   drawn, copy what must outlive it).
        pub fn borrow(self: *Self, context: anytype, comptime function: fn (@TypeOf(context), ?T) bool) void {
            self.lock.acquire();
            const changed = function(context, self.value);
            self.lock.release();
            if (!changed) return;
            self.changes.send({});
            events.RunLoop.main.wake();
        }

        /// A held value's address, 0 for none, to tell a new value from the one held.
        ///
        /// - `value`: the value.
        /// - Returns: its address.
        fn address(value: ?T) usize {
            return if (value) |pointer| @intFromPtr(pointer) else 0;
        }
    };
}

/// A value the UI reads that any thread may set, the latest one kept: for a
/// value written often off the UI thread of which only the latest matters (a
/// progress count, a byte counter, the newest status line). A change wakes
/// the loop (`RunLoop`, `.app`), a burst of them once, and the next pass
/// reads it as views build; nothing tracks which views read it, as every
/// pass rebuilds them all. Results that must each land go through
/// `Task.main`; state inside a library keeps its own change hook
/// (`RunLoop.waker`).
///
/// Each change is also sent to its `publisher()` (Combine's `$value`), on
/// the thread that made it, for `.onReceive` or a subscription an app keeps.
///
/// Two modes, by `T`:
/// - a plain value (numbers, small structs, fixed buffers), kept as a copy:
///   `init(value)`, `set(value)`, `get()`, `update(context, function)`, and
///   `publisher()` sending the value then each change; a set or update that
///   changes nothing (`std.meta.eql`; a float NaN always counts as a change)
///   wakes and sends nothing;
/// - data that owns memory, as a single-item pointer `*P` whose `P` has a
///   `pub fn deinit` safe on any thread: `init(pointer or null)`,
///   `set(pointer or null)` (the value it replaces freed on the setting
///   thread), `borrow(context, function)` (read or change it in place under
///   the lock, `function` saying whether it changed it), `publisher()`
///   sending a tick (`void`) for each change, and `deinit`, which frees the
///   value still held.
///
/// - `T`: the value's type, or a pointer to data that owns memory.
/// - Returns: the observable type.
pub fn Observable(comptime T: type) type {
    const info = @typeInfo(T);
    return if (info == .pointer and info.pointer.size == .one) ObservablePointer(T) else ObservableCopy(T);
}

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    // Nothing here does I/O to trace.
    _ = log;
}

/// A value that owns memory, for pointer mode, counting how many are freed.
const Lines = struct {
    const Self = @This();

    /// How many have been freed.
    var freed: usize = 0;

    /// The text, owned.
    text: []u8,

    /// Makes one holding a copy of `text`.
    ///
    /// - `text`: the text.
    /// - Returns: the value; propagates allocation failure.
    fn make(text: []const u8) !*Self {
        const self = try std.testing.allocator.create(Self);
        self.* = .{ .text = try std.testing.allocator.dupe(u8, text) };
        return self;
    }

    /// Frees it.
    ///
    /// - `self`: the value.
    pub fn deinit(self: *Self) void {
        Self.freed += 1;
        std.testing.allocator.free(self.text);
        std.testing.allocator.destroy(self);
    }

    /// A borrow that copies the text's length out and changes nothing.
    ///
    /// - `length`: where the length goes.
    /// - `value`: the value held.
    /// - Returns: false: nothing changed.
    fn readLength(length: *usize, value: ?*Self) bool {
        length.* = if (value) |lines| lines.text.len else 0;
        return false;
    }

    /// A borrow that upper-cases the first byte in place.
    ///
    /// - `context`: unused.
    /// - `value`: the value held.
    /// - Returns: true when it changed it.
    fn shout(context: void, value: ?*Self) bool {
        _ = context;
        const lines = value orelse return false;
        if (lines.text.len == 0) return false;
        lines.text[0] = std.ascii.toUpper(lines.text[0]);
        return true;
    }
};

/// A copy-mode value with more than one field.
const Progress = struct {
    const Self = @This();

    /// Items done.
    done: u32 = 0,
    /// Items in all.
    total: u32 = 0,

    /// An update that counts one more done.
    ///
    /// - `context`: unused.
    /// - `progress`: the value, in place.
    fn step(context: void, progress: *Self) void {
        _ = context;
        progress.done += 1;
    }

    /// An update that changes nothing.
    ///
    /// - `context`: unused.
    /// - `progress`: the value, in place.
    fn leave(context: void, progress: *Self) void {
        _ = context;
        _ = progress;
    }
};

test "observable: a copy is set, read and updated, and only a change wakes the loop" {
    const run_loop = &events.RunLoop.main;
    var progress = Observable(Progress).init(.{ .total = 10 });
    defer progress.deinit();
    _ = run_loop.take();
    progress.set(.{ .done = 3, .total = 10 });
    try std.testing.expect(run_loop.take());
    try std.testing.expectEqual(@as(u32, 3), progress.get().done);
    // The same value again: nothing to draw, so no wake.
    progress.set(.{ .done = 3, .total = 10 });
    try std.testing.expect(!run_loop.take());
    progress.update({}, Progress.step);
    try std.testing.expect(run_loop.take());
    try std.testing.expectEqual(@as(u32, 4), progress.get().done);
    progress.update({}, Progress.leave);
    try std.testing.expect(!run_loop.take());
}

/// A thread setting an observable count many times.
const Counter = struct {
    const Self = @This();

    /// Sets 1 to `count` in turn.
    ///
    /// - `observable`: the count.
    /// - `count`: how many sets.
    fn run(observable: *Observable(u32), count: u32) void {
        for (1..count + 1) |value| observable.set(@intCast(value));
    }
};

test "observable: sets from another thread land, the burst waking the loop" {
    const run_loop = &events.RunLoop.main;
    var count = Observable(u32).init(0);
    _ = run_loop.take();
    const thread = try std.Thread.spawn(.{}, Counter.run, .{ &count, 1000 });
    thread.join();
    try std.testing.expectEqual(@as(u32, 1000), count.get());
    // Each set posted, and the signal holds them as one pending wake.
    try std.testing.expect(run_loop.take());
    try std.testing.expect(!run_loop.take());
}

test "observable: a pointer is handed over, borrowed and replaced, each freed once" {
    const run_loop = &events.RunLoop.main;
    Lines.freed = 0;
    var latest = Observable(*Lines).init(null);
    defer latest.deinit();
    var length: usize = 99;
    latest.borrow(&length, Lines.readLength);
    try std.testing.expectEqual(@as(usize, 0), length);

    _ = run_loop.take();
    const first = try Lines.make("first line");
    latest.set(first);
    try std.testing.expect(run_loop.take());
    latest.borrow(&length, Lines.readLength);
    try std.testing.expectEqual(@as(usize, 10), length);
    // A borrow that only reads wakes nothing; one that changes the value does.
    try std.testing.expect(!run_loop.take());
    latest.borrow({}, Lines.shout);
    try std.testing.expect(run_loop.take());
    try std.testing.expectEqualStrings("First line", first.text);

    // The same pointer again: kept, not freed, no wake.
    latest.set(first);
    try std.testing.expect(!run_loop.take());
    try std.testing.expectEqual(@as(usize, 0), Lines.freed);
    // A new one replaces it, freeing the old.
    latest.set(try Lines.make("second"));
    try std.testing.expectEqual(@as(usize, 1), Lines.freed);
    try std.testing.expect(run_loop.take());
    // `deinit` (deferred) frees the one still held; the test allocator checks nothing leaks.
}

/// Records what an observable's publisher sends.
const Followed = struct {
    const Self = @This();

    /// The values, in order.
    values: [8]u32 = undefined,
    /// How many arrived.
    count: usize = 0,

    /// Records a value.
    ///
    /// - `self`: the record.
    /// - `value`: the value.
    pub fn call(self: *Self, value: u32) void {
        self.values[self.count] = value;
        self.count += 1;
    }
};

test "observable: its publisher sends the value, then each change, and nothing for a set that changes nothing" {
    const rx = events.Rx.shared();
    try rx.start(std.testing.allocator, std.testing.io);
    defer rx.stop();
    var count = Observable(u32).init(1);
    defer count.deinit();
    count.set(2);
    var followed: Followed = .{};
    var subscription = try (try count.publisher()).forEach(&followed);
    defer subscription.release();
    count.set(2);
    count.set(3);
    const Add = struct {
        const Self = @This();

        /// Adds ten.
        ///
        /// - `context`: unused.
        /// - `value`: the value.
        fn ten(context: void, value: *u32) void {
            _ = context;
            value.* += 10;
        }
    };
    count.update({}, Add.ten);
    try std.testing.expectEqualSlices(u32, &.{ 2, 3, 13 }, followed.values[0..followed.count]);
}
