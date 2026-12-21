//! How a POSIX signal handler wakes the event loop: a pipe the handler writes
//! a byte to, read by the loop's side, which asks the UI thread to act
//! (`App.noteSystemRequest`, a zigtask callback).

const std = @import("std");
const log = std.log.scoped(.ziggui_signal_pipe);
const mod = @import("module.zig");
const task = @import("task");

/// The pipe a signal handler wakes the event loop through (POSIX): a handler
/// may write to a pipe but may not post to the loop, which takes a lock. Its
/// read end is read on Linux by the loop itself (a `DescriptorWatcher`
/// source), elsewhere by a thread sleeping on it; each wake asks the UI
/// thread to act on whatever flag the handler set
/// (`App.activation_requested`, `App.quit_signalled`) at the next pass
/// (`App.noteSystemRequest`). Made once,
/// for the process, and shared by every handler. Windows has no such signals.
pub const SignalPipe = struct {
    const Self = @This();

    /// The read end, then the write end (non-blocking: a full pipe holds a
    /// wake already); -1 until `open`.
    var ends: [2]std.c.fd_t = .{ -1, -1 };

    /// Makes the pipe, once for the process, and has it read. A failure is
    /// logged, and a handler's wake then comes only with the next event.
    pub fn open() void {
        if (mod.os_tag == .windows) return;
        if (ends[0] >= 0) return;
        var made: [2]std.c.fd_t = .{ -1, -1 };
        if (std.c.pipe(&made) != 0) return log.warn("no signal pipe: {s}", .{@tagName(std.c.errno(@as(c_int, -1)))});
        // Both ends non-blocking on Linux, where the loop drains the read end; the write end everywhere.
        const non_blocking: c_int = @bitCast(std.c.O{ .NONBLOCK = true });
        const blocked = std.c.fcntl(made[1], std.c.F.SETFL, non_blocking) != 0 or (mod.os_tag == .linux and std.c.fcntl(made[0], std.c.F.SETFL, non_blocking) != 0);
        if (blocked) {
            log.warn("the signal pipe would block: {s}", .{@tagName(std.c.errno(@as(c_int, -1)))});
            Self.closeEnds(&made);
            return;
        }
        // Neither end goes to a program the app starts (a terminal's shell,
        // `open -R`): one could read the wakes or write false ones.
        for (made) |end| {
            if (std.c.fcntl(end, std.c.F.SETFD, @as(c_int, std.c.FD_CLOEXEC)) != 0) log.warn("a signal pipe end stays open across exec: {s}", .{@tagName(std.c.errno(@as(c_int, -1)))});
        }
        if (mod.os_tag == .linux) {
            ends = made;
            mod.linux.DescriptorWatcher.shared().register(.{ .prepare = Self.prepare, .dispatch = Self.dispatch });
            return;
        }
        const thread = std.Thread.spawn(.{}, Self.wait, .{made[0]}) catch |err| {
            log.warn("no signal thread: {s}", .{@errorName(err)});
            Self.closeEnds(&made);
            return;
        };
        thread.detach();
        ends = made;
    }

    /// Wakes the loop from a signal handler: writes a byte to the pipe, which
    /// a handler may (`write` is async-signal-safe). Before `open`, nothing.
    pub fn notify() void {
        if (mod.os_tag == .windows) return;
        if (ends[1] >= 0) _ = std.c.write(ends[1], "!", 1);
    }

    /// The signal thread (not Linux): sleeps reading the pipe and posts each
    /// wake to the loop. Ends if the pipe fails.
    ///
    /// - `read_end`: the pipe's read end.
    fn wait(read_end: std.c.fd_t) void {
        var sink: [16]u8 = undefined;
        while (true) {
            const count = std.c.read(read_end, &sink, sink.len);
            if (count > 0) {
                mod.App.noteSystemRequest();
                continue;
            }
            if (count < 0 and std.c.errno(@as(c_int, -1)) == .INTR) continue;
            log.warn("the signal pipe ended: {s}", .{if (count == 0) "closed" else @tagName(std.c.errno(@as(c_int, -1)))});
            return;
        }
    }

    /// `WatchedSource.prepare` (Linux): the pipe's read end.
    ///
    /// - `context`: unused.
    /// - `set`: the wait's descriptors.
    fn prepare(context: ?*anyopaque, set: *mod.linux.DescriptorSet) void {
        _ = context;
        set.add(ends[0], mod.linux.DescriptorSet.poll_in);
    }

    /// `WatchedSource.dispatch` (Linux): drains the pipe without blocking, and
    /// posts a wake that came to the loop.
    ///
    /// - `context`: unused.
    fn dispatch(context: ?*anyopaque) void {
        _ = context;
        var sink: [16]u8 = undefined;
        var woken = false;
        while (std.c.read(ends[0], &sink, sink.len) > 0) woken = true;
        if (woken) mod.App.noteSystemRequest();
    }

    /// Closes a pipe's two ends; a failure is logged.
    ///
    /// - `made`: the read end, then the write end.
    fn closeEnds(made: *const [2]std.c.fd_t) void {
        for (made) |end| if (end >= 0 and std.c.close(end) != 0) log.warn("a signal pipe end was not closed: {s}", .{@tagName(std.c.errno(@as(c_int, -1)))});
    }
};

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
}

test "signal pipe: a handler's wake asks the UI thread to act" {
    if (comptime mod.os_tag == .windows) return error.SkipZigTest;
    SignalPipe.open();
    // Neither end survives an exec.
    for (SignalPipe.ends) |end| try std.testing.expect((std.c.fcntl(end, std.c.F.GETFD) & std.c.FD_CLOEXEC) != 0);
    task.Task.drain();
    SignalPipe.notify();
    // Read on Linux by the loop's watcher (dispatched here, as a wait would), elsewhere by the thread.
    var tries: usize = 0;
    while (!task.Task.pending()) : (tries += 1) {
        if (tries > 2000) return error.Timeout;
        if (comptime mod.os_tag == .linux) SignalPipe.dispatch(null);
        try std.testing.io.sleep(std.Io.Duration.fromMilliseconds(1), .awake);
    }
    // No loop runs: the request does nothing, and is gone.
    task.Task.drain();
    try std.testing.expect(!task.Task.pending());
}
