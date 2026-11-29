//! The platform's secret store, as function pointers: the SDL runtime installs
//! its own as its loop starts (as it does an `AuthenticationBackend`), so
//! `Keychain` stays free of platform code and an app's headless tests can name
//! it, and tests install `TestKeychain`.

const std = @import("std");
const log = std.log.scoped(.ziggui_keychain_backend);

/// One platform's keychain: generic-password items, each named by a service
/// and an account. Every pointer runs on the caller's thread, and may block
/// while the keychain itself asks the user about an item.
pub const KeychainBackend = struct {
    const Self = @This();

    /// Whether an item is there, reading nothing secret (so no keychain prompt).
    ///
    /// - `service`: the item's service.
    /// - `account`: the item's account.
    /// - Returns: true when the item is there.
    has: *const fn (service: []const u8, account: []const u8) bool,
    /// Copies an item's secret into the caller's buffer.
    ///
    /// - `service`: the item's service.
    /// - `account`: the item's account.
    /// - `buffer`: receives the secret; untouched when null is returned.
    /// - Returns: the secret's length, or null when missing, refused or larger than `buffer`.
    read: *const fn (service: []const u8, account: []const u8, buffer: []u8) ?usize,
    /// Writes an item, replacing one of the same service and account.
    ///
    /// - `service`: the item's service.
    /// - `account`: the item's account.
    /// - `secret`: the secret; borrowed.
    /// - `label`: what the platform's keychain app shows for the item.
    /// - Returns: true when written; false when refused (an item it would have replaced may be gone then).
    write: *const fn (service: []const u8, account: []const u8, secret: []const u8, label: []const u8) bool,
    /// Deletes an item; nothing when it is not there.
    ///
    /// - `service`: the item's service.
    /// - `account`: the item's account.
    delete: *const fn (service: []const u8, account: []const u8) void,
};

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    // Nothing here does I/O to trace.
    _ = log;
}
