//! The Windows platform code: the Win32 calls SDL does not make, the
//! native-view host that places child windows over SDL's, the WebView2 web
//! view and the Media Foundation player. Other targets reach it only through
//! the compile-time selectors in the parent module (`VideoBackend`,
//! `WebBackend`, `NativeBackend`) and the Windows branches of `App` and the
//! event loop.

const std = @import("std");
const log = std.log.scoped(.ziggui_windows_module);
const mod = @import("../module.zig");

/// The Win32 calls SDL does not make: the notification-area icon and the icon resource.
pub const Win32 = @import("win32.zig").Win32;
/// The Windows notifications: the notification area's balloons.
pub const ShellNotificationBackend = @import("shell_notification_backend.zig").ShellNotificationBackend;
/// The bits of COM the web view and the player share.
pub const Com = @import("com.zig").Com;
/// SDL's Direct3D 12 backend put on WARP, the CPU renderer Windows ships.
pub const D3d12Interop = @import("d3d12_interop.zig").D3d12Interop;
/// COM's `HRESULT`, shared by the Windows files: negative is a failure.
pub const HRESULT = @import("com.zig").HRESULT;
/// COM's `PROPVARIANT`, as far as a string or GUID value reads it.
pub const PROPVARIANT = @import("com.zig").PROPVARIANT;
/// A window handle, shared by the Windows files.
pub const HWND = @import("win32.zig").HWND;
/// A message's word parameter, shared by the Windows files.
pub const WPARAM = @import("win32.zig").WPARAM;
/// Win32's `NOTIFYICONDATAW`, shared by the status item and the notification balloons.
pub const NOTIFYICONDATAW = @import("win32.zig").NOTIFYICONDATAW;
/// A message's long parameter, shared by the Windows files.
pub const LPARAM = @import("win32.zig").LPARAM;
/// A window procedure's result, shared by the Windows files.
pub const LRESULT = @import("win32.zig").LRESULT;
/// Win32's `RECT`, shared by the Windows files.
pub const RECT = @import("win32.zig").RECT;
/// The Windows native-view host: child windows placed over SDL's.
pub const Win32NativeHost = @import("win32_native_host.zig").Win32NativeHost;
/// The Windows media player (Media Foundation), its frames drawn under ziggui's surface.
pub const MediaFoundationPlayer = @import("media_foundation_player.zig").MediaFoundationPlayer;
/// The Windows audio outputs: the active render endpoints, by endpoint id.
pub const MmDeviceAudioOutputs = @import("mm_device_audio_outputs.zig").MmDeviceAudioOutputs;
/// The Windows web view (WebView2), placed by `Win32NativeHost`.
pub const WebView2Backend = @import("web_view2_backend.zig").WebView2Backend;
/// How a second launch brings the running copy forward (`AppInstance`): a named event the running copy waits on.
pub const ActivationEvent = @import("activation_event.zig").ActivationEvent;
/// The Windows Reduce Motion: client-area animations turned off, followed as settings change.
pub const ClientAreaAnimation = @import("client_area_animation.zig").ClientAreaAnimation;

// -----------------------------------------------------------------------------
// From the sdl module

/// The target CPU (`WebView2Backend` picks the runtime's library by it), from the sdl module.
pub const cpu_arch = mod.cpu_arch;
/// Whether SDL was built with `d3d12_interop.c` (`D3d12Interop`), from the sdl module.
pub const has_d3d12_interop = mod.has_d3d12_interop;
/// The app (`ClientAreaAnimation` publishes Reduce Motion into it), from the sdl module.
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
}
