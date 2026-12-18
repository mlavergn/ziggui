//! The platform capture a `CaptureSession` drives and `CaptureSource.list`
//! asks, as function pointers: the SDL runtime installs its own
//! (AVFoundation on macOS) as its loop starts, so the views stay free of any
//! platform code, and tests install a fake.

const std = @import("std");
const log = std.log.scoped(.ziggui_capture_backend);
const mod = @import("module.zig");

/// What a capture session is doing.
pub const CaptureState = enum {
    const Self = @This();

    /// No source is started.
    idle,
    /// Started, its first frame not shown yet (the platform may be asking
    /// for permission).
    starting,
    /// Frames are coming.
    running,
    /// It ran and stopped on its own: the source was unplugged, or another
    /// app took it.
    interrupted,
    /// The platform refused the source (`CaptureObservation.failure` says why).
    failed,
    /// The person turned camera access off for the app (macOS: System
    /// Settings › Privacy & Security › Camera).
    permissionDenied,
    /// No capture on this platform, headless or in tests without a fake.
    unsupported,
};

/// One sample of a capture session (`CaptureSession.observe`).
pub const CaptureObservation = struct {
    const Self = @This();

    /// What the session is doing.
    state: CaptureState = .idle,
    /// The source's picture, in pixels; 0 until it runs. A phone's screen
    /// turns from portrait to landscape here as it rotates.
    width: u32 = 0,
    /// The picture's height, in pixels; 0 until it runs.
    height: u32 = 0,
    /// Why it failed, for a person; empty otherwise. Points into the
    /// platform session and stays valid until the next observation.
    failure: []const u8 = "",
};

/// One platform's capture operations. Every function runs on the UI thread;
/// the session functions take the native handle `create` returned.
pub const CaptureBackend = struct {
    const Self = @This();

    /// The platform's capture, for a system report ("AVFoundation").
    name: []const u8 = "",

    /// Lists the sources there are now.
    ///
    /// - `allocator`: owns the list and its strings.
    /// - `options`: what to include (screens).
    /// - Returns: the sources; propagates allocation failure.
    list: *const fn (allocator: std.mem.Allocator, options: mod.CaptureSourceOptions) std.mem.Allocator.Error![]mod.CaptureSource,

    /// Starts capturing the source whose id is `id`, or returns null when it
    /// cannot (the session then reports `.failed` with `failure`).
    ///
    /// - `id`: the source's `CaptureSource.id`.
    /// - `audio`: whether its sound plays too, where it has any.
    /// - `failure`: set, on null, to why, for a person: static text ("The
    ///   source is not connected.", "…in use by another app…").
    /// - Returns: the native session, or null.
    create: *const fn (id: [:0]const u8, audio: bool, failure: *[]const u8) ?*anyopaque,

    /// Stops the session, takes its picture off screen and frees it.
    ///
    /// - `handle`: the native session.
    destroy: *const fn (handle: *anyopaque) void,

    /// Mutes or unmutes the source's sound.
    ///
    /// - `handle`: the native session.
    /// - `muted`: whether it is muted.
    set_muted: *const fn (handle: *anyopaque, muted: bool) void,

    /// Samples the session's state.
    ///
    /// - `handle`: the native session.
    /// - Returns: the sample.
    observe: *const fn (handle: *anyopaque) CaptureObservation,

    /// The platform view showing the picture (an `NSView` on macOS), placed
    /// by `NativeView`; null where the platform has none.
    ///
    /// - `handle`: the native session.
    /// - Returns: the view, owned by the session.
    view: *const fn (handle: *anyopaque) ?*anyopaque,
};

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    // Nothing here does I/O to trace.
    _ = log;
}
