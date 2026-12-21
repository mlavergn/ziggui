//! A capture session's live picture in the view tree (AVFoundation's
//! `AVCaptureVideoPreviewLayer`).

// View constructors are PascalCase functions, as in SwiftUI.
// zlint-disable case-convention

const std = @import("std");
const log = std.log.scoped(.ziggui_capture_preview);
const mod = @import("module.zig");
const views = @import("../module.zig");

/// Shows `session`'s live picture, aspect-fit on black. It fills what it is
/// offered (size it with `.frame`). On macOS the picture is the platform's
/// preview layer, placed over the window's surface as a `NativeView` is, so
/// ziggui draws nothing over it; headless, or while the session is idle, it
/// is a placeholder frame with a camera glyph. While a source is started it
/// samples the session every `CaptureSession.refresh_interval_ms` (`observe`),
/// so a source unplugged or rotated shows in `session.sample` without an
/// event; idle, it asks for no frames at all.
///
/// - `session`: the session; it must outlive the frame.
/// - Returns: the view.
pub fn CapturePreview(session: *mod.CaptureSession) views.View {
    if (session.handle == null) return CapturePreviewContent.picture(session);
    return views.TimelineView(.{ .periodic = .{ .by_ms = mod.CaptureSession.refresh_interval_ms } }, mod.CaptureSession, session, CapturePreviewContent.sampled);
}

/// `CapturePreview`'s helpers.
const CapturePreviewContent = struct {
    const Self = @This();

    /// The preview for a timeline entry: the session sampled, then its picture.
    ///
    /// - `session`: the session.
    /// - `timeline`: the entry (unused: the sample is what changes).
    /// - Returns: the view.
    fn sampled(session: *mod.CaptureSession, timeline: views.TimelineContext) views.View {
        _ = timeline;
        _ = session.observe();
        return Self.picture(session);
    }

    /// The session's platform view, or the camera placeholder without one.
    ///
    /// - `session`: the session.
    /// - Returns: the view.
    fn picture(session: *const mod.CaptureSession) views.View {
        return .{ .kind = .{ .nativeView = .{ .handle = session.nativeView(), .placeholder = .camera } } };
    }
};

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    // Nothing here does I/O to trace.
    _ = log;
}

test "CapturePreview is a camera placeholder while its session is idle" {
    var session = mod.CaptureSession.init(std.testing.allocator);
    defer session.deinit();
    const view = CapturePreview(&session);
    try std.testing.expect(view.kind.nativeView.handle == null);
    try std.testing.expectEqual(.camera, view.kind.nativeView.placeholder);
}

test "an idle CapturePreview asks for no frames" {
    var session = mod.CaptureSession.init(std.testing.allocator);
    defer session.deinit();
    const clock = views.FrameClock.shared();
    _ = clock.beginFrame(1_000);
    defer _ = clock.beginFrame(0);
    const idle = CapturePreview(&session);
    try std.testing.expect(idle.kind.nativeView.handle == null);
    try std.testing.expectEqual(@as(?u64, null), clock.earliestFrame());
}
