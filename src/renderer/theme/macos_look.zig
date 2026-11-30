//! Which look the macOS theme family draws in: the one the Mac it runs on
//! draws in, or always macOS 26's Liquid Glass or macOS 27's flat controls.

const std = @import("std");
const log = std.log.scoped(.ziggui_macos_look);
const mod = @import("module.zig");

/// How the macOS theme family draws (`MacosTheme.theme`): as the Mac it runs
/// on draws (`automatic`, the default), or always as macOS 26 or macOS 27
/// does. An app keeps it with its look (`AppearanceSettings.macos_look`).
pub const MacosLook = enum {
    const Self = @This();

    /// As the Mac it runs on draws: flat on macOS 27 and later, Liquid Glass
    /// before, elsewhere and headless (`MacosSystemLook`).
    automatic,
    /// macOS 26's Liquid Glass: frosted, floating controls with rims and shadows.
    liquidGlass,
    /// macOS 27's flat controls: translucent fills with no shadow or rim.
    flat,

    /// Every look, in the order a picker offers them.
    pub const all = [_]Self{ .automatic, .liquidGlass, .flat };

    /// A name for menus and pickers.
    ///
    /// - `self`: the look.
    /// - Returns: the name.
    pub fn displayName(self: *const Self) []const u8 {
        return switch (self.*) {
            .automatic => "Automatic",
            .liquidGlass => "Liquid Glass",
            .flat => "Flat",
        };
    }

    /// The look drawn: `automatic` as the system's (`MacosSystemLook`), any
    /// other as it is.
    ///
    /// - `self`: the look.
    /// - Returns: `liquidGlass` or `flat`.
    pub fn resolved(self: *const Self) Self {
        return if (self.* == .automatic) mod.MacosSystemLook.shared().look else self.*;
    }
};

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    // Nothing here does I/O to trace.
    _ = log;
}

test "an automatic look follows the system's, a chosen one stays" {
    const system = mod.MacosSystemLook.shared();
    const saved = system.look;
    defer system.look = saved;
    system.set(.flat);
    try std.testing.expectEqual(MacosLook.flat, MacosLook.automatic.resolved());
    try std.testing.expectEqual(MacosLook.liquidGlass, MacosLook.liquidGlass.resolved());
    system.set(.liquidGlass);
    try std.testing.expectEqual(MacosLook.liquidGlass, MacosLook.automatic.resolved());
    try std.testing.expectEqual(MacosLook.flat, MacosLook.flat.resolved());
}
