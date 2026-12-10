//! Which families a Settings pane's font pop-up offers, and how it maps a
//! family's name to its index in them and back.

const std = @import("std");
const log = std.log.scoped(.ziggui_settings_font_family);
const renderer = @import("renderer");

/// The families a font row's pop-up offers (`SettingsFontRowOptions.names`)
/// from the `FontRegistry`, and a family's index in them, as its binding
/// reads and keeps it.
pub const SettingsFontFamily = enum {
    const Self = @This();

    /// Every registered family, the bundled sans first.
    any,
    /// The families marked monospaced, the bundled mono first.
    monospaced,

    /// The families offered, as the pop-up lists them.
    ///
    /// - `self`: which families.
    /// - `allocator`: the build arena.
    /// - Returns: their names; propagates allocation failure.
    pub fn names(self: *const Self, allocator: std.mem.Allocator) std.mem.Allocator.Error![]const []const u8 {
        const registry = renderer.FontRegistry.shared();
        return switch (self.*) {
            .any => registry.namesAlloc(allocator),
            .monospaced => registry.monospacedNamesAlloc(allocator),
        };
    }

    /// A family's index among those offered.
    ///
    /// - `self`: which families.
    /// - `family`: the family's name.
    /// - Returns: its index; 0 (the bundled family) for a name not among them.
    pub fn indexOf(self: *const Self, family: []const u8) i64 {
        const registry = renderer.FontRegistry.shared();
        const found = switch (self.*) {
            .any => registry.familyIndex(family),
            .monospaced => registry.monospacedIndex(family),
        };
        return @intCast(found orelse 0);
    }

    /// The family at an index among those offered.
    ///
    /// - `self`: which families.
    /// - `at`: the index; clamped to the families.
    /// - Returns: its name, or null with none registered.
    pub fn nameAt(self: *const Self, at: i64) ?[]const u8 {
        const registry = renderer.FontRegistry.shared();
        const count = switch (self.*) {
            .any => registry.familyCount(),
            .monospaced => registry.monospacedCount(),
        };
        if (count == 0) return null;
        const clamped: usize = @intCast(std.math.clamp(at, 0, @as(i64, @intCast(count - 1))));
        return switch (self.*) {
            .any => registry.familyName(clamped),
            .monospaced => registry.monospacedName(clamped),
        };
    }
};

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    // Nothing here does I/O to trace.
    _ = log;
}

test "a family's index and name round-trip, clamped, unknown names reading as the bundled family" {
    const any: SettingsFontFamily = .any;
    const monospaced: SettingsFontFamily = .monospaced;
    try std.testing.expectEqualStrings(renderer.FontRegistry.bundled_mono, monospaced.nameAt(0).?);
    try std.testing.expectEqualStrings(renderer.FontRegistry.bundled_mono, monospaced.nameAt(99).?);
    try std.testing.expectEqual(@as(i64, 0), monospaced.indexOf("No Such Family"));
    try std.testing.expectEqual(@as(i64, 0), any.indexOf("No Such Family"));
    const first = any.nameAt(-5).?;
    try std.testing.expectEqual(@as(i64, 0), any.indexOf(first));
    const names = try any.names(std.testing.allocator);
    defer std.testing.allocator.free(names);
    try std.testing.expectEqualStrings(first, names[0]);
    for (names, 0..) |family, at| try std.testing.expectEqual(@as(i64, @intCast(at)), any.indexOf(family));
}
