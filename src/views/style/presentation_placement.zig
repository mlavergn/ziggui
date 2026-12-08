//! Where a sheet or alert stands in its window.

const std = @import("std");
const log = std.log.scoped(.ziggui_presentation_placement);

/// Where a sheet or alert stands in its window (`View.presentationPlacement`,
/// set on the presented content): centred, or with its top held still while
/// its height changes.
pub const PresentationPlacement = enum {
    const Self = @This();

    /// Centred in the window: a panel whose height changes moves its top and bottom alike.
    center,
    /// Its top a fixed share of the window's height down (`top_fraction`), so a panel
    /// whose height changes (a progress card's rows coming and going) grows and
    /// shrinks at its bottom alone; raised only as far as keeps it in the window.
    top,

    /// How far down the window a `.top` panel's top stands, as a share of its height.
    pub const top_fraction: f32 = 0.2;
};

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    // Nothing here does I/O to trace.
    _ = log;
}
