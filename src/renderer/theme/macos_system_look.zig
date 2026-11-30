//! The look macOS draws in on the machine this runs on, which
//! `MacosLook.automatic` follows.

const std = @import("std");
const log = std.log.scoped(.ziggui_macos_system_look);
const mod = @import("module.zig");

/// The look macOS draws in here, which `MacosLook.automatic` follows. The
/// runtime sets it as it starts (`flat` on macOS 27 and later); headless, in
/// tests and on other systems it stays `liquidGlass`, so what they draw does
/// not depend on the machine.
pub const MacosSystemLook = struct {
    const Self = @This();

    /// The one instance.
    var shared_look: Self = .{};

    /// The system's look: `liquidGlass` or `flat`, never `automatic`.
    look: mod.MacosLook = .liquidGlass,

    /// The one instance.
    ///
    /// - Returns: the instance.
    pub fn shared() *Self {
        return &shared_look;
    }

    /// Sets the system's look; `automatic`, which names none, is taken as
    /// `liquidGlass`.
    ///
    /// - `self`: the instance.
    /// - `look`: the look.
    pub fn set(self: *Self, look: mod.MacosLook) void {
        self.look = if (look == .automatic) .liquidGlass else look;
    }

    /// The look a macOS version draws in: flat from macOS 27, Liquid Glass before.
    ///
    /// - `major`: the macOS major version (`26` for macOS 26).
    /// - Returns: the look.
    pub fn forVersion(major: u32) mod.MacosLook {
        return if (major >= 27) .flat else .liquidGlass;
    }
};

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    // Nothing here does I/O to trace.
    _ = log;
}

test "the system look is Liquid Glass until set, flat from macOS 27, and never automatic" {
    var system: MacosSystemLook = .{};
    try std.testing.expectEqual(mod.MacosLook.liquidGlass, system.look);
    system.set(.automatic);
    try std.testing.expectEqual(mod.MacosLook.liquidGlass, system.look);
    system.set(MacosSystemLook.forVersion(27));
    try std.testing.expectEqual(mod.MacosLook.flat, system.look);
    try std.testing.expectEqual(mod.MacosLook.liquidGlass, MacosSystemLook.forVersion(26));
    try std.testing.expectEqual(mod.MacosLook.flat, MacosSystemLook.forVersion(28));
}
