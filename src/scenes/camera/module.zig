//! Camera control: the gestures that move a scene's point of view.

const std = @import("std");
const log = std.log.scoped(.ziggui_camera_module);

/// Orbits and zooms a scene's point of view about its camera target.
pub const SceneCameraControl = @import("scene_camera_control.zig").SceneCameraControl;

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    // Nothing here does I/O to trace.
    _ = log;
}
