//! The screensaver and sleep an app keeps away while it is open (IOKit's
//! power assertions, Windows' execution state, the freedesktop screensaver
//! and the XDG inhibit portal), through the installed `PowerAssertionBackend`.
//! With no backend (headless, in tests) nothing is held, though the settings
//! asked for are kept and held once one is installed.

const std = @import("std");
const log = std.log.scoped(.ziggui_power_assertions);
const mod = @import("module.zig");

/// What the app asks the system to allow. Stateless but for the settings
/// asked for and the installed backend; on the UI thread.
pub const PowerAssertions = struct {
    const Self = @This();

    /// The backend the settings go to, installed by the SDL runtime as its
    /// loop starts; null headless and in tests, unless a test installs one.
    var installed_backend: ?*const mod.PowerAssertionBackend = null;

    /// What the app last asked for (`apply`); both allowed at first.
    var requested: mod.PowerSettings = .{};

    /// What the backend was last told, `requested.effective()` while one is installed.
    var held: mod.PowerSettings = .{};

    /// Installs the backend the settings go to, and hands it what the app
    /// asked for before; the one it replaces is told to hold nothing first.
    /// The SDL runtime calls this as its loop starts and ends.
    ///
    /// - `backend`: the platform's power assertions; null for none.
    pub fn setBackend(backend: ?*const mod.PowerAssertionBackend) void {
        if (installed_backend) |previous| if (!held.same(.{})) previous.apply(.{});
        installed_backend = backend;
        held = .{};
        Self.holdRequested();
    }

    /// Asks the system to keep away what the settings do not allow, and lets
    /// go of what they allow again; an app calls it as it starts with its
    /// saved settings (before `App.run` too: they are held as the loop
    /// starts), and `PowerControls` with each change.
    ///
    /// - `settings`: what to allow.
    pub fn apply(settings: mod.PowerSettings) void {
        requested = settings;
        Self.holdRequested();
    }

    /// What the app last asked for.
    ///
    /// - Returns: the settings `apply` was last given; both allowed before.
    pub fn current() mod.PowerSettings {
        return requested;
    }

    /// Whether a backend is installed, so the settings take effect.
    ///
    /// - Returns: false headless and in tests.
    pub fn isAvailable() bool {
        return installed_backend != null;
    }

    /// Tells the backend what is asked for when it differs from what it holds.
    fn holdRequested() void {
        const backend = installed_backend orelse return;
        const wanted = requested.effective();
        if (wanted.same(held)) return;
        log.debug("allowing the screensaver: {}, sleep: {}", .{ wanted.allow_screensaver, wanted.allow_sleep });
        backend.apply(wanted);
        held = wanted;
    }
};

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
}

/// Helpers for the tests below.
const TestSupport = struct {
    const Self = @This();

    /// What the fake backend was last told.
    var last: mod.PowerSettings = .{};
    /// How many times it was told.
    var calls: u32 = 0;

    /// A backend that records what it is told.
    const backend: mod.PowerAssertionBackend = .{ .apply = Self.record };

    /// Records what the backend is told.
    ///
    /// - `settings`: what to allow.
    fn record(settings: mod.PowerSettings) void {
        last = settings;
        calls += 1;
    }

    /// Clears the record and the service.
    fn reset() void {
        PowerAssertions.setBackend(null);
        PowerAssertions.apply(.{});
        last = .{};
        calls = 0;
    }
};

test "power assertions: kept without a backend, held once one is installed, let go as it goes" {
    TestSupport.reset();
    defer TestSupport.reset();
    PowerAssertions.apply(.{ .allow_sleep = false });
    try std.testing.expect(!PowerAssertions.isAvailable());
    try std.testing.expect(PowerAssertions.current().same(.{ .allow_sleep = false }));

    PowerAssertions.setBackend(&TestSupport.backend);
    try std.testing.expect(PowerAssertions.isAvailable());
    try std.testing.expectEqual(@as(u32, 1), TestSupport.calls);
    try std.testing.expect(TestSupport.last.same(.{ .allow_sleep = false }));

    PowerAssertions.setBackend(null);
    try std.testing.expectEqual(@as(u32, 2), TestSupport.calls);
    try std.testing.expect(TestSupport.last.same(.{}));
}

test "power assertions: only a change reaches the backend, no screensaver meaning no sleep" {
    TestSupport.reset();
    defer TestSupport.reset();
    PowerAssertions.setBackend(&TestSupport.backend);
    // Both allowed, nothing held: the backend is not told.
    try std.testing.expectEqual(@as(u32, 0), TestSupport.calls);
    PowerAssertions.apply(.{ .allow_screensaver = false });
    try std.testing.expect(TestSupport.last.same(.{ .allow_screensaver = false, .allow_sleep = false }));
    // The same effect again: nothing new to hold.
    PowerAssertions.apply(.{ .allow_screensaver = false, .allow_sleep = false });
    try std.testing.expectEqual(@as(u32, 1), TestSupport.calls);
    PowerAssertions.apply(.{});
    try std.testing.expectEqual(@as(u32, 2), TestSupport.calls);
    try std.testing.expect(TestSupport.last.same(.{}));
}
