//! What a `TerminalView` tells as its size in cells changes: the app resizes its program's terminal.

const std = @import("std");
const log = std.log.scoped(.ziggui_terminal_resize_callback);
const mod = @import("module.zig");

/// Told the columns and rows a `TerminalView` fits, from its frame and its
/// font's cell, whenever they change (and the first time it is drawn). The
/// app resizes the program's pseudo-terminal (`Pty.resize`, so the program
/// gets SIGWINCH) and its `zigtty.VtScreen` (`resize`) at once; the view
/// draws the screen as it is after the call. Called on the UI thread as the
/// view paints.
pub const TerminalResizeCallback = struct {
    const Self = @This();

    /// The app's state, handed back to `function`.
    context: ?*anyopaque = null,

    /// Takes the new size.
    ///
    /// - `context`: the app's state.
    /// - `columns`: the columns the view fits, at least 1.
    /// - `rows`: the rows it fits, at least 1.
    function: *const fn (context: ?*anyopaque, columns: u16, rows: u16) void,

    /// A callback over a method of `T`.
    ///
    /// - `T`: the app's state type.
    /// - `context`: the state, at a stable address.
    /// - `method`: called with the columns and rows.
    /// - Returns: the callback.
    pub fn init(comptime T: type, context: *T, comptime method: fn (*T, u16, u16) void) Self {
        const Trampoline = struct {
            const Self = @This();

            /// Calls `method` on the state.
            ///
            /// - `pointer`: the state.
            /// - `columns`: the columns.
            /// - `rows`: the rows.
            fn call(pointer: ?*anyopaque, columns: u16, rows: u16) void {
                method(@ptrCast(@alignCast(pointer.?)), columns, rows);
            }
        };
        const self = Self{ .context = context, .function = Trampoline.call };
        return self;
    }

    /// Tells the size.
    ///
    /// - `self`: the callback.
    /// - `columns`: the columns.
    /// - `rows`: the rows.
    pub fn call(self: *const Self, columns: u16, rows: u16) void {
        self.function(self.context, columns, rows);
    }
};

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    // Nothing here does I/O to trace.
    _ = log;
}

test "a resize callback hands the size to its method" {
    const Sink = struct {
        const Self = @This();

        /// The last size's columns.
        columns: u16 = 0,
        /// The last size's rows.
        rows: u16 = 0,

        /// Keeps the size.
        ///
        /// - `self`: the sink.
        /// - `columns`: the columns.
        /// - `rows`: the rows.
        fn take(self: *Self, columns: u16, rows: u16) void {
            self.columns = columns;
            self.rows = rows;
        }
    };
    var sink: Sink = .{};
    mod.TerminalResizeCallback.init(Sink, &sink, Sink.take).call(120, 40);
    try std.testing.expectEqual(@as(u16, 120), sink.columns);
    try std.testing.expectEqual(@as(u16, 40), sink.rows);
}
