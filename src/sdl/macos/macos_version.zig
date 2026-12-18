//! The macOS version this runs on, as the kernel reports it
//! (`kern.osproductversion`, "27.1"): what `MacosLook.automatic` follows.

const std = @import("std");
const log = std.log.scoped(.ziggui_macos_version);
const sdl = @import("../module.zig");

/// The macOS version this runs on.
pub const MacosVersion = struct {
    const Self = @This();

    /// The major version this runs on ("27.1" is 27).
    ///
    /// - Returns: the major version, or null (logged) when the kernel does not say.
    pub fn major() ?u32 {
        var buffer: [32]u8 = undefined;
        var length: usize = buffer.len;
        if (std.c.sysctlbyname("kern.osproductversion", &buffer, &length, null, 0) != 0) {
            log.warn("macOS version not read: sysctl kern.osproductversion failed", .{});
            return null;
        }
        return Self.majorOf(buffer[0..@min(length, buffer.len)]);
    }

    /// The major version in a product version ("27.1", "26", NUL-ended or not).
    ///
    /// - `text`: the product version.
    /// - Returns: the major version, or null (logged) when it names none.
    fn majorOf(text: []const u8) ?u32 {
        const version = std.mem.sliceTo(text, 0);
        const end = std.mem.findScalar(u8, version, '.') orelse version.len;
        return std.fmt.parseInt(u32, version[0..end], 10) catch |err| {
            log.warn("macOS version {s} not read: {s}", .{ version, @errorName(err) });
            return null;
        };
    }
};

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
}

test "the major version is read from the product version" {
    try std.testing.expectEqual(@as(?u32, 27), MacosVersion.majorOf("27.1"));
    try std.testing.expectEqual(@as(?u32, 26), MacosVersion.majorOf("26\x00"));
    try std.testing.expectEqual(@as(?u32, 15), MacosVersion.majorOf("15.7.2"));
}

test "this Mac reports its version" {
    // The kernel's name exists only on macOS; a cross-compiled test-sdl skips it.
    if (comptime sdl.os_tag != .macos) return error.SkipZigTest;
    try std.testing.expect(MacosVersion.major().? >= 11);
}
