//! Picks this OS's capture at compile time and installs it for
//! `CaptureSession` and `CaptureSource` as the event loop starts:
//! AVFoundation's cameras and device screens on macOS. Elsewhere there is
//! none yet: apps list no sources and their sessions report `.unsupported`.

const std = @import("std");
const log = std.log.scoped(.ziggui_system_capture_backend);
const sdl = @import("../module.zig");
const views = @import("views");

/// This OS's capture, as the event loop installs it.
pub const SystemCaptureBackend = struct {
    const Self = @This();

    /// The platform's capture, or null where there is none yet.
    const platform: ?*const views.CaptureBackend = switch (sdl.os_tag) {
        .macos => &sdl.macos.AvFoundationCapture.backend,
        else => null,
    };

    /// Installs this OS's capture as the one sessions and sources use.
    pub fn install() void {
        views.CaptureSession.setBackend(platform);
    }

    /// Uninstalls it; the loop calls this as it ends. Sessions started
    /// before keep working (and stopping) through their own backend.
    pub fn uninstall() void {
        views.CaptureSession.setBackend(null);
    }
};

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    // Nothing here does I/O to trace.
    _ = log;
}
