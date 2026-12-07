//! App barrel: the half of `ziggui.App` both builds have, over `events` and
//! `views`. The core build exports `AppRuntime` as `ziggui.App`; the SDL
//! runtime's `App` (`src/sdl/app.zig`) forwards its statics, so app code
//! calls `ziggui.App.timestamp()` in either build.

const std = @import("std");
const log = std.log.scoped(.ziggui_app_module);

/// What an app asks of the running loop and its clock, as statics (`ziggui.App` in the core build).
pub const AppRuntime = @import("app_runtime.zig").AppRuntime;

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    _ = @import("app_runtime.zig");
    // Nothing here does I/O to trace.
    _ = log;
}
