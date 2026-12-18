//! Sleep held off on macOS for `PowerAssertions`: an `NSProcessInfo`
//! activity with `NSActivityIdleSystemSleepDisabled`, begun while the app's
//! settings do not allow sleep and ended when they allow it again. The
//! screensaver's assertion is SDL's (`SDL_DisableScreenSaver`).

const std = @import("std");
const log = std.log.scoped(.ziggui_ns_process_info_activity);
const mod = @import("module.zig");
const sdl = @import("../module.zig");

/// The one activity that keeps the computer from sleeping when idle, held
/// while sleep is not allowed; on the UI thread.
pub const NsProcessInfoActivity = struct {
    const Self = @This();

    /// `NSActivityIdleSystemSleepDisabled`: the system does not sleep when idle.
    const idle_system_sleep_disabled: u64 = 1 << 20;

    /// What `pmset -g assertions` lists the activity as.
    const reason = "Allow sleep is off in the app's settings";

    /// The activity's token, retained, while one is held.
    var activity: mod.Id = null;

    /// Begins or ends the activity; nothing when it already stands as asked.
    ///
    /// - `prevent`: whether the computer is kept awake.
    pub fn holdSleep(prevent: bool) void {
        if (prevent == (activity != null)) return;
        const pool = mod.ObjectiveC.pushPool();
        defer mod.ObjectiveC.popPool(pool);
        const process_info = mod.ObjectiveC.send(mod.Id, mod.ObjectiveC.class("NSProcessInfo"), "processInfo", .{});
        if (process_info == null) return log.warn("no process info: sleep is not held off", .{});
        if (!prevent) {
            mod.ObjectiveC.send(void, process_info, "endActivity:", .{activity});
            mod.ObjectiveC.release(activity);
            activity = null;
            return;
        }
        // The token is autoreleased: kept until the activity ends.
        const token = mod.ObjectiveC.send(mod.Id, process_info, "beginActivityWithOptions:reason:", .{ idle_system_sleep_disabled, mod.ObjectiveC.string(reason) });
        if (token == null) return log.warn("no activity begun: sleep is not held off", .{});
        activity = mod.ObjectiveC.retain(token);
    }
};

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
}

test "ns process info activity: sleep held off and let go" {
    if (comptime sdl.os_tag != .macos) return error.SkipZigTest;
    NsProcessInfoActivity.holdSleep(true);
    try std.testing.expect(NsProcessInfoActivity.activity != null);
    // Asked again: the one activity stands.
    const held = NsProcessInfoActivity.activity;
    NsProcessInfoActivity.holdSleep(true);
    try std.testing.expectEqual(held, NsProcessInfoActivity.activity);
    NsProcessInfoActivity.holdSleep(false);
    try std.testing.expect(NsProcessInfoActivity.activity == null);
}
