//! How a second launch brings the running copy forward on Windows
//! (`AppInstance`), which has no signal to send: a named, auto-reset event
//! the running copy waits on, and the second launch sets, beside a named
//! mapping holding the running copy's process id, which the second launch
//! lets take the foreground.

const std = @import("std");
const log = std.log.scoped(.ziggui_activation_event);
const mod = @import("module.zig");
const sdl = @import("../module.zig");

/// A kernel object's handle.
const HANDLE = ?*anyopaque;

/// Win32's `SECURITY_ATTRIBUTES`.
const SECURITY_ATTRIBUTES = extern struct {
    const Self = @This();

    /// `nLength`.
    nLength: u32 = @sizeOf(SECURITY_ATTRIBUTES),
    /// `lpSecurityDescriptor`.
    lpSecurityDescriptor: ?*anyopaque = null,
    /// `bInheritHandle`.
    bInheritHandle: i32 = 0,
};

/// The running copy's end of a named activation event (Windows): the event,
/// a mapping publishing the running copy's process id, and a thread waiting
/// on the event, which runs a callback each time another launch sets it
/// (`signal`). The event is auto-reset, so each set is one callback, and at
/// most one runs each `min_interval_ms`. The name is the caller's, in the
/// session's own namespace (`Local\`), and both objects are made with
/// `security_descriptor`, so only the user who made them reaches them. Both
/// must be new: one that already exists was made by some other process
/// (`signal` only opens them), so the copy does not listen rather than
/// trust it.
pub const ActivationEvent = struct {
    const Self = @This();

    /// The longest name of either object, in UTF-16 units: an event name
    /// (`AppInstance` makes them up to 128) and `mapping_suffix`.
    const max_name = 160;
    /// What the process mapping's name adds to the event's.
    const mapping_suffix = "-process";
    /// The security descriptor both objects are made with, in SDDL: a
    /// protected DACL (`D:P`, nothing inherited) granting all access (`GA`)
    /// to the object's owner (`OW`, OWNER RIGHTS: the user who made it, or
    /// Administrators for a copy running elevated) and to SYSTEM (`SY`),
    /// and to nobody else, not another account's process in the same
    /// session. A copy running elevated is then reached only by a launch
    /// running elevated too.
    const security_descriptor = "D:P(A;;GA;;;OW)(A;;GA;;;SY)";
    /// `SDDL_REVISION_1`.
    const sddl_revision_1: u32 = 1;
    /// `ERROR_ALREADY_EXISTS`: a named object was opened, not made.
    const error_already_exists: u32 = 183;
    /// `EVENT_MODIFY_STATE`: the right `SetEvent` needs, all `signal` asks for.
    const event_modify_state: u32 = 0x0002;
    /// `FILE_MAP_WRITE`: a view the running copy writes its id through.
    const file_map_write: u32 = 0x0002;
    /// `FILE_MAP_READ`: a view `signal` reads the id through, all it asks for.
    const file_map_read: u32 = 0x0004;
    /// `PAGE_READWRITE`: the mapping's pages.
    const page_read_write: u32 = 0x04;
    /// `INVALID_HANDLE_VALUE`: a mapping backed by the paging file, not a file.
    const invalid_handle_value: HANDLE = @ptrFromInt(std.math.maxInt(usize));
    /// `WAIT_OBJECT_0`: the first handle of a wait was set.
    const wait_object_0: u32 = 0;
    /// `WAIT_TIMEOUT`: a wait's time ran out.
    const wait_timeout: u32 = 0x0102;
    /// `INFINITE`: a wait with no time limit.
    const infinite: u32 = 0xFFFF_FFFF;
    /// The least time between two callbacks, in milliseconds: a backstop,
    /// so a process setting the event over and over wakes the loop a few
    /// times a second, never in a tight loop.
    const min_interval_ms: u32 = 250;

    /// `CreateEventW`.
    extern "kernel32" fn CreateEventW(attributes: ?*const SECURITY_ATTRIBUTES, manual_reset: i32, initial_state: i32, name: ?[*:0]const u16) callconv(.winapi) HANDLE;
    /// `OpenEventW`.
    extern "kernel32" fn OpenEventW(access: u32, inherit: i32, name: [*:0]const u16) callconv(.winapi) HANDLE;
    /// `SetEvent`.
    extern "kernel32" fn SetEvent(event: HANDLE) callconv(.winapi) i32;
    /// `WaitForMultipleObjects`.
    extern "kernel32" fn WaitForMultipleObjects(count: u32, handles: [*]const HANDLE, wait_all: i32, milliseconds: u32) callconv(.winapi) u32;
    /// `WaitForSingleObject`.
    extern "kernel32" fn WaitForSingleObject(handle: HANDLE, milliseconds: u32) callconv(.winapi) u32;
    /// `CloseHandle`.
    extern "kernel32" fn CloseHandle(handle: HANDLE) callconv(.winapi) i32;
    /// `CreateFileMappingW`.
    extern "kernel32" fn CreateFileMappingW(file: HANDLE, attributes: ?*const SECURITY_ATTRIBUTES, protect: u32, maximum_size_high: u32, maximum_size_low: u32, name: ?[*:0]const u16) callconv(.winapi) HANDLE;
    /// `OpenFileMappingW`.
    extern "kernel32" fn OpenFileMappingW(access: u32, inherit: i32, name: [*:0]const u16) callconv(.winapi) HANDLE;
    /// `MapViewOfFile`.
    extern "kernel32" fn MapViewOfFile(mapping: HANDLE, access: u32, offset_high: u32, offset_low: u32, bytes: usize) callconv(.winapi) ?*anyopaque;
    /// `UnmapViewOfFile`.
    extern "kernel32" fn UnmapViewOfFile(base: ?*const anyopaque) callconv(.winapi) i32;
    /// `GetCurrentProcessId`.
    extern "kernel32" fn GetCurrentProcessId() callconv(.winapi) u32;
    /// `SetLastError`.
    extern "kernel32" fn SetLastError(code: u32) callconv(.winapi) void;
    /// `LocalFree`.
    extern "kernel32" fn LocalFree(memory: ?*anyopaque) callconv(.winapi) ?*anyopaque;
    /// `ConvertStringSecurityDescriptorToSecurityDescriptorW`.
    extern "advapi32" fn ConvertStringSecurityDescriptorToSecurityDescriptorW(string_descriptor: [*:0]const u16, revision: u32, descriptor: *?*anyopaque, descriptor_size: ?*u32) callconv(.winapi) i32;
    /// `AllowSetForegroundWindow`.
    extern "user32" fn AllowSetForegroundWindow(process_id: u32) callconv(.winapi) i32;

    /// The named event another launch sets.
    wanted: HANDLE = null,
    /// The named mapping holding this process's id, which another launch reads.
    process_mapping: HANDLE = null,
    /// The unnamed event `close` sets, ending the thread.
    stop: HANDLE = null,
    /// The thread waiting on both events.
    thread: ?std.Thread = null,

    /// Makes the named event and the process mapping, both new and only the
    /// user's (`security_descriptor`), writes this process's id in the
    /// mapping, and starts the thread waiting on the event. Either object
    /// found already made, by some other process, is refused, logged: the
    /// app runs on, and another launch cannot bring it forward.
    ///
    /// - `name`: the event's name, `Local\`-prefixed, at most
    ///   `max_name - mapping_suffix.len` units.
    /// - `on_set`: what runs, on the waiting thread, each time the event is set.
    /// - Returns: the listening end, or null when Windows refused a step (logged).
    pub fn listen(name: [:0]const u16, on_set: *const fn () void) ?Self {
        log.debug("{s}:{d} :: {s}", .{ @src().file, @src().line, @src().fn_name });
        var mapping_buffer: [max_name:0]u16 = undefined;
        const mapping_name = Self.mappingName(&mapping_buffer, name) orelse {
            log.warn("the activation event's name is too long: another launch cannot bring this one forward", .{});
            return null;
        };
        var descriptor: ?*anyopaque = null;
        if (ConvertStringSecurityDescriptorToSecurityDescriptorW(std.unicode.utf8ToUtf16LeStringLiteral(security_descriptor), sddl_revision_1, &descriptor, null) == 0) {
            log.warn("no activation security descriptor [{d}]: another launch cannot bring this one forward", .{mod.Win32.GetLastError()});
            return null;
        }
        defer _ = LocalFree(descriptor);
        const attributes: SECURITY_ATTRIBUTES = .{ .lpSecurityDescriptor = descriptor };
        var self = Self{};
        // Cleared first, so `madeHere` reads only what each call set.
        SetLastError(0);
        self.wanted = Self.madeHere(CreateEventW(&attributes, 0, 0, name.ptr), "activation event") orelse return null;
        SetLastError(0);
        self.process_mapping = Self.madeHere(CreateFileMappingW(invalid_handle_value, &attributes, page_read_write, 0, @sizeOf(u32), mapping_name.ptr), "activation process mapping") orelse {
            self.closeHandles();
            return null;
        };
        if (!Self.publishProcess(self.process_mapping)) {
            self.closeHandles();
            return null;
        }
        self.stop = CreateEventW(null, 1, 0, null) orelse {
            log.warn("no activation stop event [{d}]: another launch cannot bring this one forward", .{mod.Win32.GetLastError()});
            self.closeHandles();
            return null;
        };
        self.thread = std.Thread.spawn(.{}, Self.wait, .{ self.wanted, self.stop, on_set }) catch |err| {
            log.warn("no activation thread [{t}]: another launch cannot bring this one forward", .{err});
            self.closeHandles();
            return null;
        };
        return self;
    }

    /// Ends the thread and lets the events and the mapping go, in the
    /// reverse of the order `listen` made them; the names are free once no
    /// launch holds them open.
    ///
    /// - `self`: the listening end.
    pub fn close(self: *Self) void {
        log.debug("{s}:{d} :: {s}", .{ @src().file, @src().line, @src().fn_name });
        if (self.thread) |thread| {
            _ = SetEvent(self.stop);
            thread.join();
            self.thread = null;
        }
        self.closeHandles();
    }

    /// Sets the running copy's event, letting that copy alone take the
    /// foreground first (`AllowSetForegroundWindow` with the id its mapping
    /// holds): this launch, just started by the person, may; the running
    /// copy, asked from the background, may not on its own. Without the id
    /// no process is let (logged), never every one.
    ///
    /// - `name`: the event's name, as the running copy made it.
    /// - Returns: true when the event was set; false when there is none
    ///   (the running copy has not made it yet, or is gone), logged.
    pub fn signal(name: [:0]const u16) bool {
        const event = OpenEventW(event_modify_state, 0, name.ptr) orelse {
            log.info("no activation event to set [{d}]", .{mod.Win32.GetLastError()});
            return false;
        };
        defer _ = CloseHandle(event);
        if (Self.runningProcess(name)) |process_id| {
            if (AllowSetForegroundWindow(process_id) == 0) log.info("the running copy may not take the foreground [{d}]", .{mod.Win32.GetLastError()});
        } else log.info("the running copy may not take the foreground: its process id is unknown", .{});
        if (SetEvent(event) == 0) {
            log.info("the activation event was not set [{d}]", .{mod.Win32.GetLastError()});
            return false;
        }
        return true;
    }

    /// The process mapping's name for an event's: the event's and `mapping_suffix`.
    ///
    /// - `buffer`: where the name is written.
    /// - `name`: the event's name.
    /// - Returns: the name, in `buffer`; null when it would not fit.
    fn mappingName(buffer: *[max_name:0]u16, name: []const u16) ?[:0]const u16 {
        const suffix = std.unicode.utf8ToUtf16LeStringLiteral(mapping_suffix);
        if (name.len + suffix.len > max_name) return null;
        @memcpy(buffer[0..name.len], name);
        @memcpy(buffer[name.len..][0..suffix.len], suffix);
        buffer[name.len + suffix.len] = 0;
        return buffer[0 .. name.len + suffix.len :0];
    }

    /// The running copy's process id, from its mapping.
    ///
    /// - `name`: the event's name, as the running copy made it.
    /// - Returns: the id; null when there is no mapping to read, or it holds none (logged).
    fn runningProcess(name: [:0]const u16) ?u32 {
        var buffer: [max_name:0]u16 = undefined;
        const mapping_name = Self.mappingName(&buffer, name) orelse return null;
        const mapping = OpenFileMappingW(file_map_read, 0, mapping_name.ptr) orelse {
            log.info("no activation process mapping [{d}]", .{mod.Win32.GetLastError()});
            return null;
        };
        defer _ = CloseHandle(mapping);
        const view = MapViewOfFile(mapping, file_map_read, 0, 0, @sizeOf(u32)) orelse {
            log.info("the activation process mapping was not read [{d}]", .{mod.Win32.GetLastError()});
            return null;
        };
        defer _ = UnmapViewOfFile(view);
        const slot: *align(1) const u32 = @ptrCast(view);
        const process_id = slot.*;
        return if (process_id != 0) process_id else null;
    }

    /// Writes this process's id in its mapping.
    ///
    /// - `mapping`: the process mapping, just made.
    /// - Returns: false when it could not be written (logged).
    fn publishProcess(mapping: HANDLE) bool {
        const view = MapViewOfFile(mapping, file_map_write, 0, 0, @sizeOf(u32)) orelse {
            log.warn("the activation process mapping was not written [{d}]: another launch cannot bring this one forward", .{mod.Win32.GetLastError()});
            return false;
        };
        defer _ = UnmapViewOfFile(view);
        const slot: *align(1) u32 = @ptrCast(view);
        slot.* = GetCurrentProcessId();
        return true;
    }

    /// Takes a named object `listen` just asked to make, only when this call
    /// made it: one that already existed (`ERROR_ALREADY_EXISTS`) is some
    /// other process's, and is let go. Read right after the call that made
    /// the handle, before any other call sets the thread's last error.
    ///
    /// - `handle`: what the call returned.
    /// - `what`: what the logs call it.
    /// - Returns: the handle, or null when there is none or it was not made here (logged).
    fn madeHere(handle: HANDLE, what: []const u8) HANDLE {
        const last_error = mod.Win32.GetLastError();
        const made = handle orelse {
            log.warn("no {s} [{d}]: another launch cannot bring this one forward", .{ what, last_error });
            return null;
        };
        if (last_error != error_already_exists) return made;
        _ = CloseHandle(made);
        log.warn("the {s} was made by another process: another launch cannot bring this one forward", .{what});
        return null;
    }

    /// The waiting thread: runs `on_set` each time the named event is set,
    /// at most once each `min_interval_ms`, until the stop event is or the
    /// wait fails.
    ///
    /// - `wanted`: the named event.
    /// - `stop`: the stop event.
    /// - `on_set`: what runs each time.
    fn wait(wanted: HANDLE, stop: HANDLE, on_set: *const fn () void) void {
        const handles = [_]HANDLE{ wanted, stop };
        while (true) {
            const woken = WaitForMultipleObjects(handles.len, &handles, 0, infinite);
            if (woken == wait_object_0) {
                on_set();
                // The pause hears the stop event, so `close` never waits it out.
                const paused = WaitForSingleObject(stop, min_interval_ms);
                if (paused == wait_timeout) continue;
                if (paused != wait_object_0) log.warn("the activation wait ended [{d}]", .{mod.Win32.GetLastError()});
                return;
            }
            if (woken != wait_object_0 + 1) log.warn("the activation wait ended [{d}]", .{mod.Win32.GetLastError()});
            return;
        }
    }

    /// Closes whichever handles are open, the last made first.
    ///
    /// - `self`: the listening end.
    fn closeHandles(self: *Self) void {
        if (self.stop) |handle| _ = CloseHandle(handle);
        if (self.process_mapping) |handle| _ = CloseHandle(handle);
        if (self.wanted) |handle| _ = CloseHandle(handle);
        self.stop = null;
        self.process_mapping = null;
        self.wanted = null;
    }
};

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
}

test "activation event: a set runs the callback, once a set, and close ends the thread" {
    if (comptime sdl.os_tag != .windows) return error.SkipZigTest;
    const Count = struct {
        const Self = @This();

        /// How many times the callback ran.
        var sets = std.atomic.Value(u32).init(0);

        /// The callback: counts a run.
        fn bump() void {
            _ = sets.fetchAdd(1, .acq_rel);
        }
    };
    const name = std.unicode.utf8ToUtf16LeStringLiteral("Local\\ziggui-activation-event-test");
    var listening = ActivationEvent.listen(name, Count.bump) orelse return error.NoEvent;
    defer listening.close();
    try std.testing.expect(ActivationEvent.signal(name));
    var tries: usize = 0;
    while (Count.sets.load(.acquire) == 0) : (tries += 1) {
        if (tries > 2000) return error.Timeout;
        try std.testing.io.sleep(std.Io.Duration.fromMilliseconds(1), .awake);
    }
    try std.testing.expectEqual(@as(u32, 1), Count.sets.load(.acquire));
    // A name no copy made is no event to set.
    try std.testing.expect(!ActivationEvent.signal(std.unicode.utf8ToUtf16LeStringLiteral("Local\\ziggui-activation-event-none")));
}

test "activation event publishes this process's id for another launch to read" {
    if (comptime sdl.os_tag != .windows) return error.SkipZigTest;
    const Ignore = struct {
        const Self = @This();

        /// The callback: does nothing.
        fn ignore() void {}
    };
    const name = std.unicode.utf8ToUtf16LeStringLiteral("Local\\ziggui-activation-event-process-test");
    var listening = ActivationEvent.listen(name, Ignore.ignore) orelse return error.NoEvent;
    defer listening.close();
    try std.testing.expectEqual(@as(?u32, ActivationEvent.GetCurrentProcessId()), ActivationEvent.runningProcess(name));
}

test "activation event refuses an event another process made first" {
    if (comptime sdl.os_tag != .windows) return error.SkipZigTest;
    const Ignore = struct {
        const Self = @This();

        /// The callback: does nothing.
        fn ignore() void {}
    };
    const name = std.unicode.utf8ToUtf16LeStringLiteral("Local\\ziggui-activation-event-squatted-test");
    // A squatter's event, manual-reset and set: a listener would fire for ever.
    const squatted = ActivationEvent.CreateEventW(null, 1, 1, name.ptr) orelse return error.NoEvent;
    defer _ = ActivationEvent.CloseHandle(squatted);
    try std.testing.expect(ActivationEvent.listen(name, Ignore.ignore) == null);
}

test "activation event names its process mapping after the event" {
    var buffer: [ActivationEvent.max_name:0]u16 = undefined;
    const name = ActivationEvent.mappingName(&buffer, std.unicode.utf8ToUtf16LeStringLiteral("Local\\ziggui-activation-x")) orelse return error.TooLong;
    try std.testing.expectEqualSlices(u16, std.unicode.utf8ToUtf16LeStringLiteral("Local\\ziggui-activation-x-process"), name);
    try std.testing.expectEqual(@as(u16, 0), name.ptr[name.len]);
    // A name with no room for the suffix is refused, never cut.
    const long: [ActivationEvent.max_name]u16 = @splat('a');
    try std.testing.expect(ActivationEvent.mappingName(&buffer, &long) == null);
}
