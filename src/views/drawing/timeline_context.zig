//! What a `TimelineView` hands its content: SwiftUI's `TimelineView.Context`.

const std = @import("std");
const log = std.log.scoped(.ziggui_timeline_context);

/// What a `TimelineView` hands its content as it builds, after SwiftUI's
/// `TimelineView.Context`.
pub const TimelineContext = struct {
    const Self = @This();

    /// The schedule's entry this frame falls in, on the frame clock, in
    /// milliseconds (SwiftUI's `context.date`): the latest entry at or before
    /// the frame, the frame's own time for an animation.
    time_ms: u64,
};

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    // Values only: nothing here does I/O to trace.
    _ = log;
}
