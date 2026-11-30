//! The rolling frame-time log `App.setFrameLog` (`ZIGGUI_FRAME_LOG`) prints.

const std = @import("std");
const log = std.log.scoped(.ziggui_frame_statistics);

/// Rolling per-second render-time accumulator (see `App.setFrameLog`).
pub const FrameStatistics = struct {
    const Self = @This();

    /// Frames since the last report.
    count: u32 = 0,
    /// Their summed render time.
    sum_ns: u64 = 0,
    /// The longest of them.
    max_ns: u64 = 0,
    /// When the last report printed (SDL ticks).
    last_report_ms: u64 = 0,

    /// Adds one frame's render time, printing a report about once a second.
    ///
    /// - `self`: the log.
    /// - `elapsed_ns`: the frame's render time, in nanoseconds.
    /// - `now_ms`: the time now, in milliseconds.
    pub fn record(self: *Self, elapsed_ns: u64, now_ms: u64) void {
        self.count += 1;
        self.sum_ns += elapsed_ns;
        if (elapsed_ns > self.max_ns) self.max_ns = elapsed_ns;
        if (self.last_report_ms == 0) self.last_report_ms = now_ms;
        if (now_ms - self.last_report_ms >= 1000 and self.count > 0) {
            const last_ms = @as(f64, @floatFromInt(elapsed_ns)) / 1.0e6;
            const average_ms = @as(f64, @floatFromInt(self.sum_ns)) / @as(f64, @floatFromInt(self.count)) / 1.0e6;
            const max_ms = @as(f64, @floatFromInt(self.max_ns)) / 1.0e6;
            Self.print("[ziggui] render: last {d:.2}ms  avg {d:.2}ms  max {d:.2}ms  ({d} frames, {d:.0} fps-equiv)\n", .{
                last_ms, average_ms, max_ms, self.count, if (average_ms > 0) 1000.0 / average_ms else 0,
            });
            self.count = 0;
            self.sum_ns = 0;
            self.max_ns = 0;
            self.last_report_ms = now_ms;
        }
    }

    /// Writes a line of the frame log (`ZIGGUI_FRAME_LOG`) to standard error,
    /// whatever the build's log level, since the log is asked for.
    ///
    /// - `format`: the line's format string.
    /// - `args`: the values it formats.
    pub fn print(comptime format: []const u8, args: anytype) void {
        var buffer: [256]u8 = undefined;
        var stderr = std.Io.File.stderr().writerStreaming(std.Io.Threaded.global_single_threaded.io(), &buffer);
        stderr.interface.print(format, args) catch |err| return log.warn("frame log not written: {s}", .{@errorName(err)});
        stderr.interface.flush() catch |err| log.warn("frame log not written: {s}", .{@errorName(err)});
    }
};

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    std.testing.refAllDecls(FrameStatistics);
    // Its `print` writes only when the log is asked for.
    _ = log;
}
