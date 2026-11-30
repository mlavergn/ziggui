//! What a `TerminalView` sends the bytes typed into it to: the app writes them to its program.

const std = @import("std");
const log = std.log.scoped(.ziggui_terminal_input_callback);
const mod = @import("module.zig");

/// Receives the bytes a `TerminalView` sends its program: keys encoded as a
/// VT program reads them, typed and pasted text, mouse reports and the
/// screen's replies to its queries. The app writes them to the program's
/// pseudo-terminal (`zigtty.Pty.write`, `PtySession.write`); the view owns
/// no process. Called on the UI thread, from the event loop or as the view
/// paints; `bytes` is borrowed for the call.
pub const TerminalInputCallback = struct {
    const Self = @This();

    /// The app's state, handed back to `function`.
    context: ?*anyopaque = null,

    /// Takes the bytes.
    ///
    /// - `context`: the app's state.
    /// - `bytes`: the input, valid for the call.
    function: *const fn (context: ?*anyopaque, bytes: []const u8) void,

    /// A callback over a method of `T`.
    ///
    /// - `T`: the app's state type.
    /// - `context`: the state, at a stable address.
    /// - `method`: called with the bytes.
    /// - Returns: the callback.
    pub fn init(comptime T: type, context: *T, comptime method: fn (*T, []const u8) void) Self {
        const Trampoline = struct {
            const Self = @This();

            /// Calls `method` on the state.
            ///
            /// - `pointer`: the state.
            /// - `bytes`: the input.
            fn call(pointer: ?*anyopaque, bytes: []const u8) void {
                method(@ptrCast(@alignCast(pointer.?)), bytes);
            }
        };
        const self = Self{ .context = context, .function = Trampoline.call };
        return self;
    }

    /// Sends the bytes on.
    ///
    /// - `self`: the callback.
    /// - `bytes`: the input; nothing is sent when empty.
    pub fn call(self: *const Self, bytes: []const u8) void {
        if (bytes.len == 0) return;
        self.function(self.context, bytes);
    }
};

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    // Nothing here does I/O to trace.
    _ = log;
}

test "an input callback hands the bytes to its method" {
    const Sink = struct {
        const Self = @This();

        /// How many bytes it took.
        count: usize = 0,

        /// Counts the bytes.
        ///
        /// - `self`: the sink.
        /// - `bytes`: the input.
        fn take(self: *Self, bytes: []const u8) void {
            self.count += bytes.len;
        }
    };
    var sink: Sink = .{};
    const callback = mod.TerminalInputCallback.init(Sink, &sink, Sink.take);
    callback.call("ls\r");
    callback.call("");
    try std.testing.expectEqual(@as(usize, 3), sink.count);
}
