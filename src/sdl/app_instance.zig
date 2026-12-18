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
/// (opening files, `App.run`); on `.running`, `activateRunning` the other
/// and exit.
///
/// Bringing the running copy forward: on POSIX it is sent
/// `activation_signal` (by the id the lock file holds); on Windows, where
/// the lock hides the id, the claiming copy waits on a named, auto-reset
/// event (`ActivationEvent`, `Local\` and a name made from the lock's path,
/// only the user's, refused when another process made it first) beside a
/// named mapping holding its process id, which a second launch reads to let
/// it alone take the foreground, then sets the event. Either way the running
/// copy's next pass shows its main window (`App.activation_requested`).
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
    /// killed by it. Windows has no such signal. From `std.posix`, since
    /// `std.Io` names no signals (ZIGSTYLE B.4.c).
    pub const activation_signal = if (mod.os_tag == .windows) {} else std.posix.SIG.URG;

    /// The longest activation event name, in bytes (well within Windows'
    /// `MAX_PATH` for a kernel object's name).
    const max_event_name = 128;
    /// The activation event's name before the lock's: the session's own
    /// namespace, so only this user's launches in this session reach it.
    const event_prefix = "Local\\ziggui-activation-";
    /// The most bytes of the lock's file name kept in the event's name.
    const max_event_stem = 64;

    /// Allocator for the path; outlives the value.
    allocator: std.mem.Allocator,
    /// IO interface for the lock file.
    io: std.Io,
    /// The lock file, owned.
    path: []u8,
    /// The lock file, open and locked while this process holds it.
    file: ?std.Io.File = null,
    /// The activation event this process waits on while it holds the lock (Windows).
    activation: ?mod.windows.ActivationEvent = null,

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
    /// process writes its id into the file and listens for another launch:
    /// it catches `activation_signal` (POSIX), or waits on its activation
    /// event (Windows), either setting `App.activation_requested`, so the
    /// loop shows the window.
    ///
    /// - `self`: the instance.
    /// - Returns: `.claimed`, or `.running` with the other process's id
    ///   (null on Windows; `activateRunning` needs none).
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
        self.listenForActivation();
        return .claimed;
    }

    /// Lets the lock go, if held, emptied first, so a launch that locks it
    /// next never reads this process's id as its own holder's. The file
    /// stays: removed, a launch that had opened it could lock the old file
    /// while the next locks a new one. On Windows the activation event's
    /// thread ends and the event goes first.
    ///
    /// - `self`: the instance.
    pub fn release(self: *Self) void {
        if (mod.os_tag == .windows) if (self.activation) |*activation| {
            activation.close();
            self.activation = null;
        };
        const file = self.file orelse return;
        self.file = null;
        file.setLength(self.io, 0) catch |err| log.info("cannot empty {s} [{t}]", .{ self.path, err });
        file.unlock(self.io);
        file.close(self.io);
    }

    /// Brings the app's running copy forward, the one `claim` found holding
    /// this instance's lock: on POSIX by its id (`activate`); on Windows,
    /// needing none, by setting its activation event, after letting it take
    /// the foreground (`AllowSetForegroundWindow` with the id its activation
    /// mapping publishes), which a process asked from the background may not
    /// do on its own. It shows a window hidden to the tray too.
    ///
    /// - `self`: the instance, as `claim` left it on `.running`.
    /// - `pid`: the running copy's id (`AppInstanceClaim.running`), or null;
    ///   POSIX does nothing without one, Windows ignores it.
    pub fn activateRunning(self: *const Self, pid: ?i32) void {
        log.debug("{s}:{d} :: {s}", .{ @src().file, @src().line, @src().fn_name });
        if (mod.os_tag != .windows) return if (pid) |id| Self.activate(id);
        var name: [max_event_name]u8 = undefined;
        var wide: [max_event_name:0]u16 = undefined;
        if (!mod.windows.ActivationEvent.signal(Self.widen(&wide, Self.eventName(&name, self.path)))) log.info("the running copy was not reached", .{});
    }

    /// Brings the app's running copy forward by its id (POSIX): on macOS
    /// AppKit activates it (`Cocoa.activateProcess`), and it is sent
    /// `activation_signal`, so it shows a window hidden to the tray too.
    /// Windows has no id to reach it by: use `activateRunning`.
    ///
    /// - `pid`: the running copy (`AppInstanceClaim.running`).
    pub fn activate(pid: i32) void {
        if (pid <= 0 or mod.os_tag == .windows) return;
        if (mod.os_tag == .macos and !mod.macos.Cocoa.activateProcess(pid)) log.info("AppKit did not activate process {d}", .{pid});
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

    /// Listens for another launch asking this one forward: the activation
    /// event (Windows), else `activation_signal`.
    ///
    /// - `self`: the instance, holding the lock.
    fn listenForActivation(self: *Self) void {
        if (mod.os_tag != .windows) return Self.catchActivation();
        if (self.activation != null) return;
        var name: [max_event_name]u8 = undefined;
        var wide: [max_event_name:0]u16 = undefined;
        self.activation = mod.windows.ActivationEvent.listen(Self.widen(&wide, Self.eventName(&name, self.path)), Self.onActivationEvent);
    }

    /// The activation event was set (Windows, on its waiting thread): sets
    /// the flag and wakes the loop, as the signal handler does.
    fn onActivationEvent() void {
        mod.App.shared().activation_requested.store(true, .release);
        events.RunLoop.main.wake(.window);
    }

    /// The activation event's name for a lock: `event_prefix`, the lock's
    /// file name (letters, lowercased, digits, `-`, `.`, `_`; anything else
    /// `_`, at most `max_event_stem` bytes) and a hash of its whole path,
    /// case and separators folded as Windows folds a path, so one lock
    /// spelled two ways is one event and two folders' locks of one name are
    /// two. Never a `\` past the namespace's, which a kernel object's name
    /// may not hold.
    ///
    /// - `buffer`: where the name is written.
    /// - `path`: the lock's path.
    /// - Returns: the name, ASCII, in `buffer`.
    fn eventName(buffer: *[max_event_name]u8, path: []const u8) []const u8 {
        const stem_start = if (std.mem.findLastAny(u8, path, "/\\")) |separator| separator + 1 else 0;
        const stem = path[stem_start..];
        var hash = std.hash.Fnv1a_64.init();
        for (path) |character| hash.update(&.{if (character == '/') '\\' else std.ascii.toLower(character)});
        @memcpy(buffer[0..event_prefix.len], event_prefix);
        var length: usize = event_prefix.len;
        for (stem[0..@min(stem.len, max_event_stem)]) |character| {
            const safe = std.ascii.isAlphanumeric(character) or character == '-' or character == '.' or character == '_';
            buffer[length] = if (safe) std.ascii.toLower(character) else '_';
            length += 1;
        }
        const tail = std.mem.print(buffer[length..], "-{x:0>16}", .{hash.final()}) catch unreachable;
        return buffer[0 .. length + tail.len];
    }

    /// Widens an ASCII name to UTF-16, NUL-terminated, as Windows' `W` calls take it.
    ///
    /// - `buffer`: where the name is written.
    /// - `name`: the name, ASCII, at most `max_event_name` bytes.
    /// - Returns: the name, in `buffer`.
    fn widen(buffer: *[max_event_name:0]u16, name: []const u8) [:0]const u16 {
        for (name, 0..) |character, index| buffer[index] = character;
        buffer[name.len] = 0;
        return buffer[0..name.len :0];
    }

    /// Catches `activation_signal` (POSIX), setting `App.activation_requested`
    /// and waking the loop through the `SignalPipe`. A system call the signal
    /// lands in restarts (`SA_RESTART`) rather than failing with `EINTR` in
    /// code that does not retry (C libraries).
    fn catchActivation() void {
        if (mod.os_tag == .windows) return;
        mod.SignalPipe.open();
        // std.Io catches no signals, so the handler goes in through std.posix (ZIGSTYLE B.4.c).
        const action: std.posix.Sigaction = .{ .handler = .{ .handler = Self.onActivationSignal }, .mask = std.posix.sigemptyset(), .flags = std.posix.SA.RESTART };
        std.posix.sigaction(activation_signal, &action, null);
    }

    /// The signal handler: sets the flag and wakes the loop through the
    /// `SignalPipe`, both safe in a handler (an atomic store, `write`).
    ///
    /// - `signal`: the signal caught.
    fn onActivationSignal(signal: std.posix.SIG) callconv(.c) void {
        _ = signal;
        mod.App.shared().activation_requested.store(true, .release);
        mod.SignalPipe.notify();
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
    const victim = try temporary.dir.readFileAlloc(io, "victim", allocator, std.Io.Limit.limited(64));
    defer allocator.free(victim);
    try std.testing.expectEqualStrings("keep me", victim);

    var held = try AppInstance.init(allocator, io, directory, "held");
    defer held.deinit();
    try std.testing.expectEqual(AppInstanceClaim.claimed, held.claim());
    held.release();
    const left = try temporary.dir.readFileAlloc(io, "held.lock", allocator, std.Io.Limit.limited(64));
    defer allocator.free(left);
    try std.testing.expectEqualStrings("", left);
}

test "app instance activating a gone process does nothing" {
    // No process has an id this large on macOS or Linux.
    AppInstance.activate(99999999);
    AppInstance.activate(0);
}

test "app instance names its activation event for its lock, safely" {
    var buffer: [AppInstance.max_event_name]u8 = undefined;
    const name = AppInstance.eventName(&buffer, "C:\\Users\\Me\\AppData\\Local\\Temp/ziggui-gallery.lock");
    try std.testing.expect(std.mem.startsWith(u8, name, "Local\\ziggui-activation-ziggui-gallery.lock-"));
    // One backslash, the namespace's; ASCII; a 16-digit hash at the end.
    try std.testing.expectEqual(@as(usize, 1), std.mem.count(u8, name, "\\"));
    for (name) |character| try std.testing.expect(std.ascii.isPrint(character));
    try std.testing.expectEqual(@as(usize, AppInstance.event_prefix.len + "ziggui-gallery.lock".len + 17), name.len);
    // Case and separators fold, as Windows folds them; another folder is another event.
    var folded: [AppInstance.max_event_name]u8 = undefined;
    try std.testing.expectEqualStrings(name, AppInstance.eventName(&folded, "c:/users/me/appdata/local/temp\\ZIGGUI-GALLERY.LOCK"));
    var other: [AppInstance.max_event_name]u8 = undefined;
    try std.testing.expect(!std.mem.eql(u8, name, AppInstance.eventName(&other, "D:\\Temp\\ziggui-gallery.lock")));
    // Anything but letters, digits, '-', '.' and '_' becomes '_'; a long name is cut.
    var odd: [AppInstance.max_event_name]u8 = undefined;
    try std.testing.expect(std.mem.startsWith(u8, AppInstance.eventName(&odd, "/tmp/My App é:1.lock"), "Local\\ziggui-activation-my_app____1.lock-"));
    var long: [AppInstance.max_event_name]u8 = undefined;
    const stem: [200]u8 = @splat('a');
    try std.testing.expectEqual(@as(usize, AppInstance.event_prefix.len + AppInstance.max_event_stem + 17), AppInstance.eventName(&long, &stem).len);
    // Widened for Windows' calls, NUL-terminated.
    var wide: [AppInstance.max_event_name:0]u16 = undefined;
    const widened = AppInstance.widen(&wide, name);
    try std.testing.expectEqual(name.len, widened.len);
    try std.testing.expectEqual(@as(u16, 'L'), widened[0]);
    try std.testing.expectEqual(@as(u16, 0), widened.ptr[widened.len]);
}

test "app instance: another launch's activation reaches the running copy" {
    // macOS would also ask AppKit to activate this test process.
    if (comptime mod.os_tag != .windows and mod.os_tag != .linux) return error.SkipZigTest;
    const allocator = std.testing.allocator;
    const io = std.testing.io;
    var temporary = std.testing.tmpDir(.{});
    defer temporary.cleanup();
    const directory = try temporary.dir.realPathFileAlloc(io, ".", allocator);
    defer allocator.free(directory);

    var running = try AppInstance.init(allocator, io, directory, "activated");
    defer running.deinit();
    try std.testing.expectEqual(AppInstanceClaim.claimed, running.claim());
    var launch = try AppInstance.init(allocator, io, directory, "activated");
    defer launch.deinit();
    const found = launch.claim();
    try std.testing.expect(found == .running);

    const app = mod.App.shared();
    _ = app.takeActivationRequest();
    launch.activateRunning(found.running);
    var tries: usize = 0;
    while (!app.takeActivationRequest()) : (tries += 1) {
        if (tries > 2000) return error.Timeout;
        try std.testing.io.sleep(std.Io.Duration.fromMilliseconds(1), .awake);
    }
}
