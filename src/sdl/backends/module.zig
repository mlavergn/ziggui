//! The platform backends the runtime installs, each choosing this OS's
//! implementation at compile time: video, audio, web and native views, the
//! clipboard, file dialogs, the keychain, authentication, audio devices, the
//! file manager, the system theme, Reduce Motion, and the screensaver and
//! sleep an app holds off.

const std = @import("std");
const log = std.log.scoped(.ziggui_backends_module);
const mod = @import("../module.zig");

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
/// SDL's local time and clock style for `TimeZone`, installed as the loop starts.
pub const SdlTimeZone = @import("sdl_time_zone.zig").SdlTimeZone;
/// SDL's image loading (PNG, JPEG) for `ImageDecoder`, installed as the loop starts.
pub const SdlImageDecoder = @import("sdl_image_decoder.zig").SdlImageDecoder;
/// SDL's open and save panels for `FileDialog` (and AppKit's for content types), installed as the loop starts.
pub const SdlFileDialog = @import("sdl_file_dialog.zig").SdlFileDialog;
/// SDL's audio devices for `AudioRecorder` and `AudioClipPlayer`.
pub const SdlAudioDevices = @import("sdl_audio_devices.zig").SdlAudioDevices;
/// Shows a local file in the system's file manager.
pub const FileManager = @import("file_manager.zig").FileManager;
/// The OS light/dark preference.
pub const SystemTheme = @import("system_theme.zig").SystemTheme;
/// This OS's Reduce Motion for `App.accessibilityReduceMotion`, followed while the loop runs.
pub const AccessibilityReduceMotion = @import("accessibility_reduce_motion.zig").AccessibilityReduceMotion;
/// This OS's screensaver and sleep assertions for `PowerAssertions`, installed as the loop starts.
pub const SystemPowerAssertions = @import("system_power_assertions.zig").SystemPowerAssertions;
/// The origin rule every web view's bridges apply.
pub const WebOrigin = @import("web_origin.zig").WebOrigin;
/// A video frame the player hands the renderer to draw under the surface (Windows).
pub const VideoUnderlay = @import("video_underlay.zig").VideoUnderlay;

// -----------------------------------------------------------------------------
// From the sdl module

/// The running app: its window, loop flag, handlers, and `run`, from the sdl module.
pub const App = mod.App;
/// The OS this runtime is built for (a compile-time invariant), from the sdl module.
pub const os_tag = mod.os_tag;
/// The Linux code (`Gtk`, `StatusNotifier`, `GstreamerPlayer`, …), from the sdl module.
pub const linux = mod.linux;
/// The macOS code (`Cocoa`, `AppKitNativeHost`, `AvFoundationPlayer`, …), from the sdl module.
pub const macos = mod.macos;
/// The Windows code (`Win32`, `Win32NativeHost`, `D3d12Interop`, …), from the sdl module.
pub const windows = mod.windows;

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
    _ = @import("sdl_time_zone.zig");
    _ = @import("sdl_image_decoder.zig");
    _ = @import("sdl_file_dialog.zig");
    _ = @import("sdl_audio_devices.zig");
    _ = @import("file_manager.zig");
    _ = @import("system_theme.zig");
    _ = @import("accessibility_reduce_motion.zig");
    _ = @import("system_power_assertions.zig");
    _ = @import("web_origin.zig");
    _ = @import("video_underlay.zig");
}
