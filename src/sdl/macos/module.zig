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

// -----------------------------------------------------------------------------
// From the sdl module

/// The app and its window (`Cocoa` reaches the window), from the sdl module.
pub const App = @import("../module.zig").App;
/// The native app menu's data (`Cocoa` installs it), from the sdl module.
pub const CommandMenu = @import("../module.zig").CommandMenu;
/// One entry of a `CommandMenu`, a submenu's included.
pub const CommandItem = @import("../module.zig").CommandItem;
/// The window's icon (`Cocoa` sets the Dock's), from the sdl module.
pub const WindowIcon = @import("../module.zig").WindowIcon;
/// Frames for a moment after a resize (the video and native-view hosts), from the sdl module.
pub const ResizeSettle = @import("../module.zig").ResizeSettle;
/// The origin rule the web view's bridges apply, from the sdl module.
pub const WebOrigin = @import("../module.zig").WebOrigin;
/// An opaque shape rays meet (the Metal ray tracer takes them), from the sdl module.
pub const SceneRayShape = @import("../module.zig").SceneRayShape;
/// A directional light's cookie (the Metal ray tracer binds it), from the sdl module.
pub const SceneRayCookie = @import("../module.zig").SceneRayCookie;
/// A texture on a plane (the Metal ray tracer binds a cookie's and overlays'), from the sdl module.
pub const SceneRayPlane = @import("../module.zig").SceneRayPlane;
/// A scene's environment (the Metal ray tracer binds it), from the sdl module.
pub const SceneRayEnvironment = @import("../module.zig").SceneRayEnvironment;
/// The target OS, from the sdl module.
pub const os_tag = @import("../module.zig").os_tag;
/// The target CPU, from the sdl module.
pub const cpu_arch = @import("../module.zig").cpu_arch;
/// Whether SDL was built with `metal_interop.m` (`MetalInterop`), from the sdl module.
pub const has_metal_interop = @import("../module.zig").has_metal_interop;
/// Whether the app opted into WebKit's INTERNAL API (`AppOptions.webkit_private_api`): never for the Mac App Store.
pub const has_webkit_private_api = @import("../module.zig").has_webkit_private_api;

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    // Nothing here does I/O to trace.
    _ = log;
}
