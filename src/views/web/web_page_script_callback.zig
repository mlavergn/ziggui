//! What a `WebPage` calls with a script's result.

const std = @import("std");
const log = std.log.scoped(.ziggui_web_page_script_callback);
const mod = @import("module.zig");

/// A handler for a script's result (`WebPage.evaluate`), called once.
pub const WebPageScriptCallback = struct {
    const Self = @This();

    /// The context `function` is called with.
    context: ?*anyopaque = null,

    /// Called with the context and the result.
    function: *const fn (?*anyopaque, mod.WebPageScriptResult) void,

    /// A callback calling `method` on `context`.
    ///
    /// - `T`: the context's type.
    /// - `context`: the context; it must outlive the callback's one call.
    /// - `method`: the method called with it and the result.
    /// - Returns: the callback.
    pub fn init(comptime T: type, context: *T, comptime method: fn (*T, mod.WebPageScriptResult) void) Self {
        const self = Self{ .context = context, .function = struct {
            const Self = @This();

            /// Calls `method` on the context with the result.
            ///
            /// - `pointer`: the context.
            /// - `result`: the result.
            fn call(pointer: ?*anyopaque, result: mod.WebPageScriptResult) void {
                method(@ptrCast(@alignCast(pointer.?)), result);
            }
        }.call };
        return self;
    }

    /// Calls the handler with a result.
    ///
    /// - `self`: the callback.
    /// - `result`: the result, borrowed for the call.
    pub fn call(self: *const Self, result: mod.WebPageScriptResult) void {
        self.function(self.context, result);
    }
};

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    // Nothing here does I/O to trace.
    _ = log;
}
