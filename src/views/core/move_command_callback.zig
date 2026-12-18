//! What `View.onMoveCommand` calls with the arrow the focus chain heard.

const std = @import("std");
const log = std.log.scoped(.ziggui_move_command_callback);
const views = @import("../module.zig");

/// What `View.onMoveCommand` calls (SwiftUI's `onMoveCommand(perform:)`):
/// an arrow pressed alone while the view, or one inside it, has the
/// keyboard focus, and no `onKeyPress` took it.
pub const MoveCommandCallback = struct {
    const Self = @This();

    /// What `function` gets back.
    context: ?*anyopaque = null,

    /// The handler.
    ///
    /// - `context`: the context.
    /// - `direction`: the arrow.
    function: *const fn (context: ?*anyopaque, direction: views.MoveCommandDirection) void,

    /// Wraps a method taking a typed context and the direction.
    ///
    /// - `T`: the context's type.
    /// - `context`: the context; app state at a stable address.
    /// - `method`: the method.
    /// - Returns: the callback.
    pub fn init(comptime T: type, context: *T, comptime method: fn (*T, views.MoveCommandDirection) void) Self {
        const self = Self{ .context = context, .function = struct {
            const Self = @This();

            /// Calls `method` on the context with the direction.
            ///
            /// - `pointer`: the context.
            /// - `direction`: the arrow.
            fn call(pointer: ?*anyopaque, direction: views.MoveCommandDirection) void {
                method(@ptrCast(@alignCast(pointer.?)), direction);
            }
        }.call };
        return self;
    }

    /// Calls the handler with `direction`.
    ///
    /// - `self`: the callback.
    /// - `direction`: the arrow.
    pub fn call(self: *const Self, direction: views.MoveCommandDirection) void {
        self.function(self.context, direction);
    }
};

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    // Nothing here does I/O to trace.
    _ = log;
}

test "a move command callback calls its method with the arrow" {
    const Probe = struct {
        const Self = @This();

        /// The arrow heard last.
        heard: ?views.MoveCommandDirection = null,

        /// Records the arrow.
        ///
        /// - `self`: the probe.
        /// - `direction`: the arrow.
        fn move(self: *Self, direction: views.MoveCommandDirection) void {
            self.heard = direction;
        }
    };
    var probe: Probe = .{};
    MoveCommandCallback.init(Probe, &probe, Probe.move).call(.left);
    try std.testing.expectEqual(@as(?views.MoveCommandDirection, .left), probe.heard);
}
