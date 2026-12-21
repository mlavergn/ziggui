//! A live capture of one camera or screen, modeled on AVFoundation's
//! `AVCaptureSession`: started on a `CaptureSource`, sampled, muted, and its
//! picture shown by a `CapturePreview`. The platform capture behind it comes
//! from the installed `CaptureBackend`.

const std = @import("std");
const log = std.log.scoped(.ziggui_capture_session);
const mod = @import("module.zig");
const views = @import("../module.zig");
const events = @import("events");

/// How `CaptureSession.start` starts.
pub const CaptureStartOptions = struct {
    const Self = @This();

    /// Play the source's sound on this machine too, where it has any (a
    /// phone's screen does; a camera's microphone is not played).
    audio: bool = false,
};

/// A capture session the app owns, like a `Player`: its address must stay
/// put while views show it. Call it from the UI thread.
pub const CaptureSession = struct {
    const Self = @This();

    /// How often a `CapturePreview` samples its session while shown, in
    /// milliseconds, so a source unplugged or rotated is seen without an
    /// event.
    pub const refresh_interval_ms: u64 = 500;

    /// The backend sessions are made with and sources listed by, installed
    /// by the SDL runtime as its loop starts; null headless and in tests,
    /// unless a test installs one.
    var installed_backend: ?*const mod.CaptureBackend = null;

    /// Allocator for the source's id; outlives the value.
    allocator: std.mem.Allocator,
    /// The native session, while one is started.
    handle: ?*anyopaque = null,
    /// The backend the native session was made with.
    backend: ?*const mod.CaptureBackend = null,
    /// The started source's id, owned.
    source_id: ?[:0]u8 = null,
    /// Whether the sound is muted; kept across starts.
    muted: bool = false,
    /// The last sample (`observe`).
    sample: mod.CaptureObservation = .{},
    /// What it is doing, and each change (`statePublisher`).
    states: events.CurrentValueSubject(mod.CaptureState) = events.CurrentValueSubject(mod.CaptureState).init(.idle),
    /// Its place among the sessions sampled as the platform signals
    /// (`noteChanged`), once its publisher was asked for.
    followed: views.FollowedLink(Self) = .{},

    /// The sessions whose state is followed.
    var followed_sessions: views.FollowedList(Self, "followed", Self.resample) = .{};

    /// Constructs an idle session.
    ///
    /// - `allocator`: allocator for the source's id; must outlive the value.
    /// - Returns: the session.
    pub fn init(allocator: std.mem.Allocator) Self {
        log.debug("{s}:{d} :: {s}", .{ @src().file, @src().line, @src().fn_name });
        const self = Self{ .allocator = allocator };
        return self;
    }

    /// Stops the session and frees it.
    ///
    /// - `self`: the session.
    pub fn deinit(self: *Self) void {
        log.debug("{s}:{d} :: {s}", .{ @src().file, @src().line, @src().fn_name });
        followed_sessions.remove(self);
        self.stop();
        self.states.deinit();
    }

    /// Installs the backend sessions are made with and sources are listed
    /// by; the SDL runtime calls this as its loop starts and ends. A session
    /// keeps the backend it was started with.
    ///
    /// - `backend`: the platform's capture; null for none.
    pub fn setBackend(backend: ?*const mod.CaptureBackend) void {
        installed_backend = backend;
    }

    /// The installed backend, which `CaptureSource.list` asks.
    ///
    /// - Returns: the backend, or null headless and in tests.
    pub fn installedBackend() ?*const mod.CaptureBackend {
        return installed_backend;
    }

    /// Whether this platform can capture.
    ///
    /// - Returns: true with a backend installed.
    pub fn available() bool {
        return installed_backend != null;
    }

    /// Starts capturing the source whose id is `id`, stopping any source
    /// started before. Without a backend the session reports `.unsupported`;
    /// a source the platform cannot start reports `.failed`, its
    /// `CaptureObservation.failure` saying why (not connected, in use).
    ///
    /// - `self`: the session.
    /// - `id`: the source's `CaptureSource.id`; copied.
    /// - `options`: whether its sound plays.
    /// - Returns: nothing; propagates allocation failure.
    pub fn start(self: *Self, id: []const u8, options: CaptureStartOptions) std.mem.Allocator.Error!void {
        log.debug("{s}:{d} :: {s}", .{ @src().file, @src().line, @src().fn_name });
        self.stop();
        const copy = try self.allocator.dupeSentinel(u8, id, 0);
        self.source_id = copy;
        const backend = installed_backend orelse {
            self.sample = .{ .state = .unsupported };
            self.states.send(self.sample.state);
            return;
        };
        var failure: []const u8 = "The source cannot be captured.";
        const handle = backend.create(copy, options.audio, &failure) orelse {
            self.sample = .{ .state = .failed, .failure = failure };
            self.states.send(self.sample.state);
            return;
        };
        self.handle = handle;
        self.backend = backend;
        if (self.muted) backend.set_muted(handle, true);
        self.sample = .{ .state = .starting };
        self.states.send(self.sample.state);
    }

    /// Stops the session and takes its picture off screen; idle afterwards.
    ///
    /// - `self`: the session.
    pub fn stop(self: *Self) void {
        if (self.handle) |handle| self.backend.?.destroy(handle);
        if (self.source_id) |id| self.allocator.free(id);
        self.handle = null;
        self.backend = null;
        self.source_id = null;
        self.sample = .{};
        self.states.send(self.sample.state);
    }

    /// Mutes or unmutes the source's sound; kept for the next start.
    ///
    /// - `self`: the session.
    /// - `muted`: whether it is muted.
    pub fn setMuted(self: *Self, muted: bool) void {
        self.muted = muted;
        if (self.handle) |handle| self.backend.?.set_muted(handle, muted);
    }

    /// Whether the sound is muted.
    ///
    /// - `self`: the session.
    /// - Returns: true while muted.
    pub fn isMuted(self: *const Self) bool {
        return self.muted;
    }

    /// The started source's id.
    ///
    /// - `self`: the session.
    /// - Returns: the id, or null while idle.
    pub fn sourceId(self: *const Self) ?[]const u8 {
        return if (self.source_id) |id| id else null;
    }

    /// Samples the session now; the last sample stays in `sample`, and its
    /// state is sent when it changed (`statePublisher`).
    ///
    /// - `self`: the session.
    /// - Returns: the sample.
    pub fn observe(self: *Self) mod.CaptureObservation {
        if (self.handle) |handle| self.sample = self.backend.?.observe(handle);
        self.states.send(self.sample.state);
        return self.sample;
    }

    /// What the session is doing, then each change: starting, running,
    /// interrupted (unplugged, taken by another app), failed, refused access.
    /// Sent on the UI thread as the platform signals a change (`noteChanged`)
    /// and as the session is observed. The session is followed from the
    /// first call on, so keep it at a stable address from then.
    ///
    /// - `self`: the session.
    /// - Returns: the stream; `error.RuntimeClosed` with no runtime
    ///   (`ziggui.Rx`); `error.OutOfMemory`.
    pub fn statePublisher(self: *Self) error{ RuntimeClosed, OutOfMemory }!events.CurrentValueSubject(mod.CaptureState).Publisher {
        followed_sessions.add(self);
        return self.states.publisher();
    }

    /// Tells the sessions the platform's capture changed (a session started
    /// or stopped running), from any thread: the followed sessions are
    /// sampled on the UI thread at the next pass (a zigtask callback, which
    /// wakes the loop).
    pub fn noteChanged() void {
        followed_sessions.requestWalk();
    }

    /// The platform view showing the picture, for `CapturePreview`.
    ///
    /// - `self`: the session.
    /// - Returns: the view, or null while idle or where the platform has none.
    pub fn nativeView(self: *const Self) ?*anyopaque {
        const handle = self.handle orelse return null;
        return self.backend.?.view(handle);
    }

    /// Samples a followed session (`noteChanged`), on the UI thread.
    ///
    /// - `self`: the session.
    fn resample(self: *Self) void {
        _ = self.observe();
    }
};

// -----------------------------------------------------------------------------
// Unit Tests

/// A backend over one fake source, for the tests.
const FakeCapture = struct {
    const Self = @This();

    /// One native session.
    const Native = struct {
        const Self = @This();

        /// Whether its sound is muted.
        muted: bool = false,
        /// How many times it was sampled.
        observations: usize = 0,
    };

    /// The fake's capture.
    const backend: mod.CaptureBackend = .{
        .name = "Fake",
        .list = Self.list,
        .create = Self.create,
        .destroy = Self.destroy,
        .set_muted = Self.setMuted,
        .observe = Self.observeNative,
        .view = Self.view,
    };

    /// The one native session there can be.
    var native: Native = .{};
    /// Whether it is made.
    var live = false;
    /// What `view` hands out.
    var marker: u8 = 0;

    /// `CaptureBackend.list`: one iPhone screen, when screens are asked for.
    ///
    /// - `allocator`: owns the list and its strings.
    /// - `options`: what to include.
    /// - Returns: the sources; propagates allocation failure.
    fn list(allocator: std.mem.Allocator, options: mod.CaptureSourceOptions) std.mem.Allocator.Error![]mod.CaptureSource {
        if (!options.screens) return &.{};
        const sources = try allocator.alloc(mod.CaptureSource, 1);
        errdefer allocator.free(sources);
        const id = try allocator.dupe(u8, "screen-1");
        errdefer allocator.free(id);
        sources[0] = .{ .id = id, .name = try allocator.dupe(u8, "iPhone"), .kind = .screen };
        return sources;
    }

    /// `CaptureBackend.create`: the one native session, for the screen's id.
    ///
    /// - `id`: the source's id.
    /// - `audio`: whether its sound plays (ignored).
    /// - `failure`: set, on null, to why.
    /// - Returns: the native session, or null for any other id.
    fn create(id: [:0]const u8, audio: bool, failure: *[]const u8) ?*anyopaque {
        _ = audio;
        if (!std.mem.eql(u8, id, "screen-1")) {
            failure.* = "The source is not connected.";
            return null;
        }
        native = .{};
        live = true;
        return &native;
    }

    /// `CaptureBackend.destroy`: the native session is no longer made.
    ///
    /// - `handle`: the native session.
    fn destroy(handle: *anyopaque) void {
        _ = handle;
        live = false;
    }

    /// `CaptureBackend.set_muted`: notes the sound muted or not.
    ///
    /// - `handle`: the native session.
    /// - `muted`: whether it is muted.
    fn setMuted(handle: *anyopaque, muted: bool) void {
        const session: *Native = @ptrCast(@alignCast(handle));
        session.muted = muted;
    }

    /// `CaptureBackend.observe`: running in portrait, then turned to landscape.
    ///
    /// - `handle`: the native session.
    /// - Returns: the sample.
    fn observeNative(handle: *anyopaque) mod.CaptureObservation {
        const session: *Native = @ptrCast(@alignCast(handle));
        session.observations += 1;
        // Running in portrait, then turned to landscape.
        return if (session.observations < 3) .{ .state = .running, .width = 1284, .height = 2778 } else .{ .state = .running, .width = 2778, .height = 1284 };
    }

    /// `CaptureBackend.view`: a marker standing for the platform view.
    ///
    /// - `handle`: the native session.
    /// - Returns: the marker's address.
    fn view(handle: *anyopaque) ?*anyopaque {
        _ = handle;
        return &marker;
    }
};

test {
    std.testing.refAllDecls(@This());
}

test "capture session: unsupported without a backend" {
    var session = CaptureSession.init(std.testing.allocator);
    defer session.deinit();
    try std.testing.expect(!CaptureSession.available());
    try session.start("screen-1", .{});
    try std.testing.expectEqual(mod.CaptureState.unsupported, session.observe().state);
    try std.testing.expect(session.nativeView() == null);
}

test "capture session: starts, observes, mutes, stops" {
    CaptureSession.setBackend(&FakeCapture.backend);
    defer CaptureSession.setBackend(null);

    const sources = try mod.CaptureSource.list(std.testing.allocator, .{ .screens = true });
    defer mod.CaptureSource.free(std.testing.allocator, sources);
    try std.testing.expectEqual(1, sources.len);

    var session = CaptureSession.init(std.testing.allocator);
    defer session.deinit();
    session.setMuted(true);
    try session.start(sources[0].id, .{ .audio = true });
    try std.testing.expectEqual(mod.CaptureState.starting, session.sample.state);
    // Muted before it started: the new session starts muted.
    try std.testing.expect(FakeCapture.native.muted);
    try std.testing.expectEqualStrings("screen-1", session.sourceId().?);
    try std.testing.expect(session.nativeView() != null);

    const portrait = session.observe();
    try std.testing.expectEqual(mod.CaptureState.running, portrait.state);
    try std.testing.expect(portrait.height > portrait.width);
    _ = session.observe();
    const landscape = session.observe();
    try std.testing.expect(landscape.width > landscape.height);

    session.setMuted(false);
    try std.testing.expect(!FakeCapture.native.muted);
    session.stop();
    try std.testing.expect(!FakeCapture.live);
    try std.testing.expectEqual(mod.CaptureState.idle, session.observe().state);
    try std.testing.expect(!session.isMuted());
}

test "capture session: a source gone fails" {
    CaptureSession.setBackend(&FakeCapture.backend);
    defer CaptureSession.setBackend(null);

    var session = CaptureSession.init(std.testing.allocator);
    defer session.deinit();
    try session.start("unplugged", .{});
    const observation = session.observe();
    try std.testing.expectEqual(mod.CaptureState.failed, observation.state);
    try std.testing.expect(observation.failure.len != 0);
}
