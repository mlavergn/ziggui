//! The sources `LoopSignal.take` hands the event loop: who signalled since
//! it last looked.

const std = @import("std");
const log = std.log.scoped(.ziggui_loop_signal_sources);
const mod = @import("module.zig");

/// The sources that signalled since the loop last took them (`LoopSignal.take`).
pub const LoopSignalSources = struct {
    const Self = @This();

    /// One bit per `LoopSignalSource` (`LoopSignalSource.bit`).
    bits: u32 = 0,

    /// Whether no source signalled.
    ///
    /// - `self`: the sources.
    /// - Returns: true when none did.
    pub fn isEmpty(self: *const Self) bool {
        return self.bits == 0;
    }

    /// Whether `source` signalled.
    ///
    /// - `self`: the sources.
    /// - `source`: the source.
    /// - Returns: true when it did.
    pub fn contains(self: *const Self, source: mod.LoopSignalSource) bool {
        return self.bits & source.bit() != 0;
    }

    /// Writes the sources' names, space-separated (`ZIGGUI_FRAME_LOG`).
    ///
    /// - `self`: the sources.
    /// - `writer`: where they go.
    /// - Returns: nothing; propagates the writer's failure.
    pub fn format(self: *const Self, writer: *std.Io.Writer) std.Io.Writer.Error!void {
        var first = true;
        for (std.enums.values(mod.LoopSignalSource)) |source| {
            if (!self.contains(source)) continue;
            if (!first) try writer.writeByte(' ');
            try writer.writeAll(@tagName(source));
            first = false;
        }
    }
};

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    std.testing.refAllDecls(LoopSignalSources);
    // Nothing here does I/O to trace.
    _ = log;
}

test "loop signal sources: what they hold, and their names" {
    const none = LoopSignalSources{};
    try std.testing.expect(none.isEmpty());
    const some = LoopSignalSources{ .bits = mod.LoopSignalSource.tray.bit() | mod.LoopSignalSource.app.bit() };
    try std.testing.expect(!some.isEmpty() and some.contains(.tray) and some.contains(.app) and !some.contains(.player));
    var buffer: [64]u8 = undefined;
    try std.testing.expectEqualStrings("app tray", try std.mem.print(&buffer, "{f}", .{some}));
}
