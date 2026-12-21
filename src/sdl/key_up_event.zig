//! A key coming up in one of the app's windows, as `App.keyUpPublisher` sends it.

const std = @import("std");
const log = std.log.scoped(.ziggui_key_up_event);

/// A key coming up in one of the app's windows (`App.keyUpPublisher`), beside the
/// key-downs: an app tells an Alt tap from the Alt of Alt+Tab or Alt+F4 with it.
pub const KeyUpEvent = struct {
    const Self = @This();

    /// The SDL keycode (`SDLK_*`).
    keycode: u32,
    /// The modifier mask (`SDL_KMOD_*`).
    modifiers: u16,
};

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    // Nothing here does I/O to trace.
    _ = log;
}
