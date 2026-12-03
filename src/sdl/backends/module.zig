//! The platform backends the runtime installs, each choosing this OS's
//! implementation at compile time: video, audio, web and native views, the
//! clipboard, file dialogs, the keychain, authentication, audio devices, the
//! file manager and the system theme.

const std = @import("std");
const log = std.log.scoped(.ziggui_backends_module);

/// This OS's audio output listing for `AudioOutputs`.
pub const AudioBackend = @import("audio_backend.zig").AudioBackend;
/// This OS's media player for `Player`, and the placement of its pictures.
pub const VideoBackend = @import("video_backend.zig").VideoBackend;
/// This OS's web view for `WebPage`, installed as the loop starts.
pub const WebBackend = @import("web_backend.zig").WebBackend;
/// This OS's host for `NativeView`: placement, overlay hiding and keyboard focus.
pub const NativeBackend = @import("native_backend.zig").NativeBackend;
/// The native-view host for an OS with none: it places nothing.
pub const NativeHostStub = @import("native_host_stub.zig").NativeHostStub;
/// This OS's device-owner authentication for `AuthenticationContext`, installed as the loop starts.
pub const LocalAuthenticationBackend = @import("local_authentication_backend.zig").LocalAuthenticationBackend;
/// This OS's keychain for `Keychain`, installed as the loop starts (and by an app before `App.run`, to read a key sooner).
pub const SystemKeychainBackend = @import("system_keychain_backend.zig").SystemKeychainBackend;
/// This OS's notifications for `UserNotifications`, installed as the loop starts.
pub const SystemNotificationBackend = @import("system_notification_backend.zig").SystemNotificationBackend;
/// SDL's clipboard and URL handler for `Clipboard`, installed as the loop starts.
pub const SdlClipboard = @import("sdl_clipboard.zig").SdlClipboard;
/// SDL's open and save panels for `FileDialog` (and AppKit's for content types), installed as the loop starts.
pub const SdlFileDialog = @import("sdl_file_dialog.zig").SdlFileDialog;
/// SDL's audio devices for `AudioRecorder` and `AudioClipPlayer`.
pub const SdlAudioDevices = @import("sdl_audio_devices.zig").SdlAudioDevices;
/// Shows a local file in the system's file manager.
pub const FileManager = @import("file_manager.zig").FileManager;
/// The OS light/dark preference.
pub const SystemTheme = @import("system_theme.zig").SystemTheme;
/// The origin rule every web view's bridges apply.
pub const WebOrigin = @import("web_origin.zig").WebOrigin;
/// A video frame the player hands the renderer to draw under the surface (Windows).
pub const VideoUnderlay = @import("video_underlay.zig").VideoUnderlay;

// -----------------------------------------------------------------------------
// From the sdl module

/// The running app: its window, loop flag, handlers, and `run`, from the sdl module.
pub const App = @import("../module.zig").App;
/// The macOS native-view host: app `NSView`s above the Metal view, from the sdl module.
pub const AppKitNativeHost = @import("../module.zig").AppKitNativeHost;
/// The macOS media player: AVFoundation, its pictures behind the Metal view, from the sdl module.
pub const AvFoundationPlayer = @import("../module.zig").AvFoundationPlayer;
/// The system clipboard and the OS URL handler: the core's, which `SdlClipboard` backs, from the sdl module.
pub const Clipboard = @import("../module.zig").Clipboard;
/// The macOS audio outputs: Core Audio's output devices, by UID, from the sdl module.
pub const CoreAudioOutputs = @import("../module.zig").CoreAudioOutputs;
/// The Linux audio outputs: GStreamer's device monitor, and a device's sink for a player, from the sdl module.
pub const GstreamerAudioOutputs = @import("../module.zig").GstreamerAudioOutputs;
/// The Linux media player: GStreamer's `playbin`, its frames drawn by ziggui, from the sdl module.
pub const GstreamerPlayer = @import("../module.zig").GstreamerPlayer;
/// The Linux native-view host: app `GtkWidget`s in X11 child windows of SDL's, from the sdl module.
pub const GtkNativeHost = @import("../module.zig").GtkNativeHost;
/// The macOS device-owner authentication: LocalAuthentication's `LAContext` (Touch ID), from the sdl module.
pub const LaContextBackend = @import("../module.zig").LaContextBackend;
/// The Windows media player: Media Foundation, its frames drawn under the surface, from the sdl module.
pub const MediaFoundationPlayer = @import("../module.zig").MediaFoundationPlayer;
/// The Windows audio outputs: the active render endpoints, by endpoint id, from the sdl module.
pub const MmDeviceAudioOutputs = @import("../module.zig").MmDeviceAudioOutputs;
/// The macOS open panel for content types: AppKit's `NSOpenPanel`, which can offer packages (apps), from the sdl module.
pub const NsOpenPanel = @import("../module.zig").NsOpenPanel;
/// The macOS keychain: the login keychain's generic-password items through the Security framework, from the sdl module.
pub const SecItemKeychainBackend = @import("../module.zig").SecItemKeychainBackend;
/// The macOS notifications: UserNotifications' `UNUserNotificationCenter`, from the sdl module.
pub const UnUserNotificationBackend = @import("../module.zig").UnUserNotificationBackend;
/// The Linux notifications: the freedesktop notification service over D-Bus, from the sdl module.
pub const FreedesktopNotificationBackend = @import("../module.zig").FreedesktopNotificationBackend;
/// The Windows notifications: the notification area's balloons, from the sdl module.
pub const ShellNotificationBackend = @import("../module.zig").ShellNotificationBackend;
/// The Linux web view: a WebKitGTK `WebKitWebView` per `WebPage`, placed by the native-view host, from the sdl module.
pub const WebKitGtkBackend = @import("../module.zig").WebKitGtkBackend;
/// The Windows web view: a WebView2 controller per `WebPage`, placed by the native-view host, from the sdl module.
pub const WebView2Backend = @import("../module.zig").WebView2Backend;
/// The Windows native-view host: child windows above SDL's swapchain, from the sdl module.
pub const Win32NativeHost = @import("../module.zig").Win32NativeHost;
/// The macOS web view: a `WKWebView` per `WebPage`, placed by the native-view host, from the sdl module.
pub const WkWebViewBackend = @import("../module.zig").WkWebViewBackend;
/// The OS this runtime is built for (a compile-time invariant), from the sdl module.
pub const os_tag = @import("../module.zig").os_tag;

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    // Nothing here does I/O to trace.
    _ = log;
    _ = @import("audio_backend.zig");
    _ = @import("video_backend.zig");
    _ = @import("web_backend.zig");
    _ = @import("native_backend.zig");
    _ = @import("native_host_stub.zig");
    _ = @import("local_authentication_backend.zig");
    _ = @import("system_keychain_backend.zig");
    _ = @import("sdl_clipboard.zig");
    _ = @import("sdl_file_dialog.zig");
    _ = @import("sdl_audio_devices.zig");
    _ = @import("file_manager.zig");
    _ = @import("system_theme.zig");
    _ = @import("web_origin.zig");
    _ = @import("video_underlay.zig");
}
