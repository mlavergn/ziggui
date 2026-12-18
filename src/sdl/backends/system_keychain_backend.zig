//! Picks this OS's keychain at compile time and installs it for `Keychain`:
//! the login keychain through the Security framework on macOS. Elsewhere
//! there is none yet, and nothing is kept.
//!
//! The event loop installs it as it starts and leaves it installed when it
//! ends, since it holds nothing of the window's: an app can still delete or
//! write an item after `App.run` returns. It needs no window or AppKit, so an
//! app that reads a key before `App.run` calls `install` itself first.

const std = @import("std");
const log = std.log.scoped(.ziggui_system_keychain_backend);
const sdl = @import("../module.zig");
const views = @import("views");

/// This OS's keychain, as the event loop installs it.
pub const SystemKeychainBackend = struct {
    const Self = @This();

    /// The platform's keychain, or null where there is none yet.
    const platform: ?*const views.KeychainBackend = switch (sdl.os_tag) {
        .macos => &sdl.macos.SecItemKeychainBackend.backend,
        else => null,
    };

    /// Installs this OS's keychain as the one every `Keychain` goes to,
    /// replacing any installed; safe to call before `App.run`, and again.
    pub fn install() void {
        views.Keychain.setBackend(platform);
    }

    /// Uninstalls it, so no `Keychain` keeps anything.
    pub fn uninstall() void {
        views.Keychain.setBackend(null);
    }
};

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    // Nothing here does I/O to trace.
    _ = log;
}
