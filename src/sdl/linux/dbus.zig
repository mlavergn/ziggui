//! libdbus's ABI as ziggui's D-Bus users share it (the status item,
//! `StatusNotifier`, and the notifications, `FreedesktopNotificationBackend`):
//! the connection and message handles, `DBusError` and `DBusMessageIter` at
//! libdbus's own layout, a message handler, and the constants both send.
//! libdbus is `dlopen`ed, never linked, so each user resolves the entry points
//! it calls into a table of its own.

const std = @import("std");
const log = std.log.scoped(.ziggui_dbus);

/// A libdbus connection.
pub const DbusConnection = opaque {};

/// A libdbus message.
pub const DbusMessage = opaque {};

/// libdbus's `dbus_bool_t`.
pub const DbusBool = u32;

/// libdbus's `DBusError`.
pub const DbusError = extern struct {
    const Self = @This();

    /// The error's name.
    name: ?[*:0]const u8 = null,
    /// The error's message.
    message: ?[*:0]const u8 = null,
    /// libdbus's private bit fields.
    bits: c_uint = 0,
    /// libdbus's private padding.
    padding: ?*anyopaque = null,
};

/// libdbus's `DBusMessageIter`: a public struct of opaque fields, which the
/// caller provides and libdbus fills (72 bytes on 64-bit); 80 here, room to spare.
pub const DbusMessageIter = extern struct {
    const Self = @This();

    /// libdbus's private fields.
    opaque_fields: [10]u64 = @splat(0),
};

/// What a libdbus message handler did with a message (`DBusHandlerResult`).
pub const DbusHandlerResult = enum(c_int) {
    const Self = @This();

    /// The message was handled.
    handled = 0,
    /// Another handler should look at it.
    notYetHandled = 1,
    /// Out of memory; libdbus retries.
    needMemory = 2,
};

/// A libdbus message handler (`DBusHandleMessageFunction`).
pub const DbusMessageFn = *const fn (*DbusConnection, *DbusMessage, ?*anyopaque) callconv(.c) DbusHandlerResult;

/// libdbus's `DBusAddTimeoutFunction`: keeps a timeout; false refuses it.
pub const DbusAddTimeoutFn = *const fn (*anyopaque, ?*anyopaque) callconv(.c) DbusBool;

/// libdbus's `DBusRemoveTimeoutFunction` and `DBusTimeoutToggledFunction`.
pub const DbusTimeoutFn = *const fn (*anyopaque, ?*anyopaque) callconv(.c) void;

/// The D-Bus constants both users send.
pub const Dbus = struct {
    const Self = @This();

    /// `DBUS_BUS_SESSION`.
    pub const bus_session: c_int = 0;
    /// `DBUS_TYPE_STRING`.
    pub const type_string: c_int = 's';
    /// `DBUS_TYPE_INT32`.
    pub const type_int32: c_int = 'i';
    /// `DBUS_TYPE_UINT32`.
    pub const type_uint32: c_int = 'u';
    /// `DBUS_TYPE_BOOLEAN`.
    pub const type_bool: c_int = 'b';
    /// `DBUS_TYPE_BYTE`.
    pub const type_byte: c_int = 'y';
    /// `DBUS_TYPE_ARRAY`.
    pub const type_array: c_int = 'a';
    /// `DBUS_TYPE_VARIANT`.
    pub const type_variant: c_int = 'v';
    /// `DBUS_TYPE_STRUCT`.
    pub const type_struct: c_int = 'r';
    /// `DBUS_TYPE_DICT_ENTRY`.
    pub const type_dict_entry: c_int = 'e';
};

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    // Nothing here does I/O to trace.
    _ = log;
}

test "the ABI structs hold libdbus's 64-bit layouts" {
    // libdbus writes 72 bytes into an iterator: it may be larger, never smaller.
    try std.testing.expect(@sizeOf(DbusMessageIter) >= 72);
    try std.testing.expectEqual(@as(usize, 8), @alignOf(DbusMessageIter));
    try std.testing.expectEqual(@as(usize, 32), @sizeOf(DbusError));
}
