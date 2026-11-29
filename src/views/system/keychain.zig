//! Secrets in the system keychain: generic-password items, each named by a
//! service (the app's own, as "ZigSecrets Touch ID") and an account (which of
//! its secrets), through the installed `KeychainBackend`. With no backend
//! (headless, in tests, an OS whose backend is not written yet) nothing is
//! kept: `has` says no, `read` finds nothing and `write` keeps nothing.
//!
//! It pairs with `AuthenticationContext`, whose answer proves the owner is
//! present but is not a key: an app keeps a random key under its own service,
//! reads it only after `poll` says `.succeeded`, and zeroes the buffer it read
//! into (`std.crypto.secureZero`) once done with the key.

const std = @import("std");
const log = std.log.scoped(.ziggui_keychain);
const mod = @import("module.zig");

/// One service's items in the system keychain. A value naming the service;
/// every call goes straight to the installed backend.
pub const Keychain = struct {
    const Self = @This();

    /// The items' service, borrowed: the app's, so its items are told from another app's.
    service: []const u8,

    /// The backend every keychain goes to, installed by the SDL runtime as its
    /// loop starts; null headless and in tests, unless a test installs one.
    var installed_backend: ?*const mod.KeychainBackend = null;

    /// A keychain over one service's items.
    ///
    /// - `service`: the items' service, borrowed for as long as the keychain is used.
    /// - Returns: the keychain.
    pub fn init(service: []const u8) Self {
        const self = Self{ .service = service };
        return self;
    }

    /// Installs the backend every keychain goes to; the SDL runtime calls this
    /// as its loop starts, and an app may call it sooner.
    ///
    /// - `backend`: the platform's keychain; null for none.
    pub fn setBackend(backend: ?*const mod.KeychainBackend) void {
        installed_backend = backend;
    }

    /// Whether an item is there, reading nothing secret (so the keychain asks no one).
    ///
    /// - `self`: the keychain.
    /// - `account`: the item's account.
    /// - Returns: true when the item is there; false without a backend.
    pub fn has(self: *const Self, account: []const u8) bool {
        const backend = installed_backend orelse return false;
        return backend.has(self.service, account);
    }

    /// Copies an item's secret into the caller's buffer, which the caller
    /// zeroes once done with it. Read it only after `AuthenticationContext`
    /// says the owner is present.
    ///
    /// - `self`: the keychain.
    /// - `account`: the item's account.
    /// - `buffer`: receives the secret.
    /// - Returns: the secret, a prefix of `buffer`, or null when missing, refused, larger than `buffer`, or without a backend.
    pub fn read(self: *const Self, account: []const u8, buffer: []u8) ?[]u8 {
        log.debug("{s}:{d} :: {s}", .{ @src().file, @src().line, @src().fn_name });
        const backend = installed_backend orelse return null;
        const length = backend.read(self.service, account, buffer) orelse return null;
        if (length > buffer.len) {
            log.warn("the keychain backend read past the buffer", .{});
            return null;
        }
        return buffer[0..length];
    }

    /// Writes an item, replacing one of the same account.
    ///
    /// - `self`: the keychain.
    /// - `account`: the item's account.
    /// - `secret`: the secret; borrowed, never kept by the keychain value.
    /// - `label`: what the platform's keychain app (Keychain Access) shows for the item.
    /// - Returns: true when written; false when refused (an item it would have replaced may be gone then), and without a backend.
    pub fn write(self: *const Self, account: []const u8, secret: []const u8, label: []const u8) bool {
        log.debug("{s}:{d} :: {s}", .{ @src().file, @src().line, @src().fn_name });
        const backend = installed_backend orelse {
            log.debug("no keychain backend: the secret was not kept", .{});
            return false;
        };
        return backend.write(self.service, account, secret, label);
    }

    /// Deletes an item; nothing when it is not there, and without a backend.
    ///
    /// - `self`: the keychain.
    /// - `account`: the item's account.
    pub fn delete(self: *const Self, account: []const u8) void {
        log.debug("{s}:{d} :: {s}", .{ @src().file, @src().line, @src().fn_name });
        const backend = installed_backend orelse return;
        backend.delete(self.service, account);
    }
};

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
}

test "keychain: nothing is kept without a backend" {
    Keychain.setBackend(null);
    const keychain = Keychain.init("ziggui test");
    var buffer: [32]u8 = undefined;
    try std.testing.expect(!keychain.write("key", "secret", "ziggui test key"));
    try std.testing.expect(!keychain.has("key"));
    try std.testing.expectEqual(@as(?[]u8, null), keychain.read("key", &buffer));
    keychain.delete("key");
}

test "keychain: an item is written, read, replaced and deleted" {
    const fake = mod.TestKeychain.install();
    defer fake.uninstall();
    const keychain = Keychain.init("ziggui test");
    var buffer: [32]u8 = undefined;
    try std.testing.expect(!keychain.has("key"));
    try std.testing.expectEqual(@as(?[]u8, null), keychain.read("key", &buffer));

    try std.testing.expect(keychain.write("key", "first", "ziggui test key"));
    try std.testing.expect(keychain.has("key"));
    try std.testing.expectEqualStrings("first", keychain.read("key", &buffer).?);
    try std.testing.expectEqualStrings("ziggui test key", fake.label("ziggui test", "key").?);

    try std.testing.expect(keychain.write("key", "second", "ziggui test key"));
    try std.testing.expectEqual(@as(usize, 1), fake.count());
    try std.testing.expectEqualStrings("second", keychain.read("key", &buffer).?);

    keychain.delete("key");
    try std.testing.expect(!keychain.has("key"));
    try std.testing.expectEqual(@as(usize, 0), fake.count());
    keychain.delete("key");
}

test "keychain: services and accounts name items apart" {
    const fake = mod.TestKeychain.install();
    defer fake.uninstall();
    const mine = Keychain.init("ziggui test");
    const theirs = Keychain.init("another app");
    var buffer: [32]u8 = undefined;
    try std.testing.expect(mine.write("key", "mine", ""));
    try std.testing.expect(mine.write("other", "other", ""));
    try std.testing.expect(!theirs.has("key"));
    try std.testing.expect(theirs.write("key", "theirs", ""));
    try std.testing.expectEqual(@as(usize, 3), fake.count());
    try std.testing.expectEqualStrings("mine", mine.read("key", &buffer).?);
    try std.testing.expectEqualStrings("theirs", theirs.read("key", &buffer).?);
    theirs.delete("key");
    try std.testing.expect(mine.has("key"));
}

test "keychain: a secret larger than the buffer is not read" {
    const fake = mod.TestKeychain.install();
    defer fake.uninstall();
    const keychain = Keychain.init("ziggui test");
    try std.testing.expect(keychain.write("key", "a secret longer than eight bytes", ""));
    var small: [8]u8 = @splat(0);
    try std.testing.expectEqual(@as(?[]u8, null), keychain.read("key", &small));
    try std.testing.expectEqualSlices(u8, &@as([8]u8, @splat(0)), &small);
}

test "keychain: a refused write writes nothing" {
    const fake = mod.TestKeychain.install();
    defer fake.uninstall();
    const keychain = Keychain.init("ziggui test");
    fake.refuse_write = true;
    try std.testing.expect(!keychain.write("key", "dropped", ""));
    try std.testing.expect(!keychain.has("key"));
    try std.testing.expectEqual(@as(usize, 0), fake.count());
}
