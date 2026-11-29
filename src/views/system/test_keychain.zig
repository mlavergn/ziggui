//! A fake `KeychainBackend` for tests, the views' and an app's: a few items
//! held in memory, each named by a service and an account, and a switch that
//! refuses writes, as a keychain the user said no to. It never reaches the
//! system keychain. Its state is one shared value, since a backend's pointers
//! carry no context.

const std = @import("std");
const log = std.log.scoped(.ziggui_test_keychain);
const mod = @import("module.zig");

/// One item the fake keeps.
const TestKeychainItem = struct {
    const Self = @This();

    /// Whether the slot holds an item.
    used: bool = false,
    /// The item's service.
    service_buffer: [64]u8 = undefined,
    /// How much of `service_buffer` holds it.
    service_length: usize = 0,
    /// The item's account.
    account_buffer: [64]u8 = undefined,
    /// How much of `account_buffer` holds it.
    account_length: usize = 0,
    /// The item's secret.
    secret_buffer: [256]u8 = undefined,
    /// How much of `secret_buffer` holds it.
    secret_length: usize = 0,
    /// The item's label.
    label_buffer: [64]u8 = undefined,
    /// How much of `label_buffer` holds it.
    label_length: usize = 0,

    /// Whether this is the item a service and an account name.
    ///
    /// - `self`: the slot.
    /// - `service`: the service.
    /// - `account`: the account.
    /// - Returns: true when it holds that item.
    fn names(self: *const Self, service: []const u8, account: []const u8) bool {
        return self.used and std.mem.eql(u8, self.service_buffer[0..self.service_length], service) and std.mem.eql(u8, self.account_buffer[0..self.account_length], account);
    }
};

/// The fake keychain: install it, drive it, uninstall it.
pub const TestKeychain = struct {
    const Self = @This();

    /// Refuses every write, as a keychain the user said no to.
    refuse_write: bool = false,
    /// How many writes were asked for, refused ones included.
    write_count: usize = 0,
    /// The items, in slots.
    items: [8]TestKeychainItem = @splat(.{}),

    /// The one fake.
    var instance: Self = .{};

    /// The fake's backend.
    const backend: mod.KeychainBackend = .{
        .has = Self.hasOf,
        .read = Self.readOf,
        .write = Self.writeOf,
        .delete = Self.deleteOf,
    };

    /// Installs the fake, empty, as the backend every `Keychain` goes to.
    ///
    /// - Returns: the fake, to drive.
    pub fn install() *Self {
        instance = .{};
        mod.Keychain.setBackend(&backend);
        return &instance;
    }

    /// Uninstalls the fake, wiping what it held.
    ///
    /// - `self`: the fake.
    pub fn uninstall(self: *Self) void {
        std.crypto.secureZero(u8, std.mem.asBytes(&self.items));
        mod.Keychain.setBackend(null);
    }

    /// How many items the fake holds.
    ///
    /// - `self`: the fake.
    /// - Returns: the count, across services.
    pub fn count(self: *const Self) usize {
        var total: usize = 0;
        for (&self.items) |*item| {
            if (item.used) total += 1;
        }
        return total;
    }

    /// An item's secret, as the fake holds it.
    ///
    /// - `self`: the fake.
    /// - `service`: the item's service.
    /// - `account`: the item's account.
    /// - Returns: the secret, or null when the item is not there.
    pub fn secret(self: *const Self, service: []const u8, account: []const u8) ?[]const u8 {
        const item = self.find(service, account) orelse return null;
        return item.secret_buffer[0..item.secret_length];
    }

    /// An item's label, as the fake holds it.
    ///
    /// - `self`: the fake.
    /// - `service`: the item's service.
    /// - `account`: the item's account.
    /// - Returns: the label, or null when the item is not there.
    pub fn label(self: *const Self, service: []const u8, account: []const u8) ?[]const u8 {
        const item = self.find(service, account) orelse return null;
        return item.label_buffer[0..item.label_length];
    }

    /// The slot holding an item.
    ///
    /// - `self`: the fake.
    /// - `service`: the item's service.
    /// - `account`: the item's account.
    /// - Returns: the slot, or null when the item is not there.
    fn find(self: *const Self, service: []const u8, account: []const u8) ?*const TestKeychainItem {
        for (&self.items) |*item| {
            if (item.names(service, account)) return item;
        }
        return null;
    }

    /// Answers `Keychain.has`.
    ///
    /// - `service`: the item's service.
    /// - `account`: the item's account.
    /// - Returns: true when the item is there.
    fn hasOf(service: []const u8, account: []const u8) bool {
        return instance.find(service, account) != null;
    }

    /// Answers `Keychain.read`.
    ///
    /// - `service`: the item's service.
    /// - `account`: the item's account.
    /// - `buffer`: receives the secret.
    /// - Returns: the secret's length, or null when missing or larger than `buffer`.
    fn readOf(service: []const u8, account: []const u8, buffer: []u8) ?usize {
        const item = instance.find(service, account) orelse return null;
        if (item.secret_length > buffer.len) return null;
        @memcpy(buffer[0..item.secret_length], item.secret_buffer[0..item.secret_length]);
        return item.secret_length;
    }

    /// Answers `Keychain.write`: the item replaces one of the same name, else takes a free slot.
    ///
    /// - `service`: the item's service.
    /// - `account`: the item's account.
    /// - `value`: the secret.
    /// - `text`: the label.
    /// - Returns: true when kept; false when refusing, full, or a part is larger than its buffer.
    fn writeOf(service: []const u8, account: []const u8, value: []const u8, text: []const u8) bool {
        instance.write_count += 1;
        if (instance.refuse_write) return false;
        var slot: ?*TestKeychainItem = null;
        for (&instance.items) |*item| {
            if (item.names(service, account)) {
                slot = item;
                break;
            }
            if (!item.used and slot == null) slot = item;
        }
        const item = slot orelse {
            log.warn("the fake keychain is full", .{});
            return false;
        };
        if (service.len > item.service_buffer.len or account.len > item.account_buffer.len or value.len > item.secret_buffer.len or text.len > item.label_buffer.len) return false;
        item.used = true;
        item.service_length = service.len;
        @memcpy(item.service_buffer[0..service.len], service);
        item.account_length = account.len;
        @memcpy(item.account_buffer[0..account.len], account);
        item.secret_length = value.len;
        @memcpy(item.secret_buffer[0..value.len], value);
        item.label_length = text.len;
        @memcpy(item.label_buffer[0..text.len], text);
        return true;
    }

    /// Answers `Keychain.delete`.
    ///
    /// - `service`: the item's service.
    /// - `account`: the item's account.
    fn deleteOf(service: []const u8, account: []const u8) void {
        for (&instance.items) |*item| {
            if (item.names(service, account)) {
                std.crypto.secureZero(u8, std.mem.asBytes(item));
                item.* = .{};
            }
        }
    }
};

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
}

test "the fake keychain holds items in memory, and says when it is full" {
    const fake = TestKeychain.install();
    defer fake.uninstall();
    const keychain = mod.Keychain.init("ziggui test");
    try std.testing.expect(keychain.write("key", "secret", "label"));
    try std.testing.expectEqualStrings("secret", fake.secret("ziggui test", "key").?);
    try std.testing.expectEqual(@as(?[]const u8, null), fake.secret("ziggui test", "other"));

    var name_buffer: [8]u8 = undefined;
    var index: usize = 1;
    while (index < fake.items.len) : (index += 1) {
        const account = try std.mem.print(&name_buffer, "key{d}", .{index});
        try std.testing.expect(keychain.write(account, "secret", ""));
    }
    try std.testing.expectEqual(fake.items.len, fake.count());
    try std.testing.expect(!keychain.write("one more", "secret", ""));
    // A full keychain still replaces an item it holds.
    try std.testing.expect(keychain.write("key", "replaced", ""));
    try std.testing.expectEqualStrings("replaced", fake.secret("ziggui test", "key").?);
    try std.testing.expectEqual(fake.items.len + 2, fake.write_count);
}

test "the fake keychain refuses a secret larger than its slot" {
    const fake = TestKeychain.install();
    defer fake.uninstall();
    const keychain = mod.Keychain.init("ziggui test");
    const large: [300]u8 = @splat('x');
    try std.testing.expect(!keychain.write("key", &large, ""));
    try std.testing.expectEqual(@as(usize, 0), fake.count());
}
