//! A quit asked for, as `App.quitPublisher` sends it.

const std = @import("std");
const log = std.log.scoped(.ziggui_quit_request);
const events = @import("events");

/// A quit asked for (`App.quitPublisher`): `SDL_EVENT_QUIT` (⌘Q, the app
/// menu's Quit, a logout), the main window's close button, the last window
/// closing, or a quit signal (`App.quitOnSignals`). `cancel()` keeps the
/// loop running (an app with unsaved work asks first); with no one
/// listening, or no one cancelling, it quits. `App.terminate()` never asks.
pub const QuitRequest = struct {
    const Self = @This();

    /// The answer: handled means refused.
    reply: events.EventReply = .{},

    /// Refuses the quit: the loop runs on.
    ///
    /// - `self`: the request.
    pub fn cancel(self: *const Self) void {
        self.reply.handle();
    }
};

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    // Nothing here does I/O to trace.
    _ = log;
}
