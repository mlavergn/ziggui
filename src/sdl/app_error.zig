//! The errors the SDL runtime's entry points return.

const std = @import("std");
const log = std.log.scoped(.ziggui_app_error);

/// Why the runtime could not start: SDL, its window or its renderer did not
/// come up (`SdlInit`), the tray icon could not be created (`TrayInit`), or a
/// window was opened while no loop runs (`NotRunning`: `App.openWindow`
/// before `App.run` or after it returned).
pub const AppError = error{ SdlInit, TrayInit, NotRunning };

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    // Nothing here does I/O to trace.
    _ = log;
}
