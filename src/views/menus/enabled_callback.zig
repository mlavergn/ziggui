//! A type-erased question a menu asks of its app: can this entry be chosen
//! now? SwiftUI's `.disabled` on a menu command, asked as the menu opens.

const std = @import("std");
const log = std.log.scoped(.ziggui_enabled_callback);

/// Whether a menu entry can be chosen now, asked of the app each time the
/// menu opens (macOS's `validateMenuItem:`, also as a key equivalent
/// matches it; the drawn bar as it draws) and before a shortcut or a choice
/// acts.
pub const EnabledCallback = struct {
    const Self = @This();

    /// What `function` gets back.
    context: ?*anyopaque = null,

    /// The question.
    function: *const fn (?*anyopaque) bool,

    /// Wraps a method taking a typed context pointer.
    ///
    /// - `T`: the context's type.
    /// - `context`: the context.
    /// - `method`: the method asked, with it.
    /// - Returns: the callback.
    pub fn init(comptime T: type, context: *T, comptime method: fn (*T) bool) Self {
        const self = Self{ .context = context, .function = struct {
            const Self = @This();

            /// Asks `method` of the context.
            ///
            /// - `pointer`: the context.
            /// - Returns: what `method` answers.
            fn call(pointer: ?*anyopaque) bool {
                return method(@ptrCast(@alignCast(pointer.?)));
            }
        }.call };
        return self;
    }

    /// Asks the question.
    ///
    /// - `self`: the callback.
    /// - Returns: true when the entry can be chosen.
    pub fn call(self: *const Self) bool {
        return self.function(self.context);
    }
};

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    // Nothing here does I/O to trace.
    _ = log;
}

test "an enabled callback asks its method of its context" {
    const Probe = struct {
        const Self = @This();

        /// The answer.
        open: bool = false,

        /// Answers.
        ///
        /// - `self`: the probe.
        /// - Returns: `open`.
        fn ask(self: *Self) bool {
            return self.open;
        }
    };
    var probe: Probe = .{};
    const callback = EnabledCallback.init(Probe, &probe, Probe.ask);
    try std.testing.expect(!callback.call());
    probe.open = true;
    try std.testing.expect(callback.call());
}
