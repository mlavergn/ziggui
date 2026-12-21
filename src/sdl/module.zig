//! The SDL runtime barrel: the `sdl` build module, which the app `ziggui`
//! (`linkApp`) imports and re-exports. It opens the window, drives the event
//! loop, presents frames on the GPU or the software rasterizer, and reaches
//! the OS for menus, the tray, the clipboard and file dialogs. The platform
//! backends are in `backends/`, the windows in `window/`, each OS's own code
//! in `macos/`, `windows/` and `linux/`, and the GPU's in `gpu/`, each barrel
//! re-exported here under its directory's name (`sdl.windows.Win32NativeHost`).
//!
//! Only application executables compile this module; the core library and
//! its tests never link SDL, so `zig build test` stays headless.

const std = @import("std");
const log = std.log.scoped(.ziggui_sdl_module);
const builtin = @import("builtin");

/// The OS this runtime is built for (a compile-time invariant).
pub const os_tag = builtin.os.tag;
/// The CPU this runtime is built for (a compile-time invariant).
pub const cpu_arch = builtin.cpu.arch;
/// Whether SDL was built with `macos/metal_interop.m` in place of its Metal
/// GPU backend (macOS, from the release; not a prebuilt `-Dsdl3-prefix` SDL),
/// so `MetalInterop` reaches SDL_GPU's Metal objects (a compile-time invariant).
pub const has_metal_interop = @import("sdl_config").metal_interop;
/// Whether SDL was built with `gpu/vulkan_interop.c` in place of its Vulkan
/// GPU backend (Windows and Linux, from the release; not a prebuilt
/// `-Dsdl3-prefix` SDL), so `VulkanInterop` reaches SDL_GPU's Vulkan objects
/// and a device that can trace rays is made able to (a compile-time invariant).
pub const has_vulkan_interop = @import("sdl_config").vulkan_interop;
/// Whether SDL was built with `windows/d3d12_interop.c` in place of its
/// Direct3D 12 GPU backend (Windows, from the release), so `D3d12Interop`
/// can put it on WARP (a compile-time invariant).
pub const has_d3d12_interop = @import("sdl_config").d3d12_interop;
/// Whether the app opted into WebKit's INTERNAL (private) API
/// (`AppOptions.webkit_private_api`): unsupported, liable to change in any
/// macOS release, and grounds for Mac App Store rejection. Off by default, and
/// off, nothing private is compiled in (a compile-time invariant).
pub const has_webkit_private_api = @import("sdl_config").webkit_private_api;

/// SDL3's C API, translated from `c.h` (keycodes, modifier masks, events).
pub const sdl_c = @import("sdl_c");

/// The half of `App` both builds have, whose statics `App` forwards (from the app module).
pub const AppRuntime = @import("app").AppRuntime;
/// The running app, after AppKit's `NSApplication`: its windows, loop flag, handlers, and `run`.
pub const App = @import("app.zig").App;
/// How `App.run` opens the window and renders.
pub const AppConfig = @import("app_config.zig").AppConfig;
/// Why the runtime could not start.
pub const AppError = @import("app_error.zig").AppError;
/// How a POSIX signal handler wakes the event loop: a pipe the loop's side reads (`AppInstance`, `App.quitOnSignals`).
pub const SignalPipe = @import("signal_pipe.zig").SignalPipe;
/// One running copy of an app: an OS file lock, and bringing the running copy forward.
pub const AppInstance = @import("app_instance.zig").AppInstance;
/// What `AppInstance.claim` found.
pub const AppInstanceClaim = @import("app_instance.zig").AppInstanceClaim;
/// The event loop `App.run` drives for one app state type.
pub const EventLoop = @import("event_loop.zig").EventLoop;
/// The rolling frame-time log (`App.setFrameLog`).
pub const FrameStatistics = @import("frame_statistics.zig").FrameStatistics;
/// A mouse event in the main window, in points.
pub const MouseEvent = @import("mouse_event.zig").MouseEvent;
/// What a `MouseEvent` reports: a press, a release, a move or a wheel turn.
pub const MouseEventKind = @import("mouse_event.zig").MouseEventKind;
/// A key going down in the main window (`App.keyPublisher`); `reply.handle()` consumes it.
pub const KeyDownEvent = @import("key_down_event.zig").KeyDownEvent;
/// A key coming up in the main window (`App.keyUpPublisher`).
pub const KeyUpEvent = @import("key_up_event.zig").KeyUpEvent;
/// Text typed into the main window (`App.textPublisher`); `reply.handle()` consumes it.
pub const TextInputEvent = @import("text_input_event.zig").TextInputEvent;
/// A main-window mouse event (`App.mousePublisher`); `reply.handle()` consumes it.
pub const MouseInputEvent = @import("mouse_input_event.zig").MouseInputEvent;
/// A quit asked for (`App.quitPublisher`); `cancel()` keeps the loop running.
pub const QuitRequest = @import("quit_request.zig").QuitRequest;
/// The system's on-screen keyboard where it is the only one (tvOS), following the focused field.
pub const ScreenKeyboard = @import("screen_keyboard.zig").ScreenKeyboard;

/// The windows: each window's painter, the windows `App.openWindow` opens,
/// the popover window, the tray, and where a window opens.
pub const window = @import("window/module.zig");
/// The platform backends the runtime installs, each choosing this OS's
/// implementation at compile time (video, audio, web and native views, the
/// clipboard, file dialogs, the keychain, notifications, authentication).
pub const backends = @import("backends/module.zig");
/// The macOS code: the Objective-C bridge, AppKit, AVFoundation, WebKit,
/// Metal and the system services.
pub const macos = @import("macos/module.zig");
/// The Windows code: Win32, COM, Media Foundation, WebView2 and Direct3D 12.
pub const windows = @import("windows/module.zig");
/// The Linux code: GTK, WebKitGTK, GStreamer, D-Bus and the descriptor watcher.
pub const linux = @import("linux/module.zig");
/// The GPU code: SDL_GPU, the scene renderer, the Vulkan interop and the
/// ray tracers' scene types.
pub const gpu = @import("gpu/module.zig");

/// This build's ray tracer, which `SceneRenderer` traces a scene's rays with:
/// Metal's on macOS, Vulkan's where SDL is built with `vulkan_interop.c`
/// (Windows and Linux, from the release), else the stub. Each says whether a
/// device traces rays (`supported`); a Vulkan one on a Windows machine whose
/// SDL chose Direct3D 12 does not.
pub const SceneRayTracer = if (os_tag == .macos) macos.MetalSceneRayTracer else if (has_vulkan_interop) gpu.VulkanSceneRayTracer else gpu.SceneRayTracerStub;

// -----------------------------------------------------------------------------
// Unit Tests

test {
    // Zig compiles only what is referenced, and `refAllDecls(@This())`
    // resolves each declaration (importing every file, so each file's own
    // tests run on every platform) but none of a struct's own declarations,
    // so code no app calls on a platform would go unchecked.
    const Reach = struct {
        const Self = @This();

        /// An app state for the generic types, which only hand it to the bodies.
        const Probe = struct {
            const Self = @This();
        };

        /// The barrels under this one, by declaration name.
        const namespaces = .{ "window", "backends", "macos", "windows", "linux", "gpu" };

        /// Reports whether the test references the own declarations of a
        /// type in one of the barrels: every type's, except the other OSes'
        /// barrels (`macos`, `windows`, `linux`) and the Vulkan interop's
        /// types (`gpu`'s `Vulkan*`) where SDL is not built with it, so a
        /// cross-compiled `zig build test-sdl` analyzes what that platform
        /// builds. A barrel's re-exports of another barrel are skipped, as
        /// that barrel is reached itself.
        ///
        /// - `namespace`: the barrel's name, empty for this one.
        /// - `name`: the declaration's name.
        /// - Returns: true when the test references its declarations.
        fn descends(comptime namespace: []const u8, comptime name: []const u8) bool {
            if (std.mem.eql(u8, name, "sdl_c")) return false;
            inline for (namespaces) |other| {
                if (std.mem.eql(u8, name, other)) return false;
            }
            if (std.mem.eql(u8, namespace, "macos")) return os_tag == .macos;
            if (std.mem.eql(u8, namespace, "windows")) return os_tag == .windows;
            if (std.mem.eql(u8, namespace, "linux")) return os_tag == .linux;
            if (std.mem.eql(u8, namespace, "gpu") and std.mem.startsWith(u8, name, "Vulkan")) return has_vulkan_interop;
            if (std.mem.eql(u8, name, "SceneRayTracer")) return os_tag == .macos or has_vulkan_interop;
            return true;
        }
    };

    std.testing.refAllDecls(@This());
    // Every declaration's name is compared with the barrels' names at
    // compile time, which outruns the default quota.
    @setEvalBranchQuota(20_000);
    inline for (.{""} ++ Reach.namespaces) |namespace| {
        const barrel = if (namespace.len == 0) @This() else @field(@This(), namespace);
        inline for (comptime std.meta.declarations(barrel)) |name| {
            const value = @field(barrel, name);
            if (comptime @TypeOf(value) == type and Reach.descends(namespace, name)) switch (@typeInfo(value)) {
                .@"struct", .@"enum", .@"union", .@"opaque" => std.testing.refAllDecls(value),
                else => {},
            };
        }
    }
    // The generic types, instantiated over the probe state.
    std.testing.refAllDecls(EventLoop(Reach.Probe));
    std.testing.refAllDecls(window.PopoverWindowSpecification(Reach.Probe));
    std.testing.refAllDecls(window.WindowSpecification(Reach.Probe));
    std.testing.refAllDecls(window.AppWindowBinding(Reach.Probe));
    std.testing.refAllDecls(window.WindowPainter(Reach.Probe));
    // Nothing here does I/O to trace.
    _ = log;
}
