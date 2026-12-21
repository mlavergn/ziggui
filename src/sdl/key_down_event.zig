//! A key going down in one of the app's windows, as `App.keyPublisher` sends it.

const std = @import("std");
const log = std.log.scoped(.ziggui_key_down_event);
const events = @import("events");

/// A key going down in one of the app's windows (`App.keyPublisher`), heard after a
/// focused view without ⌘ (Ctrl elsewhere) and before it with: an app's
/// shortcuts and clipboard. `reply.handle()` consumes it, so the loop skips
/// its own handling (a field's editing).
pub const KeyDownEvent = struct {
    const Self = @This();

    /// The SDL keycode (`SDLK_*`, through `ziggui.sdl.sdl_c`).
    keycode: u32,
    /// The modifier mask (`SDL_KMOD_*`).
    modifiers: u16,
    /// The answer: `handle()` consumes the key.
    reply: events.EventReply = .{},
};

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    // Nothing here does I/O to trace.
    _ = log;
}
