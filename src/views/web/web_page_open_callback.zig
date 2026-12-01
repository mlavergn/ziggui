//! What a `WebPage` calls when its page asks for a new window.

const std = @import("std");
const log = std.log.scoped(.ziggui_web_page_open_callback);
const mod = @import("module.zig");

/// A handler for a page's request to open an address in a new window (a
/// `target="_blank"` link, `window.open`): the app opens it where it likes,
/// a new tab for a browser.
pub const WebPageOpenCallback = struct {
    const Self = @This();

    /// The context `function` is called with.
    context: ?*anyopaque = null,

    /// Called with the context and the address the page asked for.
    function: *const fn (?*anyopaque, []const u8) void,

    /// A callback calling `method` on `context`.
    ///
    /// - `T`: the context's type.
    /// - `context`: the context; it must outlive the page's use of the callback.
    /// - `method`: the method called with it and each address.
    /// - Returns: the callback.
    pub fn init(comptime T: type, context: *T, comptime method: fn (*T, []const u8) void) Self {
        const self = Self{ .context = context, .function = struct {
            const Self = @This();

            /// Calls `method` on the context with the address.
            ///
            /// - `pointer`: the context.
            /// - `url`: the address.
            fn call(pointer: ?*anyopaque, url: []const u8) void {
                method(@ptrCast(@alignCast(pointer.?)), url);
            }
        }.call };
        return self;
    }

    /// Calls the handler with `url`.
    ///
    /// - `self`: the callback.
    /// - `url`: the address, borrowed for the call.
    pub fn call(self: *const Self, url: []const u8) void {
        self.function(self.context, url);
    }
};

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    // Nothing here does I/O to trace.
    _ = log;
    _ = mod;
}
