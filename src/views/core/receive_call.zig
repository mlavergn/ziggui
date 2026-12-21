//! What an `.onReceive` subscription calls with each value: the view's
//! callback, inline on the UI thread or a pass later from another thread.

const std = @import("std");
const log = std.log.scoped(.ziggui_receive_call);
const mod = @import("module.zig");
const views = @import("../module.zig");
const events = @import("events");
const task = @import("task");

/// A value on its way from another thread to the UI thread for an
/// `.onReceive` callback: a zigtask payload (`Task.main`).
///
/// - `T`: the value type.
/// - Returns: the hop type.
fn ReceiveHop(comptime T: type) type {
    return struct {
        const Self = @This();

        /// The receiver.
        receiver: ReceiveCall(T),
        /// The value, copied.
        value: T,

        /// Frees the hop: after it ran, or when it never does.
        ///
        /// - `self`: the hop.
        pub fn deinit(self: *Self) void {
            std.heap.smp_allocator.destroy(self);
        }

        /// Hands the value to the callback on the UI thread, while its
        /// subscription is still kept, then frees the hop.
        ///
        /// - `self`: the hop; this call's.
        fn run(self: *Self) void {
            defer self.deinit();
            if (!mod.ReceiveTable.shared().contains(self.receiver.key)) return;
            self.receiver.function(self.receiver.context, self.value);
        }
    };
}

/// What `ReceiveCall` asks of a value's type.
const ReceiveValue = struct {
    const Self = @This();

    /// Whether a hop's warning was logged, so it is logged once.
    var warned = std.atomic.Value(bool).init(false);

    /// Whether a value of `T` holds a pointer (a slice included), which a
    /// hop copies without what it points at.
    ///
    /// - `T`: the type.
    /// - Returns: true when it does.
    fn holdsPointers(comptime T: type) bool {
        return switch (@typeInfo(T)) {
            .pointer => true,
            .optional => |optional| Self.holdsPointers(optional.child),
            .array => |array| Self.holdsPointers(array.child),
            .@"struct" => |info| {
                inline for (info.field_types) |field_type| if (Self.holdsPointers(field_type)) return true;
                return false;
            },
            .@"union" => |info| {
                inline for (info.field_types) |field_type| if (Self.holdsPointers(field_type)) return true;
                return false;
            },
            else => false,
        };
    }

    /// Warns, once and in Debug, that a value holding pointers hops threads.
    ///
    /// - `type_name`: the value's type.
    fn warnHop(type_name: []const u8) void {
        if (!views.is_debug) return;
        if (warned.swap(true, .monotonic)) return;
        log.warn("onReceive: a {s} sent on another thread reaches the UI thread a pass later, copied without what it points at", .{type_name});
    }
};

/// What an `.onReceive` subscription calls with each value: the view's
/// callback, copied into the subscription (zigrx's callback convention, a
/// struct with `call`). A value sent on the UI thread reaches the callback
/// at once, inside the send, so data it borrows (a picked path) is still
/// there; one that runs as views build (a `CurrentValueSubject`'s value as
/// the view subscribes) wakes the loop, so what it changed gets a frame. One
/// sent on another thread hops to the UI thread (a zigtask payload,
/// `Task.main`) and runs at the next pass, if the view's subscription is
/// still kept then: the value is copied, not what it points at, so a value
/// holding pointers must own what they point at until then (Debug warns
/// once).
///
/// - `T`: the value type, copied for a hop.
/// - Returns: the receiver type.
pub fn ReceiveCall(comptime T: type) type {
    return struct {
        const Self = @This();

        /// The callback's context: app state, never the build arena.
        context: ?*anyopaque,
        /// The callback's function.
        function: *const fn (?*anyopaque, T) void,
        /// The subscription's key in the `ReceiveTable`, so a hop that lands
        /// after its view stopped asking runs nothing.
        key: u64,

        /// Hands a value to the callback: at once on the UI thread, else at
        /// the next pass.
        ///
        /// - `self`: the receiver.
        /// - `value`: the value.
        pub fn call(self: *const Self, value: T) void {
            if (events.RunLoopScheduler.isMainThread()) {
                self.function(self.context, value);
                if (mod.BuildScope.shared().arena != null) events.RunLoop.main.wake();
                return;
            }
            if (comptime ReceiveValue.holdsPointers(T)) ReceiveValue.warnHop(@typeName(T));
            const hop = std.heap.smp_allocator.create(ReceiveHop(T)) catch |err| {
                log.warn("onReceive dropped a value: {s}", .{@errorName(err)});
                return;
            };
            hop.* = .{ .receiver = self.*, .value = value };
            task.Task.main(.{ .payload = hop, .function = ReceiveHop(T).run });
        }
    };
}

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    std.testing.refAllDecls(ReceiveCall(u32));
}
