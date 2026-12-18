//! The cameras and screens a `CaptureSession` can show, as AVFoundation's
//! `AVCaptureDevice` lists them: the installed `CaptureBackend` reports
//! them. With none installed (headless, in tests, or an OS whose backend is
//! not written yet) there are none.

const std = @import("std");
const log = std.log.scoped(.ziggui_capture_source);
const mod = @import("module.zig");

/// What a source captures.
pub const CaptureSourceKind = enum {
    const Self = @This();

    /// A camera: built in, on USB, or a phone's (Continuity Camera).
    camera,
    /// A device's screen: an iPhone or iPad on USB, as QuickTime shows it.
    screen,
};

/// What `CaptureSource.list` includes.
pub const CaptureSourceOptions = struct {
    const Self = @This();

    /// Include the screens of iPhones and iPads on USB. On macOS this turns on
    /// CoreMediaIO's screen capture devices for the process, as QuickTime
    /// does; they appear a moment later (up to a few seconds), so list again
    /// until the one wanted shows.
    screens: bool = false,
};

/// One camera or screen to capture.
pub const CaptureSource = struct {
    const Self = @This();

    /// The platform's identifier for it, for `CaptureSession.start`; stable
    /// while it stays connected.
    id: []const u8,
    /// Its name, as the system shows it: a device's screen is named as the
    /// device ("iPhone 12 Pro Max").
    name: []const u8,
    /// A camera or a screen.
    kind: CaptureSourceKind,

    /// Lists the sources now, probing the system.
    ///
    /// - `allocator`: owns the list and its strings: free them with `free`,
    ///   or with an arena all at once.
    /// - `options`: what to include.
    /// - Returns: the sources, none without a backend; propagates allocation failure.
    pub fn list(allocator: std.mem.Allocator, options: CaptureSourceOptions) std.mem.Allocator.Error![]Self {
        const backend = mod.CaptureSession.installedBackend() orelse return &.{};
        return backend.list(allocator, options);
    }

    /// Frees a list `list` made, and its strings.
    ///
    /// - `allocator`: the allocator `list` was given.
    /// - `sources`: the list.
    pub fn free(allocator: std.mem.Allocator, sources: []const Self) void {
        for (sources) |source| {
            allocator.free(source.id);
            allocator.free(source.name);
        }
        allocator.free(sources);
    }

    /// The source among `sources` of `kind` named exactly `name`.
    ///
    /// - `sources`: what `list` returned.
    /// - `kind`: a camera or a screen.
    /// - `name`: the name to match.
    /// - Returns: the one match; null when none, or when several share the
    ///   name, which the caller cannot tell apart.
    pub fn named(sources: []const Self, kind: CaptureSourceKind, name: []const u8) ?Self {
        var found: ?Self = null;
        for (sources) |source| {
            if (!source.isNamed(kind, name)) continue;
            if (found != null) return null;
            found = source;
        }
        return found;
    }

    /// How many sources among `sources` of `kind` are named exactly `name`.
    ///
    /// - `sources`: what `list` returned.
    /// - `kind`: a camera or a screen.
    /// - `name`: the name to match.
    /// - Returns: the count.
    pub fn countNamed(sources: []const Self, kind: CaptureSourceKind, name: []const u8) usize {
        var count: usize = 0;
        for (sources) |source| {
            if (source.isNamed(kind, name)) count += 1;
        }
        return count;
    }

    /// Whether this source is of `kind` and named exactly `name`.
    ///
    /// - `self`: the source.
    /// - `kind`: a camera or a screen.
    /// - `name`: the name to match.
    /// - Returns: true for a match.
    fn isNamed(self: *const Self, kind: CaptureSourceKind, name: []const u8) bool {
        return self.kind == kind and std.mem.eql(u8, self.name, name);
    }
};

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    // Nothing here does I/O to trace.
    _ = log;
}

test "capture sources: none without a backend, and a name finds one screen" {
    const none = try CaptureSource.list(std.testing.allocator, .{ .screens = true });
    try std.testing.expectEqual(0, none.len);

    const sources = [_]CaptureSource{
        .{ .id = "a", .name = "iPhone", .kind = .screen },
        .{ .id = "b", .name = "iPhone", .kind = .camera },
        .{ .id = "c", .name = "iPad", .kind = .screen },
        .{ .id = "d", .name = "iPad", .kind = .screen },
    };
    try std.testing.expectEqualStrings("a", CaptureSource.named(&sources, .screen, "iPhone").?.id);
    try std.testing.expectEqualStrings("b", CaptureSource.named(&sources, .camera, "iPhone").?.id);
    // Two screens share a name: neither can be told apart.
    try std.testing.expect(CaptureSource.named(&sources, .screen, "iPad") == null);
    try std.testing.expectEqual(2, CaptureSource.countNamed(&sources, .screen, "iPad"));
    try std.testing.expect(CaptureSource.named(&sources, .screen, "Mac") == null);
}
