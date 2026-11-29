//! The SDL_GPU drawing code: the UI's `Gpu` backend, the 3D `SceneRenderer`,
//! the Vulkan interop and ray tracer, and the shapes, cookies, planes and
//! environments every ray tracer takes. The parent module re-exports each
//! under the same name; the few `sdl` names these files use come back from it
//! at the end.
const std = @import("std");
const log = std.log.scoped(.ziggui_gpu_module);

/// The SDL_GPU backend.
pub const Gpu = @import("gpu.zig").Gpu;
/// Draws 3D scenes (`SceneView`) on the GPU device `Gpu` draws with.
pub const SceneRenderer = @import("scene_renderer.zig").SceneRenderer;
/// The shaders a `SceneRenderer`'s pipelines are made from.
pub const SceneShaders = @import("scene_renderer.zig").SceneShaders;
/// SDL_GPU's Vulkan device, its functions and command buffers, for Vulkan work SDL_GPU has no API for.
pub const VulkanInterop = @import("vulkan_interop.zig").VulkanInterop;
/// The Vulkan functions `VulkanInterop` loads from SDL's device.
pub const VulkanFunctions = @import("vulkan_interop.zig").VulkanFunctions;
/// A buffer of ziggui's own on SDL's Vulkan device (`VulkanInterop.makeBuffer`).
pub const VulkanBuffer = @import("vulkan_interop.zig").VulkanBuffer;
/// Where a `VulkanBuffer` lives: shared with the CPU, or the GPU's alone.
pub const VulkanMemory = @import("vulkan_interop.zig").VulkanMemory;
/// The Vulkan ray tracing behind a scene's ray-traced shadows and reflections, on SDL's Vulkan device.
pub const VulkanSceneRayTracer = @import("vulkan_scene_ray_tracer.zig").VulkanSceneRayTracer;
/// The ray tracer where SDL is built with neither interop: never made.
pub const SceneRayTracerStub = @import("scene_ray_tracer_stub.zig").SceneRayTracerStub;
/// An opaque shape rays meet, as `SceneRayTracer.prepare` takes it.
pub const SceneRayShape = @import("scene_ray_shape.zig").SceneRayShape;
/// A directional light's cookie, as `SceneRayTracer.bind` takes it.
pub const SceneRayCookie = @import("scene_ray_cookie.zig").SceneRayCookie;
/// A texture on a plane, as `SceneRayTracer.bind` takes a cookie's or an overlay's.
pub const SceneRayPlane = @import("scene_ray_plane.zig").SceneRayPlane;
/// A scene's environment, as `SceneRayTracer.bind` takes it.
pub const SceneRayEnvironment = @import("scene_ray_environment.zig").SceneRayEnvironment;

// -----------------------------------------------------------------------------
// From the sdl module

/// This build's ray tracer (Metal's, Vulkan's or the stub), from the sdl module.
pub const SceneRayTracer = @import("../module.zig").SceneRayTracer;
/// A video frame `Gpu` draws under the surface (Windows), from the sdl module.
pub const VideoUnderlay = @import("../module.zig").VideoUnderlay;
/// SDL's Direct3D 12 backend put on WARP (`Gpu.initOnWarp`), from the sdl module.
pub const D3d12Interop = @import("../module.zig").D3d12Interop;
/// The target OS, from the sdl module.
pub const os_tag = @import("../module.zig").os_tag;
/// Whether SDL was built with `vulkan_interop.c` (`VulkanInterop`), from the sdl module.
pub const has_vulkan_interop = @import("../module.zig").has_vulkan_interop;

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    // Nothing here does I/O to trace.
    _ = log;
}
