//! Whether an app lets the screensaver and sleep come while it is open, as
//! one plain value it keeps and saves.

const std = @import("std");
const log = std.log.scoped(.ziggui_power_settings);

/// What an app's Settings allow while it is open. ziggui stores nothing: the
/// app embeds this value in its own settings (ZON writes and reads it as it
/// is) and hands it to `PowerAssertions.apply` as it starts; `PowerPane`
/// (the components module's) binds a Settings page's toggles to it and applies
/// each change. Both
/// allowed by default: the screensaver and sleep come as the system's own
/// settings say, and the person turns either off to keep it away.
pub const PowerSettings = struct {
    const Self = @This();

    /// Let the screensaver start and the display sleep; off, the app keeps
    /// both away (and so the computer's sleep too: a display kept awake
    /// keeps it awake).
    allow_screensaver: bool = true,

    /// Let the computer sleep when idle; off, the app keeps it awake, the
    /// display still free to sleep and the screensaver to start (but on
    /// tvOS, whose one idle timer starts both, the screensaver is kept away too).
    allow_sleep: bool = true,

    /// Whether two settings hold the same.
    ///
    /// - `self`: the settings.
    /// - `other`: the settings to compare with.
    /// - Returns: true when both choices match.
    pub fn same(self: *const Self, other: Self) bool {
        return self.allow_screensaver == other.allow_screensaver and self.allow_sleep == other.allow_sleep;
    }

    /// What the system is asked to allow: sleep kept away whenever the
    /// screensaver is, as every platform's display assertion keeps the
    /// computer awake too, so all of them do it alike.
    ///
    /// - `self`: the settings.
    /// - Returns: the settings, sleep not allowed while the screensaver is not.
    pub fn effective(self: *const Self) Self {
        return .{ .allow_screensaver = self.allow_screensaver, .allow_sleep = self.allow_sleep and self.allow_screensaver };
    }
};

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    // Nothing here does I/O to trace.
    _ = log;
}

test "power settings: both allowed by default, and no screensaver means no sleep" {
    const defaults: PowerSettings = .{};
    try std.testing.expect(defaults.allow_screensaver and defaults.allow_sleep);
    try std.testing.expect(defaults.effective().same(.{}));
    const awake: PowerSettings = .{ .allow_sleep = false };
    try std.testing.expect(awake.effective().same(.{ .allow_sleep = false }));
    const no_screensaver: PowerSettings = .{ .allow_screensaver = false };
    try std.testing.expect(no_screensaver.effective().same(.{ .allow_screensaver = false, .allow_sleep = false }));
    try std.testing.expect(!no_screensaver.same(no_screensaver.effective()));
}
