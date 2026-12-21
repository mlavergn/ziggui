//! What a player is doing, as `Player.statePublisher` sends each change.

const std = @import("std");
const log = std.log.scoped(.ziggui_player_state);
const mod = @import("module.zig");

/// What a player is doing, as `Player.statePublisher` sends each change:
/// whether its item can play, and what it is doing with time.
pub const PlayerState = struct {
    const Self = @This();

    /// Whether the current item can play; `.failed` with `observe().failure` saying why.
    status: mod.PlayerStatus = .unknown,
    /// What the player is doing with time.
    time_control: mod.PlayerTimeControl = .paused,
};

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    // Nothing here does I/O to trace.
    _ = log;
}
