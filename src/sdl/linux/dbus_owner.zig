//! The unique bus name a D-Bus service answered from, kept so that only its
//! signals are believed: any client on the bus may send a signal under a
//! service's well-known name straight to a connection, but the bus stamps
//! every message with its sender's unique name, which no client can forge.

const std = @import("std");
const log = std.log.scoped(.ziggui_dbus_owner);
const mod = @import("module.zig");

/// A service's unique bus name (`:1.42`), from a reply it sent
/// (`dbus_message_get_sender`), NUL-terminated; empty until one came, or
/// once the service is known to have gone. A name longer than
/// `Dbus.max_bus_name` is never kept, so nothing matches it.
pub const DbusOwner = struct {
    const Self = @This();

    /// The name, NUL-terminated; empty while unknown.
    name: [mod.Dbus.max_bus_name + 1]u8 = @splat(0),

    /// Keeps the name a reply came from.
    ///
    /// - `self`: the owner.
    /// - `sender`: the reply's sender; one too long, or empty, forgets the owner.
    pub fn remember(self: *Self, sender: []const u8) void {
        if (sender.len == 0 or sender.len > mod.Dbus.max_bus_name or std.mem.findScalar(u8, sender, 0) != null) return self.forget();
        @memcpy(self.name[0..sender.len], sender);
        self.name[sender.len] = 0;
    }

    /// Forgets the name (the service left the bus), so no signal is
    /// believed until a reply names the next owner.
    ///
    /// - `self`: the owner.
    pub fn forget(self: *Self) void {
        self.name = @splat(0);
    }

    /// Reports whether a name is kept.
    ///
    /// - `self`: the owner.
    /// - Returns: true once a reply named the service.
    pub fn isKnown(self: *const Self) bool {
        return self.name[0] != 0;
    }

    /// Reports whether a message came from the service: its sender is the
    /// name kept.
    ///
    /// - `self`: the owner.
    /// - `sender`: the message's sender (`dbus_message_get_sender`).
    /// - Returns: true when a name is kept and it is that one.
    pub fn isSender(self: *const Self, sender: []const u8) bool {
        return self.isKnown() and std.mem.eql(u8, sender, std.mem.sliceTo(&self.name, 0));
    }
};

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    // Nothing here does I/O to trace.
    _ = log;
}

test "dbus owner believes only the name a reply came from" {
    var owner: DbusOwner = .{};
    // Nothing is believed before a reply.
    try std.testing.expect(!owner.isKnown());
    try std.testing.expect(!owner.isSender(""));
    try std.testing.expect(!owner.isSender(":1.42"));
    owner.remember(":1.42");
    try std.testing.expect(owner.isKnown());
    try std.testing.expect(owner.isSender(":1.42"));
    try std.testing.expect(!owner.isSender(":1.4"));
    try std.testing.expect(!owner.isSender(":1.420"));
    try std.testing.expect(!owner.isSender("org.freedesktop.portal.Desktop"));
    // A new owner replaces the old, whose signals are then dropped.
    owner.remember(":1.7");
    try std.testing.expect(owner.isSender(":1.7"));
    try std.testing.expect(!owner.isSender(":1.42"));
    owner.forget();
    try std.testing.expect(!owner.isSender(":1.7"));
}

test "dbus owner keeps no name it cannot hold whole" {
    var owner: DbusOwner = .{};
    owner.remember(":1.42");
    const long: [mod.Dbus.max_bus_name + 1]u8 = @splat('a');
    owner.remember(&long);
    try std.testing.expect(!owner.isKnown());
    try std.testing.expect(!owner.isSender(&long));
    try std.testing.expect(!owner.isSender(long[0..mod.Dbus.max_bus_name]));
    // The longest name that fits is kept whole.
    owner.remember(long[0..mod.Dbus.max_bus_name]);
    try std.testing.expect(owner.isSender(long[0..mod.Dbus.max_bus_name]));
    // A name with a NUL inside is no name.
    owner.remember(":1\x00.42");
    try std.testing.expect(!owner.isKnown());
}
