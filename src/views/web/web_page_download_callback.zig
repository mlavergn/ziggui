//! What a `WebPage` calls with each report on its downloads.

const std = @import("std");
const log = std.log.scoped(.ziggui_web_page_download_callback);
const mod = @import("module.zig");

/// A handler for a page's download reports (`WebPage.onDownload`).
pub const WebPageDownloadCallback = struct {
    const Self = @This();

    /// The context `function` is called with.
    context: ?*anyopaque = null,

    /// Called with the context and each report.
    function: *const fn (?*anyopaque, mod.WebPageDownload) void,

    /// A callback calling `method` on `context`.
    ///
    /// - `T`: the context's type.
    /// - `context`: the context; it must outlive the page's use of the callback.
    /// - `method`: the method called with it and each report.
    /// - Returns: the callback.
    pub fn init(comptime T: type, context: *T, comptime method: fn (*T, mod.WebPageDownload) void) Self {
        const self = Self{ .context = context, .function = struct {
            const Self = @This();

            /// Calls `method` on the context with the report.
            ///
            /// - `pointer`: the context.
            /// - `report`: the report.
            fn call(pointer: ?*anyopaque, report: mod.WebPageDownload) void {
                method(@ptrCast(@alignCast(pointer.?)), report);
            }
        }.call };
        return self;
    }

    /// Calls the handler with a report.
    ///
    /// - `self`: the callback.
    /// - `report`: the report, borrowed for the call.
    pub fn call(self: *const Self, report: mod.WebPageDownload) void {
        self.function(self.context, report);
    }
};

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    // Nothing here does I/O to trace.
    _ = log;
}
