//! libdbus, loaded at run time once for every D-Bus client (the tray item,
//! the notifications, the settings portal, the `DbusSource` they run on), so
//! the build needs no D-Bus headers and a system without it goes without
//! them.

const std = @import("std");
const log = std.log.scoped(.ziggui_libdbus);
const mod = @import("module.zig");
const sdl = @import("../module.zig");

/// The libdbus entry points the D-Bus clients use, each named for its C function.
pub const LibdbusApi = struct {
    const Self = @This();

    /// `dbus_error_init`.
    dbus_error_init: *const fn (*mod.DbusError) callconv(.c) void,
    /// `dbus_error_free`.
    dbus_error_free: *const fn (*mod.DbusError) callconv(.c) void,
    /// `dbus_bus_get_private`.
    dbus_bus_get_private: *const fn (c_int, *mod.DbusError) callconv(.c) ?*mod.DbusConnection,
    /// `dbus_bus_request_name`.
    dbus_bus_request_name: *const fn (*mod.DbusConnection, [*:0]const u8, c_uint, *mod.DbusError) callconv(.c) c_int,
    /// `dbus_bus_add_match`.
    dbus_bus_add_match: *const fn (*mod.DbusConnection, [*:0]const u8, ?*mod.DbusError) callconv(.c) void,
    /// `dbus_connection_set_exit_on_disconnect`.
    dbus_connection_set_exit_on_disconnect: *const fn (*mod.DbusConnection, mod.DbusBool) callconv(.c) void,
    /// `dbus_connection_add_filter`.
    dbus_connection_add_filter: *const fn (*mod.DbusConnection, mod.DbusMessageFn, ?*anyopaque, ?*const anyopaque) callconv(.c) mod.DbusBool,
    /// `dbus_connection_try_register_object_path`.
    dbus_connection_try_register_object_path: *const fn (*mod.DbusConnection, [*:0]const u8, *const anyopaque, ?*anyopaque, *mod.DbusError) callconv(.c) mod.DbusBool,
    /// `dbus_connection_get_unix_fd`.
    dbus_connection_get_unix_fd: *const fn (*mod.DbusConnection, *c_int) callconv(.c) mod.DbusBool,
    /// `dbus_connection_read_write`.
    dbus_connection_read_write: *const fn (*mod.DbusConnection, c_int) callconv(.c) mod.DbusBool,
    /// `dbus_connection_get_dispatch_status`.
    dbus_connection_get_dispatch_status: *const fn (*mod.DbusConnection) callconv(.c) c_int,
    /// `dbus_connection_dispatch`.
    dbus_connection_dispatch: *const fn (*mod.DbusConnection) callconv(.c) c_int,
    /// `dbus_connection_has_messages_to_send`.
    dbus_connection_has_messages_to_send: *const fn (*mod.DbusConnection) callconv(.c) mod.DbusBool,
    /// `dbus_connection_set_timeout_functions`.
    dbus_connection_set_timeout_functions: *const fn (*mod.DbusConnection, mod.DbusAddTimeoutFn, mod.DbusTimeoutFn, mod.DbusTimeoutFn, ?*anyopaque, ?*const anyopaque) callconv(.c) mod.DbusBool,
    /// `dbus_connection_send`.
    dbus_connection_send: *const fn (*mod.DbusConnection, *mod.DbusMessage, ?*u32) callconv(.c) mod.DbusBool,
    /// `dbus_connection_send_with_reply`.
    dbus_connection_send_with_reply: *const fn (*mod.DbusConnection, *mod.DbusMessage, *?*anyopaque, c_int) callconv(.c) mod.DbusBool,
    /// `dbus_connection_send_with_reply_and_block`.
    dbus_connection_send_with_reply_and_block: *const fn (*mod.DbusConnection, *mod.DbusMessage, c_int, *mod.DbusError) callconv(.c) ?*mod.DbusMessage,
    /// `dbus_connection_close`.
    dbus_connection_close: *const fn (*mod.DbusConnection) callconv(.c) void,
    /// `dbus_connection_unref`.
    dbus_connection_unref: *const fn (*mod.DbusConnection) callconv(.c) void,
    /// `dbus_timeout_get_interval`.
    dbus_timeout_get_interval: *const fn (*anyopaque) callconv(.c) c_int,
    /// `dbus_timeout_get_enabled`.
    dbus_timeout_get_enabled: *const fn (*anyopaque) callconv(.c) mod.DbusBool,
    /// `dbus_timeout_handle`.
    dbus_timeout_handle: *const fn (*anyopaque) callconv(.c) mod.DbusBool,
    /// `dbus_pending_call_set_notify`.
    dbus_pending_call_set_notify: *const fn (*anyopaque, *const fn (*anyopaque, ?*anyopaque) callconv(.c) void, ?*anyopaque, ?*const fn (?*anyopaque) callconv(.c) void) callconv(.c) mod.DbusBool,
    /// `dbus_pending_call_steal_reply`.
    dbus_pending_call_steal_reply: *const fn (*anyopaque) callconv(.c) ?*mod.DbusMessage,
    /// `dbus_pending_call_unref`.
    dbus_pending_call_unref: *const fn (*anyopaque) callconv(.c) void,
    /// `dbus_message_new_method_call`.
    dbus_message_new_method_call: *const fn ([*:0]const u8, [*:0]const u8, [*:0]const u8, [*:0]const u8) callconv(.c) ?*mod.DbusMessage,
    /// `dbus_message_new_method_return`.
    dbus_message_new_method_return: *const fn (*mod.DbusMessage) callconv(.c) ?*mod.DbusMessage,
    /// `dbus_message_unref`.
    dbus_message_unref: *const fn (*mod.DbusMessage) callconv(.c) void,
    /// `dbus_message_get_type`.
    dbus_message_get_type: *const fn (*mod.DbusMessage) callconv(.c) c_int,
    /// `dbus_message_get_sender`.
    dbus_message_get_sender: *const fn (*mod.DbusMessage) callconv(.c) ?[*:0]const u8,
    /// `dbus_message_is_method_call`.
    dbus_message_is_method_call: *const fn (*mod.DbusMessage, [*:0]const u8, [*:0]const u8) callconv(.c) mod.DbusBool,
    /// `dbus_message_is_signal`.
    dbus_message_is_signal: *const fn (*mod.DbusMessage, [*:0]const u8, [*:0]const u8) callconv(.c) mod.DbusBool,
    /// `dbus_message_iter_init`.
    dbus_message_iter_init: *const fn (*mod.DbusMessage, *mod.DbusMessageIter) callconv(.c) mod.DbusBool,
    /// `dbus_message_iter_init_append`.
    dbus_message_iter_init_append: *const fn (*mod.DbusMessage, *mod.DbusMessageIter) callconv(.c) void,
    /// `dbus_message_iter_get_arg_type`.
    dbus_message_iter_get_arg_type: *const fn (*mod.DbusMessageIter) callconv(.c) c_int,
    /// `dbus_message_iter_get_basic`.
    dbus_message_iter_get_basic: *const fn (*mod.DbusMessageIter, *anyopaque) callconv(.c) void,
    /// `dbus_message_iter_next`.
    dbus_message_iter_next: *const fn (*mod.DbusMessageIter) callconv(.c) mod.DbusBool,
    /// `dbus_message_iter_recurse`.
    dbus_message_iter_recurse: *const fn (*mod.DbusMessageIter, *mod.DbusMessageIter) callconv(.c) void,
    /// `dbus_message_iter_append_basic`.
    dbus_message_iter_append_basic: *const fn (*mod.DbusMessageIter, c_int, *const anyopaque) callconv(.c) mod.DbusBool,
    /// `dbus_message_iter_append_fixed_array`.
    dbus_message_iter_append_fixed_array: *const fn (*mod.DbusMessageIter, c_int, *const anyopaque, c_int) callconv(.c) mod.DbusBool,
    /// `dbus_message_iter_open_container`.
    dbus_message_iter_open_container: *const fn (*mod.DbusMessageIter, c_int, ?[*:0]const u8, *mod.DbusMessageIter) callconv(.c) mod.DbusBool,
    /// `dbus_message_iter_close_container`.
    dbus_message_iter_close_container: *const fn (*mod.DbusMessageIter, *mod.DbusMessageIter) callconv(.c) mod.DbusBool,
};

/// libdbus, loaded once for the process on the UI thread.
pub const Libdbus = struct {
    const Self = @This();

    /// Whether libdbus loaded: unknown, yes, or no.
    var loaded: ?bool = null;

    /// The entry points, once loaded.
    var table: LibdbusApi = undefined;

    /// Loads libdbus once; a missing library or entry point is logged once.
    ///
    /// - Returns: the entry points, or null without libdbus.
    pub fn load() ?*const LibdbusApi {
        if (loaded == null) loaded = mod.DynamicApi.load(LibdbusApi, &table, &.{"libdbus-1.so.3"}, Self.libraryOf, "D-Bus (the tray item, notifications, Reduce Motion)");
        return if (loaded.?) &table else null;
    }

    /// Every entry point is libdbus's.
    ///
    /// - `name`: the entry point.
    /// - Returns: 0, the one library.
    fn libraryOf(comptime name: []const u8) usize {
        _ = name;
        return 0;
    }
};

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    // `load` reaches `dlopen`, which Windows has not.
    if (comptime sdl.os_tag == .linux) std.testing.refAllDecls(Libdbus);
    // Nothing here does I/O to trace.
    _ = log;
}

test "every libdbus entry point is named for its C function" {
    inline for (@typeInfo(LibdbusApi).@"struct".field_names) |name| {
        try std.testing.expect(std.mem.startsWith(u8, name, "dbus_"));
    }
}
