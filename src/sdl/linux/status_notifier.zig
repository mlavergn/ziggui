//! The Linux status item: a StatusNotifierItem published over D-Bus, so a
//! click on the tray icon reaches the app as `Activate` (the macOS status-item
//! click) instead of opening a menu. SDL's tray goes through AppIndicator,
//! which answers `Activate` with an error and leaves hosts to show its menu.
//!
//! libdbus is loaded at run time (`Libdbus`, shared with the notifications),
//! so the build needs no D-Bus headers and a system without it falls back to
//! SDL's tray. Everything runs
//! on the UI thread: the connection is a source of the `DescriptorWatcher`,
//! which wakes the loop when the bus has something, and a click reaches the
//! UI loop through `StatusNotifier.takeClick`.

const std = @import("std");
const log = std.log.scoped(.ziggui_status_notifier);
const mod = @import("module.zig");
const sdl = @import("../module.zig");
const task = @import("task");

/// libdbus's `DBusObjectPathVTable`.
const VTable = extern struct {
    const Self = @This();

    /// Called when the path is unregistered.
    unregister: ?*const anyopaque = null,
    /// Called for each message to the path.
    message: mod.DbusMessageFn,
    /// libdbus's reserved slots.
    pad: [4]?*const anyopaque = @splat(null),
};

/// The Linux status item's D-Bus state. One per process (`shared`), all of
/// it the UI thread's.
pub const StatusNotifier = struct {
    const Self = @This();

    /// `DBUS_NAME_FLAG_DO_NOT_QUEUE`.
    const name_do_not_queue: c_uint = 4;

    const item_path = "/StatusNotifierItem";
    const item_interface = "org.kde.StatusNotifierItem";
    const properties_interface = "org.freedesktop.DBus.Properties";
    const watcher = "org.kde.StatusNotifierWatcher";

    /// The item's object-path handlers (static, as libdbus keeps the pointer).
    const vtable: VTable = .{ .message = Self.handle };

    /// No `Menu`: hosts then send `Activate`/`ContextMenu` for both buttons.
    const property_names = [_][:0]const u8{ "Category", "Id", "Title", "Status", "ItemIsMenu", "IconPixmap", "ToolTip" };

    /// libdbus's entry points (`Libdbus.load`), once `create` loaded them.
    api: *const mod.LibdbusApi = undefined,

    /// The item's connection on the `DescriptorWatcher`.
    source: mod.DbusSource = .{ .name = "the tray item" },

    /// The item's bus name.
    bus_name: [64:0]u8 = @splat(0),

    /// The item's title and tooltip.
    title: [128:0]u8 = @splat(0),

    /// The icon as ARGB32 in network byte order, the StatusNotifierItem pixmap format.
    argb: []u8 = &.{},

    /// The icon's width, in pixels.
    icon_width: i32 = 0,

    /// The icon's height, in pixels.
    icon_height: i32 = 0,

    /// A click is waiting for the UI loop.
    click_pending: std.atomic.Value(bool) = std.atomic.Value(bool).init(false),

    /// The waiting click's x, in screen coordinates.
    click_x: std.atomic.Value(i32) = std.atomic.Value(i32).init(0),

    /// The waiting click's y, in screen coordinates.
    click_y: std.atomic.Value(i32) = std.atomic.Value(i32).init(0),

    /// The process's status notifier.
    var shared_notifier: Self = .{};

    /// The process's status notifier.
    ///
    /// - Returns: the shared status notifier.
    pub fn shared() *Self {
        return &shared_notifier;
    }

    /// Publishes the item and registers it with the desktop's
    /// StatusNotifierWatcher, then has the `DescriptorWatcher` watch its
    /// connection. A click signals the loop (`RunLoop`, `.tray`), which
    /// picks it up through `takeClick`.
    ///
    /// - `self`: the status notifier.
    /// - `allocator`: owns the icon's ARGB copy for the process's life.
    /// - `rgba`: the icon, row-major RGBA8.
    /// - `width`: the icon's width, in pixels.
    /// - `height`: the icon's height, in pixels.
    /// - `tooltip`: the item's title and tooltip.
    /// - Returns: false when `rgba` is not `width * height * 4` bytes, or
    ///   there is no D-Bus or no tray host listening; the caller then falls
    ///   back to SDL's tray.
    pub fn create(self: *Self, allocator: std.mem.Allocator, rgba: []const u8, width: c_int, height: c_int, tooltip: []const u8) bool {
        log.debug("{s}:{d} :: {s}", .{ @src().file, @src().line, @src().fn_name });
        // The pixmap is sent as `width` x `height`; other bytes would misdraw.
        if (!sdl.window.WindowIcon.pixelsMatch(rgba, width, height)) return false;
        self.api = mod.Libdbus.load() orelse return false;
        const connection = self.source.connect(self.api) orelse return false;
        // A connection given up before it is watched is let go.
        var kept = false;
        defer if (!kept) self.source.abandon();
        var dbus_error: mod.DbusError = .{};
        self.api.dbus_error_init(&dbus_error);
        defer self.api.dbus_error_free(&dbus_error);

        _ = std.mem.printSentinel(&self.bus_name, "org.kde.StatusNotifierItem-{d}-1", .{std.os.linux.getpid()}, 0) catch |err| {
            log.info("no tray item: no bus name [{t}]", .{err});
            return false;
        };
        if (self.api.dbus_bus_request_name(connection, &self.bus_name, Self.name_do_not_queue, &dbus_error) != 1) {
            log.info("no tray item: its bus name was refused", .{});
            return false;
        }
        if (self.api.dbus_connection_try_register_object_path(connection, Self.item_path, @ptrCast(&Self.vtable), null, &dbus_error) == 0) {
            log.info("no tray item: its object path was refused", .{});
            return false;
        }

        // Pixmap first: the watcher asks for properties as soon as we register.
        self.argb = allocator.alloc(u8, rgba.len) catch |err| {
            log.info("no tray item: no icon copy [{t}]", .{err});
            return false;
        };
        var index: usize = 0;
        while (index + 3 < rgba.len) : (index += 4) {
            self.argb[index] = rgba[index + 3];
            self.argb[index + 1] = rgba[index];
            self.argb[index + 2] = rgba[index + 1];
            self.argb[index + 3] = rgba[index + 2];
        }
        self.icon_width = width;
        self.icon_height = height;
        const title = Self.utf8Prefix(tooltip, self.title.len);
        self.title = @splat(0);
        @memcpy(self.title[0..title.len], title);

        const register = self.registerMessage() orelse {
            log.info("no tray item: no registration to send", .{});
            return false;
        };
        defer self.api.dbus_message_unref(register);
        const reply = self.api.dbus_connection_send_with_reply_and_block(connection, register, 2000, &dbus_error) orelse {
            log.info("no tray item: no tray host registered it", .{});
            return false;
        };
        self.api.dbus_message_unref(reply);

        // A restarted tray host (the panel reloading) forgets the item: register
        // again when the watcher's name gets a new owner.
        self.api.dbus_bus_add_match(connection, "type='signal',interface='" ++ mod.Dbus.service_dbus ++ "',member='NameOwnerChanged',arg0='" ++ Self.watcher ++ "'", null);
        if (self.api.dbus_connection_add_filter(connection, Self.watcherChanged, null, null) == 0) log.info("the tray item is not registered again when the tray host restarts: libdbus took no filter", .{});

        self.source.watch();
        kept = true;
        return true;
    }

    /// Takes the click since the last call, if any.
    ///
    /// - `self`: the status notifier.
    /// - Returns: the screen position the host reported, (0, 0) when it sends
    ///   none (COSMIC), or null with no click.
    pub fn takeClick(self: *Self) ?[2]i32 {
        if (!self.click_pending.swap(false, .acquire)) return null;
        return .{ self.click_x.load(.monotonic), self.click_y.load(.monotonic) };
    }

    /// A `RegisterStatusNotifierItem` call carrying the item's bus name.
    ///
    /// - `self`: the item.
    /// - Returns: the call, or null when it could not be made.
    fn registerMessage(self: *Self) ?*mod.DbusMessage {
        const message = self.api.dbus_message_new_method_call(Self.watcher, "/StatusNotifierWatcher", Self.watcher, "RegisterStatusNotifierItem") orelse return null;
        var iterator: mod.DbusMessageIter = .{};
        self.api.dbus_message_iter_init_append(message, &iterator);
        const name_pointer: [*:0]const u8 = &self.bus_name;
        _ = self.api.dbus_message_iter_append_basic(&iterator, mod.Dbus.type_string, @ptrCast(&name_pointer));
        return message;
    }

    /// The watcher's owner changed: register again with the new one.
    ///
    /// - `connection`: the item's connection.
    /// - `message`: the signal.
    /// - Returns: whether the signal was handled.
    fn watcherChanged(connection: *mod.DbusConnection, message: *mod.DbusMessage, _: ?*anyopaque) callconv(.c) mod.DbusHandlerResult {
        const self = Self.shared();
        if (self.api.dbus_message_is_signal(message, mod.Dbus.service_dbus, "NameOwnerChanged") == 0) return .notYetHandled;
        // Arguments: name, old owner, new owner; an empty new owner means it left.
        var iterator: mod.DbusMessageIter = .{};
        var new_owner: [*:0]const u8 = "";
        if (self.api.dbus_message_iter_init(message, &iterator) != 0 and self.api.dbus_message_iter_next(&iterator) != 0 and self.api.dbus_message_iter_next(&iterator) != 0 and self.api.dbus_message_iter_get_arg_type(&iterator) == mod.Dbus.type_string)
            self.api.dbus_message_iter_get_basic(&iterator, @ptrCast(&new_owner));
        if (new_owner[0] != 0) if (self.registerMessage()) |register| {
            _ = self.api.dbus_connection_send(connection, register, null);
            self.api.dbus_message_unref(register);
        };
        return .notYetHandled;
    }

    /// The item's object-path handler: clicks, and the property reads.
    ///
    /// - `connection`: the item's connection.
    /// - `message`: the call.
    /// - Returns: whether the call was handled.
    fn handle(connection: *mod.DbusConnection, message: *mod.DbusMessage, _: ?*anyopaque) callconv(.c) mod.DbusHandlerResult {
        const self = Self.shared();
        if (self.api.dbus_message_is_method_call(message, Self.item_interface, "Activate") != 0 or
            self.api.dbus_message_is_method_call(message, Self.item_interface, "SecondaryActivate") != 0 or
            self.api.dbus_message_is_method_call(message, Self.item_interface, "ContextMenu") != 0)
        {
            var iterator: mod.DbusMessageIter = .{};
            var x: i32 = 0;
            var y: i32 = 0;
            if (self.api.dbus_message_iter_init(message, &iterator) != 0 and self.api.dbus_message_iter_get_arg_type(&iterator) == mod.Dbus.type_int32) {
                self.api.dbus_message_iter_get_basic(&iterator, &x);
                if (self.api.dbus_message_iter_next(&iterator) != 0 and self.api.dbus_message_iter_get_arg_type(&iterator) == mod.Dbus.type_int32) self.api.dbus_message_iter_get_basic(&iterator, &y);
            }
            self.click_x.store(x, .monotonic);
            self.click_y.store(y, .monotonic);
            self.click_pending.store(true, .release);
            // The click runs on the UI thread at the next pass (`StatusItem`).
            task.Task.main(.{ .context = null, .function = sdl.window.StatusItem.linuxClicked });
            return self.replyEmpty(connection, message);
        }
        if (self.api.dbus_message_is_method_call(message, Self.item_interface, "Scroll") != 0 or
            self.api.dbus_message_is_method_call(message, Self.item_interface, "ProvideXdgActivationToken") != 0)
            return self.replyEmpty(connection, message);
        if (self.api.dbus_message_is_method_call(message, Self.properties_interface, "GetAll") != 0) {
            const reply = self.api.dbus_message_new_method_return(message) orelse return .needMemory;
            defer self.api.dbus_message_unref(reply);
            var iterator: mod.DbusMessageIter = .{};
            self.api.dbus_message_iter_init_append(reply, &iterator);
            var dictionary: mod.DbusMessageIter = .{};
            _ = self.api.dbus_message_iter_open_container(&iterator, mod.Dbus.type_array, "{sv}", &dictionary);
            for (Self.property_names) |name| {
                var entry: mod.DbusMessageIter = .{};
                _ = self.api.dbus_message_iter_open_container(&dictionary, mod.Dbus.type_dict_entry, null, &entry);
                self.appendString(&entry, name);
                self.appendProperty(&entry, name);
                _ = self.api.dbus_message_iter_close_container(&dictionary, &entry);
            }
            _ = self.api.dbus_message_iter_close_container(&iterator, &dictionary);
            _ = self.api.dbus_connection_send(connection, reply, null);
            return .handled;
        }
        if (self.api.dbus_message_is_method_call(message, Self.properties_interface, "Get") != 0) {
            var iterator: mod.DbusMessageIter = .{};
            var name: [*:0]const u8 = "";
            if (self.api.dbus_message_iter_init(message, &iterator) != 0 and self.api.dbus_message_iter_next(&iterator) != 0 and self.api.dbus_message_iter_get_arg_type(&iterator) == mod.Dbus.type_string)
                self.api.dbus_message_iter_get_basic(&iterator, @ptrCast(&name));
            const property = std.mem.span(name);
            for (Self.property_names) |property_name| if (std.mem.eql(u8, property_name, property)) {
                const reply = self.api.dbus_message_new_method_return(message) orelse return .needMemory;
                defer self.api.dbus_message_unref(reply);
                var out: mod.DbusMessageIter = .{};
                self.api.dbus_message_iter_init_append(reply, &out);
                self.appendProperty(&out, property_name);
                _ = self.api.dbus_connection_send(connection, reply, null);
                return .handled;
            };
        }
        // libdbus answers anything else with UnknownMethod.
        return .notYetHandled;
    }

    /// Answers a method call with an empty return.
    ///
    /// - `self`: the item.
    /// - `connection`: the item's connection.
    /// - `message`: the call answered.
    /// - Returns: handled.
    fn replyEmpty(self: *Self, connection: *mod.DbusConnection, message: *mod.DbusMessage) mod.DbusHandlerResult {
        const reply = self.api.dbus_message_new_method_return(message) orelse return .needMemory;
        _ = self.api.dbus_connection_send(connection, reply, null);
        self.api.dbus_message_unref(reply);
        return .handled;
    }

    /// Appends property `name` as a variant.
    ///
    /// - `self`: the item.
    /// - `iterator`: where it is appended.
    /// - `name`: the property's name.
    fn appendProperty(self: *Self, iterator: *mod.DbusMessageIter, name: []const u8) void {
        const signature: [:0]const u8 = if (std.mem.eql(u8, name, "ItemIsMenu"))
            "b"
        else if (std.mem.eql(u8, name, "IconPixmap"))
            "a(iiay)"
        else if (std.mem.eql(u8, name, "ToolTip"))
            "(sa(iiay)ss)"
        else
            "s";
        var variant: mod.DbusMessageIter = .{};
        _ = self.api.dbus_message_iter_open_container(iterator, mod.Dbus.type_variant, signature, &variant);
        if (std.mem.eql(u8, name, "Category")) {
            self.appendString(&variant, "ApplicationStatus");
        } else if (std.mem.eql(u8, name, "Id")) {
            self.appendString(&variant, std.mem.sliceTo(&self.title, 0));
        } else if (std.mem.eql(u8, name, "Title")) {
            self.appendString(&variant, std.mem.sliceTo(&self.title, 0));
        } else if (std.mem.eql(u8, name, "Status")) {
            self.appendString(&variant, "Active");
        } else if (std.mem.eql(u8, name, "ItemIsMenu")) {
            const item_is_menu: mod.DbusBool = 0;
            _ = self.api.dbus_message_iter_append_basic(&variant, mod.Dbus.type_bool, &item_is_menu);
        } else if (std.mem.eql(u8, name, "IconPixmap")) {
            self.appendPixmaps(&variant, true);
        } else if (std.mem.eql(u8, name, "ToolTip")) {
            var tip: mod.DbusMessageIter = .{};
            _ = self.api.dbus_message_iter_open_container(&variant, mod.Dbus.type_struct, null, &tip);
            self.appendString(&tip, "");
            self.appendPixmaps(&tip, false);
            self.appendString(&tip, std.mem.sliceTo(&self.title, 0));
            self.appendString(&tip, "");
            _ = self.api.dbus_message_iter_close_container(&variant, &tip);
        }
        _ = self.api.dbus_message_iter_close_container(iterator, &variant);
    }

    /// Appends an `a(iiay)` holding the icon, or empty.
    ///
    /// - `self`: the item.
    /// - `iterator`: where it is appended.
    /// - `with_icon`: whether to include the icon.
    fn appendPixmaps(self: *Self, iterator: *mod.DbusMessageIter, with_icon: bool) void {
        var array: mod.DbusMessageIter = .{};
        _ = self.api.dbus_message_iter_open_container(iterator, mod.Dbus.type_array, "(iiay)", &array);
        if (with_icon) {
            var pixmap: mod.DbusMessageIter = .{};
            _ = self.api.dbus_message_iter_open_container(&array, mod.Dbus.type_struct, null, &pixmap);
            _ = self.api.dbus_message_iter_append_basic(&pixmap, mod.Dbus.type_int32, &self.icon_width);
            _ = self.api.dbus_message_iter_append_basic(&pixmap, mod.Dbus.type_int32, &self.icon_height);
            var bytes: mod.DbusMessageIter = .{};
            _ = self.api.dbus_message_iter_open_container(&pixmap, mod.Dbus.type_array, "y", &bytes);
            const pointer: [*]const u8 = self.argb.ptr;
            _ = self.api.dbus_message_iter_append_fixed_array(&bytes, mod.Dbus.type_byte, @ptrCast(&pointer), @intCast(self.argb.len));
            _ = self.api.dbus_message_iter_close_container(&pixmap, &bytes);
            _ = self.api.dbus_message_iter_close_container(&array, &pixmap);
        }
        _ = self.api.dbus_message_iter_close_container(iterator, &array);
    }

    /// Appends a string, cut to 256 bytes on a code-point boundary.
    ///
    /// - `self`: the item.
    /// - `iterator`: where it is appended.
    /// - `string`: the string.
    fn appendString(self: *Self, iterator: *mod.DbusMessageIter, string: []const u8) void {
        var buffer: [256:0]u8 = @splat(0);
        const prefix = Self.utf8Prefix(string, buffer.len);
        @memcpy(buffer[0..prefix.len], prefix);
        const pointer: [*:0]const u8 = &buffer;
        _ = self.api.dbus_message_iter_append_basic(iterator, mod.Dbus.type_string, @ptrCast(&pointer));
    }

    /// The longest prefix of `string` at most `limit` bytes long that ends on
    /// a code-point boundary. libdbus aborts the process on invalid UTF-8, so a
    /// string that is not valid UTF-8 becomes "".
    ///
    /// - `string`: the string to cut.
    /// - `limit`: the most bytes the prefix may hold.
    /// - Returns: the prefix, valid UTF-8.
    fn utf8Prefix(string: []const u8, limit: usize) []const u8 {
        var count = @min(string.len, limit);
        // Back off continuation bytes (10xxxxxx) so the cut lands before a lead byte.
        while (count > 0 and count < string.len and string[count] & 0xC0 == 0x80) count -= 1;
        const prefix = string[0..count];
        return if (std.unicode.utf8ValidateSlice(prefix)) prefix else "";
    }
};

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
}

test "status_notifier: utf8Prefix cuts on a code-point boundary" {
    // "é" is two bytes and "€" three: a byte cut inside either backs off before it.
    try std.testing.expectEqualStrings("ab", StatusNotifier.utf8Prefix("abé", 3));
    try std.testing.expectEqualStrings("abé", StatusNotifier.utf8Prefix("abé", 4));
    try std.testing.expectEqualStrings("a", StatusNotifier.utf8Prefix("a€", 3));
    try std.testing.expectEqualStrings("a€", StatusNotifier.utf8Prefix("a€", 8));
    try std.testing.expectEqualStrings("", StatusNotifier.utf8Prefix("\xff\xfe", 8));
}
