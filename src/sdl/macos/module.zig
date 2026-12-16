//! The macOS platform code: the Objective-C runtime bridge and what is built
//! on it (AppKit window chrome, AVFoundation video, the AppKit native-view
//! host, WebKit web pages, LocalAuthentication's Touch ID, AppKit's open
//! panel for content types, the Security framework's keychain). Other
//! targets reach none of it but through the compile-time selectors in the
//! parent module (`VideoBackend`, `NativeBackend`, `WebBackend`,
//! `LocalAuthenticationBackend`, `SystemKeychainBackend`), the macOS
//! branch of `SdlFileDialog` and the macOS branches of `App` and the event
//! loop, so their builds never link the Objective-C runtime.

const std = @import("std");
const log = std.log.scoped(.ziggui_macos_module);
const mod = @import("../module.zig");

/// The typed `objc_msgSend` bridge and the runtime calls around it.
pub const ObjectiveC = @import("objective_c.zig").ObjectiveC;
/// An Objective-C object pointer (`id`), nil as null.
pub const Id = @import("objective_c.zig").Id;
/// One method a class `ObjectiveC.defineClass` registers answers.
pub const ObjectiveCMethod = @import("objective_c.zig").ObjectiveCMethod;
/// Core Graphics' `CGPoint` (AppKit's `NSPoint`).
pub const CGPoint = @import("objective_c.zig").CGPoint;
/// Core Graphics' `CGSize` (AppKit's `NSSize`).
pub const CGSize = @import("objective_c.zig").CGSize;
/// Core Graphics' `CGRect` (AppKit's `NSRect`).
pub const CGRect = @import("objective_c.zig").CGRect;
/// Core Media's `CMTime`: a rational time.
pub const CMTime = @import("objective_c.zig").CMTime;
/// Core Media's `CMTimeRange`: a start and a duration.
pub const CMTimeRange = @import("objective_c.zig").CMTimeRange;
/// A global Objective-C block, laid out by hand, a framework calls back through.
pub const ObjectiveCBlock = @import("objective_c_block.zig").ObjectiveCBlock;
/// The descriptor an `ObjectiveCBlock` points at.
pub const ObjectiveCBlockDescriptor = @import("objective_c_block.zig").ObjectiveCBlockDescriptor;
/// AppKit through the Objective-C runtime: the unified title bar, the menu bar, template tray icons.
pub const Cocoa = @import("cocoa.zig").Cocoa;
/// The macOS media player: AVFoundation, its pictures behind the Metal view.
pub const AvFoundationPlayer = @import("av_foundation_player.zig").AvFoundationPlayer;
/// The macOS audio outputs: Core Audio's output devices, by UID.
pub const CoreAudioOutputs = @import("core_audio_outputs.zig").CoreAudioOutputs;
/// The macOS native-view host: app `NSView`s above the Metal view.
pub const AppKitNativeHost = @import("app_kit_native_host.zig").AppKitNativeHost;
/// The macOS web view: a `WKWebView` per `WebPage`, placed by the native-view host.
pub const WkWebViewBackend = @import("wk_web_view_backend.zig").WkWebViewBackend;
/// The downloads every macOS `WebPage` makes, saved into the Downloads folder.
pub const WkDownloadDelegate = @import("wk_download_delegate.zig").WkDownloadDelegate;
/// SDL_GPU's Metal objects (device, textures, command buffers), for Metal work SDL_GPU has no API for.
pub const MetalInterop = @import("metal_interop.zig").MetalInterop;
/// The Metal ray tracing behind a scene's ray-traced shadows and reflections: its shapes' acceleration structures.
pub const MetalSceneRayTracer = @import("metal_scene_ray_tracer.zig").MetalSceneRayTracer;
/// The macOS device-owner authentication: LocalAuthentication's `LAContext` (Touch ID).
pub const LaContextBackend = @import("la_context_backend.zig").LaContextBackend;
/// The macOS version this runs on (`kern.osproductversion`).
pub const MacosVersion = @import("macos_version.zig").MacosVersion;
/// The macOS open panel for content types: AppKit's `NSOpenPanel`, which can offer packages (apps).
pub const NsOpenPanel = @import("ns_open_panel.zig").NsOpenPanel;
/// The macOS keychain: the login keychain's generic-password items through the Security framework.
pub const SecItemKeychainBackend = @import("sec_item_keychain_backend.zig").SecItemKeychainBackend;
/// The macOS notifications: UserNotifications' `UNUserNotificationCenter`, through the Objective-C runtime.
pub const UnUserNotificationBackend = @import("un_user_notification_backend.zig").UnUserNotificationBackend;
/// The documents macOS hands the app to open: its own `aevt/odoc` handler, answered at once.
pub const OpenDocuments = @import("open_documents.zig").OpenDocuments;
/// The macOS Reduce Motion: NSWorkspace's accessibility display options, followed as they change.
pub const NsWorkspaceAccessibility = @import("ns_workspace_accessibility.zig").NsWorkspaceAccessibility;
/// Sleep held off on macOS: an `NSProcessInfo` activity with `NSActivityIdleSystemSleepDisabled`.
pub const NsProcessInfoActivity = @import("ns_process_info_activity.zig").NsProcessInfoActivity;

// -----------------------------------------------------------------------------
// From the sdl module

/// The app and its window (`Cocoa` reaches the window), from the sdl module.
pub const App = mod.App;
/// The target CPU, from the sdl module.
pub const cpu_arch = mod.cpu_arch;
/// Whether SDL was built with `metal_interop.m` (`MetalInterop`), from the sdl module.
pub const has_metal_interop = mod.has_metal_interop;
/// Whether the app opted into WebKit's INTERNAL API (`AppOptions.webkit_private_api`): never for the Mac App Store.
pub const has_webkit_private_api = mod.has_webkit_private_api;
/// The target OS, from the sdl module.
pub const os_tag = mod.os_tag;
/// The platform backends (`VideoBackend`, `NativeBackend`, `WebOrigin`, …), from the sdl module.
pub const backends = mod.backends;
/// The GPU code (`Gpu`, `SceneRenderer`, the ray tracers' scene types, …), from the sdl module.
pub const gpu = mod.gpu;
/// The windows' code (`WindowPainter`, `PopoverWindow`, `WindowIcon`, …), from the sdl module.
pub const window = mod.window;

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    // Nothing here does I/O to trace.
    _ = log;
}
