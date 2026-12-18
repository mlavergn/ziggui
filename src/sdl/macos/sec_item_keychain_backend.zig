//! The macOS `KeychainBackend`: the login keychain through the Security
//! framework's SecItem calls, one generic-password item (`kSecClassGenericPassword`)
//! per service and account, its data the secret. Plain C calls with no AppKit
//! behind them, so they work before `App.run` as well as inside the loop.
//!
//! The keychain trusts the app that made an item to read it; another program,
//! or the same app rebuilt with another signature (an ad-hoc build after a
//! rebuild), is asked about first by the keychain itself, in its own dialog,
//! and the call blocks until the user answers. Core Foundation's copy of a
//! secret (the item's data a read hands back) is freed unzeroed, since CF owns
//! that memory; only the caller's buffer is the caller's to zero. A write
//! deletes an item of the same name first, so the new item trusts this app,
//! and a refused add leaves neither.

const std = @import("std");
const log = std.log.scoped(.ziggui_sec_item_keychain_backend);
const sdl = @import("../module.zig");
const views = @import("views");

/// The login keychain as a `KeychainBackend`.
pub const SecItemKeychainBackend = struct {
    const Self = @This();

    /// The backend the runtime installs.
    pub const backend: views.KeychainBackend = .{
        .has = Self.has,
        .read = Self.read,
        .write = Self.write,
        .delete = Self.delete,
    };

    /// `errSecSuccess`.
    const success: i32 = 0;
    /// `errSecItemNotFound`.
    const item_not_found: i32 = -25300;
    /// `kCFStringEncodingUTF8`.
    const encoding_utf8: u32 = 0x08000100;
    /// The most attributes a query adds to its class, service and account.
    const extra_limit = 2;

    /// `SecItemCopyMatching`.
    extern fn SecItemCopyMatching(query: *const anyopaque, result: ?*?*const anyopaque) i32;
    /// `SecItemAdd`.
    extern fn SecItemAdd(attributes: *const anyopaque, result: ?*?*const anyopaque) i32;
    /// `SecItemDelete`.
    extern fn SecItemDelete(query: *const anyopaque) i32;
    /// `CFDictionaryCreate`.
    extern fn CFDictionaryCreate(allocator: ?*const anyopaque, keys: [*]const ?*const anyopaque, values: [*]const ?*const anyopaque, count: isize, key_callbacks: *const anyopaque, value_callbacks: *const anyopaque) ?*const anyopaque;
    /// `CFDictionaryGetCount`.
    extern fn CFDictionaryGetCount(dictionary: *const anyopaque) isize;
    /// `CFStringCreateWithBytes`.
    extern fn CFStringCreateWithBytes(allocator: ?*const anyopaque, bytes: [*]const u8, length: isize, encoding: u32, external: u8) ?*const anyopaque;
    /// `CFDataCreateWithBytesNoCopy`.
    extern fn CFDataCreateWithBytesNoCopy(allocator: ?*const anyopaque, bytes: [*]const u8, length: isize, deallocator: ?*const anyopaque) ?*const anyopaque;
    /// `CFDataGetLength`.
    extern fn CFDataGetLength(data: *const anyopaque) isize;
    /// `CFDataGetBytePtr`.
    extern fn CFDataGetBytePtr(data: *const anyopaque) ?[*]const u8;
    /// `CFRelease`.
    extern fn CFRelease(object: *const anyopaque) void;
    /// `kCFTypeDictionaryKeyCallBacks`.
    extern const kCFTypeDictionaryKeyCallBacks: anyopaque;
    /// `kCFTypeDictionaryValueCallBacks`.
    extern const kCFTypeDictionaryValueCallBacks: anyopaque;
    /// `kCFBooleanTrue`.
    extern const kCFBooleanTrue: ?*const anyopaque;
    /// `kCFAllocatorNull`.
    extern const kCFAllocatorNull: ?*const anyopaque;
    /// `kSecClass`.
    extern const kSecClass: ?*const anyopaque;
    /// `kSecClassGenericPassword`.
    extern const kSecClassGenericPassword: ?*const anyopaque;
    /// `kSecAttrService`.
    extern const kSecAttrService: ?*const anyopaque;
    /// `kSecAttrAccount`.
    extern const kSecAttrAccount: ?*const anyopaque;
    /// `kSecAttrLabel`.
    extern const kSecAttrLabel: ?*const anyopaque;
    /// `kSecValueData`.
    extern const kSecValueData: ?*const anyopaque;
    /// `kSecReturnData`.
    extern const kSecReturnData: ?*const anyopaque;
    /// `kSecMatchLimit`.
    extern const kSecMatchLimit: ?*const anyopaque;
    /// `kSecMatchLimitOne`.
    extern const kSecMatchLimitOne: ?*const anyopaque;

    /// Whether an item is there, asking for no data (so the keychain asks no one).
    ///
    /// - `service`: the item's service.
    /// - `account`: the item's account.
    /// - Returns: true when the item is there.
    fn has(service: []const u8, account: []const u8) bool {
        const query = Self.itemQuery(service, account, &.{kSecMatchLimit}, &.{kSecMatchLimitOne}) orelse return false;
        defer CFRelease(query);
        return SecItemCopyMatching(query, null) == success;
    }

    /// Copies an item's secret into the caller's buffer.
    ///
    /// - `service`: the item's service.
    /// - `account`: the item's account.
    /// - `buffer`: receives the secret.
    /// - Returns: the secret's length, or null when missing, refused (logged) or larger than `buffer` (logged).
    fn read(service: []const u8, account: []const u8, buffer: []u8) ?usize {
        const query = Self.itemQuery(service, account, &.{ kSecMatchLimit, kSecReturnData }, &.{ kSecMatchLimitOne, kCFBooleanTrue }) orelse return null;
        defer CFRelease(query);
        var result: ?*const anyopaque = null;
        const status = SecItemCopyMatching(query, &result);
        if (status == item_not_found) return null;
        if (status != success) {
            log.warn("the keychain did not give the item (OSStatus {d})", .{status});
            return null;
        }
        const data = result orelse return null;
        // Core Foundation's copy, freed unzeroed: CF owns it.
        defer CFRelease(data);
        const length: usize = @intCast(CFDataGetLength(data));
        if (length > buffer.len) {
            log.warn("the keychain item is {d} bytes, more than the {d} offered", .{ length, buffer.len });
            return null;
        }
        if (length == 0) return 0;
        const bytes = CFDataGetBytePtr(data) orelse return null;
        @memcpy(buffer[0..length], bytes[0..length]);
        return length;
    }

    /// Writes an item, deleting one of the same name first.
    ///
    /// - `service`: the item's service.
    /// - `account`: the item's account.
    /// - `secret`: the secret; borrowed by a no-copy `CFData`, and copied only into the keychain.
    /// - `label`: what Keychain Access shows.
    /// - Returns: true when written; false when refused (logged).
    fn write(service: []const u8, account: []const u8, secret: []const u8, label: []const u8) bool {
        Self.delete(service, account);
        const data = CFDataCreateWithBytesNoCopy(null, secret.ptr, @intCast(secret.len), kCFAllocatorNull) orelse return false;
        defer CFRelease(data);
        const label_string = CFStringCreateWithBytes(null, label.ptr, @intCast(label.len), encoding_utf8, 0) orelse return false;
        defer CFRelease(label_string);
        const attributes = Self.itemQuery(service, account, &.{ kSecAttrLabel, kSecValueData }, &.{ label_string, data }) orelse return false;
        defer CFRelease(attributes);
        const status = SecItemAdd(attributes, null);
        if (status != success) {
            log.warn("the keychain refused the item (OSStatus {d})", .{status});
            return false;
        }
        return true;
    }

    /// Deletes an item; nothing when it is not there.
    ///
    /// - `service`: the item's service.
    /// - `account`: the item's account.
    fn delete(service: []const u8, account: []const u8) void {
        const query = Self.itemQuery(service, account, &.{}, &.{}) orelse return;
        defer CFRelease(query);
        const status = SecItemDelete(query);
        if (status != success and status != item_not_found) log.warn("the keychain kept the item (OSStatus {d})", .{status});
    }

    /// A dictionary naming an item (class, service, account), plus more attributes.
    ///
    /// - `service`: the item's service, UTF-8.
    /// - `account`: the item's account, UTF-8.
    /// - `extra_keys`: further keys.
    /// - `extra_values`: their values, as many.
    /// - Returns: the dictionary, owned (`CFRelease`), or null when it could not be made (more than `extra_limit` extras, keys and values not paired, or a name not UTF-8).
    fn itemQuery(service: []const u8, account: []const u8, extra_keys: []const ?*const anyopaque, extra_values: []const ?*const anyopaque) ?*const anyopaque {
        if (extra_keys.len > extra_limit or extra_values.len != extra_keys.len) return null;
        const service_string = CFStringCreateWithBytes(null, service.ptr, @intCast(service.len), encoding_utf8, 0) orelse return null;
        defer CFRelease(service_string);
        const account_string = CFStringCreateWithBytes(null, account.ptr, @intCast(account.len), encoding_utf8, 0) orelse return null;
        defer CFRelease(account_string);
        var keys: [3 + extra_limit]?*const anyopaque = undefined;
        var values: [3 + extra_limit]?*const anyopaque = undefined;
        keys[0..3].* = .{ kSecClass, kSecAttrService, kSecAttrAccount };
        values[0..3].* = .{ kSecClassGenericPassword, service_string, account_string };
        const count = 3 + extra_keys.len;
        @memcpy(keys[3..count], extra_keys);
        @memcpy(values[3..count], extra_values);
        return CFDictionaryCreate(null, &keys, &values, @intCast(count), &kCFTypeDictionaryKeyCallBacks, &kCFTypeDictionaryValueCallBacks);
    }
};

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
}

// These build and release queries alone: no test reads, writes or deletes a
// keychain item.

test "a keychain query names the item and carries its extras" {
    if (comptime sdl.os_tag != .macos) return error.SkipZigTest;
    const query = SecItemKeychainBackend.itemQuery("ziggui test", "key", &.{}, &.{}).?;
    defer SecItemKeychainBackend.CFRelease(query);
    try std.testing.expectEqual(@as(isize, 3), SecItemKeychainBackend.CFDictionaryGetCount(query));
    const extended = SecItemKeychainBackend.itemQuery("ziggui test", "key", &.{ SecItemKeychainBackend.kSecMatchLimit, SecItemKeychainBackend.kSecReturnData }, &.{ SecItemKeychainBackend.kSecMatchLimitOne, SecItemKeychainBackend.kCFBooleanTrue }).?;
    defer SecItemKeychainBackend.CFRelease(extended);
    try std.testing.expectEqual(@as(isize, 5), SecItemKeychainBackend.CFDictionaryGetCount(extended));
}

test "a keychain query is refused for unpaired or too many extras, and for names not UTF-8" {
    if (comptime sdl.os_tag != .macos) return error.SkipZigTest;
    const limit = SecItemKeychainBackend.kSecMatchLimit;
    try std.testing.expectEqual(@as(?*const anyopaque, null), SecItemKeychainBackend.itemQuery("ziggui test", "key", &.{ limit, limit, limit }, &.{ limit, limit, limit }));
    try std.testing.expectEqual(@as(?*const anyopaque, null), SecItemKeychainBackend.itemQuery("ziggui test", "key", &.{limit}, &.{}));
    try std.testing.expectEqual(@as(?*const anyopaque, null), SecItemKeychainBackend.itemQuery("ziggui test", "\xff\xfe", &.{}, &.{}));
}
