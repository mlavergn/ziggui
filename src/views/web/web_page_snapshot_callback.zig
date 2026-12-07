//! What a `WebPage` calls with a snapshot.

const std = @import("std");
const log = std.log.scoped(.ziggui_web_page_snapshot_callback);
const mod = @import("module.zig");

/// A handler for a page's snapshot (`WebPage.snapshot`), called once.
pub const WebPageSnapshotCallback = struct {
    const Self = @This();

    /// The context `function` is called with.
    context: ?*anyopaque = null,

    /// Called with the context and the snapshot.
    function: *const fn (?*anyopaque, mod.WebPageSnapshot) void,

    /// A callback calling `method` on `context`.
    ///
    /// - `T`: the context's type.
    /// - `context`: the context; it must outlive the callback's one call.
    /// - `method`: the method called with it and the snapshot.
    /// - Returns: the callback.
    pub fn init(comptime T: type, context: *T, comptime method: fn (*T, mod.WebPageSnapshot) void) Self {
        const self = Self{ .context = context, .function = struct {
            const Self = @This();

            /// Calls `method` on the context with the snapshot.
            ///
            /// - `pointer`: the context.
            /// - `snapshot`: the snapshot.
            fn call(pointer: ?*anyopaque, snapshot: mod.WebPageSnapshot) void {
                method(@ptrCast(@alignCast(pointer.?)), snapshot);
            }
        }.call };
        return self;
    }

    /// Calls the handler with a snapshot.
    ///
    /// - `self`: the callback.
    /// - `snapshot`: the snapshot, borrowed for the call.
    pub fn call(self: *const Self, snapshot: mod.WebPageSnapshot) void {
        self.function(self.context, snapshot);
    }
};

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    // Nothing here does I/O to trace.
    _ = log;
}
