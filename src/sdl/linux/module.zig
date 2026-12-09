//! The Linux platform code: the tray icon over D-Bus (StatusNotifierItem),
//! the freedesktop entry, GTK and what is built on it (the native-view host
//! and WebKitGTK web pages), and GStreamer video, all loaded at run time.
//! Other targets reach it only through the compile-time selectors in the
//! parent module (`VideoBackend`, `NativeBackend`, `WebBackend`) and the
//! Linux branches of `App` and the event loop.

const std = @import("std");
const log = std.log.scoped(.ziggui_linux_module);
const mod = @import("../module.zig");

/// The Linux status item: a StatusNotifierItem over D-Bus.
pub const StatusNotifier = @import("status_notifier.zig").StatusNotifier;
/// The Linux notifications: the freedesktop notification service over D-Bus.
pub const FreedesktopNotificationBackend = @import("freedesktop_notification_backend.zig").FreedesktopNotificationBackend;
/// The Linux Reduce Motion: GNOME's `enable-animations` through the XDG settings portal, followed as it changes.
pub const SettingsPortal = @import("settings_portal.zig").SettingsPortal;
/// Sleep held off on Linux: GNOME's session manager's `Inhibit`, else the XDG inhibit portal's, with the Suspend flag.
pub const SleepInhibitor = @import("sleep_inhibitor.zig").SleepInhibitor;
/// The loop woken on X11 while the screensaver is held off, so SDL's 30-second screensaver reset keeps running.
pub const X11ScreensaverPump = @import("x11_screensaver_pump.zig").X11ScreensaverPump;
/// The D-Bus constants the status item, the notifications and the portals share.
pub const Dbus = @import("dbus.zig").Dbus;
/// A libdbus connection.
pub const DbusConnection = @import("dbus.zig").DbusConnection;
/// A libdbus message.
pub const DbusMessage = @import("dbus.zig").DbusMessage;
/// libdbus's `dbus_bool_t`.
pub const DbusBool = @import("dbus.zig").DbusBool;
/// libdbus's `DBusError`.
pub const DbusError = @import("dbus.zig").DbusError;
/// libdbus's `DBusMessageIter`, with room for its 72 bytes on 64-bit.
pub const DbusMessageIter = @import("dbus.zig").DbusMessageIter;
/// What a libdbus message handler did with a message.
pub const DbusHandlerResult = @import("dbus.zig").DbusHandlerResult;
/// A libdbus message handler.
pub const DbusMessageFn = @import("dbus.zig").DbusMessageFn;
/// libdbus's add-timeout function type.
pub const DbusAddTimeoutFn = @import("dbus.zig").DbusAddTimeoutFn;
/// libdbus's remove- and toggle-timeout function type.
pub const DbusTimeoutFn = @import("dbus.zig").DbusTimeoutFn;
/// A libdbus connection on the `DescriptorWatcher`: socket, bounded dispatch, timeouts.
pub const DbusSource = @import("dbus_source.zig").DbusSource;
/// The unique bus name a service answered from: only its signals are believed.
pub const DbusOwner = @import("dbus_owner.zig").DbusOwner;
/// libdbus, loaded once for every D-Bus client.
pub const Libdbus = @import("libdbus.zig").Libdbus;
/// libdbus's entry points, each named for its C function.
pub const LibdbusApi = @import("libdbus.zig").LibdbusApi;
/// Linux desktop integration: the running executable's freedesktop entry and icon.
pub const DesktopInstall = @import("desktop_install.zig").DesktopInstall;
/// The Linux media player: GStreamer's `playbin`, its frames drawn by ziggui.
pub const GstreamerPlayer = @import("gstreamer_player.zig").GstreamerPlayer;
/// The Linux audio outputs: GStreamer's device monitor, and a device's sink for a player.
pub const GstreamerAudioOutputs = @import("gstreamer_audio_outputs.zig").GstreamerAudioOutputs;
/// GStreamer and its app sink, loaded at run time.
pub const Gstreamer = @import("gstreamer.zig").Gstreamer;
/// The GStreamer entry points `Gstreamer.start` resolves.
pub const GstreamerApi = @import("gstreamer.zig").GstreamerApi;
/// GStreamer's mini-object head.
pub const GstMiniObject = @import("gstreamer.zig").GstMiniObject;
/// GStreamer's bus message.
pub const GstMessage = @import("gstreamer.zig").GstMessage;
/// GLib's linked list node (the device monitor's devices).
pub const GList = @import("gstreamer.zig").GList;
/// A mapped GStreamer buffer.
pub const GstMapInfo = @import("gstreamer.zig").GstMapInfo;
/// The app sink's callbacks.
pub const GstAppSinkCallbacks = @import("gstreamer.zig").GstAppSinkCallbacks;
/// GTK 3, WebKitGTK and the Xlib calls around them, loaded at run time.
pub const Gtk = @import("gtk.zig").Gtk;
/// The GTK entry points `Gtk.start` resolves.
pub const GtkApi = @import("gtk.zig").GtkApi;
/// GLib's `gboolean`.
pub const Gboolean = @import("gtk.zig").Gboolean;
/// GLib's `GPollFD`.
pub const GpollFd = @import("gtk.zig").GpollFd;
/// GLib's `GError`.
pub const Gerror = @import("gtk.zig").Gerror;
/// The fields every `GdkEvent` starts with.
pub const GdkEventAny = @import("gtk.zig").GdkEventAny;
/// GDK's key event.
pub const GdkEventKey = @import("gtk.zig").GdkEventKey;
/// GDK's focus event.
pub const GdkEventFocus = @import("gtk.zig").GdkEventFocus;
/// Runs GLib's main context inside the SDL loop.
pub const GlibPump = @import("glib_pump.zig").GlibPump;
/// The one thread waiting on file descriptors for the loop (GLib's, D-Bus's, the activation pipe).
pub const DescriptorWatcher = @import("descriptor_watcher.zig").DescriptorWatcher;
/// What the sources add to one wait of the `DescriptorWatcher`.
pub const DescriptorSet = @import("descriptor_set.zig").DescriptorSet;
/// One source the `DescriptorWatcher` watches: its descriptors before a wait, its work after.
pub const WatchedSource = @import("watched_source.zig").WatchedSource;
/// Loads a C library's entry points at run time (`Gtk`, `Gstreamer`).
pub const DynamicApi = @import("dynamic_api.zig").DynamicApi;
/// The Linux native-view host: app `GtkWidget`s in X11 child windows of SDL's.
pub const GtkNativeHost = @import("gtk_native_host.zig").GtkNativeHost;
/// The Linux web view: a WebKitGTK `WebKitWebView` per `WebPage`.
pub const WebKitGtkBackend = @import("web_kit_gtk_backend.zig").WebKitGtkBackend;

// -----------------------------------------------------------------------------
// From the sdl module

/// The app and its window (`StatusNotifier` and `GtkNativeHost` reach the
/// app), from the sdl module.
pub const App = mod.App;
/// The target OS, from the sdl module.
pub const os_tag = mod.os_tag;
/// The platform backends (`VideoBackend`, `NativeBackend`, `WebOrigin`, …), from the sdl module.
pub const backends = mod.backends;
/// The windows' code (`WindowPainter`, `PopoverWindow`, `WindowIcon`, …), from the sdl module.
pub const window = mod.window;

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    // Nothing here does I/O to trace.
    _ = log;
    _ = @import("descriptor_watcher.zig");
    _ = @import("descriptor_set.zig");
    _ = @import("watched_source.zig");
    _ = @import("libdbus.zig");
    _ = @import("dbus_source.zig");
    _ = @import("dbus_owner.zig");
    _ = @import("dbus.zig");
}
