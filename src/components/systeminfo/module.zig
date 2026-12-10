//! The system-info component: a `SystemReport` as columned forms, the body of an
//! app's "System Info" sheet (how the window draws, the media player, the
//! audio output and devices). The report and the platform's facts it gathers
//! (`SystemReport`, `SystemInfo`) are the views'.

const std = @import("std");
const log = std.log.scoped(.ziggui_systeminfo_module);

/// A `SystemReport` as a columned form.
pub const SystemInfoView = @import("system_info_view.zig").SystemInfoView;
/// How the window draws and the media player, as a columned form.
pub const VideoInfoView = @import("system_info_view.zig").VideoInfoView;
/// The audio output in use and the devices, as a columned form.
pub const AudioInfoView = @import("system_info_view.zig").AudioInfoView;

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    // Nothing here does I/O to trace.
    _ = log;
    _ = @import("system_info_view.zig");
}
