//! One thing the `DescriptorWatcher` watches for the UI thread: GLib's
//! context, a D-Bus connection, `AppInstance`'s activation pipe.

const std = @import("std");
const log = std.log.scoped(.ziggui_watched_source);
const mod = @import("module.zig");

/// A source the `DescriptorWatcher` polls while SDL waits: before each wait
/// it adds its descriptors (`prepare`), after it runs what is ready
/// (`dispatch`), both on the UI thread, so its handlers never run on
/// another thread.
pub const WatchedSource = struct {
    const Self = @This();

    /// The source's own state, handed to both.
    context: ?*anyopaque = null,

    /// Adds the source's descriptors to the wait and shortens its timeout
    /// for a timer of its own; a source with work left already asks for
    /// none (`DescriptorSet.limit(0)`).
    ///
    /// - `context`: the source's state.
    /// - `set`: the wait's descriptors.
    prepare: *const fn (context: ?*anyopaque, set: *mod.DescriptorSet) void,

    /// Runs what the source has ready, on the UI thread, before and after
    /// each wait.
    ///
    /// - `context`: the source's state.
    dispatch: *const fn (context: ?*anyopaque) void,
};

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    std.testing.refAllDecls(WatchedSource);
    // Nothing here does I/O to trace.
    _ = log;
}
