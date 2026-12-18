//! What `View.onKeyPress` calls with a key the focus chain hears.

const std = @import("std");
const log = std.log.scoped(.ziggui_key_press_callback);
const views = @import("../module.zig");

/// What `View.onKeyPress` calls (SwiftUI's `onKeyPress` action): a key the
/// focused view, or one inside this view, hears (one with ⌘, or Ctrl
/// elsewhere, only after the app's key handler left it); it answers
/// whether it took it.
pub const KeyPressCallback = struct {
    const Self = @This();

    /// What `function` gets back.
    context: ?*anyopaque = null,

    /// The handler.
    ///
    /// - `context`: the context.
    /// - `key`: the key.
    /// - Returns: whether it took the key.
    function: *const fn (context: ?*anyopaque, key: views.Key) views.KeyPressResult,

    /// Wraps a method taking a typed context and the key.
    ///
    /// - `T`: the context's type.
    /// - `context`: the context; app state at a stable address.
    /// - `method`: the method.
    /// - Returns: the callback.
    pub fn init(comptime T: type, context: *T, comptime method: fn (*T, views.Key) views.KeyPressResult) Self {
        const self = Self{ .context = context, .function = struct {
            const Self = @This();

            /// Calls `method` on the context with the key.
            ///
            /// - `pointer`: the context.
            /// - `key`: the key.
            /// - Returns: what `method` answered.
            fn call(pointer: ?*anyopaque, key: views.Key) views.KeyPressResult {
                return method(@ptrCast(@alignCast(pointer.?)), key);
            }
        }.call };
        return self;
    }

    /// Calls the handler with `key`.
    ///
    /// - `self`: the callback.
    /// - `key`: the key.
    /// - Returns: whether it took the key.
    pub fn call(self: *const Self, key: views.Key) views.KeyPressResult {
        return self.function(self.context, key);
    }
};

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    // Nothing here does I/O to trace.
    _ = log;
}

test "a key press callback calls its method with the key and passes its answer back" {
    const Probe = struct {
        const Self = @This();

        /// The key heard last.
        heard: ?views.Key = null,

        /// Takes `j` alone.
        ///
        /// - `self`: the probe.
        /// - `key`: the key.
        /// - Returns: handled for `j`.
        fn press(self: *Self, key: views.Key) views.KeyPressResult {
            self.heard = key;
            return if (key.char == 'j') .handled else .ignored;
        }
    };
    var probe: Probe = .{};
    const callback = KeyPressCallback.init(Probe, &probe, Probe.press);
    try std.testing.expectEqual(views.KeyPressResult.handled, callback.call(.{ .char = 'j' }));
    try std.testing.expectEqual(views.KeyPressResult.ignored, callback.call(.{ .char = 'k' }));
    try std.testing.expectEqual(@as(?u21, 'k'), probe.heard.?.char);
}
