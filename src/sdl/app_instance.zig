//! One running copy of an app: an OS file lock, and a way for a second
//! launch to bring the first forward.

const std = @import("std");
const log = std.log.scoped(.ziggui_app_instance);
const mod = @import("module.zig");
const events = @import("events");

/// What `AppInstance.claim` found.
pub const AppInstanceClaim = union(enum) {
    const Self = @This();

    /// This process is the app's running copy, until `release`.
    claimed,
    /// Another process is: its id, or null when it cannot be read (it has
    /// not written it yet, or, on Windows, its lock covers the file).
    running: ?i32,
};

/// One running copy of an app, however it was launched: from the Dock, a
/// terminal, or another copy of the bundle. The lock is an exclusive OS lock
/// (`flock`, `LockFileEx`) on `<directory>/<name>.lock`, holding the owner's
/// process id; the OS lets it go when the process ends, a crash included,
/// so nothing is ever stale. Claim it before the app does its own start-up
/// (opening files, `App.run`); on `.running`, `activate` the other and exit.
///
/// `directory` is the app's choice, read from the environment in `main`. Use
/// a folder only this user can write: `TMPDIR` on macOS (per user), and on
/// Linux `XDG_RUNTIME_DIR` (per user, `0700`) before `TMPDIR`. In a shared
/// `/tmp` another user could hold the lock and keep the app from starting.
/// A lock file that cannot be opened (another user's in a shared `/tmp`),
/// or that is a symbolic link (never followed: the id written would land in
/// whatever it points at), claims, logged, rather than keep the app from
/// starting.
pub const AppInstance = struct {
    const Self = @This();

    /// The signal `activate` sends (POSIX). Its default action is to be
    /// ignored, so a process that is not this app (a reused id) is never
    /// killed by it. Windows has no such signal.
    pub const activation_signal = if (mod.os_tag == .windows) {} else std.posix.SIG.URG;

    /// The pipe the signal handler wakes the activation thread through: read
    /// end, then the write end (non-blocking: a full pipe holds a wake
    /// already). A handler may write to a pipe but may not post to the event
    /// loop, which takes a lock. Made once, for the process.
    var activation_pipe: [2]std.c.fd_t = .{ -1, -1 };

    /// Allocator for the path; outlives the value.
    allocator: std.mem.Allocator,
    /// IO interface for the lock file.
    io: std.Io,
    /// The lock file, owned.
    path: []u8,
    /// The lock file, open and locked while this process holds it.
    file: ?std.Io.File = null,

    /// Names the lock; nothing is opened yet.
    ///
    /// - `allocator`: allocator for the path.
    /// - `io`: IO interface for the lock file.
    /// - `directory`: the directory the lock goes in, absolute (the temporary directory).
    /// - `name`: the app's name for its lock (its executable's, say).
    /// - Returns: the instance, unclaimed; propagates allocation failure.
    pub fn init(allocator: std.mem.Allocator, io: std.Io, directory: []const u8, name: []const u8) !Self {
        log.debug("{s}:{d} :: {s}", .{ @src().file, @src().line, @src().fn_name });

        const path = try allocator.print("{s}/{s}.lock", .{ std.mem.trimEnd(u8, directory, "/\\"), name });
        const self = Self{ .allocator = allocator, .io = io, .path = path };
        return self;
    }

    /// Lets the lock go, if held, and frees the path.
    ///
    /// - `self`: the instance.
    pub fn deinit(self: *Self) void {
        self.release();
        self.allocator.free(self.path);
    }

    /// Takes the lock, unless another process holds it. Holding it, this
    /// process writes its id into the file and catches `activation_signal`,
    /// which sets `App.activation_requested`, so the loop shows the window.
    ///
    /// - `self`: the instance.
    /// - Returns: `.claimed`, or `.running` with the other process's id.
    pub fn claim(self: *Self) AppInstanceClaim {
        if (self.file != null) return .claimed;
        if (std.Io.Dir.path.dirname(self.path)) |directory| std.Io.Dir.cwd().createDirPath(self.io, directory) catch |err| {
            log.info("cannot create {s} [{t}]", .{ directory, err });
        };
        // A link planted where the lock goes would have `writeId` overwrite
        // its target; the check and the open are not one step, so a folder
        // only this user writes (see above) is what keeps it out.
        if (std.Io.Dir.cwd().statFile(self.io, self.path, .{ .follow_symlinks = false })) |stat| {
            if (stat.kind == .sym_link) {
                log.warn("{s} is a link, so another copy may run", .{self.path});
                return .claimed;
            }
        } else |err| if (err != error.FileNotFound) log.info("cannot inspect {s} [{t}]", .{ self.path, err });
        const file = std.Io.Dir.createFileAbsolute(self.io, self.path, .{ .read = true, .truncate = false }) catch |err| {
            log.warn("cannot open {s}, so another copy may run [{t}]", .{ self.path, err });
            return .claimed;
        };
        const locked = file.tryLock(self.io, .exclusive) catch |err| {
            log.warn("cannot lock {s}, so another copy may run [{t}]", .{ self.path, err });
            file.close(self.io);
            return .claimed;
        };
        if (!locked) {
            defer file.close(self.io);
            return .{ .running = self.holder(file) };
        }

        self.file = file;
        self.writeId(file);
        Self.catchActivation();
        return .claimed;
    }

    /// Lets the lock go, if held, emptied first, so a launch that locks it
    /// next never reads this process's id as its own holder's. The file
    /// stays: removed, a launch that had opened it could lock the old file
    /// while the next locks a new one.
    ///
    /// - `self`: the instance.
    pub fn release(self: *Self) void {
        const file = self.file orelse return;
        self.file = null;
        file.setLength(self.io, 0) catch |err| log.info("cannot empty {s} [{t}]", .{ self.path, err });
        file.unlock(self.io);
        file.close(self.io);
    }

    /// Brings the app's running copy forward: on macOS AppKit activates it
    /// (`Cocoa.activateProcess`), and on POSIX it is sent
    /// `activation_signal`, so it shows a window hidden to the tray too.
    /// Windows does nothing yet.
    ///
    /// - `pid`: the running copy (`AppInstanceClaim.running`).
    pub fn activate(pid: i32) void {
        if (pid <= 0 or mod.os_tag == .windows) return;
        if (mod.os_tag == .macos and !mod.Cocoa.activateProcess(pid)) log.info("AppKit did not activate process {d}", .{pid});
        // std.Io sends no signals, so this one call stays on std.posix (ZIGSTYLE B.4.c).
        std.posix.kill(pid, activation_signal) catch |err| log.info("cannot signal process {d} [{t}]", .{ pid, err });
    }

    /// This process's id.
    ///
    /// - Returns: the id.
    pub fn processId() i32 {
        if (mod.os_tag == .windows) return @intCast(std.os.windows.GetCurrentProcessId());
        return @intCast(std.c.getpid());
    }

    /// The process id a lock file holds; a failed read is logged.
    ///
    /// - `self`: the instance.
    /// - `file`: the lock file, open for reading.
    /// - Returns: the id, or null when there is none to read (always on
    ///   Windows, whose lock covers the file's bytes).
    fn holder(self: *const Self, file: std.Io.File) ?i32 {
        if (mod.os_tag == .windows) return null;
        var buffer: [32]u8 = undefined;
        const length = file.readPositionalAll(self.io, &buffer, 0) catch |err| {
            log.info("cannot read {s} [{t}]", .{ self.path, err });
            return null;
        };
        const id = std.fmt.parseInt(i32, std.mem.trim(u8, buffer[0..length], " \r\n"), 10) catch return null;
        return if (id > 0) id else null;
    }

    /// Writes this process's id over the lock file's contents; a failure is
    /// logged, since the lock holds without it.
    ///
    /// - `self`: the instance.
    /// - `file`: the lock file, locked.
    fn writeId(self: *const Self, file: std.Io.File) void {
        var buffer: [16]u8 = undefined;
        const text = std.mem.print(&buffer, "{d}\n", .{Self.processId()}) catch |err| return log.info("cannot write {s} [{t}]", .{ self.path, err });
        file.setLength(self.io, 0) catch |err| return log.info("cannot empty {s} [{t}]", .{ self.path, err });
        file.writePositionalAll(self.io, text, 0) catch |err| log.info("cannot write {s} [{t}]", .{ self.path, err });
    }

    /// Catches `activation_signal` (POSIX), setting `App.activation_requested`
    /// and waking the loop through the activation pipe, which posts
    /// `LoopSignal` (`.window`) as it is read: on Linux by the loop itself,
    /// the pipe a source of the `DescriptorWatcher`; elsewhere by a thread
    /// sleeping on it. A system call
    /// the signal lands in restarts (`SA_RESTART`) rather than failing with
    /// `EINTR` in code that does not retry (C libraries).
    fn catchActivation() void {
        if (mod.os_tag == .windows) return;
        Self.openActivationPipe();
        // std.Io catches no signals, so the handler goes in through std.posix (ZIGSTYLE B.4.c).
        const action: std.posix.Sigaction = .{ .handler = .{ .handler = Self.onActivationSignal }, .mask = std.posix.sigemptyset(), .flags = std.posix.SA.RESTART };
        std.posix.sigaction(activation_signal, &action, null);
    }

    /// The signal handler: sets the flag and writes a byte to the activation
    /// pipe, both safe in a handler (an atomic store, `write`).
    ///
    /// - `signal`: the signal caught.
    fn onActivationSignal(signal: std.posix.SIG) callconv(.c) void {
        _ = signal;
        mod.App.shared().activation_requested.store(true, .release);
        if (activation_pipe[1] >= 0) _ = std.c.write(activation_pipe[1], "!", 1);
    }

    /// Makes the activation pipe, once for the process, and has it read: on
    /// Linux by the loop (a `DescriptorWatcher` source), elsewhere by a
    /// thread that sleeps on it. A failure is logged, and a second launch
    /// then brings this one forward only at its next event.
    fn openActivationPipe() void {
        if (activation_pipe[0] >= 0) return;
        var ends: [2]std.c.fd_t = .{ -1, -1 };
        if (std.c.pipe(&ends) != 0) return log.warn("no activation pipe: {s}", .{@tagName(std.c.errno(@as(c_int, -1)))});
        // Both ends non-blocking on Linux, where the loop drains the read end; the write end everywhere.
        const non_blocking: c_int = @bitCast(std.c.O{ .NONBLOCK = true });
        const blocked = std.c.fcntl(ends[1], std.c.F.SETFL, non_blocking) != 0 or (mod.os_tag == .linux and std.c.fcntl(ends[0], std.c.F.SETFL, non_blocking) != 0);
        if (blocked) {
            log.warn("the activation pipe would block: {s}", .{@tagName(std.c.errno(@as(c_int, -1)))});
            Self.closeEnds(&ends);
            return;
        }
        if (mod.os_tag == .linux) {
            activation_pipe = ends;
            mod.DescriptorWatcher.shared().register(.{ .prepare = Self.prepareActivation, .dispatch = Self.readActivation });
            return;
        }
        const thread = std.Thread.spawn(.{}, Self.waitForActivation, .{ends[0]}) catch |err| {
            log.warn("no activation thread: {s}", .{@errorName(err)});
            Self.closeEnds(&ends);
            return;
        };
        thread.detach();
        activation_pipe = ends;
    }

    /// The activation thread: sleeps reading the pipe, and posts each wake to
    /// the event loop (`LoopSignal`, `.window`), whose next pass takes
    /// `App.activation_requested`. Ends if the pipe fails.
    ///
    /// - `read_end`: the pipe's read end.
    fn waitForActivation(read_end: std.c.fd_t) void {
        var sink: [16]u8 = undefined;
        while (true) {
            const count = std.c.read(read_end, &sink, sink.len);
            if (count > 0) {
                events.LoopSignal.shared().post(.window);
                continue;
            }
            if (count < 0 and std.c.errno(@as(c_int, -1)) == .INTR) continue;
            log.warn("the activation pipe ended: {s}", .{if (count == 0) "closed" else @tagName(std.c.errno(@as(c_int, -1)))});
            return;
        }
    }

    /// `WatchedSource.prepare` (Linux): the activation pipe's read end.
    ///
    /// - `context`: unused.
    /// - `set`: the wait's descriptors.
    fn prepareActivation(context: ?*anyopaque, set: *mod.DescriptorSet) void {
        _ = context;
        set.add(activation_pipe[0], mod.DescriptorSet.poll_in);
    }

    /// `WatchedSource.dispatch` (Linux): drains the activation pipe without
    /// blocking, and posts a wake that came to the loop (`LoopSignal`,
    /// `.window`), whose next pass takes `App.activation_requested`.
    ///
    /// - `context`: unused.
    fn readActivation(context: ?*anyopaque) void {
        _ = context;
        var sink: [16]u8 = undefined;
        var woken = false;
        while (std.c.read(activation_pipe[0], &sink, sink.len) > 0) woken = true;
        if (woken) events.LoopSignal.shared().post(.window);
    }

    /// Closes a pipe's two ends; a failure is logged.
    ///
    /// - `ends`: the read end, then the write end.
    fn closeEnds(ends: *const [2]std.c.fd_t) void {
        for (ends) |end| if (end >= 0 and std.c.close(end) != 0) log.warn("an activation pipe end was not closed: {s}", .{@tagName(std.c.errno(@as(c_int, -1)))});
    }
};

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    std.testing.refAllDecls(AppInstance);
}

test "app instance claims once, names its holder, and lets go" {
    const allocator = std.testing.allocator;
    const io = std.testing.io;
    var temporary = std.testing.tmpDir(.{});
    defer temporary.cleanup();
    const directory = try temporary.dir.realPathFileAlloc(io, ".", allocator);
    defer allocator.free(directory);

    var first = try AppInstance.init(allocator, io, directory, "probe");
    defer first.deinit();
    try std.testing.expectEqual(AppInstanceClaim.claimed, first.claim());
    // Claiming what it holds is no change.
    try std.testing.expectEqual(AppInstanceClaim.claimed, first.claim());

    // A second lock on the file (as another launch would take) is refused,
    // and reads the holder's id where the platform lets it.
    var second = try AppInstance.init(allocator, io, directory, "probe");
    defer second.deinit();
    const found = second.claim();
    try std.testing.expect(found == .running);
    if (mod.os_tag != .windows) try std.testing.expectEqual(@as(?i32, AppInstance.processId()), found.running);
    // Another name is another app.
    var other = try AppInstance.init(allocator, io, directory, "other");
    defer other.deinit();
    try std.testing.expectEqual(AppInstanceClaim.claimed, other.claim());

    first.release();
    try std.testing.expectEqual(AppInstanceClaim.claimed, second.claim());
}

test "app instance never follows a link where its lock goes, and empties the lock as it lets go" {
    if (mod.os_tag == .windows) return error.SkipZigTest;
    const allocator = std.testing.allocator;
    const io = std.testing.io;
    var temporary = std.testing.tmpDir(.{});
    defer temporary.cleanup();
    const directory = try temporary.dir.realPathFileAlloc(io, ".", allocator);
    defer allocator.free(directory);
    try temporary.dir.writeFile(io, .{ .sub_path = "victim", .data = "keep me" });
    try temporary.dir.symLink(io, "victim", "linked.lock", .{});

    var linked = try AppInstance.init(allocator, io, directory, "linked");
    defer linked.deinit();
    try std.testing.expectEqual(AppInstanceClaim.claimed, linked.claim());
    try std.testing.expect(linked.file == null);
    const victim = try temporary.dir.readFileAlloc(io, "victim", allocator, .limited(64));
    defer allocator.free(victim);
    try std.testing.expectEqualStrings("keep me", victim);

    var held = try AppInstance.init(allocator, io, directory, "held");
    defer held.deinit();
    try std.testing.expectEqual(AppInstanceClaim.claimed, held.claim());
    held.release();
    const left = try temporary.dir.readFileAlloc(io, "held.lock", allocator, .limited(64));
    defer allocator.free(left);
    try std.testing.expectEqualStrings("", left);
}

test "app instance activating a gone process does nothing" {
    // No process has an id this large on macOS or Linux.
    AppInstance.activate(99999999);
    AppInstance.activate(0);
}
