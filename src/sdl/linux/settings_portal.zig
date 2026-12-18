//! The Linux Reduce Motion `App.accessibilityReduceMotion` follows: GNOME's
//! `org.gnome.desktop.interface` `enable-animations`, turned off, through
//! the XDG settings portal (`org.freedesktop.portal.Settings`) over D-Bus:
//! read once as the loop starts, then kept current from the portal's
//! `SettingChanged` signal, and read again whenever the portal's name gets
//! a new owner (`xdg-desktop-portal` restarted).
//!
//! Everything runs on the UI thread. Connecting is synchronous, as the loop
//! starts (`DbusSource.connect`: libdbus's connect and `Hello`, at once on a
//! desktop); after that the thread never waits on the bus: the connection
//! is a source of the `DescriptorWatcher`, each read is sent with its reply
//! taken as it comes (a pending call), and only signals from the portal's
//! own unique name, as its reply carries it, are believed.

const std = @import("std");
const log = std.log.scoped(.ziggui_settings_portal);
const mod = @import("module.zig");
const sdl = @import("../module.zig");

/// The settings portal's `enable-animations`, published into
/// `App.accessibilityReduceMotion`. A desktop without the portal, or whose
/// portal does not know the key, leaves it false.
pub const SettingsPortal = struct {
    const Self = @This();

    /// The portal's bus name.
    const service = "org.freedesktop.portal.Desktop";
    /// Its object.
    const service_path = "/org/freedesktop/portal/desktop";
    /// The settings interface.
    const interface = "org.freedesktop.portal.Settings";
    /// The setting's namespace.
    const setting_namespace = "org.gnome.desktop.interface";
    /// The setting: whether animations are on.
    const setting_key = "enable-animations";
    /// How long a read's reply may take, in milliseconds: the portal may be
    /// started for it.
    const reply_timeout_ms: c_int = 5000;
    /// How many variants deep a value is unwrapped (`Read` wraps it twice).
    const max_variant_depth: usize = 4;

    /// Whether the bus was reached: unknown, yes, or no.
    var started: ?bool = null;
    /// libdbus's entry points (`Libdbus.load`), once `start` loaded them.
    var api: *const mod.LibdbusApi = undefined;
    /// The connection on the `DescriptorWatcher`.
    var source: mod.DbusSource = .{ .name = "the settings portal" };
    /// The portal's unique bus name, from its reply: only its signals are
    /// believed. Forgotten as the portal's name changes owner.
    var service_owner: mod.DbusOwner = .{};

    /// Connects to the session bus once, follows the setting's changes and
    /// asks for its value; on the UI thread, as the loop starts. Without
    /// libdbus or a session bus, logged, the setting stays false.
    pub fn start() void {
        log.debug("{s}:{d} :: {s}", .{ @src().file, @src().line, @src().fn_name });
        if (started != null) return;
        started = false;
        api = mod.Libdbus.load() orelse return;
        const opened = source.connect(api) orelse return;
        // Only this one setting's changes, from the portal: any client could send a signal by its name.
        api.dbus_bus_add_match(opened, "type='signal',sender='" ++ service ++ "',interface='" ++ interface ++ "',member='SettingChanged',path='" ++ service_path ++ "',arg0='" ++ setting_namespace ++ "',arg1='" ++ setting_key ++ "'", null);
        // The portal restarting (a new owner of its name), from the bus itself.
        api.dbus_bus_add_match(opened, "type='signal',sender='" ++ mod.Dbus.service_dbus ++ "',interface='" ++ mod.Dbus.service_dbus ++ "',member='NameOwnerChanged',arg0='" ++ service ++ "'", null);
        if (api.dbus_connection_add_filter(opened, Self.signalArrived, null, null) == 0) log.info("Reduce Motion is read once: its changes would be lost", .{});
        source.watch();
        started = true;
        Self.readSetting();
    }

    /// Asks the portal for the setting: `ReadOne` (the portal's version 2)
    /// first, an older portal's `Read` if it refuses (`readOneReplied`).
    fn readSetting() void {
        Self.read("ReadOne", Self.readOneReplied);
    }

    /// Asks the portal for the setting, its reply taken as it comes.
    ///
    /// - `method`: `ReadOne`, or the older `Read`.
    /// - `replied`: what takes the reply.
    fn read(method: [*:0]const u8, replied: *const fn (*anyopaque, ?*anyopaque) callconv(.c) void) void {
        const connection = source.connection orelse return;
        const message = api.dbus_message_new_method_call(service, service_path, interface, method) orelse
            return log.info("Reduce Motion is not read: no call to send", .{});
        defer api.dbus_message_unref(message);
        var arguments: mod.DbusMessageIter = .{};
        api.dbus_message_iter_init_append(message, &arguments);
        const namespace: [*:0]const u8 = setting_namespace;
        const key: [*:0]const u8 = setting_key;
        _ = api.dbus_message_iter_append_basic(&arguments, mod.Dbus.type_string, @ptrCast(&namespace));
        _ = api.dbus_message_iter_append_basic(&arguments, mod.Dbus.type_string, @ptrCast(&key));
        var pending: ?*anyopaque = null;
        if (api.dbus_connection_send_with_reply(connection, message, &pending, reply_timeout_ms) == 0 or pending == null)
            return log.info("Reduce Motion is not read: the call was not sent", .{});
        defer api.dbus_pending_call_unref(pending.?);
        if (api.dbus_pending_call_set_notify(pending.?, replied, null, null) == 0) log.info("Reduce Motion is not read: its reply would be lost", .{});
    }

    /// `ReadOne`'s reply came: the setting, or a refusal, which asks again
    /// with `Read` (a portal older than version 2).
    ///
    /// - `pending`: the pending call.
    /// - `context`: unused.
    fn readOneReplied(pending: *anyopaque, context: ?*anyopaque) callconv(.c) void {
        _ = context;
        if (!Self.takeReply(pending)) Self.read("Read", Self.readReplied);
    }

    /// `Read`'s reply came: the setting, or a refusal (no such setting), logged.
    ///
    /// - `pending`: the pending call.
    /// - `context`: unused.
    fn readReplied(pending: *anyopaque, context: ?*anyopaque) callconv(.c) void {
        _ = context;
        if (!Self.takeReply(pending)) log.info("Reduce Motion is not followed: the settings portal has no {s}", .{setting_key});
    }

    /// Takes a read's reply: keeps the portal's unique name and publishes
    /// the setting.
    ///
    /// - `pending`: the pending call.
    /// - Returns: false when the portal refused, or answered with no boolean.
    fn takeReply(pending: *anyopaque) bool {
        const reply = api.dbus_pending_call_steal_reply(pending) orelse return false;
        defer api.dbus_message_unref(reply);
        if (api.dbus_message_get_type(reply) != mod.Dbus.message_type_method_return) return false;
        var results: mod.DbusMessageIter = .{};
        if (api.dbus_message_iter_init(reply, &results) == 0) return false;
        const animates = Self.booleanIn(&results) orelse return false;
        // The portal answers from its unique name: the one its signals carry.
        if (api.dbus_message_get_sender(reply)) |owner| service_owner.remember(std.mem.span(owner));
        sdl.App.setAccessibilityReduceMotion(!animates);
        return true;
    }

    /// The portal's `SettingChanged` for `enable-animations`, from the portal
    /// itself: publishes the new value. The bus's `NameOwnerChanged` for the
    /// portal's name: the old owner is forgotten and, with a new one, the
    /// setting read again, as at start.
    ///
    /// - `connection`: the connection; unused.
    /// - `message`: the message.
    /// - `context`: unused.
    /// - Returns: whether it was one of ours.
    fn signalArrived(connection: *mod.DbusConnection, message: *mod.DbusMessage, context: ?*anyopaque) callconv(.c) mod.DbusHandlerResult {
        _ = connection;
        _ = context;
        if (api.dbus_message_is_signal(message, mod.Dbus.service_dbus, "NameOwnerChanged") != 0) return Self.ownerChanged(message);
        if (api.dbus_message_is_signal(message, interface, "SettingChanged") == 0) return .notYetHandled;
        // Only the portal's own: any client may send a signal by its name straight to this connection.
        const sender = api.dbus_message_get_sender(message) orelse return .handled;
        if (!service_owner.isSender(std.mem.span(sender))) return .handled;
        var arguments: mod.DbusMessageIter = .{};
        if (api.dbus_message_iter_init(message, &arguments) == 0) return .handled;
        if (!Self.stringIs(&arguments, setting_namespace) or api.dbus_message_iter_next(&arguments) == 0) return .handled;
        if (!Self.stringIs(&arguments, setting_key) or api.dbus_message_iter_next(&arguments) == 0) return .handled;
        const animates = Self.booleanIn(&arguments) orelse return .handled;
        sdl.App.setAccessibilityReduceMotion(!animates);
        return .handled;
    }

    /// The bus's `NameOwnerChanged` (name, old owner, new owner): for the
    /// portal's name, from the bus itself, forgets the old owner and, when
    /// there is a new one, reads the setting again, which may have changed
    /// while no portal answered; its reply names the new owner.
    ///
    /// - `message`: the signal.
    /// - Returns: `.handled` when it was the portal's; else `.notYetHandled`.
    fn ownerChanged(message: *mod.DbusMessage) mod.DbusHandlerResult {
        // Only the bus's own: any client may send a signal by that name straight to this connection.
        const sender = api.dbus_message_get_sender(message) orelse return .notYetHandled;
        if (!std.mem.eql(u8, std.mem.span(sender), mod.Dbus.service_dbus)) return .notYetHandled;
        var arguments: mod.DbusMessageIter = .{};
        if (api.dbus_message_iter_init(message, &arguments) == 0 or !Self.stringIs(&arguments, service)) return .notYetHandled;
        service_owner.forget();
        if (api.dbus_message_iter_next(&arguments) == 0 or api.dbus_message_iter_next(&arguments) == 0) return .handled;
        // An empty new owner: the portal left; the next owner's change reads it again.
        if (Self.stringIs(&arguments, "")) return .handled;
        Self.readSetting();
        return .handled;
    }

    /// Whether the argument an iterator is on is a given string.
    ///
    /// - `iterator`: the iterator.
    /// - `expected`: the string.
    /// - Returns: true when it is that string.
    fn stringIs(iterator: *mod.DbusMessageIter, expected: []const u8) bool {
        if (api.dbus_message_iter_get_arg_type(iterator) != mod.Dbus.type_string) return false;
        var text: [*:0]const u8 = "";
        api.dbus_message_iter_get_basic(iterator, @ptrCast(&text));
        return std.mem.eql(u8, std.mem.span(text), expected);
    }

    /// The boolean an iterator's argument holds, through the variants
    /// wrapping it (`ReadOne` and the signal wrap it once, `Read` twice).
    ///
    /// - `iterator`: the iterator, on the value.
    /// - Returns: the boolean, or null when the value is none.
    fn booleanIn(iterator: *mod.DbusMessageIter) ?bool {
        var current = iterator.*;
        for (0..max_variant_depth) |_| {
            switch (api.dbus_message_iter_get_arg_type(&current)) {
                mod.Dbus.type_bool => {
                    var value: mod.DbusBool = 0;
                    api.dbus_message_iter_get_basic(&current, @ptrCast(&value));
                    return value != 0;
                },
                mod.Dbus.type_variant => {
                    var inner: mod.DbusMessageIter = .{};
                    api.dbus_message_iter_recurse(&current, &inner);
                    current = inner;
                },
                else => return null,
            }
        }
        return null;
    }
};

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
}

test "settings portal answers enable-animations on a desktop session" {
    // Only where a session bus runs a settings portal (a desktop session, not CI).
    if (comptime sdl.os_tag != .linux) return error.SkipZigTest;
    if (std.c.getenv("DBUS_SESSION_BUS_ADDRESS") == null) return error.SkipZigTest;
    defer sdl.App.setAccessibilityReduceMotion(false);
    SettingsPortal.start();
    const connection = SettingsPortal.source.connection orelse return error.SkipZigTest;
    // The loop's watcher dispatches the connection; here, by hand until the reply came.
    var tries: usize = 0;
    while (!SettingsPortal.service_owner.isKnown()) : (tries += 1) {
        if (tries > 300) return error.SkipZigTest;
        _ = SettingsPortal.api.dbus_connection_read_write(connection, 10);
        while (SettingsPortal.api.dbus_connection_get_dispatch_status(connection) == 0) _ = SettingsPortal.api.dbus_connection_dispatch(connection);
    }
    // A reply with a boolean names the portal, whose signals are then believed.
    try std.testing.expect(SettingsPortal.service_owner.name[0] == ':');
}
