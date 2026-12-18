//! Draws 3D scenes (`renderer.SceneStep`, a `SceneView`'s) on the GPU device
//! the UI draws with: the lit and blended pipelines and the shadow maps' depth
//! pipeline, the vertices and textures each geometry and material uploads
//! (kept by key and freed once unused), a depth buffer the size of the target,
//! and up to four shadow maps.
//!
//! A scene step breaks the UI's render pass: shadow passes first, one per
//! directional light that casts a shadow, then a pass over the target (its
//! pixels kept, a fresh depth buffer) viewported to the view and cut to its
//! clip: the opaque shapes, then the translucent ones from back to front.
//! A scene that asks for `SceneLightingTechnique.rayTraced` on a device that
//! traces rays (`SceneRayTracer`: Metal's, or Vulkan's ray queries) draws no shadow maps: its opaque shapes'
//! acceleration structures are built instead, and the pass draws with the
//! traced fragment shader, which meets rays toward each light (soft ones
//! from a light with a source size, point lights' too) and along a
//! reflective surface's mirror direction against them.
//! Like the rest of the `sdl` module this file links C and is never part of
//! the core library or its tests.

const std = @import("std");
const log = std.log.scoped(.ziggui_scene_renderer);
const mod = @import("module.zig");
const sdl = @import("../module.zig");
const renderer = @import("renderer");
const scenes = @import("scenes");
const sdl_c = @import("sdl_c");

/// The scene vertex's attributes: position, normal and texture coordinates.
const vertex_attributes = [_]sdl_c.SDL_GPUVertexAttribute{
    .{ .location = 0, .buffer_slot = 0, .format = sdl_c.SDL_GPU_VERTEXELEMENTFORMAT_FLOAT3, .offset = @offsetOf(scenes.SceneVertex, "position") },
    .{ .location = 1, .buffer_slot = 0, .format = sdl_c.SDL_GPU_VERTEXELEMENTFORMAT_FLOAT3, .offset = @offsetOf(scenes.SceneVertex, "normal") },
    .{ .location = 2, .buffer_slot = 0, .format = sdl_c.SDL_GPU_VERTEXELEMENTFORMAT_FLOAT2, .offset = @offsetOf(scenes.SceneVertex, "uv") },
};

/// The scene vertex buffer's layout.
const vertex_buffer_description = sdl_c.SDL_GPUVertexBufferDescription{
    .slot = 0,
    .pitch = @sizeOf(scenes.SceneVertex),
    .input_rate = sdl_c.SDL_GPU_VERTEXINPUTRATE_VERTEX,
    .instance_step_rate = 0,
};

/// What a geometry modifier's body is spliced between, after `scene.metal`:
/// a vertex function that hands the modifier the vertex, then places it as
/// `scene_vertex` does.
const modifier_prefix =
    \\
    \\// A shader modifier (SceneShaderModifier), its bodies spliced in.
    \\struct SceneModifierValues {
    \\    float4 values[32];
    \\};
    \\
    \\// A modifier's textures (`SceneShaderModifier.textures`), each with its sampler.
    \\typedef array<texture2d<float>, 4> SceneModifierTextures;
    \\typedef array<sampler, 4> SceneModifierSamplers;
    \\
    \\static void scene_geometry_modifier(thread float3 &position, thread float3 &normal, thread float2 &uv, thread float4 &tint, thread float4 &custom, thread float4 &custom2, constant float4 *values, SceneModifierTextures textures, SceneModifierSamplers samplers) {
    \\
;
/// What follows a geometry modifier's body.
const modifier_suffix =
    \\
    \\}
    \\
    \\vertex SceneVaryings scene_vertex_modified(SceneVertexIn in [[stage_in]],
    \\                                           constant SceneVertexUniforms &u [[buffer(0)]],
    \\                                           constant SceneModifierValues &modifier [[buffer(1)]],
    \\                                           SceneModifierTextures textures [[texture(0)]],
    \\                                           SceneModifierSamplers samplers [[sampler(0)]]) {
    \\    float3 position = in.position;
    \\    float3 normal = in.normal;
    \\    float2 uv = in.uv;
    \\    float4 tint = float4(1.0);
    \\    float4 custom = float4(0.0);
    \\    float4 custom2 = float4(0.0);
    \\    scene_geometry_modifier(position, normal, uv, tint, custom, custom2, modifier.values, textures, samplers);
    \\    SceneVaryings out;
    \\    float4 world = u.model * float4(position, 1.0);
    \\    out.world = world.xyz;
    \\    float3x3 normal_matrix = float3x3(u.normal_matrix[0].xyz, u.normal_matrix[1].xyz, u.normal_matrix[2].xyz);
    \\    out.normal = normal_matrix * normal;
    \\    out.uv = uv;
    \\    out.tint = tint;
    \\    out.custom = custom;
    \\    out.custom2 = custom2;
    \\    out.position = u.view_projection * world;
    \\    return out;
    \\}
    \\
;

/// What a modifier's surface body is spliced between, after its vertex
/// function: the function it is the body of.
const surface_prefix =
    \\
    \\static void scene_surface_modifier(thread float3 &world, float3 eye, float4 custom, float4 custom2, thread float3 &normal, thread float2 &uv, thread float4 &tint, thread float &direct, constant float4 *values, SceneModifierTextures textures, SceneModifierSamplers samplers) {
    \\
;
/// What follows a surface body: the lit fragment function that runs it,
/// then shades as `scene_fragment` does, its values at uniform slot 2.
const surface_suffix =
    \\
    \\}
    \\
    \\static SceneVaryings scene_surface_modified(SceneVaryings in, constant SceneLights &lights, constant SceneModifierValues &modifier, SceneModifierTextures textures, SceneModifierSamplers samplers, thread float &direct) {
    \\    SceneVaryings modified = in;
    \\    direct = 1.0;
    \\    scene_surface_modifier(modified.world, lights.eye.xyz, in.custom, in.custom2, modified.normal, modified.uv, modified.tint, direct, modifier.values, textures, samplers);
    \\    return modified;
    \\}
    \\
    \\fragment float4 scene_fragment_modified(SceneVaryings in [[stage_in]],
    \\                                        constant SceneLights &lights [[buffer(0)]],
    \\                                        constant SceneSurface &surface [[buffer(1)]],
    \\                                        constant SceneModifierValues &modifier [[buffer(2)]],
    \\                                        texture2d<float> base_texture [[texture(0)]],
    \\                                        sampler base_sampler [[sampler(0)]],
    \\                                        depth2d<float> shadow_map0 [[texture(1)]],
    \\                                        sampler shadow_sampler0 [[sampler(1)]],
    \\                                        depth2d<float> shadow_map1 [[texture(2)]],
    \\                                        sampler shadow_sampler1 [[sampler(2)]],
    \\                                        depth2d<float> shadow_map2 [[texture(3)]],
    \\                                        sampler shadow_sampler2 [[sampler(3)]],
    \\                                        depth2d<float> shadow_map3 [[texture(4)]],
    \\                                        sampler shadow_sampler3 [[sampler(4)]],
    \\                                        SceneModifierTextures textures [[texture(5)]],
    \\                                        SceneModifierSamplers samplers [[sampler(5)]]) {
    \\    MappedLighting lighting = { shadow_map0, shadow_sampler0, shadow_map1, shadow_sampler1,
    \\                                shadow_map2, shadow_sampler2, shadow_map3, shadow_sampler3 };
    \\    float direct;
    \\    const SceneVaryings modified = scene_surface_modified(in, lights, modifier, textures, samplers, direct);
    \\    return shade(modified, lights, surface, base_texture, base_sampler, lighting, direct);
    \\}
    \\
;
/// What follows `surface_suffix` where rays are traced: the traced
/// fragment function that runs the surface body, then shades as
/// `scene_traced_fragment` does.
const surface_traced_suffix =
    \\
    \\fragment float4 scene_traced_fragment_modified(SceneVaryings in [[stage_in]],
    \\                                               constant SceneLights &lights [[buffer(0)]],
    \\                                               constant SceneSurface &surface [[buffer(1)]],
    \\                                               constant SceneModifierValues &modifier [[buffer(2)]],
    \\                                               texture2d<float> base_texture [[texture(0)]],
    \\                                               sampler base_sampler [[sampler(0)]],
    \\                                               SceneModifierTextures modifier_textures [[texture(1)]],
    \\                                               SceneModifierSamplers modifier_samplers [[sampler(1)]],
    \\                                               raytracing::instance_acceleration_structure shapes [[buffer(16)]],
    \\                                               device const SceneHitInstance *instances [[buffer(17)]],
    \\                                               device const SceneHitTriangle *triangles [[buffer(18)]],
    \\                                               constant SceneTracing &tracing [[buffer(19)]],
    \\                                               array<texture2d<float>, reflected_texture_count> textures [[texture(8)]],
    \\                                               texture2d<float> cookie [[texture(16)]],
    \\                                               texture2d<float> environment [[texture(17)]],
    \\                                               array<texture2d<float>, 4> overlays [[texture(18)]]) {
    \\    // Its rays leave from the surface as drawn, wherever the surface body moved the point shaded.
    \\    TracedLighting lighting = { shapes, instances, triangles, &tracing, textures, cookie, environment, overlays, in.world, drawn_normal(in, lights) };
    \\    float direct;
    \\    const SceneVaryings modified = scene_surface_modified(in, lights, modifier, modifier_textures, modifier_samplers, direct);
    \\    return shade(modified, lights, surface, base_texture, base_sampler, lighting, direct);
    \\}
    \\
;

/// The shaders a `SceneRenderer`'s pipelines are made from, made by `Gpu`
/// (which holds the HLSL compiler), released by it once the pipelines exist.
pub const SceneShaders = struct {
    const Self = @This();

    /// The lit vertex shader (`scene_vertex`).
    lit_vertex: *sdl_c.SDL_GPUShader,
    /// The lit fragment shader (`scene_fragment`).
    lit_fragment: *sdl_c.SDL_GPUShader,
    /// The shadow map's vertex shader (`scene_shadow_vertex`).
    shadow_vertex: *sdl_c.SDL_GPUShader,
    /// The shadow map's fragment shader (`scene_shadow_fragment`).
    shadow_fragment: *sdl_c.SDL_GPUShader,
    /// The lit fragment shader with ray-traced shadows and reflections
    /// (`scene_traced_fragment`), only where rays can be traced; null draws
    /// every scene's shadows from shadow maps.
    traced_fragment: ?*sdl_c.SDL_GPUShader = null,
    /// The lit shaders' Metal source (`scene.metal`), where the device takes
    /// Metal: what a geometry modifier's shaders are compiled from. Null
    /// elsewhere, where modifiers are not applied.
    msl: ?[]const u8 = null,
    /// The traced fragment shader's Metal source, where rays can be traced on Metal.
    traced_msl: ?[]const u8 = null,
};

/// The fragment shaders a geometry modifier's pipelines pair its vertex
/// shader with, compiled once from the Metal sources.
const ModifierFragments = struct {
    const Self = @This();

    /// The lit fragment shader.
    lit: *sdl_c.SDL_GPUShader,
    /// The traced fragment shader, where rays can be traced.
    traced: ?*sdl_c.SDL_GPUShader = null,
};

/// The lit and blended pipelines over one vertex and fragment shader
/// (`SceneRenderer.makePipelinePair`): the rasterized ones, the traced ones,
/// and each geometry modifier's.
const PipelinePair = struct {
    const Self = @This();

    /// Opaque shapes: depth tested and written, no blending.
    lit: *sdl_c.SDL_GPUGraphicsPipeline,
    /// Translucent shapes: depth tested, not written, blended over.
    blended: *sdl_c.SDL_GPUGraphicsPipeline,

    /// Frees both pipelines.
    ///
    /// - `self`: the pipelines.
    /// - `device`: the GPU device that made them.
    fn release(self: *const Self, device: *sdl_c.SDL_GPUDevice) void {
        sdl_c.SDL_ReleaseGPUGraphicsPipeline(device, self.lit);
        sdl_c.SDL_ReleaseGPUGraphicsPipeline(device, self.blended);
    }

    /// The pipeline for an opaque or a translucent shape.
    ///
    /// - `self`: the pipelines.
    /// - `opaque_shape`: whether the shape is opaque.
    /// - Returns: `lit` for an opaque shape, else `blended`.
    fn forShape(self: *const Self, opaque_shape: bool) *sdl_c.SDL_GPUGraphicsPipeline {
        return if (opaque_shape) self.lit else self.blended;
    }
};

/// The pipelines drawing the shapes of one geometry modifier's code, kept by
/// its `SceneShaderModifier.key`; all null when they could not be made (then
/// drawn unmodified).
const ModifiedPipelines = struct {
    const Self = @This();

    /// Opaque and translucent shapes, rasterized lighting.
    rasterized: ?PipelinePair = null,
    /// Both, ray traced.
    traced: ?PipelinePair = null,

    /// Frees the pipelines that were made.
    ///
    /// - `self`: the pipelines.
    /// - `device`: the GPU device that made them.
    fn release(self: *const Self, device: *sdl_c.SDL_GPUDevice) void {
        if (self.rasterized) |pipelines| pipelines.release(device);
        if (self.traced) |pipelines| pipelines.release(device);
    }
};

/// What identifies a geometry modifier's code by where its text lies: the
/// key `SceneRenderer.modifierKey` remembers within a frame, so text read
/// at the same addresses is hashed once a frame, not once a shape.
const ModifierText = struct {
    const Self = @This();

    /// `SceneShaderModifier.declarations`' address.
    declarations_address: usize,
    /// Its length.
    declarations_length: usize,
    /// `SceneShaderModifier.geometry`'s address.
    geometry_address: usize,
    /// Its length.
    geometry_length: usize,
    /// `SceneShaderModifier.surface`'s address.
    surface_address: usize,
    /// Its length.
    surface_length: usize,

    /// The text's place.
    ///
    /// - `modifier`: the modifier.
    /// - Returns: its slices' addresses and lengths.
    fn of(modifier: *const scenes.SceneShaderModifier) Self {
        const self = Self{
            .declarations_address = @intFromPtr(modifier.declarations.ptr),
            .declarations_length = modifier.declarations.len,
            .geometry_address = @intFromPtr(modifier.geometry.ptr),
            .geometry_length = modifier.geometry.len,
            .surface_address = @intFromPtr(modifier.surface.ptr),
            .surface_length = modifier.surface.len,
        };
        return self;
    }
};

/// Where an upload is written in the shared upload buffer.
const StagingPlacement = struct {
    const Self = @This();

    /// The upload's first byte in the buffer.
    offset: u32,
    /// Whether the buffer is mapped cycling (`SDL_MapGPUTransferBuffer`):
    /// true for a frame's first upload and when the frame has filled it, so
    /// uploads recorded earlier keep the bytes they read.
    cycle: bool,
};

/// Packs a frame's small uploads into the shared upload buffer, one after
/// another at aligned offsets, so a frame of many uploads maps it with a
/// cycle once, not once an upload. SDL cycles a transfer buffer still bound
/// to a recorded upload onto a new backing buffer, which it keeps until the
/// transfer buffer is released: cycling on every upload left one backing
/// buffer of the whole buffer's size per upload of the busiest frame for the
/// renderer's life. Writing at a fresh offset without a cycle is safe in any
/// command buffer, as bytes are written again only after a cycle, so no
/// recorded upload, this frame's or an earlier one's, reads them.
const StagingCursor = struct {
    const Self = @This();

    /// Each upload's offset is a multiple of this: Direct3D 12 copies a
    /// texture upload whose offset is not 512-aligned, and every backend
    /// wants a texel's size.
    const alignment: u32 = 512;

    /// The buffer's size.
    capacity: u32,
    /// The bytes placed since the last cycle; null when the next upload cycles.
    used: ?u32 = null,

    /// Starts a frame: its first upload cycles the buffer, so a backing
    /// buffer the GPU is done with is written from its start again.
    ///
    /// - `self`: the cursor.
    fn restart(self: *Self) void {
        self.used = null;
    }

    /// Places an upload after the frame's others, or at the start of a
    /// cycled buffer when it is the frame's first or does not fit after them.
    ///
    /// - `self`: the cursor.
    /// - `size`: the upload's bytes.
    /// - Returns: where it goes, or null when it is larger than the buffer.
    fn place(self: *Self, size: u32) ?StagingPlacement {
        if (size > self.capacity) return null;
        if (self.used) |used| {
            const offset = std.mem.alignForward(u32, used, alignment);
            if (offset <= self.capacity and size <= self.capacity - offset) {
                self.used = offset + size;
                return .{ .offset = offset, .cycle = false };
            }
        }
        self.used = size;
        return .{ .offset = 0, .cycle = true };
    }
};

/// The transfer buffer an upload is written into and where.
const StagedUpload = struct {
    const Self = @This();

    /// The transfer buffer.
    transfer_buffer: *sdl_c.SDL_GPUTransferBuffer,
    /// Where in it the upload's bytes go.
    placement: StagingPlacement,
    /// Whether it is the upload's own, released once its upload is recorded.
    temporary: bool = false,
};

/// A region of a texture's pixels (`UploadSource.region`).
const RegionSource = struct {
    const Self = @This();

    /// The texture; whole (`SceneTexture.isWhole`).
    texture: scenes.SceneTexture,
    /// The region; it fits the texture.
    region: scenes.SceneTextureRegion,

    /// The bytes one of the region's rows takes.
    ///
    /// - `self`: the region.
    /// - Returns: the length.
    fn rowBytes(self: *const Self) usize {
        const pixel_bytes: usize = @intCast(self.texture.format.bytesPerPixel());
        return @as(usize, self.region.width) * pixel_bytes;
    }
};

/// Bytes an upload copies into its transfer buffer.
const UploadSource = union(enum) {
    const Self = @This();

    /// Bytes copied as they are.
    bytes: []const u8,
    /// A region of a texture's pixels, copied row by row, tightly packed.
    region: RegionSource,

    /// The bytes the upload takes in its transfer buffer.
    ///
    /// - `self`: the source.
    /// - Returns: the length.
    fn byteLength(self: *const Self) usize {
        return switch (self.*) {
            .bytes => |bytes| bytes.len,
            .region => |region_source| region_source.rowBytes() * region_source.region.height,
        };
    }

    /// Copies the source into mapped memory.
    ///
    /// - `self`: the source.
    /// - `into`: the memory; `byteLength` bytes.
    fn write(self: *const Self, into: []u8) void {
        switch (self.*) {
            .bytes => |bytes| @memcpy(into, bytes),
            .region => |region_source| {
                const pixel_bytes: usize = @intCast(region_source.texture.format.bytesPerPixel());
                const row_bytes = region_source.rowBytes();
                const stride = @as(usize, region_source.texture.image.width) * pixel_bytes;
                for (0..region_source.region.height) |row| {
                    const from = (region_source.region.y + row) * stride + region_source.region.x * pixel_bytes;
                    @memcpy(into[row * row_bytes ..][0..row_bytes], region_source.texture.image.pixels[from..][0..row_bytes]);
                }
            },
        }
    }
};

/// A geometry's vertices and indices on the GPU.
const MeshEntry = struct {
    const Self = @This();

    /// `SceneGeometry.key`.
    key: u64,
    /// `SceneGeometry.source`: the mesh's arrays, whatever their generation.
    source: u64 = 0,
    /// The vertices.
    vertex_buffer: *sdl_c.SDL_GPUBuffer,
    /// The indices.
    index_buffer: *sdl_c.SDL_GPUBuffer,
    /// How many indices it draws.
    index_count: u32,
    /// The frame it last drew in.
    used_in: u64,
};

/// A material's texture on the GPU, with its mipmaps.
const TextureEntry = struct {
    const Self = @This();

    /// `SceneTexture.key`.
    key: u64,
    /// `SceneTexture.source`: its pixels, whatever their generation.
    source: u64 = 0,
    /// The generation its pixels are: a dirty region refreshes it only from the one before.
    generation: u64 = 0,
    /// The texture.
    texture: *sdl_c.SDL_GPUTexture,
    /// The frame it last drew in.
    used_in: u64,
};

/// The lit vertex shader's uniforms; layout as `SceneVertexUniforms` in the shaders.
const VertexUniforms = extern struct {
    const Self = @This();

    /// The shape's placement in the scene.
    model: scenes.Mat4,
    /// What turns its normals into the scene's space.
    normal_matrix: scenes.Mat4,
    /// The camera's view and projection.
    view_projection: scenes.Mat4,
};

/// The shadow vertex shader's uniforms; layout as `SceneShadowUniforms`.
const ShadowUniforms = extern struct {
    const Self = @This();

    /// The shape's placement in the scene.
    model: scenes.Mat4,
    /// The light's projection into its shadow map.
    light: scenes.Mat4,
};

/// The lit fragment shader's lights; layout as `SceneLights` (std140, every
/// member a float4 or a float4x4).
const LightUniforms = extern struct {
    const Self = @This();

    /// The camera's position; w how many directional lights.
    eye: [4]f32,
    /// The ambient light, linear; w how many point lights.
    ambient: [4]f32,
    /// Each directional light's direction; w its shadow's index, −1 for none.
    directional_direction: [scenes.SceneFrame.max_directional_lights][4]f32,
    /// Each one's color times its intensity; w its soft shadow's spread.
    directional_color: [scenes.SceneFrame.max_directional_lights][4]f32,
    /// Each point light's position; w its range.
    point_position: [scenes.SceneFrame.max_point_lights][4]f32,
    /// Each one's color times its intensity; w its source's radius, −1 casting no shadow.
    point_color: [scenes.SceneFrame.max_point_lights][4]f32,
    /// Each shadow map's projection from the scene's space.
    shadow: [scenes.SceneFrame.max_directional_lights]scenes.Mat4,
    /// One over the shadow map's side, the depth bias, and whether to encode sRGB.
    shadow_parameters: [4]f32,
    /// The exposure, the tone curve (0 none, 1 filmic), and the saturation; w unused.
    tone: [4]f32,
    /// Each point light's shadow range and soft rays (traced scenes); z, w unused.
    point_shadow: [scenes.SceneFrame.max_point_lights][4]f32,
};

/// The lit fragment shader's surface; layout as `SceneSurface`.
const SurfaceUniforms = extern struct {
    const Self = @This();

    /// The surface's color, linear, and its alpha.
    base_color: [4]f32,
    /// Its specular, shininess, whether it receives shadows, and its reflectivity when traced.
    surface: [4]f32,
    /// x the emission (`SceneMaterial.emissionShare`), y its strength, z the
    /// indirect share (`SceneMaterial.indirectShare`); w unused.
    emission: [4]f32,
};

/// A rectangle of a texture's first level as an upload's destination, its
/// pixels tightly packed in the transfer buffer.
const TextureDestination = struct {
    const Self = @This();

    /// The texture.
    texture: *sdl_c.SDL_GPUTexture,
    /// The rectangle's left edge, in pixels.
    x: u32 = 0,
    /// Its top edge, in pixels.
    y: u32 = 0,
    /// Its width (the texture's, for the whole level).
    width: u32,
    /// Its height (the texture's, for the whole level).
    height: u32,
    /// Whether the GPU may swap in fresh memory for it, rather than wait
    /// for frames still reading it (a texture refreshed whole, in place);
    /// never for a region, as the rest would be lost.
    cycle: bool = false,
};

/// Where an upload goes.
const UploadDestination = union(enum) {
    const Self = @This();

    /// A buffer, from its start.
    buffer: *sdl_c.SDL_GPUBuffer,
    /// A texture's first level, or a rectangle of it.
    texture: TextureDestination,

    /// Records the upload from where it was staged.
    ///
    /// - `self`: the destination.
    /// - `copy_pass`: the open copy pass.
    /// - `staged`: where the bytes were written, unmapped.
    /// - `size`: the bytes.
    fn record(self: *const Self, copy_pass: *sdl_c.SDL_GPUCopyPass, staged: StagedUpload, size: u32) void {
        const offset = staged.placement.offset;
        switch (self.*) {
            .buffer => |buffer| sdl_c.SDL_UploadToGPUBuffer(copy_pass, &.{ .transfer_buffer = staged.transfer_buffer, .offset = offset }, &.{ .buffer = buffer, .offset = 0, .size = size }, false),
            .texture => |texture_destination| sdl_c.SDL_UploadToGPUTexture(
                copy_pass,
                &.{ .transfer_buffer = staged.transfer_buffer, .offset = offset, .pixels_per_row = texture_destination.width, .rows_per_layer = texture_destination.height },
                &.{ .texture = texture_destination.texture, .x = texture_destination.x, .y = texture_destination.y, .w = texture_destination.width, .h = texture_destination.height, .d = 1 },
                texture_destination.cycle,
            ),
        }
    }
};

/// Draws 3D scenes on a GPU device. Made by `Gpu` on the first scene step,
/// released with it.
pub const SceneRenderer = struct {
    const Self = @This();

    /// A shadow map's side, in texels.
    pub const shadow_map_side = 2048;
    /// Frames a mesh, texture, depth buffer or shadow map outlives its last
    /// draw before it is freed (about two seconds at 60 frames a second).
    const idle_frames = 120;
    /// The depth subtracted before a shadow test, against acne.
    const shadow_bias = 0.002;
    /// Straight-alpha `over`, as the UI's pipelines blend: the translucent
    /// shapes' blend, rasterized or traced.
    const over_blend = sdl_c.SDL_GPUColorTargetBlendState{
        .src_color_blendfactor = sdl_c.SDL_GPU_BLENDFACTOR_SRC_ALPHA,
        .dst_color_blendfactor = sdl_c.SDL_GPU_BLENDFACTOR_ONE_MINUS_SRC_ALPHA,
        .color_blend_op = sdl_c.SDL_GPU_BLENDOP_ADD,
        .src_alpha_blendfactor = sdl_c.SDL_GPU_BLENDFACTOR_ONE,
        .dst_alpha_blendfactor = sdl_c.SDL_GPU_BLENDFACTOR_ONE_MINUS_SRC_ALPHA,
        .alpha_blend_op = sdl_c.SDL_GPU_BLENDOP_ADD,
        .enable_blend = true,
    };
    /// The most bytes an upload stages through the shared buffer; larger
    /// ones (a sky, a whole map) go through `large_staging_buffer`.
    const staging_limit: u32 = 4 * 1024 * 1024;
    /// The most invalid geometries' keys `failed_meshes` holds; past it a
    /// new one is built and logged each frame it is asked for.
    const max_failed_meshes = 256;

    /// Owns the caches.
    allocator: std.mem.Allocator,
    /// The GPU device.
    device: *sdl_c.SDL_GPUDevice,
    /// Opaque shapes: depth tested and written, no blending.
    lit_pipeline: *sdl_c.SDL_GPUGraphicsPipeline,
    /// Translucent shapes: depth tested, not written, blended over.
    blended_pipeline: *sdl_c.SDL_GPUGraphicsPipeline,
    /// Shadow maps: depth only.
    shadow_pipeline: *sdl_c.SDL_GPUGraphicsPipeline,
    /// Base-color textures: linear, mipmapped, repeating.
    base_sampler: *sdl_c.SDL_GPUSampler,
    /// Shadow maps: nearest, clamped.
    shadow_sampler: *sdl_c.SDL_GPUSampler,
    /// The depth buffer's format.
    depth_format: sdl_c.SDL_GPUTextureFormat,
    /// The shadow maps' format (sampled as well as written).
    shadow_format: sdl_c.SDL_GPUTextureFormat,
    /// Whether the shaders encode their output to sRGB (a UNORM target).
    encode_srgb: bool,
    /// A white texel, for a material with no texture.
    white_texture: ?*sdl_c.SDL_GPUTexture = null,
    /// A cleared depth texel, bound where a light has no shadow map.
    blank_shadow: ?*sdl_c.SDL_GPUTexture = null,
    /// Whether the white and blank texels hold their values yet.
    defaults_ready: bool = false,
    /// The depth buffer, the size of the target.
    depth_texture: ?*sdl_c.SDL_GPUTexture = null,
    /// The depth buffer's width.
    depth_width: u32 = 0,
    /// The depth buffer's height.
    depth_height: u32 = 0,
    /// One shadow map per directional light, made on first need.
    shadow_maps: [scenes.SceneFrame.max_directional_lights]?*sdl_c.SDL_GPUTexture = @splat(null),
    /// The geometries on the GPU, by `SceneGeometry.key`.
    meshes: std.AutoArrayHashMapUnmanaged(u64, MeshEntry) = .empty,
    /// The keys of geometries that could not be built (`SceneGeometry.build`'s
    /// `error.InvalidMesh`), each with the frame it was last asked for: built
    /// and logged once, not every frame, and let go once unasked for
    /// `idle_frames`. At most `max_failed_meshes`.
    failed_meshes: std.AutoArrayHashMapUnmanaged(u64, u64) = .empty,
    /// The textures on the GPU, by `SceneTexture.key`.
    textures: std.AutoArrayHashMapUnmanaged(u64, TextureEntry) = .empty,
    /// The pipelines that trace shadow rays, null where rays cannot be traced.
    traced_pipelines: ?PipelinePair = null,
    /// Builds and binds the opaque shapes' acceleration structures, beside `traced_pipelines`.
    ray_tracer: ?sdl.SceneRayTracer = null,
    /// The format of the texture scenes are drawn into.
    target_format: sdl_c.SDL_GPUTextureFormat,
    /// The Metal sources geometry modifiers are compiled with; null off Metal.
    msl: ?[]const u8 = null,
    /// The traced fragment shader's Metal source.
    traced_msl: ?[]const u8 = null,
    /// The fragment shaders the modifiers' pipelines share, once made.
    modifier_fragments: ?ModifierFragments = null,
    /// Pipelines for each geometry modifier's code drawn so far, by `SceneShaderModifier.key`.
    modified_pipelines: std.AutoArrayHashMapUnmanaged(u64, ModifiedPipelines) = .empty,
    /// This frame's modifier keys by where their text lies (`modifierKey`),
    /// cleared each frame, as text may change at an address between frames.
    modifier_keys: std.AutoHashMapUnmanaged(ModifierText, u64) = .empty,
    /// Whether a modifier that cannot apply here was logged.
    modifier_warned: bool = false,
    /// Counts the frames (`nextFrame`).
    frame_counter: u64 = 0,
    /// The frame a scene last drew in.
    drawn_in: u64 = 0,
    /// The upload buffer uploads up to `staging_limit` share (`stagingFor`),
    /// packed by `staging_cursor`; null until the first.
    staging_buffer: ?*sdl_c.SDL_GPUTransferBuffer = null,
    /// Where the frame's next small upload goes in `staging_buffer`, restarted each frame.
    staging_cursor: StagingCursor = .{ .capacity = staging_limit },
    /// The upload buffer a larger upload (a sky, a texture refreshed whole
    /// every frame) is kept in, the first such of each frame, mapped with a
    /// cycle: made at that upload's size, made again larger as one needs,
    /// and freed once unused for `idle_frames`. A second large upload in one
    /// frame gets a buffer of its own, freed once recorded.
    large_staging_buffer: ?*sdl_c.SDL_GPUTransferBuffer = null,
    /// `large_staging_buffer`'s size.
    large_staging_size: u32 = 0,
    /// The frame `large_staging_buffer` was last written in.
    large_staging_used_in: u64 = 0,
    /// Whether this frame has written `large_staging_buffer`.
    large_staging_busy: bool = false,

    /// Makes the pipelines and samplers.
    ///
    /// - `allocator`: owns the caches.
    /// - `device`: the GPU device.
    /// - `target_format`: the format of the texture scenes are drawn into.
    /// - `shaders`: the shaders, which the caller releases afterwards.
    /// - Returns: the renderer, or null when the device cannot make them (logged).
    pub fn init(allocator: std.mem.Allocator, device: *sdl_c.SDL_GPUDevice, target_format: sdl_c.SDL_GPUTextureFormat, shaders: SceneShaders) ?Self {
        log.debug("{s}:{d} :: {s}", .{ @src().file, @src().line, @src().fn_name });
        return Self.make(allocator, device, target_format, shaders) catch null;
    }

    /// Releases the pipelines, samplers, textures and buffers.
    ///
    /// - `self`: the renderer.
    pub fn deinit(self: *Self) void {
        if (self.staging_buffer) |buffer| sdl_c.SDL_ReleaseGPUTransferBuffer(self.device, buffer);
        if (self.large_staging_buffer) |buffer| sdl_c.SDL_ReleaseGPUTransferBuffer(self.device, buffer);
        if (self.ray_tracer) |*ray_tracer| ray_tracer.deinit();
        if (self.traced_pipelines) |pipelines| pipelines.release(self.device);
        for (self.modified_pipelines.values()) |entry| entry.release(self.device);
        self.modified_pipelines.deinit(self.allocator);
        self.modifier_keys.deinit(self.allocator);
        if (self.modifier_fragments) |fragments| {
            sdl_c.SDL_ReleaseGPUShader(self.device, fragments.lit);
            if (fragments.traced) |shader| sdl_c.SDL_ReleaseGPUShader(self.device, shader);
        }
        for (self.meshes.values()) |entry| Self.releaseMesh(self.device, entry);
        self.meshes.deinit(self.allocator);
        self.failed_meshes.deinit(self.allocator);
        for (self.textures.values()) |entry| sdl_c.SDL_ReleaseGPUTexture(self.device, entry.texture);
        self.textures.deinit(self.allocator);
        self.releaseTargets();
        if (self.white_texture) |texture| sdl_c.SDL_ReleaseGPUTexture(self.device, texture);
        if (self.blank_shadow) |texture| sdl_c.SDL_ReleaseGPUTexture(self.device, texture);
        sdl_c.SDL_ReleaseGPUSampler(self.device, self.base_sampler);
        sdl_c.SDL_ReleaseGPUSampler(self.device, self.shadow_sampler);
        sdl_c.SDL_ReleaseGPUGraphicsPipeline(self.device, self.lit_pipeline);
        sdl_c.SDL_ReleaseGPUGraphicsPipeline(self.device, self.blended_pipeline);
        sdl_c.SDL_ReleaseGPUGraphicsPipeline(self.device, self.shadow_pipeline);
    }

    /// Starts a frame: what has gone unused for `idle_frames` is freed, the
    /// last frame's modifier keys are forgotten, and the upload buffers
    /// start over (the frame's first upload into each cycles it).
    ///
    /// - `self`: the renderer.
    pub fn nextFrame(self: *Self) void {
        self.frame_counter += 1;
        var index: usize = 0;
        while (index < self.meshes.count()) {
            const entry = self.meshes.values()[index];
            if (entry.used_in + idle_frames >= self.frame_counter) {
                index += 1;
                continue;
            }
            Self.releaseMesh(self.device, entry);
            self.meshes.swapRemoveAt(index);
        }
        index = 0;
        while (index < self.textures.count()) {
            const entry = self.textures.values()[index];
            if (entry.used_in + idle_frames >= self.frame_counter) {
                index += 1;
                continue;
            }
            sdl_c.SDL_ReleaseGPUTexture(self.device, entry.texture);
            self.textures.swapRemoveAt(index);
        }
        index = 0;
        while (index < self.failed_meshes.count()) {
            if (self.failed_meshes.values()[index] + idle_frames >= self.frame_counter) {
                index += 1;
                continue;
            }
            self.failed_meshes.swapRemoveAt(index);
        }
        self.modifier_keys.clearRetainingCapacity();
        self.staging_cursor.restart();
        self.large_staging_busy = false;
        if (self.large_staging_buffer) |buffer| if (self.large_staging_used_in + idle_frames < self.frame_counter) {
            sdl_c.SDL_ReleaseGPUTransferBuffer(self.device, buffer);
            self.large_staging_buffer = null;
            self.large_staging_size = 0;
        };
        if (self.drawn_in + idle_frames < self.frame_counter) self.releaseTargets();
        if (self.ray_tracer) |*ray_tracer| ray_tracer.nextFrame(self.frame_counter);
    }

    /// Whether this renderer traces a scene's shadow rays (else every scene's
    /// shadows come from shadow maps).
    ///
    /// - `self`: the renderer.
    /// - Returns: true where it has the traced pipelines and a ray tracer.
    pub fn tracesRays(self: *const Self) bool {
        return self.ray_tracer != null;
    }

    /// Draws a scene step into the target: its shadow maps (or, ray traced,
    /// its opaque shapes' acceleration structures), then its shapes over what the
    /// target holds, viewported to its rect and cut to its clip.
    ///
    /// - `self`: the renderer.
    /// - `arena`: the frame's arena, for the gathered frame and uploads' data.
    /// - `command_buffer`: the frame's command buffer, outside any pass.
    /// - `step`: the scene step.
    /// - `target`: the texture drawn into.
    /// - `target_width`: its width, in pixels.
    /// - `target_height`: its height, in pixels.
    /// - Returns: true when it drew; false (nothing drawn) when the scene
    ///   could not be had or uploaded, so the caller draws its placeholder.
    pub fn draw(self: *Self, arena: std.mem.Allocator, command_buffer: *sdl_c.SDL_GPUCommandBuffer, step: renderer.SceneStep, target: *sdl_c.SDL_GPUTexture, target_width: u32, target_height: u32) bool {
        const scissor = Self.scissorOf(step, target_width, target_height) orelse return true;
        const scene: *const scenes.Scene = @ptrCast(@alignCast(step.scene));
        const frame = scenes.SceneFrame.gather(arena, scene, step.rect[2] / step.rect[3]) catch |err| {
            log.warn("scene not gathered: {s}", .{@errorName(err)});
            return false;
        };
        self.drawn_in = self.frame_counter;
        if (!self.ensureDefaults(command_buffer)) return false;
        const meshes = arena.alloc(?MeshEntry, frame.draws.len) catch |err| {
            log.warn("scene's meshes not listed: {s}", .{@errorName(err)});
            return false;
        };
        const textures = arena.alloc(*sdl_c.SDL_GPUTexture, frame.draws.len) catch |err| {
            log.warn("scene's textures not listed: {s}", .{@errorName(err)});
            return false;
        };
        var cookie: ?mod.SceneRayCookie = null;
        var environment: ?mod.SceneRayEnvironment = null;
        // A cookie and an environment are read only by a ray tracer that binds them, in a scene asking for rays.
        const reads_planes = sdl.SceneRayTracer.reads_planes and self.ray_tracer != null and scene.lighting_technique == .rayTraced;
        if (!self.prepare(arena, command_buffer, frame, meshes, textures, reads_planes, &cookie, &environment)) return false;
        if (!self.ensureDepth(target_width, target_height)) return false;

        var lights = self.lightUniforms(frame);
        const prepared = self.prepareTraced(arena, command_buffer, scene, frame, meshes, textures, &lights);
        if (!prepared) self.drawShadows(command_buffer, frame, meshes, &lights);
        const color_target = sdl_c.SDL_GPUColorTargetInfo{
            .texture = target,
            .load_op = sdl_c.SDL_GPU_LOADOP_LOAD,
            .store_op = sdl_c.SDL_GPU_STOREOP_STORE,
        };
        const depth_target = sdl_c.SDL_GPUDepthStencilTargetInfo{
            .texture = self.depth_texture,
            .clear_depth = 1,
            .load_op = sdl_c.SDL_GPU_LOADOP_CLEAR,
            .store_op = sdl_c.SDL_GPU_STOREOP_DONT_CARE,
            .stencil_load_op = sdl_c.SDL_GPU_LOADOP_DONT_CARE,
            .stencil_store_op = sdl_c.SDL_GPU_STOREOP_DONT_CARE,
            .cycle = true,
        };
        const pass = sdl_c.SDL_BeginGPURenderPass(command_buffer, &color_target, 1, &depth_target) orelse {
            log.warn("scene not drawn: no render pass [{s}]", .{sdl_c.SDL_GetError()});
            return false;
        };
        defer sdl_c.SDL_EndGPURenderPass(pass);
        // The viewport is the part on the target (a backend may refuse one past
        // its edges), the projection remapped so the scene lands as the whole
        // rect would put it.
        const viewport = [4]f32{ @floatFromInt(scissor.x), @floatFromInt(scissor.y), @floatFromInt(scissor.w), @floatFromInt(scissor.h) };
        sdl_c.SDL_SetGPUViewport(pass, &.{ .x = viewport[0], .y = viewport[1], .w = viewport[2], .h = viewport[3], .min_depth = 0, .max_depth = 1 });
        sdl_c.SDL_SetGPUScissor(pass, &scissor);
        // Bound on SDL's encoder once the pass is open; should that fail, the
        // lit shaders draw, unshadowed (the blank map answers every test).
        const traced = prepared and self.ray_tracer.?.bind(command_buffer, pass, Self.skyOf(scene, frame), cookie, environment, Self.softRays(scene.soft_shadow_rays), self.white_texture.?, self.base_sampler);
        if (prepared and !traced) lights = self.lightUniforms(frame);
        sdl_c.SDL_PushGPUFragmentUniformData(command_buffer, 0, &lights, @sizeOf(LightUniforms));
        if (!traced) {
            var shadow_bindings: [scenes.SceneFrame.max_directional_lights]sdl_c.SDL_GPUTextureSamplerBinding = undefined;
            for (&shadow_bindings, self.shadow_maps) |*binding, map| binding.* = .{ .texture = map orelse self.blank_shadow, .sampler = self.shadow_sampler };
            sdl_c.SDL_BindGPUFragmentSamplers(pass, 1, &shadow_bindings, shadow_bindings.len);
        }
        const lit_pipeline = if (traced) self.traced_pipelines.?.lit else self.lit_pipeline;
        const blended_pipeline = if (traced) self.traced_pipelines.?.blended else self.blended_pipeline;
        const view_projection = Self.fittedProjection(frame.projection, step.rect, viewport).multiply(frame.view);
        for (frame.draws, meshes, textures, 0..) |shape, mesh, texture, index| {
            const entry = mesh orelse continue;
            // Its shadow alone (and, camera-hidden, its reflection): in the shadow maps or the rays' structure, never drawn.
            if (shape.shadow_only or shape.camera_hidden) continue;
            const opaque_shape = index < frame.opaque_count;
            const modified_pipeline = if (shape.material.shader_modifier) |modifier| self.modifiedPipeline(modifier, traced, opaque_shape) else null;
            sdl_c.SDL_BindGPUGraphicsPipeline(pass, modified_pipeline orelse if (opaque_shape) lit_pipeline else blended_pipeline);
            if (modified_pipeline != null) {
                const modifier = shape.material.shader_modifier.?;
                sdl_c.SDL_PushGPUVertexUniformData(command_buffer, 1, &modifier.values, @sizeOf(@TypeOf(modifier.values)));
                // Its textures, uploaded in `prepare` (white where it has none), for both its bodies.
                var bindings: [scenes.SceneShaderModifier.max_textures]sdl_c.SDL_GPUTextureSamplerBinding = undefined;
                for (&bindings, modifier.textures) |*binding, wanted| {
                    const found = if (wanted) |modifier_texture| self.findTexture(modifier_texture.key()) else null;
                    binding.* = .{ .texture = found orelse self.white_texture.?, .sampler = self.base_sampler };
                }
                sdl_c.SDL_BindGPUVertexSamplers(pass, 0, &bindings, bindings.len);
                if (modifier.surface.len > 0) {
                    sdl_c.SDL_PushGPUFragmentUniformData(command_buffer, 2, &modifier.values, @sizeOf(@TypeOf(modifier.values)));
                    // After the base texture, and the shadow maps where they're bound.
                    sdl_c.SDL_BindGPUFragmentSamplers(pass, if (traced) 1 else 1 + scenes.SceneFrame.max_directional_lights, &bindings, bindings.len);
                }
            }
            sdl_c.SDL_BindGPUVertexBuffers(pass, 0, &.{ .buffer = entry.vertex_buffer, .offset = 0 }, 1);
            sdl_c.SDL_BindGPUIndexBuffer(pass, &.{ .buffer = entry.index_buffer, .offset = 0 }, sdl_c.SDL_GPU_INDEXELEMENTSIZE_32BIT);
            sdl_c.SDL_BindGPUFragmentSamplers(pass, 0, &.{ .texture = texture, .sampler = self.base_sampler }, 1);
            const vertex_uniforms = VertexUniforms{ .model = shape.world, .normal_matrix = shape.normal, .view_projection = view_projection };
            sdl_c.SDL_PushGPUVertexUniformData(command_buffer, 0, &vertex_uniforms, @sizeOf(VertexUniforms));
            const base = scenes.SceneFrame.linear(shape.material.base_color);
            const surface = SurfaceUniforms{
                .base_color = .{ base.x, base.y, base.z, std.math.clamp(shape.material.base_color.a, 0, 1) },
                .surface = .{ @max(shape.material.specular, 0), shape.material.shininess, if (shape.receives_shadows) 1 else 0, if (traced) shape.material.reflectivityShare() else 0 },
                .emission = .{ shape.material.emissionShare(), shape.material.emissionStrength(), shape.material.indirectShare(), 0 },
            };
            sdl_c.SDL_PushGPUFragmentUniformData(command_buffer, 1, &surface, @sizeOf(SurfaceUniforms));
            sdl_c.SDL_DrawGPUIndexedPrimitives(pass, entry.index_count, 1, 0, 0, 0);
        }
        return true;
    }

    /// Makes the pipelines and samplers, releasing what it made when one fails.
    ///
    /// - `allocator`: owns the caches.
    /// - `device`: the GPU device.
    /// - `target_format`: the format of the texture scenes are drawn into.
    /// - `shaders`: the shaders, which the caller releases afterwards.
    /// - Returns: the renderer; `error.Unsupported` when the device cannot make them (logged).
    fn make(allocator: std.mem.Allocator, device: *sdl_c.SDL_GPUDevice, target_format: sdl_c.SDL_GPUTextureFormat, shaders: SceneShaders) error{Unsupported}!Self {
        const depth_format = Self.firstSupported(device, &.{ sdl_c.SDL_GPU_TEXTUREFORMAT_D32_FLOAT, sdl_c.SDL_GPU_TEXTUREFORMAT_D24_UNORM, sdl_c.SDL_GPU_TEXTUREFORMAT_D16_UNORM }, sdl_c.SDL_GPU_TEXTUREUSAGE_DEPTH_STENCIL_TARGET) orelse {
            log.warn("no depth format for 3D scenes", .{});
            return error.Unsupported;
        };
        const shadow_format = Self.firstSupported(device, &.{ sdl_c.SDL_GPU_TEXTUREFORMAT_D32_FLOAT, sdl_c.SDL_GPU_TEXTUREFORMAT_D16_UNORM }, sdl_c.SDL_GPU_TEXTUREUSAGE_DEPTH_STENCIL_TARGET | sdl_c.SDL_GPU_TEXTUREUSAGE_SAMPLER) orelse {
            log.warn("no sampled depth format for shadow maps", .{});
            return error.Unsupported;
        };

        const rasterized_pipelines = Self.makePipelinePair(device, shaders.lit_vertex, shaders.lit_fragment, target_format, depth_format, "3D scenes") orelse return error.Unsupported;
        errdefer rasterized_pipelines.release(device);

        // No color target: the depth alone.
        var create_info = Self.litPipelineInfo(shaders.shadow_vertex, shaders.shadow_fragment, null, depth_format);
        create_info.rasterizer_state.enable_depth_bias = true;
        create_info.rasterizer_state.depth_bias_slope_factor = 1.0;
        create_info.target_info = .{ .num_color_targets = 0, .depth_stencil_format = shadow_format, .has_depth_stencil_target = true };
        const shadow_pipeline = sdl_c.SDL_CreateGPUGraphicsPipeline(device, &create_info) orelse {
            log.warn("no shadow pipeline for 3D scenes [{s}]", .{sdl_c.SDL_GetError()});
            return error.Unsupported;
        };
        errdefer sdl_c.SDL_ReleaseGPUGraphicsPipeline(device, shadow_pipeline);

        const base_sampler = sdl_c.SDL_CreateGPUSampler(device, &.{
            .min_filter = sdl_c.SDL_GPU_FILTER_LINEAR,
            .mag_filter = sdl_c.SDL_GPU_FILTER_LINEAR,
            .mipmap_mode = sdl_c.SDL_GPU_SAMPLERMIPMAPMODE_LINEAR,
            .address_mode_u = sdl_c.SDL_GPU_SAMPLERADDRESSMODE_REPEAT,
            .address_mode_v = sdl_c.SDL_GPU_SAMPLERADDRESSMODE_REPEAT,
            .address_mode_w = sdl_c.SDL_GPU_SAMPLERADDRESSMODE_REPEAT,
            .max_lod = 1000,
            // Ground seen at a grazing angle stays sharp along the view instead of blurring to its smallest mip.
            .enable_anisotropy = true,
            .max_anisotropy = 8,
        }) orelse {
            log.warn("no texture sampler for 3D scenes [{s}]", .{sdl_c.SDL_GetError()});
            return error.Unsupported;
        };
        errdefer sdl_c.SDL_ReleaseGPUSampler(device, base_sampler);
        const shadow_sampler = sdl_c.SDL_CreateGPUSampler(device, &.{
            .min_filter = sdl_c.SDL_GPU_FILTER_NEAREST,
            .mag_filter = sdl_c.SDL_GPU_FILTER_NEAREST,
            .mipmap_mode = sdl_c.SDL_GPU_SAMPLERMIPMAPMODE_NEAREST,
            .address_mode_u = sdl_c.SDL_GPU_SAMPLERADDRESSMODE_CLAMP_TO_EDGE,
            .address_mode_v = sdl_c.SDL_GPU_SAMPLERADDRESSMODE_CLAMP_TO_EDGE,
            .address_mode_w = sdl_c.SDL_GPU_SAMPLERADDRESSMODE_CLAMP_TO_EDGE,
        }) orelse {
            log.warn("no shadow map sampler for 3D scenes [{s}]", .{sdl_c.SDL_GetError()});
            return error.Unsupported;
        };

        var traced_pipelines: ?PipelinePair = null;
        var ray_tracer: ?sdl.SceneRayTracer = null;
        if (shaders.traced_fragment) |traced_fragment| {
            traced_pipelines = Self.makePipelinePair(device, shaders.lit_vertex, traced_fragment, target_format, depth_format, "ray-traced scenes (drawn rasterized)");
            if (traced_pipelines != null) ray_tracer = sdl.SceneRayTracer.init(allocator, device);
            if (ray_tracer == null) if (traced_pipelines) |pipelines| {
                log.warn("scenes draw rasterized: no ray tracer", .{});
                pipelines.release(device);
                traced_pipelines = null;
            };
        }

        const self = Self{
            .allocator = allocator,
            .device = device,
            .lit_pipeline = rasterized_pipelines.lit,
            .blended_pipeline = rasterized_pipelines.blended,
            .shadow_pipeline = shadow_pipeline,
            .base_sampler = base_sampler,
            .shadow_sampler = shadow_sampler,
            .depth_format = depth_format,
            .shadow_format = shadow_format,
            .encode_srgb = target_format != sdl_c.SDL_GPU_TEXTUREFORMAT_R8G8B8A8_UNORM_SRGB and target_format != sdl_c.SDL_GPU_TEXTUREFORMAT_B8G8R8A8_UNORM_SRGB,
            .traced_pipelines = traced_pipelines,
            .ray_tracer = ray_tracer,
            .target_format = target_format,
            .msl = shaders.msl,
            .traced_msl = shaders.traced_msl,
        };
        return self;
    }

    /// A lit pipeline's create info: scene vertices, no face culled, depth
    /// tested and written into one color target. The blended, traced,
    /// modified and shadow pipelines start from it.
    ///
    /// - `vertex_shader`: the vertex shader.
    /// - `fragment_shader`: the fragment shader.
    /// - `color_target`: the color target, null for none; must outlive the info's use.
    /// - `depth_format`: the depth buffer's format.
    /// - Returns: the create info.
    fn litPipelineInfo(vertex_shader: *sdl_c.SDL_GPUShader, fragment_shader: *sdl_c.SDL_GPUShader, color_target: ?*const sdl_c.SDL_GPUColorTargetDescription, depth_format: sdl_c.SDL_GPUTextureFormat) sdl_c.SDL_GPUGraphicsPipelineCreateInfo {
        return .{
            .vertex_shader = vertex_shader,
            .fragment_shader = fragment_shader,
            .vertex_input_state = Self.vertexInput(),
            .primitive_type = sdl_c.SDL_GPU_PRIMITIVETYPE_TRIANGLELIST,
            // Neither face is culled: a plane shows from both sides, and the
            // winding then never depends on a backend's clip-space flips.
            .rasterizer_state = .{ .fill_mode = sdl_c.SDL_GPU_FILLMODE_FILL, .cull_mode = sdl_c.SDL_GPU_CULLMODE_NONE, .front_face = sdl_c.SDL_GPU_FRONTFACE_COUNTER_CLOCKWISE },
            .multisample_state = .{},
            .depth_stencil_state = .{ .compare_op = sdl_c.SDL_GPU_COMPAREOP_LESS, .enable_depth_test = true, .enable_depth_write = true },
            .target_info = .{ .color_target_descriptions = color_target, .num_color_targets = if (color_target != null) 1 else 0, .depth_stencil_format = depth_format, .has_depth_stencil_target = true },
            .props = 0,
        };
    }

    /// The scene vertex's input layout.
    ///
    /// - Returns: the layout, over constants that outlive it.
    fn vertexInput() sdl_c.SDL_GPUVertexInputState {
        return .{
            .vertex_buffer_descriptions = &vertex_buffer_description,
            .num_vertex_buffers = 1,
            .vertex_attributes = &vertex_attributes,
            .num_vertex_attributes = vertex_attributes.len,
        };
    }

    /// The pipeline a shape with a geometry modifier draws with, its
    /// pipelines made on its code's first draw; null draws it unmodified
    /// (off Metal, or where they could not be made, logged).
    ///
    /// - `self`: the renderer.
    /// - `modifier`: the shape's modifier.
    /// - `traced`: whether this frame traces rays.
    /// - `opaque_shape`: whether the shape is opaque.
    /// - Returns: the pipeline, or null.
    fn modifiedPipeline(self: *Self, modifier: *const scenes.SceneShaderModifier, traced: bool, opaque_shape: bool) ?*sdl_c.SDL_GPUGraphicsPipeline {
        const key = self.modifierKey(modifier);
        const pipelines = self.modified_pipelines.get(key) orelse self.makeModifiedPipelines(modifier, key) orelse return null;
        const pair = (if (traced) pipelines.traced else pipelines.rasterized) orelse return null;
        return pair.forShape(opaque_shape);
    }

    /// A geometry modifier's key (`SceneShaderModifier.key`), its text hashed
    /// once a frame for each place it lies at, however many shapes share it.
    /// The same text at other addresses hashes to the same key, so shares
    /// the pipelines.
    ///
    /// - `self`: the renderer.
    /// - `modifier`: the modifier.
    /// - Returns: the key.
    fn modifierKey(self: *Self, modifier: *const scenes.SceneShaderModifier) u64 {
        const text = ModifierText.of(modifier);
        if (self.modifier_keys.get(text)) |key| return key;
        const key = modifier.key();
        // Not remembered, it is hashed again for the next shape: no harm done.
        self.modifier_keys.put(self.allocator, text, key) catch |err| log.warn("shader modifier's key not remembered: {s}", .{@errorName(err)});
        return key;
    }

    /// Compiles a geometry modifier's vertex shader and makes its pipelines,
    /// keeping them (or, when they cannot be made, that they cannot) by its key.
    ///
    /// - `self`: the renderer.
    /// - `modifier`: the modifier.
    /// - `key`: its key.
    /// - Returns: the pipelines, or null when they could not be kept.
    fn makeModifiedPipelines(self: *Self, modifier: *const scenes.SceneShaderModifier, key: u64) ?ModifiedPipelines {
        // Room to keep them first: pipelines made and then not kept would leak, and be made again every frame.
        self.modified_pipelines.ensureUnusedCapacity(self.allocator, 1) catch |err| {
            log.warn("geometry modifier drawn unmodified: {s}", .{@errorName(err)});
            return null;
        };
        var pipelines = ModifiedPipelines{};
        defer self.modified_pipelines.putAssumeCapacity(key, pipelines);
        const msl = self.msl orelse {
            if (!self.modifier_warned) log.warn("geometry modifiers apply on Metal only: drawn unmodified", .{});
            self.modifier_warned = true;
            return pipelines;
        };
        const fragments = self.modifierFragments() orelse return pipelines;
        // A surface body brings its own fragment functions: compiled over the traced source too where rays are traced.
        const shaded = modifier.surface.len > 0;
        const traced_source = if (self.traced_pipelines != null) self.traced_msl else null;
        const base = if (shaded) traced_source orelse msl else msl;
        const surface_parts = [_][]const u8{
            if (shaded) surface_prefix else "",
            modifier.surface,
            if (shaded) surface_suffix else "",
            if (shaded and traced_source != null) surface_traced_suffix else "",
        };
        const source = self.allocator.printSentinel("{s}\n{s}\n{s}{s}{s}{s}{s}{s}{s}", .{ base, modifier.declarations, modifier_prefix, modifier.geometry, modifier_suffix, surface_parts[0], surface_parts[1], surface_parts[2], surface_parts[3] }, 0) catch |err| {
            log.warn("shader modifier not compiled: {s}", .{@errorName(err)});
            return pipelines;
        };
        defer self.allocator.free(source);
        const vertex_shader = Self.createMsl(self.device, source, "scene_vertex_modified", sdl_c.SDL_GPU_SHADERSTAGE_VERTEX, scenes.SceneShaderModifier.max_textures, 2) orelse {
            log.warn("shader modifier not compiled [{s}]", .{sdl_c.SDL_GetError()});
            return pipelines;
        };
        defer sdl_c.SDL_ReleaseGPUShader(self.device, vertex_shader);
        var lit_fragment = fragments.lit;
        var traced_fragment = fragments.traced;
        if (shaded) {
            lit_fragment = Self.createMsl(self.device, source, "scene_fragment_modified", sdl_c.SDL_GPU_SHADERSTAGE_FRAGMENT, 1 + scenes.SceneFrame.max_directional_lights + scenes.SceneShaderModifier.max_textures, 3) orelse {
                log.warn("shader modifier's surface not compiled [{s}]", .{sdl_c.SDL_GetError()});
                return pipelines;
            };
            traced_fragment = null;
            if (traced_source != null) {
                traced_fragment = Self.createMsl(self.device, source, "scene_traced_fragment_modified", sdl_c.SDL_GPU_SHADERSTAGE_FRAGMENT, 1 + scenes.SceneShaderModifier.max_textures, 3);
                if (traced_fragment == null) log.warn("shader modifier drawn unmodified in ray-traced scenes: its surface not compiled [{s}]", .{sdl_c.SDL_GetError()});
            }
        }
        // The surface's own fragment shaders: the pipelines keep what they need.
        defer if (shaded) {
            sdl_c.SDL_ReleaseGPUShader(self.device, lit_fragment);
            if (traced_fragment) |shader| sdl_c.SDL_ReleaseGPUShader(self.device, shader);
        };

        pipelines.rasterized = Self.makePipelinePair(self.device, vertex_shader, lit_fragment, self.target_format, self.depth_format, "a geometry modifier (drawn unmodified)") orelse return pipelines;
        if (traced_fragment) |fragment| pipelines.traced = Self.makePipelinePair(self.device, vertex_shader, fragment, self.target_format, self.depth_format, "a geometry modifier in ray-traced scenes (drawn unmodified)");
        return pipelines;
    }

    /// The fragment shaders the modifiers' pipelines share, compiled on first need.
    ///
    /// - `self`: the renderer.
    /// - Returns: the shaders, or null when they could not be made (logged).
    fn modifierFragments(self: *Self) ?ModifierFragments {
        if (self.modifier_fragments) |fragments| return fragments;
        const msl = self.msl orelse return null;
        const lit = Self.createMsl(self.device, msl, "scene_fragment", sdl_c.SDL_GPU_SHADERSTAGE_FRAGMENT, 1 + scenes.SceneFrame.max_directional_lights, 2) orelse {
            log.warn("geometry modifiers drawn unmodified: no lit fragment shader [{s}]", .{sdl_c.SDL_GetError()});
            return null;
        };
        var fragments = ModifierFragments{ .lit = lit };
        if (self.traced_pipelines != null) if (self.traced_msl) |traced_msl| {
            fragments.traced = Self.createMsl(self.device, traced_msl, "scene_traced_fragment", sdl_c.SDL_GPU_SHADERSTAGE_FRAGMENT, 1, 2);
            if (fragments.traced == null) log.warn("geometry modifiers drawn unmodified in ray-traced scenes: no traced fragment shader [{s}]", .{sdl_c.SDL_GetError()});
        };
        self.modifier_fragments = fragments;
        return fragments;
    }

    /// A shader compiled from Metal source.
    ///
    /// - `device`: the GPU device.
    /// - `source`: the source.
    /// - `entry_point`: its entry point.
    /// - `stage`: vertex or fragment.
    /// - `samplers`: how many samplers it takes.
    /// - `uniform_buffers`: how many uniform buffers it takes.
    /// - Returns: the shader, or null when it did not compile.
    fn createMsl(device: *sdl_c.SDL_GPUDevice, source: []const u8, entry_point: [:0]const u8, stage: sdl_c.SDL_GPUShaderStage, samplers: u32, uniform_buffers: u32) ?*sdl_c.SDL_GPUShader {
        const create_info = sdl_c.SDL_GPUShaderCreateInfo{
            .code = source.ptr,
            .code_size = source.len,
            .entrypoint = entry_point.ptr,
            .format = sdl_c.SDL_GPU_SHADERFORMAT_MSL,
            .stage = stage,
            .num_samplers = samplers,
            .num_storage_textures = 0,
            .num_storage_buffers = 0,
            .num_uniform_buffers = uniform_buffers,
            .props = 0,
        };
        return sdl_c.SDL_CreateGPUShader(device, &create_info);
    }

    /// The lit and blended pipelines over a vertex and a fragment shader:
    /// the lit one depth tested and written with no blending, the blended
    /// one depth tested, not written, blended `over_blend`.
    ///
    /// - `device`: the GPU device.
    /// - `vertex_shader`: the vertex shader.
    /// - `fragment_shader`: the fragment shader.
    /// - `target_format`: the format of the texture scenes are drawn into.
    /// - `depth_format`: the depth buffer's format.
    /// - `purpose`: what they draw, for the log.
    /// - Returns: the pipelines, or null when the device cannot make them (logged).
    fn makePipelinePair(device: *sdl_c.SDL_GPUDevice, vertex_shader: *sdl_c.SDL_GPUShader, fragment_shader: *sdl_c.SDL_GPUShader, target_format: sdl_c.SDL_GPUTextureFormat, depth_format: sdl_c.SDL_GPUTextureFormat, purpose: []const u8) ?PipelinePair {
        const lit_target = sdl_c.SDL_GPUColorTargetDescription{ .format = target_format, .blend_state = .{} };
        var create_info = Self.litPipelineInfo(vertex_shader, fragment_shader, &lit_target, depth_format);
        const lit = sdl_c.SDL_CreateGPUGraphicsPipeline(device, &create_info) orelse {
            log.warn("no lit pipeline for {s} [{s}]", .{ purpose, sdl_c.SDL_GetError() });
            return null;
        };
        const blended_target = sdl_c.SDL_GPUColorTargetDescription{ .format = target_format, .blend_state = over_blend };
        create_info.target_info.color_target_descriptions = &blended_target;
        create_info.depth_stencil_state.enable_depth_write = false;
        const blended = sdl_c.SDL_CreateGPUGraphicsPipeline(device, &create_info) orelse {
            log.warn("no blended pipeline for {s} [{s}]", .{ purpose, sdl_c.SDL_GetError() });
            sdl_c.SDL_ReleaseGPUGraphicsPipeline(device, lit);
            return null;
        };
        const pipelines = PipelinePair{ .lit = lit, .blended = blended };
        return pipelines;
    }

    /// Builds a frame's acceleration structures when its scene asks for
    /// ray tracing, this renderer traces rays, and something needs a ray: a
    /// directional light casting a shadow, a point light casting one, or a
    /// reflective shape. The lights' uniforms then carry what the traced
    /// shader reads: a shadowing directional light names its own index (one
    /// with none stays -1) and its cone's width, a point light its source's
    /// radius (-1 for one casting none), the distance its shadows are traced
    /// within and its soft rays.
    ///
    /// - `self`: the renderer.
    /// - `arena`: the frame's arena, for the shapes' list.
    /// - `command_buffer`: the command buffer, outside any pass, the meshes uploaded on it.
    /// - `scene`: the scene.
    /// - `frame`: the frame.
    /// - `meshes`: each shape's mesh, null for one that could not be had.
    /// - `textures`: each shape's texture (the white texel for none).
    /// - `lights`: the lights' uniforms.
    /// - Returns: true when the frame's shadows are traced; false draws them from shadow maps.
    fn prepareTraced(self: *Self, arena: std.mem.Allocator, command_buffer: *sdl_c.SDL_GPUCommandBuffer, scene: *const scenes.Scene, frame: scenes.SceneFrame, meshes: []const ?MeshEntry, textures: []const *sdl_c.SDL_GPUTexture, lights: *LightUniforms) bool {
        if (scene.lighting_technique != .rayTraced) return false;
        const ray_tracer = if (self.ray_tracer) |*tracer| tracer else return false;
        var needs_rays = false;
        for (frame.directional_lights) |light| needs_rays = needs_rays or light.shadow != null;
        for (frame.point_lights) |light| needs_rays = needs_rays or light.casts_shadows;
        for (frame.draws) |shape| needs_rays = needs_rays or shape.material.reflectivityShare() > 0;
        if (!needs_rays) return false;
        var shapes: std.ArrayList(mod.SceneRayShape) = .empty;
        for (frame.draws[0..frame.opaque_count], meshes[0..frame.opaque_count], textures[0..frame.opaque_count]) |shape, mesh, texture| {
            const entry = mesh orelse continue;
            shapes.append(arena, .{
                .key = entry.key,
                .source = entry.source,
                .deforming = switch (shape.geometry) {
                    .mesh => |scene_mesh| scene_mesh.deforming,
                    else => false,
                },
                .geometry = shape.geometry,
                .vertex_buffer = entry.vertex_buffer,
                .index_buffer = entry.index_buffer,
                .index_count = entry.index_count,
                .world = shape.world,
                .normal = shape.normal,
                .material = shape.material,
                .texture = if (shape.material.texture != null) texture else null,
                .casts_shadows = shape.casts_shadows,
                .reflected = shape.reflected,
            }) catch |err| {
                log.warn("scene not ray traced: {s}", .{@errorName(err)});
                return false;
            };
        }
        if (!ray_tracer.prepare(arena, command_buffer, shapes.items)) return false;
        for (frame.directional_lights, 0..) |light, index| {
            if (light.shadow != null) lights.directional_direction[index][3] = @floatFromInt(index);
            lights.directional_color[index][3] = @tan(light.angular_radius);
        }
        for (frame.point_lights, 0..) |light, index| {
            lights.point_color[index][3] = if (light.casts_shadows) light.radius else -1;
            lights.point_shadow[index] = .{ light.shadow_range, @floatFromInt(Self.softRays(light.shadow_rays orelse scene.soft_shadow_rays)), 0, 0 };
        }
        return true;
    }

    /// The most rays a soft shadow sends: 4 to 32, in fours (rounded down).
    ///
    /// - `rays`: the rays asked for.
    /// - Returns: the rays sent.
    fn softRays(rays: u32) u32 {
        return std.math.clamp(rays / 4 * 4, 4, 32);
    }

    /// What a reflection that meets nothing shows: the scene's background,
    /// else its ambient light.
    ///
    /// - `scene`: the scene.
    /// - `frame`: the frame.
    /// - Returns: the color, linear.
    fn skyOf(scene: *const scenes.Scene, frame: scenes.SceneFrame) scenes.Vec3 {
        if (scene.background) |background| return scenes.SceneFrame.linear(background);
        return frame.ambient;
    }

    /// The first of `formats` the device takes for a 2D texture of `usage`.
    ///
    /// - `device`: the GPU device.
    /// - `formats`: the formats, the preferred first.
    /// - `usage`: what the texture is used for.
    /// - Returns: the format, or null when it takes none.
    fn firstSupported(device: *sdl_c.SDL_GPUDevice, formats: []const sdl_c.SDL_GPUTextureFormat, usage: sdl_c.SDL_GPUTextureUsageFlags) ?sdl_c.SDL_GPUTextureFormat {
        for (formats) |format| {
            if (sdl_c.SDL_GPUTextureSupportsFormat(device, format, sdl_c.SDL_GPU_TEXTURETYPE_2D, usage)) return format;
        }
        return null;
    }

    /// The part of the target a step draws on: its rect cut to its clip and
    /// to the target, in whole pixels.
    ///
    /// - `step`: the scene step.
    /// - `target_width`: the target's width.
    /// - `target_height`: the target's height.
    /// - Returns: the scissor, or null when nothing of it shows.
    fn scissorOf(step: renderer.SceneStep, target_width: u32, target_height: u32) ?sdl_c.SDL_Rect {
        if (!(step.rect[2] > 0 and step.rect[3] > 0)) return null;
        const left = @max(@max(step.rect[0], step.clip[0]), 0);
        const top = @max(@max(step.rect[1], step.clip[1]), 0);
        const right = @min(@min(step.rect[0] + step.rect[2], step.clip[0] + step.clip[2]), @as(f32, @floatFromInt(target_width)));
        const bottom = @min(@min(step.rect[1] + step.rect[3], step.clip[1] + step.clip[3]), @as(f32, @floatFromInt(target_height)));
        if (right <= left or bottom <= top) return null;
        const x: c_int = @intFromFloat(@floor(left));
        const y: c_int = @intFromFloat(@floor(top));
        return .{ .x = x, .y = y, .w = @as(c_int, @intFromFloat(@ceil(right))) - x, .h = @as(c_int, @intFromFloat(@ceil(bottom))) - y };
    }

    /// A projection for the whole rect, remapped to draw through a viewport
    /// that covers only part of it: clip space scaled and moved so each point
    /// lands on the pixel the whole rect's viewport would put it on.
    ///
    /// - `projection`: the projection for the whole rect.
    /// - `rect`: the whole rect (x, y, width, height), in pixels.
    /// - `viewport`: the part drawn through (x, y, width, height), in pixels.
    /// - Returns: the remapped projection.
    fn fittedProjection(projection: scenes.Mat4, rect: [4]f32, viewport: [4]f32) scenes.Mat4 {
        // Pixel x of an NDC x in the rect: rect.x + (ndc + 1) / 2 × rect.width;
        // the viewport's NDC of that pixel: (pixel - viewport.x) / viewport.width × 2 - 1.
        // Y runs down in pixels and up in NDC.
        const scale_x = rect[2] / viewport[2];
        const scale_y = rect[3] / viewport[3];
        const offset_x = (2 * (rect[0] - viewport[0]) + rect[2]) / viewport[2] - 1;
        const offset_y = 1 - (2 * (rect[1] - viewport[1]) + rect[3]) / viewport[3];
        const remap = scenes.Mat4{ .columns = .{
            .{ .x = scale_x },
            .{ .y = scale_y },
            .{ .z = 1 },
            .{ .x = offset_x, .y = offset_y, .w = 1 },
        } };
        return remap.multiply(projection);
    }

    /// The fragment shader's lights for a frame (shadow maps assigned to
    /// lights in order, their projections set as `drawShadows` draws them).
    ///
    /// - `self`: the renderer.
    /// - `frame`: the frame.
    /// - Returns: the uniforms.
    fn lightUniforms(self: *const Self, frame: scenes.SceneFrame) LightUniforms {
        var lights = std.mem.zeroes(LightUniforms);
        lights.eye = .{ frame.eye.x, frame.eye.y, frame.eye.z, @floatFromInt(frame.directional_lights.len) };
        lights.ambient = .{ frame.ambient.x, frame.ambient.y, frame.ambient.z, @floatFromInt(frame.point_lights.len) };
        for (frame.directional_lights, 0..) |light, index| {
            lights.directional_direction[index] = .{ light.direction.x, light.direction.y, light.direction.z, -1 };
            lights.directional_color[index] = .{ light.color.x, light.color.y, light.color.z, 0 };
            lights.shadow[index] = scenes.Mat4.identity;
        }
        for (frame.point_lights, 0..) |light, index| {
            lights.point_position[index] = .{ light.position.x, light.position.y, light.position.z, light.range };
            // −1: no shadow (a traced frame sets the source's radius for one that casts).
            lights.point_color[index] = .{ light.color.x, light.color.y, light.color.z, -1 };
        }
        lights.shadow_parameters = .{ 1.0 / @as(f32, shadow_map_side), shadow_bias, if (self.encode_srgb) 1 else 0, 0 };
        lights.tone = .{ frame.exposure, if (frame.tone_mapping == .filmic) 1 else 0, frame.saturation, 0 };
        return lights;
    }

    /// Draws the shadow maps: for each directional light that casts a shadow
    /// this frame, the depth of every opaque shape that casts one, seen
    /// along the light. A light whose map cannot be had casts none.
    ///
    /// - `self`: the renderer.
    /// - `command_buffer`: the command buffer, outside any pass.
    /// - `frame`: the frame.
    /// - `meshes`: each shape's mesh, null for one that could not be had.
    /// - `lights`: the lights' uniforms, given each map and projection drawn.
    fn drawShadows(self: *Self, command_buffer: *sdl_c.SDL_GPUCommandBuffer, frame: scenes.SceneFrame, meshes: []const ?MeshEntry, lights: *LightUniforms) void {
        for (frame.directional_lights, 0..) |light, index| {
            const projection = light.shadow orelse continue;
            const map = self.shadowMap(index) orelse continue;
            const depth_target = sdl_c.SDL_GPUDepthStencilTargetInfo{
                .texture = map,
                .clear_depth = 1,
                .load_op = sdl_c.SDL_GPU_LOADOP_CLEAR,
                .store_op = sdl_c.SDL_GPU_STOREOP_STORE,
                .stencil_load_op = sdl_c.SDL_GPU_LOADOP_DONT_CARE,
                .stencil_store_op = sdl_c.SDL_GPU_STOREOP_DONT_CARE,
                .cycle = true,
            };
            const pass = sdl_c.SDL_BeginGPURenderPass(command_buffer, null, 0, &depth_target) orelse {
                log.warn("shadow map not drawn: no render pass [{s}]", .{sdl_c.SDL_GetError()});
                continue;
            };
            sdl_c.SDL_BindGPUGraphicsPipeline(pass, self.shadow_pipeline);
            for (frame.draws[0..frame.opaque_count], meshes[0..frame.opaque_count]) |shape, mesh| {
                if (!shape.casts_shadows) continue;
                const entry = mesh orelse continue;
                sdl_c.SDL_BindGPUVertexBuffers(pass, 0, &.{ .buffer = entry.vertex_buffer, .offset = 0 }, 1);
                sdl_c.SDL_BindGPUIndexBuffer(pass, &.{ .buffer = entry.index_buffer, .offset = 0 }, sdl_c.SDL_GPU_INDEXELEMENTSIZE_32BIT);
                const uniforms = ShadowUniforms{ .model = shape.world, .light = projection };
                sdl_c.SDL_PushGPUVertexUniformData(command_buffer, 0, &uniforms, @sizeOf(ShadowUniforms));
                sdl_c.SDL_DrawGPUIndexedPrimitives(pass, entry.index_count, 1, 0, 0, 0);
            }
            sdl_c.SDL_EndGPURenderPass(pass);
            lights.directional_direction[index][3] = @floatFromInt(index);
            lights.shadow[index] = projection;
        }
    }

    /// Finds or uploads each shape's mesh and texture, in one copy pass,
    /// then makes the new textures' mipmaps.
    ///
    /// - `self`: the renderer.
    /// - `arena`: the frame's arena, for the geometries' data.
    /// - `command_buffer`: the command buffer, outside any pass.
    /// - `frame`: the frame.
    /// - `meshes`: filled with each shape's mesh, null for one that cannot be drawn.
    /// - `textures`: filled with each shape's texture (the white texel for none).
    /// - `reads_planes`: whether the frame's cookie and environment will be read; else they are not uploaded.
    /// - `cookie`: set to the first directional light's cookie that has one, its texture on the GPU.
    /// - `environment`: set to the frame's environment, its textures on the GPU.
    /// - Returns: false when the copy pass could not begin.
    fn prepare(self: *Self, arena: std.mem.Allocator, command_buffer: *sdl_c.SDL_GPUCommandBuffer, frame: scenes.SceneFrame, meshes: []?MeshEntry, textures: []*sdl_c.SDL_GPUTexture, reads_planes: bool, cookie: *?mod.SceneRayCookie, environment: *?mod.SceneRayEnvironment) bool {
        var copy_pass: ?*sdl_c.SDL_GPUCopyPass = null;
        var made: std.ArrayList(*sdl_c.SDL_GPUTexture) = .empty;
        for (frame.draws, meshes, textures) |shape, *mesh, *texture| {
            const mesh_key = shape.geometry.key();
            mesh.* = self.findMesh(mesh_key) orelse made_mesh: {
                if (self.failedMesh(mesh_key)) break :made_mesh null;
                if (copy_pass == null) copy_pass = sdl_c.SDL_BeginGPUCopyPass(command_buffer) orelse {
                    log.warn("scene not uploaded: no copy pass [{s}]", .{sdl_c.SDL_GetError()});
                    return false;
                };
                break :made_mesh self.uploadMesh(arena, copy_pass.?, shape.geometry, mesh_key);
            };
            // A modifier's textures only where modifiers apply (Metal); found again as the shape draws.
            if (self.msl != null) if (shape.material.shader_modifier) |modifier| for (modifier.textures) |wanted| {
                const modifier_texture = wanted orelse continue;
                _ = self.textureFor(arena, command_buffer, &copy_pass, &made, modifier_texture) orelse return false;
            };
            const material_texture = shape.material.texture orelse {
                texture.* = self.white_texture.?;
                continue;
            };
            texture.* = (self.textureFor(arena, command_buffer, &copy_pass, &made, material_texture) orelse return false) orelse self.white_texture.?;
        }
        if (reads_planes) for (frame.directional_lights, 0..) |light, index| {
            const light_cookie = light.cookie orelse continue;
            const plane = self.planeFor(arena, command_buffer, &copy_pass, &made, light_cookie) orelse return false;
            if (plane) |uploaded| cookie.* = .{ .plane = uploaded, .light = @intCast(index) };
            break;
        };
        if (reads_planes) if (frame.environment) |scene_environment| {
            const sky_texture = self.textureFor(arena, command_buffer, &copy_pass, &made, scene_environment.texture) orelse return false;
            if (sky_texture) |sky| {
                var ray_environment = mod.SceneRayEnvironment{ .texture = sky, .max_polar = std.math.degreesToRadians(std.math.clamp(scene_environment.max_polar_deg, 1, 180)), .strength = scene_environment.effectiveStrength(), .blur = @max(scene_environment.blur, 0) };
                for (scene_environment.overlays) |overlay| {
                    if (ray_environment.overlay_count == mod.SceneRayEnvironment.max_overlays) break;
                    if (!overlay.isUsable()) continue;
                    const plane = self.planeFor(arena, command_buffer, &copy_pass, &made, overlay) orelse return false;
                    if (plane) |uploaded| {
                        ray_environment.overlays[ray_environment.overlay_count] = uploaded;
                        ray_environment.overlay_count += 1;
                    }
                }
                environment.* = ray_environment;
            }
        };
        if (copy_pass) |pass| sdl_c.SDL_EndGPUCopyPass(pass);
        for (made.items) |texture| sdl_c.SDL_GenerateMipmapsForGPUTexture(command_buffer, texture);
        return true;
    }

    /// A texture on the GPU (a material's, a modifier's, a cookie's, an
    /// environment's), found or uploaded in the frame's copy pass (begun if need be), its
    /// mipmaps to be made.
    ///
    /// - `self`: the renderer.
    /// - `arena`: the frame's arena, for the made list.
    /// - `command_buffer`: the command buffer, outside any pass.
    /// - `copy_pass`: the frame's copy pass, begun here if not yet.
    /// - `made`: the textures uploaded this frame, whose mipmaps are made after the pass.
    /// - `texture`: the texture.
    /// - Returns: the texture on the GPU; null inside when it has no whole pixels to read (not logged, as an
    ///   app's empty texture is no error) or couldn't be uploaded (logged); or null when the copy pass couldn't begin (logged).
    fn textureFor(self: *Self, arena: std.mem.Allocator, command_buffer: *sdl_c.SDL_GPUCommandBuffer, copy_pass: *?*sdl_c.SDL_GPUCopyPass, made: *std.ArrayList(*sdl_c.SDL_GPUTexture), texture: scenes.SceneTexture) ??*sdl_c.SDL_GPUTexture {
        if (self.findTexture(texture.key())) |found| return found;
        if (copy_pass.* == null) copy_pass.* = sdl_c.SDL_BeginGPUCopyPass(command_buffer) orelse {
            log.warn("scene texture not uploaded: no copy pass [{s}]", .{sdl_c.SDL_GetError()});
            return null;
        };
        const uploaded = self.uploadTexture(copy_pass.*.?, texture) orelse return @as(?*sdl_c.SDL_GPUTexture, null);
        made.append(arena, uploaded) catch |err| log.warn("texture's mipmaps not made: {s}", .{@errorName(err)});
        return uploaded;
    }

    /// A texture on a plane on the GPU (`textureFor`), with the plane's equations.
    ///
    /// - `self`: the renderer.
    /// - `arena`: the frame's arena, for the made list.
    /// - `command_buffer`: the command buffer, outside any pass.
    /// - `copy_pass`: the frame's copy pass, begun here if not yet.
    /// - `made`: the textures uploaded this frame.
    /// - `plane`: the plane texture; usable.
    /// - Returns: the plane on the GPU; null inside when its texture has no whole pixels (not logged) or
    ///   couldn't be uploaded (logged); or null when the copy pass couldn't begin (logged).
    fn planeFor(self: *Self, arena: std.mem.Allocator, command_buffer: *sdl_c.SDL_GPUCommandBuffer, copy_pass: *?*sdl_c.SDL_GPUCopyPass, made: *std.ArrayList(*sdl_c.SDL_GPUTexture), plane: scenes.ScenePlaneTexture) ??mod.SceneRayPlane {
        const texture = self.textureFor(arena, command_buffer, copy_pass, made, plane.texture) orelse return null;
        const uploaded = texture orelse return @as(?mod.SceneRayPlane, null);
        return @as(?mod.SceneRayPlane, .{ .texture = uploaded, .equations = plane.equations() });
    }

    /// A geometry's mesh on the GPU, marked used this frame.
    ///
    /// - `self`: the renderer.
    /// - `key`: the geometry's key.
    /// - Returns: the mesh, or null when it has none yet.
    fn findMesh(self: *Self, key: u64) ?MeshEntry {
        const entry = self.meshes.getPtr(key) orelse return null;
        entry.used_in = self.frame_counter;
        return entry.*;
    }

    /// Whether a geometry could not be built when last asked for (an invalid
    /// mesh), marking it asked for this frame so it is kept as failed.
    ///
    /// - `self`: the renderer.
    /// - `key`: the geometry's key.
    /// - Returns: true when it failed, so is neither built nor logged again.
    fn failedMesh(self: *Self, key: u64) bool {
        const asked_in = self.failed_meshes.getPtr(key) orelse return false;
        asked_in.* = self.frame_counter;
        return true;
    }

    /// A texture on the GPU, marked used this frame.
    ///
    /// - `self`: the renderer.
    /// - `key`: the texture's key.
    /// - Returns: the texture, or null when it has none yet.
    fn findTexture(self: *Self, key: u64) ?*sdl_c.SDL_GPUTexture {
        const entry = self.textures.getPtr(key) orelse return null;
        entry.used_in = self.frame_counter;
        return entry.texture;
    }

    /// Builds a geometry's vertices and indices and uploads them. One that
    /// cannot be built (an invalid mesh) is logged once and remembered in
    /// `failed_meshes`, so it is not built again while it is asked for.
    ///
    /// - `self`: the renderer.
    /// - `arena`: the frame's arena, for the built data.
    /// - `copy_pass`: the open copy pass.
    /// - `geometry`: the geometry.
    /// - `key`: its key (`SceneGeometry.key`); not yet among `meshes`.
    /// - Returns: the mesh, or null when it cannot be drawn (an invalid mesh)
    ///   or uploaded (logged).
    fn uploadMesh(self: *Self, arena: std.mem.Allocator, copy_pass: *sdl_c.SDL_GPUCopyPass, geometry: scenes.SceneGeometry, key: u64) ?MeshEntry {
        const data = geometry.build(arena) catch |err| {
            log.warn("geometry not drawn: {s}", .{@errorName(err)});
            // Only an invalid mesh fails again: a failed allocation may not.
            if (err == error.InvalidMesh and self.failed_meshes.count() < max_failed_meshes) {
                self.failed_meshes.put(self.allocator, key, self.frame_counter) catch |put_err| log.warn("invalid geometry not remembered: {s}", .{@errorName(put_err)});
            }
            return null;
        };
        // Room to keep it first: buffers uploaded and then not kept would be uploaded again every frame.
        self.meshes.ensureUnusedCapacity(self.allocator, 1) catch |err| {
            log.warn("mesh not kept: {s}", .{@errorName(err)});
            return null;
        };
        const vertex_bytes = std.mem.sliceAsBytes(data.vertices);
        const index_bytes = std.mem.sliceAsBytes(data.indices);
        const vertex_buffer = self.uploadBuffer(copy_pass, sdl_c.SDL_GPU_BUFFERUSAGE_VERTEX, vertex_bytes) orelse return null;
        const index_buffer = self.uploadBuffer(copy_pass, sdl_c.SDL_GPU_BUFFERUSAGE_INDEX, index_bytes) orelse {
            sdl_c.SDL_ReleaseGPUBuffer(self.device, vertex_buffer);
            return null;
        };
        const entry = MeshEntry{ .key = key, .source = geometry.source(), .vertex_buffer = vertex_buffer, .index_buffer = index_buffer, .index_count = @intCast(data.indices.len), .used_in = self.frame_counter };
        // Removing entries keeps the room made above.
        if (entry.source != 0) self.releaseReplaced(entry.source);
        self.meshes.putAssumeCapacity(key, entry);
        return entry;
    }

    /// Frees the earlier uploads of a mesh's arrays that a new generation
    /// replaces, rather than keeping each for `idle_frames`: a mesh animated
    /// every frame would otherwise hold that many copies. One drawn this
    /// frame is kept (another shape may show that generation); SDL frees a
    /// released buffer once the GPU is done with it.
    ///
    /// - `self`: the renderer.
    /// - `source`: the mesh's arrays (`SceneGeometry.source`).
    fn releaseReplaced(self: *Self, source: u64) void {
        var index: usize = 0;
        while (index < self.meshes.count()) {
            const entry = self.meshes.values()[index];
            if (entry.source != source or entry.used_in == self.frame_counter) {
                index += 1;
                continue;
            }
            Self.releaseMesh(self.device, entry);
            self.meshes.swapRemoveAt(index);
        }
    }

    /// A buffer filled with bytes through a transfer buffer (`fillTransfer`).
    ///
    /// - `self`: the renderer.
    /// - `copy_pass`: the open copy pass.
    /// - `usage`: what the buffer is for.
    /// - `bytes`: what it holds.
    /// - Returns: the buffer, or null when it could not be made (logged).
    fn uploadBuffer(self: *Self, copy_pass: *sdl_c.SDL_GPUCopyPass, usage: sdl_c.SDL_GPUBufferUsageFlags, bytes: []const u8) ?*sdl_c.SDL_GPUBuffer {
        const size: u32 = std.math.cast(u32, bytes.len) orelse {
            log.warn("scene buffer not made: {d} bytes is too large", .{bytes.len});
            return null;
        };
        const buffer = sdl_c.SDL_CreateGPUBuffer(self.device, &.{ .usage = usage, .size = size }) orelse {
            log.warn("scene buffer not made [{s}]", .{sdl_c.SDL_GetError()});
            return null;
        };
        if (!self.fillTransfer(copy_pass, .{ .bytes = bytes }, .{ .buffer = buffer })) {
            sdl_c.SDL_ReleaseGPUBuffer(self.device, buffer);
            return null;
        }
        return buffer;
    }

    /// Uploads a texture in its format, with room for its mipmaps: into the
    /// GPU texture an earlier generation of its pixels made, when one not
    /// drawn this frame holds them, else into a new one.
    ///
    /// - `self`: the renderer.
    /// - `copy_pass`: the open copy pass.
    /// - `texture`: the texture; its key not yet among `textures`.
    /// - Returns: the GPU texture, or null when it has no whole pixels to
    ///   read (not logged, as an app's empty texture is no error) or could
    ///   not be made or uploaded (logged).
    fn uploadTexture(self: *Self, copy_pass: *sdl_c.SDL_GPUCopyPass, texture: scenes.SceneTexture) ?*sdl_c.SDL_GPUTexture {
        const image = texture.image;
        if (image.width == 0 or image.height == 0 or !texture.isWhole()) return null;
        const bytes = image.pixels[0..@intCast(texture.byteLength())];
        const key = texture.key();
        // Its pixels changed in place (a new generation): refreshed into the texture they made, no new one,
        // unless that one is still drawn this frame (two generations of one image shown at once
        // would otherwise take turns overwriting it, uploading it every frame).
        const source = texture.source();
        for (self.textures.values(), 0..) |*entry, index| {
            if (entry.source != source or entry.used_in == self.frame_counter) continue;
            // A region alone only onto the generation just before, so no change a skipped frame held is lost.
            const region = if (texture.dirty) |dirty_region| if (dirty_region.fits(image.width, image.height) and entry.generation +% 1 == texture.generation) dirty_region else null else null;
            const filled = if (region) |dirty_region|
                // Only the part that changed, into the same memory (cycling would lose the rest).
                self.fillTransfer(copy_pass, .{ .region = .{ .texture = texture, .region = dirty_region } }, .{ .texture = .{ .texture = entry.texture, .x = dirty_region.x, .y = dirty_region.y, .width = dirty_region.width, .height = dirty_region.height } })
            else
                self.fillTransfer(copy_pass, .{ .bytes = bytes }, .{ .texture = .{ .texture = entry.texture, .width = image.width, .height = image.height, .cycle = true } });
            if (!filled) return null;
            entry.key = key;
            entry.generation = texture.generation;
            entry.used_in = self.frame_counter;
            // Kept under its new key; the new key is not yet among `textures`, so this cannot fail.
            self.textures.setKey(index, key);
            return entry.texture;
        }
        self.textures.ensureUnusedCapacity(self.allocator, 1) catch |err| {
            log.warn("scene texture not kept: {s}", .{@errorName(err)});
            return null;
        };
        const levels: u32 = std.math.log2_int(u32, @max(image.width, image.height)) + 1;
        const gpu_texture = sdl_c.SDL_CreateGPUTexture(self.device, &.{
            .type = sdl_c.SDL_GPU_TEXTURETYPE_2D,
            .format = switch (texture.format) {
                .srgb8 => sdl_c.SDL_GPU_TEXTUREFORMAT_R8G8B8A8_UNORM_SRGB,
                .float16 => sdl_c.SDL_GPU_TEXTUREFORMAT_R16G16B16A16_FLOAT,
                .rg8 => sdl_c.SDL_GPU_TEXTUREFORMAT_R8G8_UNORM,
            },
            .usage = sdl_c.SDL_GPU_TEXTUREUSAGE_SAMPLER | sdl_c.SDL_GPU_TEXTUREUSAGE_COLOR_TARGET,
            .width = image.width,
            .height = image.height,
            .layer_count_or_depth = 1,
            .num_levels = levels,
        }) orelse {
            log.warn("scene texture not gpu_texture [{s}]", .{sdl_c.SDL_GetError()});
            return null;
        };
        if (!self.fillTransfer(copy_pass, .{ .bytes = bytes }, .{ .texture = .{ .texture = gpu_texture, .width = image.width, .height = image.height } })) {
            sdl_c.SDL_ReleaseGPUTexture(self.device, gpu_texture);
            return null;
        }
        self.textures.putAssumeCapacity(key, .{ .key = key, .source = source, .generation = texture.generation, .texture = gpu_texture, .used_in = self.frame_counter });
        return gpu_texture;
    }

    /// Copies a source into a buffer or a texture's first level (or a
    /// rectangle of it): written into the shared upload buffer after the
    /// frame's other uploads, or into `large_staging_buffer` or a buffer of its own
    /// when larger than `staging_limit` (`stagingFor`), unmapped, then the
    /// upload recorded, as SDL wants a transfer buffer unmapped before an
    /// upload from it is recorded.
    ///
    /// - `self`: the renderer.
    /// - `copy_pass`: the open copy pass.
    /// - `source`: what is copied.
    /// - `destination`: where it goes.
    /// - Returns: false when the transfer buffer could not be made or mapped (logged).
    fn fillTransfer(self: *Self, copy_pass: *sdl_c.SDL_GPUCopyPass, source: UploadSource, destination: UploadDestination) bool {
        const length = source.byteLength();
        const size: u32 = std.math.cast(u32, length) orelse {
            log.warn("scene upload not made: {d} bytes is too large", .{length});
            return false;
        };
        const staged = self.stagingFor(size) orelse return false;
        defer if (staged.temporary) sdl_c.SDL_ReleaseGPUTransferBuffer(self.device, staged.transfer_buffer);
        const mapped: [*]u8 = @ptrCast(sdl_c.SDL_MapGPUTransferBuffer(self.device, staged.transfer_buffer, staged.placement.cycle) orelse {
            log.warn("scene upload not mapped [{s}]", .{sdl_c.SDL_GetError()});
            // The cycle may not have happened: the next upload cycles, never writing bytes a recorded one reads.
            if (staged.transfer_buffer == self.staging_buffer) self.staging_cursor.restart();
            return false;
        });
        source.write(mapped[staged.placement.offset..][0..size]);
        sdl_c.SDL_UnmapGPUTransferBuffer(self.device, staged.transfer_buffer);
        destination.record(copy_pass, staged, size);
        return true;
    }

    /// Where an upload of so many bytes is written: packed into the shared
    /// buffer (made on first need) when it fits, else the frame's first
    /// large upload into `large_staging_buffer` (made, or made again larger, on
    /// need), else into a buffer of its own.
    ///
    /// - `self`: the renderer.
    /// - `size`: the bytes.
    /// - Returns: the buffer and the place, or null when a buffer could not be made (logged).
    fn stagingFor(self: *Self, size: u32) ?StagedUpload {
        if (self.staging_cursor.place(size)) |placement| {
            const staging_buffer = self.staging_buffer orelse self.makeTransferBuffer(staging_limit) orelse {
                self.staging_cursor.restart();
                return null;
            };
            self.staging_buffer = staging_buffer;
            const staged = StagedUpload{ .transfer_buffer = staging_buffer, .placement = placement };
            return staged;
        }
        if (self.large_staging_busy) {
            const staged = StagedUpload{ .transfer_buffer = self.makeTransferBuffer(size) orelse return null, .placement = .{ .offset = 0, .cycle = false }, .temporary = true };
            return staged;
        }
        if (self.large_staging_size < size) {
            if (self.large_staging_buffer) |buffer| sdl_c.SDL_ReleaseGPUTransferBuffer(self.device, buffer);
            self.large_staging_buffer = null;
            self.large_staging_size = 0;
            self.large_staging_buffer = self.makeTransferBuffer(size) orelse return null;
            self.large_staging_size = size;
        }
        self.large_staging_busy = true;
        self.large_staging_used_in = self.frame_counter;
        const staged = StagedUpload{ .transfer_buffer = self.large_staging_buffer.?, .placement = .{ .offset = 0, .cycle = true } };
        return staged;
    }

    /// An upload buffer.
    ///
    /// - `self`: the renderer.
    /// - `size`: its bytes.
    /// - Returns: the buffer, or null when it could not be made (logged).
    fn makeTransferBuffer(self: *Self, size: u32) ?*sdl_c.SDL_GPUTransferBuffer {
        return sdl_c.SDL_CreateGPUTransferBuffer(self.device, &.{ .usage = sdl_c.SDL_GPU_TRANSFERBUFFERUSAGE_UPLOAD, .size = size }) orelse {
            log.warn("scene upload not made [{s}]", .{sdl_c.SDL_GetError()});
            return null;
        };
    }

    /// Makes the white texel and the blank shadow texel the first time a
    /// scene draws: white uploaded, the depth texel cleared to 1.
    ///
    /// - `self`: the renderer.
    /// - `command_buffer`: the command buffer, outside any pass.
    /// - Returns: false when they could not be made (logged).
    fn ensureDefaults(self: *Self, command_buffer: *sdl_c.SDL_GPUCommandBuffer) bool {
        if (self.defaults_ready) return true;
        if (self.white_texture == null) self.white_texture = sdl_c.SDL_CreateGPUTexture(self.device, &.{
            .type = sdl_c.SDL_GPU_TEXTURETYPE_2D,
            .format = sdl_c.SDL_GPU_TEXTUREFORMAT_R8G8B8A8_UNORM_SRGB,
            .usage = sdl_c.SDL_GPU_TEXTUREUSAGE_SAMPLER,
            .width = 1,
            .height = 1,
            .layer_count_or_depth = 1,
            .num_levels = 1,
        });
        if (self.blank_shadow == null) self.blank_shadow = self.makeDepthTexture(1, 1, self.shadow_format, true);
        const white = self.white_texture orelse {
            log.warn("scene's white texel not made [{s}]", .{sdl_c.SDL_GetError()});
            return false;
        };
        const blank = self.blank_shadow orelse return false;
        const copy_pass = sdl_c.SDL_BeginGPUCopyPass(command_buffer) orelse {
            log.warn("scene's default texels not filled: no copy pass [{s}]", .{sdl_c.SDL_GetError()});
            return false;
        };
        const filled = self.fillTransfer(copy_pass, .{ .bytes = &.{ 255, 255, 255, 255 } }, .{ .texture = .{ .texture = white, .width = 1, .height = 1 } });
        sdl_c.SDL_EndGPUCopyPass(copy_pass);
        if (!filled) return false;
        const depth_target = sdl_c.SDL_GPUDepthStencilTargetInfo{
            .texture = blank,
            .clear_depth = 1,
            .load_op = sdl_c.SDL_GPU_LOADOP_CLEAR,
            .store_op = sdl_c.SDL_GPU_STOREOP_STORE,
            .stencil_load_op = sdl_c.SDL_GPU_LOADOP_DONT_CARE,
            .stencil_store_op = sdl_c.SDL_GPU_STOREOP_DONT_CARE,
        };
        const pass = sdl_c.SDL_BeginGPURenderPass(command_buffer, null, 0, &depth_target) orelse {
            log.warn("scene's blank shadow map not cleared: no render pass [{s}]", .{sdl_c.SDL_GetError()});
            return false;
        };
        sdl_c.SDL_EndGPURenderPass(pass);
        self.defaults_ready = true;
        return true;
    }

    /// Makes sure the depth buffer is the target's size.
    ///
    /// - `self`: the renderer.
    /// - `width`: the target's width.
    /// - `height`: the target's height.
    /// - Returns: false when it could not be made (logged).
    fn ensureDepth(self: *Self, width: u32, height: u32) bool {
        if (self.depth_texture != null and self.depth_width == width and self.depth_height == height) return true;
        if (self.depth_texture) |texture| sdl_c.SDL_ReleaseGPUTexture(self.device, texture);
        self.depth_texture = self.makeDepthTexture(width, height, self.depth_format, false);
        self.depth_width = width;
        self.depth_height = height;
        return self.depth_texture != null;
    }

    /// A light's shadow map, made on first need.
    ///
    /// - `self`: the renderer.
    /// - `index`: the light's place among the frame's directional lights.
    /// - Returns: the map, or null when it could not be made (logged).
    fn shadowMap(self: *Self, index: usize) ?*sdl_c.SDL_GPUTexture {
        if (self.shadow_maps[index] == null) self.shadow_maps[index] = self.makeDepthTexture(shadow_map_side, shadow_map_side, self.shadow_format, true);
        return self.shadow_maps[index];
    }

    /// A depth texture.
    ///
    /// - `self`: the renderer.
    /// - `width`: its width.
    /// - `height`: its height.
    /// - `format`: its depth format.
    /// - `sampled`: whether shaders sample it too (a shadow map).
    /// - Returns: the texture, or null when it could not be made (logged).
    fn makeDepthTexture(self: *Self, width: u32, height: u32, format: sdl_c.SDL_GPUTextureFormat, sampled: bool) ?*sdl_c.SDL_GPUTexture {
        const usage = sdl_c.SDL_GPU_TEXTUREUSAGE_DEPTH_STENCIL_TARGET | (if (sampled) sdl_c.SDL_GPU_TEXTUREUSAGE_SAMPLER else 0);
        return sdl_c.SDL_CreateGPUTexture(self.device, &.{
            .type = sdl_c.SDL_GPU_TEXTURETYPE_2D,
            .format = format,
            .usage = usage,
            .width = width,
            .height = height,
            .layer_count_or_depth = 1,
            .num_levels = 1,
        }) orelse {
            log.warn("scene depth texture not made [{s}]", .{sdl_c.SDL_GetError()});
            return null;
        };
    }

    /// Frees the depth buffer and the shadow maps (made again on need).
    ///
    /// - `self`: the renderer.
    fn releaseTargets(self: *Self) void {
        if (self.depth_texture) |texture| sdl_c.SDL_ReleaseGPUTexture(self.device, texture);
        self.depth_texture = null;
        self.depth_width = 0;
        self.depth_height = 0;
        for (&self.shadow_maps) |*map| {
            if (map.*) |texture| sdl_c.SDL_ReleaseGPUTexture(self.device, texture);
            map.* = null;
        }
    }

    /// Frees a mesh's buffers.
    ///
    /// - `device`: the GPU device.
    /// - `entry`: the mesh.
    fn releaseMesh(device: *sdl_c.SDL_GPUDevice, entry: MeshEntry) void {
        sdl_c.SDL_ReleaseGPUBuffer(device, entry.vertex_buffer);
        sdl_c.SDL_ReleaseGPUBuffer(device, entry.index_buffer);
    }
};

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
}

test "the light uniforms match the shaders' std140 layout" {
    try std.testing.expectEqual(@as(usize, 832), @sizeOf(LightUniforms));
    try std.testing.expectEqual(@as(usize, 192), @sizeOf(VertexUniforms));
    try std.testing.expectEqual(@as(usize, 32), @sizeOf(scenes.SceneVertex));
}

test "a scene's scissor is its rect cut to its clip and the target" {
    const marker: u8 = 0;
    const step = renderer.SceneStep{ .rect = .{ 10.5, 20, 100, 50 }, .clip = .{ 0, 0, 60, 1000 }, .scene = &marker, .placeholder = .{ .first = 0, .count = 0 } };
    const scissor = SceneRenderer.scissorOf(step, 800, 600).?;
    try std.testing.expectEqual(@as(c_int, 10), scissor.x);
    try std.testing.expectEqual(@as(c_int, 20), scissor.y);
    try std.testing.expectEqual(@as(c_int, 50), scissor.w);
    try std.testing.expectEqual(@as(c_int, 50), scissor.h);
    var hidden = step;
    hidden.clip = .{ 500, 0, 10, 10 };
    try std.testing.expectEqual(null, SceneRenderer.scissorOf(hidden, 800, 600));
}

test "a frame's small uploads pack into the shared buffer, cycling only at its first and when full" {
    var cursor = StagingCursor{ .capacity = 4096 };
    // The first cycles, the next follow it on aligned offsets without a cycle.
    try std.testing.expectEqual(StagingPlacement{ .offset = 0, .cycle = true }, cursor.place(100).?);
    try std.testing.expectEqual(StagingPlacement{ .offset = 512, .cycle = false }, cursor.place(1000).?);
    try std.testing.expectEqual(StagingPlacement{ .offset = 1536, .cycle = false }, cursor.place(512).?);
    try std.testing.expectEqual(StagingPlacement{ .offset = 2048, .cycle = false }, cursor.place(2048).?);
    // Full: the next starts a cycled buffer.
    try std.testing.expectEqual(StagingPlacement{ .offset = 0, .cycle = true }, cursor.place(1).?);
    try std.testing.expectEqual(StagingPlacement{ .offset = 512, .cycle = false }, cursor.place(3584).?);
    // Larger than the buffer: not placed, and the cursor unmoved.
    try std.testing.expectEqual(null, cursor.place(4097));
    try std.testing.expectEqual(StagingPlacement{ .offset = 0, .cycle = true }, cursor.place(4096).?);
    // A new frame cycles at its first.
    cursor.restart();
    try std.testing.expectEqual(StagingPlacement{ .offset = 0, .cycle = true }, cursor.place(8).?);
    try std.testing.expectEqual(StagingPlacement{ .offset = 512, .cycle = false }, cursor.place(0).?);
}

test "an upload's region is copied row by row, tightly packed" {
    // Three by three two-byte texels, numbered.
    var pixels: [18]u8 = undefined;
    for (&pixels, 0..) |*byte, index| byte.* = @intCast(index);
    const texture = scenes.SceneTexture{ .image = .{ .width = 3, .height = 3, .pixels = &pixels }, .format = .rg8 };
    const source = UploadSource{ .region = .{ .texture = texture, .region = .{ .x = 1, .y = 1, .width = 2, .height = 2 } } };
    try std.testing.expectEqual(@as(usize, 8), source.byteLength());
    var into: [8]u8 = undefined;
    source.write(&into);
    try std.testing.expectEqualSlices(u8, &.{ 8, 9, 10, 11, 14, 15, 16, 17 }, &into);
    const bytes = UploadSource{ .bytes = &.{ 1, 2, 3 } };
    try std.testing.expectEqual(@as(usize, 3), bytes.byteLength());
    var copied: [3]u8 = undefined;
    bytes.write(&copied);
    try std.testing.expectEqualSlices(u8, &.{ 1, 2, 3 }, &copied);
}

test "a modifier's text at the same place keys the same, and so does the same text elsewhere" {
    const text = "position.y += values[0].x;";
    const copy = try std.testing.allocator.dupe(u8, text);
    defer std.testing.allocator.free(copy);
    const first = scenes.SceneShaderModifier{ .geometry = text };
    const moved = scenes.SceneShaderModifier{ .geometry = copy };
    try std.testing.expectEqual(ModifierText.of(&first), ModifierText.of(&scenes.SceneShaderModifier{ .geometry = text }));
    try std.testing.expect(!std.meta.eql(ModifierText.of(&first), ModifierText.of(&moved)));
    try std.testing.expectEqual(first.key(), moved.key());
}

/// A small 3D scene drawn offscreen through the real GPU pipeline, for the
/// tests below: a frame, the scene's view of it, and its pixels.
const TestDraw = struct {
    const Self = @This();

    /// The image's side, in pixels.
    const side = 64;

    /// The pixels, RGBA8, `side` × `side`.
    pixels: []u8,

    /// Draws a scene filling the image over a black ground, then a white
    /// square in its top-left corner after it (UI on top).
    ///
    /// - `gpu`: the offscreen GPU.
    /// - `arena`: the frame's arena.
    /// - `scene`: the scene.
    /// - Returns: the drawing, or null when the GPU drew nothing.
    fn render(gpu: *mod.Gpu, arena: std.mem.Allocator, scene: *const scenes.Scene) ?Self {
        const whole = renderer.Rect{ .x = 0, .y = 0, .width = side, .height = side };
        const commands = [_]renderer.DrawCommand{
            .{ .fillRoundedRect = .{ .rect = whole, .color = renderer.Color.black } },
            .{ .scene = .{ .rect = whole, .scene = scene, .ground = renderer.Color.black, .ink = renderer.Color.black } },
            .{ .fillRoundedRect = .{ .rect = .{ .x = 0, .y = 0, .width = 4, .height = 4 }, .color = renderer.Color.white } },
        };
        const pixels = gpu.renderToRgba(arena, &commands, renderer.Color.black, side, side) orelse return null;
        const self = Self{ .pixels = pixels };
        return self;
    }

    /// Fills a scene with a box over a floor, lit from straight above by a
    /// directional light that casts its shadow, seen from above and in front.
    ///
    /// - `scene`: an empty scene.
    /// - Returns: the light's node; propagates allocation failure.
    fn shadowedBox(scene: *scenes.Scene) !scenes.SceneNodeId {
        scene.ambient_intensity = 0.1;
        var camera = scenes.SceneNode{ .camera = .{}, .transform = .{ .position = scenes.Vec3.init(0, 3, 5) } };
        camera.lookAt(scenes.Vec3.zero, scenes.Vec3.up);
        scene.point_of_view = try scene.addChild(scene.root(), camera);
        const down = scenes.Quaternion.fromAxisAngle(scenes.Vec3.init(1, 0, 0), -std.math.pi / 2.0);
        _ = try scene.addChild(scene.root(), .{ .geometry = .{ .plane = .{ .width = 6, .height = 6 } }, .transform = .{ .position = scenes.Vec3.init(0, -1, 0), .rotation = down }, .material = .{ .specular = 0 } });
        _ = try scene.addChild(scene.root(), .{ .geometry = .{ .box = .{} }, .material = .{ .specular = 0 } });
        return scene.addChild(scene.root(), .{ .light = .{}, .transform = .{ .rotation = down } });
    }

    /// The pixel a point of the scene lands on, through its camera.
    ///
    /// - `self`: the drawing.
    /// - `arena`: for gathering the scene's frame.
    /// - `scene`: the scene.
    /// - `point`: the point, in the scene's space.
    /// - Returns: its pixel's red, green, blue and alpha; propagates allocation failure.
    fn at(self: *const Self, arena: std.mem.Allocator, scene: *const scenes.Scene, point: scenes.Vec3) ![4]u8 {
        const frame = try scenes.SceneFrame.gather(arena, scene, 1);
        const device_point = frame.projection.multiply(frame.view).transformPoint(point);
        const x: usize = @intFromFloat(std.math.clamp((device_point.x * 0.5 + 0.5) * side, 0, side - 1));
        const y: usize = @intFromFloat(std.math.clamp((0.5 - device_point.y * 0.5) * side, 0, side - 1));
        return self.pixels[(y * side + x) * 4 ..][0..4].*;
    }
};

test "a lit box draws its color where it is, the UI after it on top, the ground beside it" {
    if (!sdl_c.SDL_Init(sdl_c.SDL_INIT_VIDEO)) return error.SkipZigTest;
    defer sdl_c.SDL_Quit();
    var gpu = mod.Gpu.init(std.testing.allocator, null) orelse return error.SkipZigTest;
    defer gpu.deinit();
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    var scene = try scenes.Scene.init(std.testing.allocator);
    defer scene.deinit();
    scene.ambient_intensity = 0;
    _ = try scene.addChild(scene.root(), .{ .geometry = .{ .box = .{} }, .material = .{ .base_color = renderer.Color.red, .specular = 0 } });
    // A light along -Z meets the box's front face square on.
    _ = try scene.addChild(scene.root(), .{ .light = .{ .kind = .{ .directional = .{ .casts_shadows = false } } } });
    const drawn = TestDraw.render(&gpu, arena.allocator(), &scene) orelse return error.SkipZigTest;
    defer std.testing.allocator.free(drawn.pixels);
    const center = try drawn.at(arena.allocator(), &scene, scenes.Vec3.init(0, 0, 0.5));
    try std.testing.expect(center[0] >= 250 and center[1] <= 5 and center[2] <= 5);
    try std.testing.expectEqualSlices(u8, &.{ 255, 255, 255, 255 }, drawn.pixels[(1 * TestDraw.side + 1) * 4 ..][0..4]);
    try std.testing.expectEqualSlices(u8, &.{ 0, 0, 0, 255 }, drawn.pixels[(TestDraw.side - 2) * 4 ..][0..4]);
}

test "a scene half off the target draws where its whole rect puts it" {
    if (!sdl_c.SDL_Init(sdl_c.SDL_INIT_VIDEO)) return error.SkipZigTest;
    defer sdl_c.SDL_Quit();
    var gpu = mod.Gpu.init(std.testing.allocator, null) orelse return error.SkipZigTest;
    defer gpu.deinit();
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    var scene = try scenes.Scene.init(std.testing.allocator);
    defer scene.deinit();
    scene.ambient_intensity = 0;
    _ = try scene.addChild(scene.root(), .{ .geometry = .{ .box = .{ .width = 0.5, .height = 0.5, .length = 0.5 } }, .material = .{ .base_color = renderer.Color.red, .specular = 0 } });
    _ = try scene.addChild(scene.root(), .{ .light = .{ .kind = .{ .directional = .{ .casts_shadows = false } } } });
    // A rect twice the target's width, from 32 pixels off its left edge: its center is the target's.
    const rect = renderer.Rect{ .x = -32, .y = 0, .width = 128, .height = 64 };
    const commands = [_]renderer.DrawCommand{
        .{ .scene = .{ .rect = rect, .scene = &scene, .ground = renderer.Color.black, .ink = renderer.Color.black } },
    };
    const pixels = gpu.renderToRgba(arena.allocator(), &commands, renderer.Color.black, TestDraw.side, TestDraw.side) orelse return error.SkipZigTest;
    defer std.testing.allocator.free(pixels);
    const center = pixels[(32 * TestDraw.side + 32) * 4 ..][0..4];
    try std.testing.expect(center[0] >= 250 and center[1] <= 5);
    // The box is small: the target's edges show the black ground.
    try std.testing.expectEqualSlices(u8, &.{ 0, 0, 0, 255 }, pixels[(32 * TestDraw.side + 1) * 4 ..][0..4]);
}

test "a texture is sampled, and a translucent pane blends over what is behind it" {
    if (!sdl_c.SDL_Init(sdl_c.SDL_INIT_VIDEO)) return error.SkipZigTest;
    defer sdl_c.SDL_Quit();
    var gpu = mod.Gpu.init(std.testing.allocator, null) orelse return error.SkipZigTest;
    defer gpu.deinit();
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    var scene = try scenes.Scene.init(std.testing.allocator);
    defer scene.deinit();
    scene.ambient_intensity = 0;
    const green_pixels = [_]u8{ 0, 255, 0, 255, 0, 255, 0, 255, 0, 255, 0, 255, 0, 255, 0, 255 };
    const green = renderer.Image{ .width = 2, .height = 2, .pixels = &green_pixels };
    _ = try scene.addChild(scene.root(), .{ .geometry = .{ .box = .{ .width = 2, .height = 2, .length = 0.1 } }, .material = .{ .texture = .{ .image = green }, .specular = 0 } });
    // A half-clear blue pane in front of the left half only.
    _ = try scene.addChild(scene.root(), .{
        .geometry = .{ .plane = .{ .width = 1, .height = 2 } },
        .material = .{ .base_color = renderer.Color.blue.withAlpha(0.5), .specular = 0 },
        .transform = .{ .position = scenes.Vec3.init(-0.5, 0, 1) },
    });
    _ = try scene.addChild(scene.root(), .{ .light = .{ .kind = .{ .directional = .{ .casts_shadows = false } } } });
    const drawn = TestDraw.render(&gpu, arena.allocator(), &scene) orelse return error.SkipZigTest;
    defer std.testing.allocator.free(drawn.pixels);
    const textured = try drawn.at(arena.allocator(), &scene, scenes.Vec3.init(0.5, 0, 0.05));
    try std.testing.expect(textured[1] >= 250 and textured[0] <= 5 and textured[2] <= 5);
    const behind_glass = try drawn.at(arena.allocator(), &scene, scenes.Vec3.init(-0.5, 0, 1));
    try std.testing.expect(behind_glass[1] > 100 and behind_glass[2] > 100 and behind_glass[0] <= 5);
}

test "a directional light's shadow darkens the floor under a box, the floor beside it lit" {
    if (!sdl_c.SDL_Init(sdl_c.SDL_INIT_VIDEO)) return error.SkipZigTest;
    defer sdl_c.SDL_Quit();
    var gpu = mod.Gpu.init(std.testing.allocator, null) orelse return error.SkipZigTest;
    defer gpu.deinit();
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    var scene = try scenes.Scene.init(std.testing.allocator);
    defer scene.deinit();
    _ = try TestDraw.shadowedBox(&scene);
    const drawn = TestDraw.render(&gpu, arena.allocator(), &scene) orelse return error.SkipZigTest;
    defer std.testing.allocator.free(drawn.pixels);
    // Under the box's front edge (seen past its bottom) is in shadow; well to the side is lit.
    const shaded = try drawn.at(arena.allocator(), &scene, scenes.Vec3.init(0, -1, 0.3));
    const lit = try drawn.at(arena.allocator(), &scene, scenes.Vec3.init(1.8, -1, 0.3));
    try std.testing.expect(lit[0] > 200);
    try std.testing.expect(shaded[0] < 100);
}

test "a ray-traced shadow darkens the floor under a box, the floor beside it lit, and draws no shadow map" {
    if (!sdl_c.SDL_Init(sdl_c.SDL_INIT_VIDEO)) return error.SkipZigTest;
    defer sdl_c.SDL_Quit();
    var gpu = mod.Gpu.init(std.testing.allocator, null) orelse return error.SkipZigTest;
    defer gpu.deinit();
    if (!sdl.SceneRayTracer.supported(gpu.device)) return error.SkipZigTest;
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    var scene = try scenes.Scene.init(std.testing.allocator);
    defer scene.deinit();
    _ = try TestDraw.shadowedBox(&scene);
    scene.lighting_technique = .rayTraced;
    const drawn = TestDraw.render(&gpu, arena.allocator(), &scene) orelse return error.SkipZigTest;
    defer std.testing.allocator.free(drawn.pixels);
    // Traced: the floor's and the box's structures built, no shadow map made.
    const scene_renderer = &gpu.scene_renderer.?;
    try std.testing.expect(scene_renderer.tracesRays());
    try std.testing.expectEqual(@as(usize, 2), scene_renderer.ray_tracer.?.primitives.items.len);
    try std.testing.expectEqual(null, scene_renderer.shadow_maps[0]);
    const shaded = try drawn.at(arena.allocator(), &scene, scenes.Vec3.init(0, -1, 0.3));
    const lit = try drawn.at(arena.allocator(), &scene, scenes.Vec3.init(1.8, -1, 0.3));
    try std.testing.expect(lit[0] > 200);
    try std.testing.expect(shaded[0] < 100);
}

test "a deforming mesh moved in place is refitted, not built again, and its traced shadow follows it" {
    if (!sdl_c.SDL_Init(sdl_c.SDL_INIT_VIDEO)) return error.SkipZigTest;
    defer sdl_c.SDL_Quit();
    var gpu = mod.Gpu.init(std.testing.allocator, null) orelse return error.SkipZigTest;
    defer gpu.deinit();
    if (!sdl.SceneRayTracer.supported(gpu.device)) return error.SkipZigTest;
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    var scene = try scenes.Scene.init(std.testing.allocator);
    defer scene.deinit();
    scene.ambient_intensity = 0.1;
    scene.lighting_technique = .rayTraced;
    var camera = scenes.SceneNode{ .camera = .{}, .transform = .{ .position = scenes.Vec3.init(0, 3, 5) } };
    camera.lookAt(scenes.Vec3.zero, scenes.Vec3.up);
    scene.point_of_view = try scene.addChild(scene.root(), camera);
    const down = scenes.Quaternion.fromAxisAngle(scenes.Vec3.init(1, 0, 0), -std.math.pi / 2.0);
    _ = try scene.addChild(scene.root(), .{ .geometry = .{ .plane = .{ .width = 6, .height = 6 } }, .transform = .{ .position = scenes.Vec3.init(0, -1, 0), .rotation = down }, .material = .{ .specular = 0 } });
    _ = try scene.addChild(scene.root(), .{ .light = .{}, .transform = .{ .rotation = down } });
    // A sheet over the floor's left, moved in place to its right.
    var positions = [_][3]f32{ .{ -1.6, 0, -0.5 }, .{ -1.6, 0, 0.5 }, .{ -0.4, 0, 0.5 }, .{ -0.4, 0, -0.5 } };
    const normals = [_][3]f32{ .{ 0, 1, 0 }, .{ 0, 1, 0 }, .{ 0, 1, 0 }, .{ 0, 1, 0 } };
    const indices = [_]u32{ 0, 1, 2, 0, 2, 3 };
    const sheet = try scene.addChild(scene.root(), .{ .geometry = .{ .mesh = .{ .positions = &positions, .normals = &normals, .indices = &indices, .deforming = true } }, .material = .{ .specular = 0 } });
    const left = scenes.Vec3.init(-1, -1, 0.3);
    const right = scenes.Vec3.init(1, -1, 0.3);
    const first = TestDraw.render(&gpu, arena.allocator(), &scene) orelse return error.SkipZigTest;
    defer std.testing.allocator.free(first.pixels);
    try std.testing.expect((try first.at(arena.allocator(), &scene, left))[0] < 100);
    try std.testing.expect((try first.at(arena.allocator(), &scene, right))[0] > 200);
    const ray_tracer = &gpu.scene_renderer.?.ray_tracer.?;
    try std.testing.expectEqual(@as(usize, 2), ray_tracer.primitives.items.len);
    const built = ray_tracer.primitives.items[1].structure;
    for (&positions) |*position| position[0] += 2;
    switch (scene.node(sheet).?.geometry.?) {
        .mesh => |*mesh| mesh.generation += 1,
        else => unreachable,
    }
    const moved = TestDraw.render(&gpu, arena.allocator(), &scene) orelse return error.SkipZigTest;
    defer std.testing.allocator.free(moved.pixels);
    try std.testing.expect((try moved.at(arena.allocator(), &scene, left))[0] > 200);
    try std.testing.expect((try moved.at(arena.allocator(), &scene, right))[0] < 100);
    // The same structure, refitted: no second one built for the new generation.
    try std.testing.expectEqual(@as(usize, 2), ray_tracer.primitives.items.len);
    try std.testing.expectEqual(built, ray_tracer.primitives.items[1].structure);
}

/// An offscreen GPU that traces rays, for the ray tracing tests below.
const TracingGpu = struct {
    const Self = @This();

    /// The backend.
    gpu: mod.Gpu,
    /// The frame's arena.
    arena: std.heap.ArenaAllocator,

    /// Starts SDL's video and a GPU that traces rays.
    ///
    /// - Returns: the GPU, or `error.SkipZigTest` where there is none or it traces no rays.
    fn init() !Self {
        if (!sdl_c.SDL_Init(sdl_c.SDL_INIT_VIDEO)) return error.SkipZigTest;
        errdefer sdl_c.SDL_Quit();
        var gpu = mod.Gpu.init(std.testing.allocator, null) orelse return error.SkipZigTest;
        errdefer gpu.deinit();
        if (!sdl.SceneRayTracer.supported(gpu.device)) return error.SkipZigTest;
        const self = Self{ .gpu = gpu, .arena = std.heap.ArenaAllocator.init(std.testing.allocator) };
        return self;
    }

    /// Frees the GPU and stops SDL's video.
    ///
    /// - `self`: the GPU.
    fn deinit(self: *Self) void {
        self.arena.deinit();
        self.gpu.deinit();
        sdl_c.SDL_Quit();
    }

    /// Whether the device compiles Metal from source: what geometry
    /// modifiers need, and what draws emission until the committed SPIR-V is
    /// compiled again (`compile.sh`).
    ///
    /// - `self`: the GPU.
    /// - Returns: true on Metal.
    fn compilesMetal(self: *const Self) bool {
        const formats = sdl_c.SDL_GetGPUShaderFormats(self.gpu.device);
        return formats & sdl_c.SDL_GPU_SHADERFORMAT_MSL != 0 and formats & sdl_c.SDL_GPU_SHADERFORMAT_SPIRV == 0;
    }

    /// Fills a scene with a mirror facing the default camera and, behind
    /// the camera, a box it reflects, lit evenly by ambient light alone so
    /// the box shows its own colors.
    ///
    /// - `scene`: an empty scene.
    /// - `box_material`: the box's surface.
    /// - Returns: nothing; propagates allocation failure.
    fn mirrorAndBox(scene: *scenes.Scene, box_material: scenes.SceneMaterial) !void {
        scene.ambient_intensity = 1;
        _ = try scene.addChild(scene.root(), .{ .geometry = .{ .plane = .{ .width = 6, .height = 6 } }, .material = .{ .base_color = renderer.Color.black, .specular = 0, .reflectivity = 1 } });
        _ = try scene.addChild(scene.root(), .{ .geometry = .{ .box = .{ .width = 3, .height = 3, .length = 1 } }, .material = box_material, .transform = .{ .position = scenes.Vec3.init(0, 0, 8) } });
    }

    /// The red channel where a point of the scene lands, drawn ray traced.
    ///
    /// - `self`: the GPU.
    /// - `scene`: the scene, asked to be ray traced.
    /// - `point`: the point, in the scene's space.
    /// - Returns: its pixel's red; `error.SkipZigTest` when the GPU drew nothing;
    ///   propagates allocation failure.
    fn redAt(self: *Self, scene: *scenes.Scene, point: scenes.Vec3) !u8 {
        scene.lighting_technique = .rayTraced;
        const drawn = TestDraw.render(&self.gpu, self.arena.allocator(), scene) orelse return error.SkipZigTest;
        defer std.testing.allocator.free(drawn.pixels);
        return (try drawn.at(self.arena.allocator(), scene, point))[0];
    }
};

test "a ray-traced point light casts a shadow under a box, which shadow maps never cast" {
    var tracing_gpu = try TracingGpu.init();
    defer tracing_gpu.deinit();
    var scene = try scenes.Scene.init(std.testing.allocator);
    defer scene.deinit();
    const sun = try TestDraw.shadowedBox(&scene);
    // The sun turned off; a bright lamp straight over the box casts instead.
    scene.node(sun).?.hidden = true;
    const lamp = try scene.addChild(scene.root(), .{ .light = .{ .kind = .{ .point = .{ .range = 20, .casts_shadows = true } }, .intensity = 3 }, .transform = .{ .position = scenes.Vec3.init(0, 3, 0) } });
    const shaded = try tracing_gpu.redAt(&scene, scenes.Vec3.init(0, -1, 0.3));
    const lit = try tracing_gpu.redAt(&scene, scenes.Vec3.init(1.8, -1, 0.3));
    try std.testing.expect(lit > 150);
    // The ambient light alone (0.1, linear) is 89 in sRGB.
    try std.testing.expect(shaded < 100);
    // Its shadows traced only within 2 units: the floor, 4 below, is lit unshadowed.
    scene.node(lamp).?.light.?.kind = .{ .point = .{ .range = 20, .casts_shadows = true, .shadow_range = 2 } };
    try std.testing.expect(try tracing_gpu.redAt(&scene, scenes.Vec3.init(0, -1, 0.3)) > 150);
    scene.node(lamp).?.light.?.kind = .{ .point = .{ .range = 20, .casts_shadows = true, .radius = 0.2, .shadow_rays = 8 } };
    try std.testing.expect(try tracing_gpu.redAt(&scene, scenes.Vec3.init(0, -1, 0.3)) < 100);
    scene.lighting_technique = .rasterized;
    const drawn = TestDraw.render(&tracing_gpu.gpu, tracing_gpu.arena.allocator(), &scene) orelse return error.SkipZigTest;
    defer std.testing.allocator.free(drawn.pixels);
    try std.testing.expect((try drawn.at(tracing_gpu.arena.allocator(), &scene, scenes.Vec3.init(0, -1, 0.3)))[0] > 150);
}

test "a ray-traced shadow from a wide source darkens the floor just past its hard edge" {
    var tracing_gpu = try TracingGpu.init();
    defer tracing_gpu.deinit();
    var scene = try scenes.Scene.init(std.testing.allocator);
    defer scene.deinit();
    const sun = try TestDraw.shadowedBox(&scene);
    // Just past the box's side, which a hard shadow from straight above leaves lit.
    const past_edge = scenes.Vec3.init(0.6, -1, 0);
    const hard = try tracing_gpu.redAt(&scene, past_edge);
    scene.node(sun).?.light.?.kind.directional.angular_diameter = 30;
    const soft = try tracing_gpu.redAt(&scene, past_edge);
    try std.testing.expect(hard > 200);
    try std.testing.expect(soft < hard - 20);
}

test "a ray-traced mirror shows the box behind the camera, and the sky where nothing is" {
    var tracing_gpu = try TracingGpu.init();
    defer tracing_gpu.deinit();
    var scene = try scenes.Scene.init(std.testing.allocator);
    defer scene.deinit();
    scene.background = renderer.Color.blue;
    try TracingGpu.mirrorAndBox(&scene, .{ .base_color = renderer.Color.red, .specular = 0 });
    const mirrored = try tracing_gpu.redAt(&scene, scenes.Vec3.zero);
    try std.testing.expect(mirrored > 200);
    // The mirror's edge, seen at an angle, reflects past the box: the blue sky.
    scene.lighting_technique = .rayTraced;
    const drawn = TestDraw.render(&tracing_gpu.gpu, tracing_gpu.arena.allocator(), &scene) orelse return error.SkipZigTest;
    defer std.testing.allocator.free(drawn.pixels);
    const edge = try drawn.at(tracing_gpu.arena.allocator(), &scene, scenes.Vec3.init(2.8, 2.8, 0));
    try std.testing.expect(edge[2] > 200 and edge[0] < 60);
}

test "an emissive surface shows its own color in the dark, and so does its reflection" {
    var tracing_gpu = try TracingGpu.init();
    defer tracing_gpu.deinit();
    if (!tracing_gpu.compilesMetal()) return error.SkipZigTest;
    var scene = try scenes.Scene.init(std.testing.allocator);
    defer scene.deinit();
    try TracingGpu.mirrorAndBox(&scene, .{ .base_color = renderer.Color.red, .specular = 0, .emission = 1 });
    // No light at all: only what the box gives off itself shows.
    scene.ambient_intensity = 0;
    const mirrored = try tracing_gpu.redAt(&scene, scenes.Vec3.zero);
    try std.testing.expect(mirrored > 200);
    // An emissive face seen directly, rasterized, in the dark.
    var lamp = try scenes.Scene.init(std.testing.allocator);
    defer lamp.deinit();
    lamp.ambient_intensity = 0;
    _ = try lamp.addChild(lamp.root(), .{ .geometry = .{ .plane = .{ .width = 4, .height = 4 } }, .material = .{ .base_color = renderer.Color.red, .emission = 1 } });
    const drawn = TestDraw.render(&tracing_gpu.gpu, tracing_gpu.arena.allocator(), &lamp) orelse return error.SkipZigTest;
    defer std.testing.allocator.free(drawn.pixels);
    try std.testing.expect((try drawn.at(tracing_gpu.arena.allocator(), &lamp, scenes.Vec3.zero))[0] > 200);
}

test "a geometry modifier moves and recolors a surface on the GPU from values the app sets" {
    var tracing_gpu = try TracingGpu.init();
    defer tracing_gpu.deinit();
    if (!tracing_gpu.compilesMetal()) return error.SkipZigTest;
    var scene = try scenes.Scene.init(std.testing.allocator);
    defer scene.deinit();
    scene.ambient_intensity = 0;
    // Red then green; the modifier picks the texel with values[0].x and lifts the surface by values[0].y.
    const strip = [_]u8{ 255, 0, 0, 255, 0, 255, 0, 255 };
    var modifier = scenes.SceneShaderModifier{ .geometry = "uv = float2(values[0].x, 0.5); position.y += values[0].y;" };
    modifier.values[0] = .{ 0.75, 0, 0, 0 };
    _ = try scene.addChild(scene.root(), .{ .geometry = .{ .plane = .{ .width = 4, .height = 4 } }, .material = .{ .texture = .{ .image = .{ .width = 2, .height = 1, .pixels = &strip } }, .emission = 1, .shader_modifier = &modifier } });
    // A light casting shadows, so the traced pass really traces (an unlit scene draws rasterized).
    _ = try scene.addChild(scene.root(), .{ .light = .{ .kind = .{ .directional = .{} } }, .transform = .{ .position = scenes.Vec3.init(0, 4, 4) } });
    for ([_]scenes.SceneLightingTechnique{ .rasterized, .rayTraced }) |technique| {
        scene.lighting_technique = technique;
        modifier.values[0] = .{ 0.75, 0, 0, 0 };
        const green = TestDraw.render(&tracing_gpu.gpu, tracing_gpu.arena.allocator(), &scene) orelse return error.SkipZigTest;
        defer std.testing.allocator.free(green.pixels);
        const center = try green.at(tracing_gpu.arena.allocator(), &scene, scenes.Vec3.zero);
        try std.testing.expect(center[1] > 200 and center[0] < 60);
        // Lifted far above the view: the center shows what is behind.
        modifier.values[0] = .{ 0.25, 50, 0, 0 };
        const moved = TestDraw.render(&tracing_gpu.gpu, tracing_gpu.arena.allocator(), &scene) orelse return error.SkipZigTest;
        defer std.testing.allocator.free(moved.pixels);
        const behind = try moved.at(tracing_gpu.arena.allocator(), &scene, scenes.Vec3.zero);
        try std.testing.expect(behind[0] < 100);
    }
}

test "a modifier's surface body recomputes texture coordinates per pixel from values the app sets" {
    var tracing_gpu = try TracingGpu.init();
    defer tracing_gpu.deinit();
    if (!tracing_gpu.compilesMetal()) return error.SkipZigTest;
    var scene = try scenes.Scene.init(std.testing.allocator);
    defer scene.deinit();
    scene.ambient_intensity = 0;
    // Red then green; the surface picks red left of x 0 and green right of it,
    // a split no blend of the plane's four corners makes, then tints by values[0].
    const strip = [_]u8{ 255, 0, 0, 255, 0, 255, 0, 255 };
    var modifier = scenes.SceneShaderModifier{ .surface = "uv = float2(world.x < 0.0 ? 0.25 : 0.75, 0.5); tint = values[0]; normal = normalize(eye - world);" };
    modifier.values[0] = .{ 1, 0, 1, 1 };
    _ = try scene.addChild(scene.root(), .{ .geometry = .{ .plane = .{ .width = 4, .height = 4 } }, .material = .{ .texture = .{ .image = .{ .width = 2, .height = 1, .pixels = &strip } }, .emission = 1, .shader_modifier = &modifier } });
    _ = try scene.addChild(scene.root(), .{ .light = .{ .kind = .{ .directional = .{} } }, .transform = .{ .position = scenes.Vec3.init(0, 4, 4) } });
    for ([_]scenes.SceneLightingTechnique{ .rasterized, .rayTraced }) |technique| {
        scene.lighting_technique = technique;
        const drawn = TestDraw.render(&tracing_gpu.gpu, tracing_gpu.arena.allocator(), &scene) orelse return error.SkipZigTest;
        defer std.testing.allocator.free(drawn.pixels);
        const left = try drawn.at(tracing_gpu.arena.allocator(), &scene, scenes.Vec3.init(-0.2, 0, 0));
        const right = try drawn.at(tracing_gpu.arena.allocator(), &scene, scenes.Vec3.init(0.2, 0, 0));
        // Red, untinted; green, its green tinted away.
        try std.testing.expect(left[0] > 200 and left[1] < 60);
        try std.testing.expect(right[0] < 60 and right[1] < 60);
    }
}

test "a modifier reads a float texture per vertex and per pixel, hands a value on, and sees it refreshed in place" {
    var tracing_gpu = try TracingGpu.init();
    defer tracing_gpu.deinit();
    if (!tracing_gpu.compilesMetal()) return error.SkipZigTest;
    var scene = try scenes.Scene.init(std.testing.allocator);
    defer scene.deinit();
    scene.ambient_intensity = 0;
    // One texel, red 0.25: above what eight bits hold once scaled by 4, it shows the float's precision.
    var texel = [4]f16{ 0.25, 0, 0, 1 };
    var modifier = scenes.SceneShaderModifier{
        .geometry = "custom = textures[0].sample(samplers[0], float2(0.5), level(0.0)); custom2 = float4(0.0, 0.25, 0.0, 0.0);",
        .surface = "tint = float4(custom.x * 4.0, custom2.y * 4.0, textures[0].sample(samplers[0], float2(0.5)).x * 4.0, 1.0);",
    };
    modifier.textures[0] = .{ .image = .{ .width = 1, .height = 1, .pixels = std.mem.sliceAsBytes(&texel) }, .format = .float16 };
    _ = try scene.addChild(scene.root(), .{ .geometry = .{ .plane = .{ .width = 4, .height = 4 } }, .material = .{ .emission = 1, .shader_modifier = &modifier } });
    const drawn = TestDraw.render(&tracing_gpu.gpu, tracing_gpu.arena.allocator(), &scene) orelse return error.SkipZigTest;
    defer std.testing.allocator.free(drawn.pixels);
    const full = try drawn.at(tracing_gpu.arena.allocator(), &scene, scenes.Vec3.zero);
    // Read per vertex (red) and per pixel (blue), and handed on as `custom2` (green): 0.25 × 4, white.
    try std.testing.expect(full[0] > 245 and full[1] > 245 and full[2] > 245);
    // Rewritten in place, a new generation: both see the new value (0.0625 × 4 = 0.25 linear, about 137 in sRGB).
    texel[0] = 0.0625;
    modifier.textures[0].?.generation += 1;
    const refreshed = TestDraw.render(&tracing_gpu.gpu, tracing_gpu.arena.allocator(), &scene) orelse return error.SkipZigTest;
    defer std.testing.allocator.free(refreshed.pixels);
    const quarter = try refreshed.at(tracing_gpu.arena.allocator(), &scene, scenes.Vec3.zero);
    try std.testing.expect(quarter[0] > 120 and quarter[0] < 155);
    try std.testing.expect(quarter[2] > 120 and quarter[2] < 155);
}

test "a dirty region refreshes only that part of a texture, keeping the rest" {
    var tracing_gpu = try TracingGpu.init();
    defer tracing_gpu.deinit();
    if (!tracing_gpu.compilesMetal()) return error.SkipZigTest;
    var scene = try scenes.Scene.init(std.testing.allocator);
    defer scene.deinit();
    scene.ambient_intensity = 0;
    // Four texels, red and green bytes each (`rg8`): the plane shows their red, left to right.
    var texels = [8]u8{ 0, 0, 0, 0, 0, 0, 0, 0 };
    var modifier = scenes.SceneShaderModifier{ .surface = "tint = float4(textures[0].sample(samplers[0], uv).rrr, 1.0);" };
    modifier.textures[0] = .{ .image = .{ .width = 4, .height = 1, .pixels = &texels }, .format = .rg8 };
    _ = try scene.addChild(scene.root(), .{ .geometry = .{ .plane = .{ .width = 4, .height = 4 } }, .material = .{ .emission = 1, .shader_modifier = &modifier } });
    const arena = tracing_gpu.arena.allocator();
    const first = TestDraw.render(&tracing_gpu.gpu, arena, &scene) orelse return error.SkipZigTest;
    defer std.testing.allocator.free(first.pixels);
    try std.testing.expect((try first.at(arena, &scene, scenes.Vec3.init(1.5, 0, 0)))[0] < 20);
    // The rightmost texel alone changes, and says so.
    texels[6] = 255;
    modifier.textures[0].?.generation += 1;
    modifier.textures[0].?.dirty = .{ .x = 3, .y = 0, .width = 1, .height = 1 };
    const second = TestDraw.render(&tracing_gpu.gpu, arena, &scene) orelse return error.SkipZigTest;
    defer std.testing.allocator.free(second.pixels);
    try std.testing.expect((try second.at(arena, &scene, scenes.Vec3.init(1.5, 0, 0)))[0] > 235);
    try std.testing.expect((try second.at(arena, &scene, scenes.Vec3.init(-1.5, 0, 0)))[0] < 20);
    // Then the leftmost alone: the rightmost keeps what the last refresh gave it.
    texels[0] = 255;
    modifier.textures[0].?.generation += 1;
    modifier.textures[0].?.dirty = .{ .x = 0, .y = 0, .width = 1, .height = 1 };
    const third = TestDraw.render(&tracing_gpu.gpu, arena, &scene) orelse return error.SkipZigTest;
    defer std.testing.allocator.free(third.pixels);
    try std.testing.expect((try third.at(arena, &scene, scenes.Vec3.init(-1.5, 0, 0)))[0] > 235);
    try std.testing.expect((try third.at(arena, &scene, scenes.Vec3.init(1.5, 0, 0)))[0] > 235);
}

test "a surface body's point moved under its surface is lit through it, and its direct share dims the light alone" {
    var tracing_gpu = try TracingGpu.init();
    defer tracing_gpu.deinit();
    if (!tracing_gpu.compilesMetal()) return error.SkipZigTest;
    var scene = try scenes.Scene.init(std.testing.allocator);
    defer scene.deinit();
    // As `shadowedBox`, its floor's points shaded 5 cm under it (a footprint's floor).
    scene.ambient_intensity = 0.1;
    var camera = scenes.SceneNode{ .camera = .{}, .transform = .{ .position = scenes.Vec3.init(0, 3, 5) } };
    camera.lookAt(scenes.Vec3.zero, scenes.Vec3.up);
    scene.point_of_view = try scene.addChild(scene.root(), camera);
    const down = scenes.Quaternion.fromAxisAngle(scenes.Vec3.init(1, 0, 0), -std.math.pi / 2.0);
    var modifier = scenes.SceneShaderModifier{ .surface = "world.y -= 0.05; direct = values[0].x;" };
    modifier.values[0] = .{ 1, 0, 0, 0 };
    _ = try scene.addChild(scene.root(), .{ .geometry = .{ .plane = .{ .width = 6, .height = 6 } }, .transform = .{ .position = scenes.Vec3.init(0, -1, 0), .rotation = down }, .material = .{ .specular = 0, .shader_modifier = &modifier } });
    _ = try scene.addChild(scene.root(), .{ .geometry = .{ .box = .{} }, .material = .{ .specular = 0 } });
    _ = try scene.addChild(scene.root(), .{ .light = .{}, .transform = .{ .rotation = down } });
    // Its rays leave where they cross back out through the floor: lit in the open, shadowed under the box.
    const lit = try tracing_gpu.redAt(&scene, scenes.Vec3.init(1.8, -1, 0.3));
    try std.testing.expect(lit > 150);
    try std.testing.expect(try tracing_gpu.redAt(&scene, scenes.Vec3.init(0, -1, 0.3)) < 100);
    // A quarter of the direct light: dimmer than in full light, brighter than the ambient alone (89).
    modifier.values[0] = .{ 0.25, 0, 0, 0 };
    const dimmed = try tracing_gpu.redAt(&scene, scenes.Vec3.init(1.8, -1, 0.3));
    try std.testing.expect(dimmed < lit - 30 and dimmed > 100);
}

test "a geometry modifier's tint multiplies the surface's color" {
    var tracing_gpu = try TracingGpu.init();
    defer tracing_gpu.deinit();
    if (!tracing_gpu.compilesMetal()) return error.SkipZigTest;
    var scene = try scenes.Scene.init(std.testing.allocator);
    defer scene.deinit();
    scene.ambient_intensity = 0;
    var modifier = scenes.SceneShaderModifier{ .geometry = "tint = blue_of(values[0]);", .declarations = "static float4 blue_of(float4 v) { return float4(v.xyz, 1.0); }" };
    modifier.values[0] = .{ 0, 0, 1, 0 };
    _ = try scene.addChild(scene.root(), .{ .geometry = .{ .plane = .{ .width = 4, .height = 4 } }, .material = .{ .emission = 1, .shader_modifier = &modifier } });
    _ = try scene.addChild(scene.root(), .{ .light = .{ .kind = .{ .directional = .{} } }, .transform = .{ .position = scenes.Vec3.init(0, 4, 4) } });
    for ([_]scenes.SceneLightingTechnique{ .rasterized, .rayTraced }) |technique| {
        scene.lighting_technique = technique;
        const drawn = TestDraw.render(&tracing_gpu.gpu, tracing_gpu.arena.allocator(), &scene) orelse return error.SkipZigTest;
        defer std.testing.allocator.free(drawn.pixels);
        const center = try drawn.at(tracing_gpu.arena.allocator(), &scene, scenes.Vec3.zero);
        // White, tinted blue.
        try std.testing.expect(center[2] > 200 and center[0] < 40 and center[1] < 40);
    }
}

test "a ray-traced light shines through its cookie, which its origin slides" {
    if (!sdl_c.SDL_Init(sdl_c.SDL_INIT_VIDEO)) return error.SkipZigTest;
    defer sdl_c.SDL_Quit();
    var gpu = mod.Gpu.init(std.testing.allocator, null) orelse return error.SkipZigTest;
    defer gpu.deinit();
    if (!sdl.SceneRayTracer.supported(gpu.device)) return error.SkipZigTest;
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    var scene = try scenes.Scene.init(std.testing.allocator);
    defer scene.deinit();
    const light = try TestDraw.shadowedBox(&scene);
    scene.lighting_technique = .rayTraced;
    // Black then white across a 6-unit tile, on a plane above the floor: black over x in 0–3.
    const stripes = [_]u8{ 0, 0, 0, 255, 0, 0, 0, 255, 255, 255, 255, 255, 255, 255, 255, 255 };
    const cookie = scenes.ScenePlaneTexture.level(.{ .image = .{ .width = 4, .height = 1, .pixels = &stripes } }, scenes.Vec3.init(0, 10, 0), 6);
    scene.node(light).?.light.?.kind = .{ .directional = .{ .cookie = cookie } };
    const drawn = TestDraw.render(&gpu, arena.allocator(), &scene) orelse return error.SkipZigTest;
    defer std.testing.allocator.free(drawn.pixels);
    const under_black = try drawn.at(arena.allocator(), &scene, scenes.Vec3.init(1.8, -1, 0.3));
    const under_white = try drawn.at(arena.allocator(), &scene, scenes.Vec3.init(-1.8, -1, 0.3));
    try std.testing.expect(under_white[0] > 200);
    try std.testing.expect(under_black[0] < 100);
    // Moved half a tile: the stripes swap.
    var moved_cookie = cookie;
    moved_cookie.origin.x = -3;
    scene.node(light).?.light.?.kind = .{ .directional = .{ .cookie = moved_cookie } };
    const moved = TestDraw.render(&gpu, arena.allocator(), &scene) orelse return error.SkipZigTest;
    defer std.testing.allocator.free(moved.pixels);
    try std.testing.expect((try moved.at(arena.allocator(), &scene, scenes.Vec3.init(1.8, -1, 0.3)))[0] > 200);
    try std.testing.expect((try moved.at(arena.allocator(), &scene, scenes.Vec3.init(-1.8, -1, 0.3)))[0] < 100);
}

test "a shadow-only or camera-hidden shape casts its shadow, rasterized or traced, but is not drawn" {
    if (!sdl_c.SDL_Init(sdl_c.SDL_INIT_VIDEO)) return error.SkipZigTest;
    defer sdl_c.SDL_Quit();
    var gpu = mod.Gpu.init(std.testing.allocator, null) orelse return error.SkipZigTest;
    defer gpu.deinit();
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    for ([_]bool{ true, false }) |shadow_only| {
        var scene = try scenes.Scene.init(std.testing.allocator);
        defer scene.deinit();
        _ = try TestDraw.shadowedBox(&scene);
        // The box (the third node: camera, floor, box), red and seen only by its shadow.
        const visits = try scene.walk(std.testing.allocator);
        defer std.testing.allocator.free(visits);
        for (visits) |visit| if (visit.node.geometry) |geometry| if (geometry == .box) {
            const box = scene.node(visit.id).?;
            box.shadow_only = shadow_only;
            box.camera_hidden = !shadow_only;
            box.material.base_color = renderer.Color.rgb(1, 0, 0);
        };
        const techniques = [_]scenes.SceneLightingTechnique{ .rasterized, .rayTraced };
        for (techniques) |technique| {
            if (technique == .rayTraced and !sdl.SceneRayTracer.supported(gpu.device)) continue;
            scene.lighting_technique = technique;
            const drawn = TestDraw.render(&gpu, arena.allocator(), &scene) orelse return error.SkipZigTest;
            defer std.testing.allocator.free(drawn.pixels);
            const shaded = try drawn.at(arena.allocator(), &scene, scenes.Vec3.init(0, -1, 0.3));
            try std.testing.expect(shaded[0] < 100);
            // Where the box's top would be: whatever is behind it, not the red box.
            const top = try drawn.at(arena.allocator(), &scene, scenes.Vec3.init(0, 0.5, 0));
            try std.testing.expect(@as(i32, top[0]) - @as(i32, top[1]) < 40);
        }
    }
}

test "a rasterized scene uploads no cookie or environment, which only a ray tracer reads" {
    if (!sdl_c.SDL_Init(sdl_c.SDL_INIT_VIDEO)) return error.SkipZigTest;
    defer sdl_c.SDL_Quit();
    var gpu = mod.Gpu.init(std.testing.allocator, null) orelse return error.SkipZigTest;
    defer gpu.deinit();
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    var scene = try scenes.Scene.init(std.testing.allocator);
    defer scene.deinit();
    const light = try TestDraw.shadowedBox(&scene);
    const plain = TestDraw.render(&gpu, arena.allocator(), &scene) orelse return error.SkipZigTest;
    std.testing.allocator.free(plain.pixels);
    const textures_before = gpu.scene_renderer.?.textures.count();
    const gray = [_]u8{ 128, 128, 128, 255 };
    const texture = scenes.SceneTexture{ .image = .{ .width = 1, .height = 1, .pixels = &gray } };
    const sky = [_]u8{ 0, 0, 255, 255 };
    scene.environment = .{ .texture = .{ .image = .{ .width = 1, .height = 1, .pixels = &sky } } };
    scene.node(light).?.light.?.kind = .{ .directional = .{ .cookie = scenes.ScenePlaneTexture.level(texture, scenes.Vec3.init(0, 10, 0), 4) } };
    const rasterized = TestDraw.render(&gpu, arena.allocator(), &scene) orelse return error.SkipZigTest;
    std.testing.allocator.free(rasterized.pixels);
    try std.testing.expectEqual(textures_before, gpu.scene_renderer.?.textures.count());
    if (!sdl.SceneRayTracer.reads_planes or !gpu.scene_renderer.?.tracesRays()) return;
    scene.lighting_technique = .rayTraced;
    const traced = TestDraw.render(&gpu, arena.allocator(), &scene) orelse return error.SkipZigTest;
    std.testing.allocator.free(traced.pixels);
    try std.testing.expectEqual(textures_before + 2, gpu.scene_renderer.?.textures.count());
}

test "a ray-traced mirror shows the environment where nothing is, and its overlay over it" {
    var tracing_gpu = try TracingGpu.init();
    defer tracing_gpu.deinit();
    var scene = try scenes.Scene.init(std.testing.allocator);
    defer scene.deinit();
    scene.background = renderer.Color.blue;
    try TracingGpu.mirrorAndBox(&scene, .{ .base_color = renderer.Color.red, .specular = 0 });
    scene.lighting_technique = .rayTraced;
    // A green sky everywhere: the mirror's edge, past the box, shows it rather than the blue.
    const green = [_]u8{ 0, 255, 0, 255, 0, 255, 0, 255, 0, 255, 0, 255, 0, 255, 0, 255 };
    scene.environment = .{ .texture = .{ .image = .{ .width = 2, .height = 2, .pixels = &green } }, .blur = 0 };
    const drawn = TestDraw.render(&tracing_gpu.gpu, tracing_gpu.arena.allocator(), &scene) orelse return error.SkipZigTest;
    defer std.testing.allocator.free(drawn.pixels);
    const edge = try drawn.at(tracing_gpu.arena.allocator(), &scene, scenes.Vec3.init(2.8, 2.8, 0));
    try std.testing.expect(edge[1] > 200 and edge[2] < 60);
    // An opaque red overlay on a level plane high above: the edge, looking up past the box, sees it.
    const red = [_]u8{ 255, 0, 0, 255, 255, 0, 0, 255, 255, 0, 0, 255, 255, 0, 0, 255 };
    const overlays = [_]scenes.ScenePlaneTexture{scenes.ScenePlaneTexture.level(.{ .image = .{ .width = 2, .height = 2, .pixels = &red } }, scenes.Vec3.init(0, 50, 0), 10)};
    scene.environment.?.overlays = &overlays;
    const covered = TestDraw.render(&tracing_gpu.gpu, tracing_gpu.arena.allocator(), &scene) orelse return error.SkipZigTest;
    defer std.testing.allocator.free(covered.pixels);
    const overlaid = try covered.at(tracing_gpu.arena.allocator(), &scene, scenes.Vec3.init(2.8, 2.8, 0));
    try std.testing.expect(overlaid[0] > 200 and overlaid[1] < 60);
}

test "a scene's exposure brightens it, a filmic curve rolls light past white off below it" {
    var tracing_gpu = try TracingGpu.init();
    defer tracing_gpu.deinit();
    if (!tracing_gpu.compilesMetal()) return error.SkipZigTest;
    var scene = try scenes.Scene.init(std.testing.allocator);
    defer scene.deinit();
    scene.ambient_intensity = 0;
    // A wholly emissive surface, its color a mid gray (0.21 linear) at twice its strength.
    _ = try scene.addChild(scene.root(), .{ .geometry = .{ .plane = .{ .width = 4, .height = 4 } }, .material = .{ .base_color = renderer.Color.rgb(0.5, 0.5, 0.5), .emission = 1, .emission_strength = 2 } });
    const plain = TestDraw.render(&tracing_gpu.gpu, tracing_gpu.arena.allocator(), &scene) orelse return error.SkipZigTest;
    defer std.testing.allocator.free(plain.pixels);
    const at_strength = (try plain.at(tracing_gpu.arena.allocator(), &scene, scenes.Vec3.zero))[0];
    // 0.43 linear: about 175 in sRGB.
    try std.testing.expect(at_strength > 160 and at_strength < 190);
    scene.exposure = 4;
    const blown = TestDraw.render(&tracing_gpu.gpu, tracing_gpu.arena.allocator(), &scene) orelse return error.SkipZigTest;
    defer std.testing.allocator.free(blown.pixels);
    try std.testing.expect((try blown.at(tracing_gpu.arena.allocator(), &scene, scenes.Vec3.zero))[0] > 250);
    scene.tone_mapping = .filmic;
    const filmic = TestDraw.render(&tracing_gpu.gpu, tracing_gpu.arena.allocator(), &scene) orelse return error.SkipZigTest;
    defer std.testing.allocator.free(filmic.pixels);
    const rolled = (try filmic.at(tracing_gpu.arena.allocator(), &scene, scenes.Vec3.zero))[0];
    try std.testing.expect(rolled > 230 and rolled < 252);
}

test "a scene's saturation grays or deepens its colors, about their luminance" {
    var tracing_gpu = try TracingGpu.init();
    defer tracing_gpu.deinit();
    if (!tracing_gpu.compilesMetal()) return error.SkipZigTest;
    var scene = try scenes.Scene.init(std.testing.allocator);
    defer scene.deinit();
    scene.ambient_intensity = 0;
    // A muted orange, wholly emissive.
    _ = try scene.addChild(scene.root(), .{ .geometry = .{ .plane = .{ .width = 4, .height = 4 } }, .material = .{ .base_color = renderer.Color.rgb(0.8, 0.5, 0.3), .emission = 1 } });
    var spreads: [3]i32 = undefined;
    for ([_]f32{ 0, 1, 1.6 }, &spreads) |saturation, *spread| {
        scene.saturation = saturation;
        const drawn = TestDraw.render(&tracing_gpu.gpu, tracing_gpu.arena.allocator(), &scene) orelse return error.SkipZigTest;
        defer std.testing.allocator.free(drawn.pixels);
        const pixel = try drawn.at(tracing_gpu.arena.allocator(), &scene, scenes.Vec3.zero);
        spread.* = @as(i32, pixel[0]) - @as(i32, pixel[2]);
    }
    // Gray at 0; its own at 1; further from gray above.
    try std.testing.expect(@abs(spreads[0]) <= 2);
    try std.testing.expect(spreads[1] > 60);
    try std.testing.expect(spreads[2] > spreads[1] + 20);
}

test "a ray-traced mirror samples the reflected shape's texture, not its average" {
    var tracing_gpu = try TracingGpu.init();
    defer tracing_gpu.deinit();
    var scene = try scenes.Scene.init(std.testing.allocator);
    defer scene.deinit();
    // Red, green, red: the middle (where the mirror's center looks) is green,
    // the average mostly red.
    const strip = [_]u8{ 255, 0, 0, 255, 0, 255, 0, 255, 255, 0, 0, 255 };
    try TracingGpu.mirrorAndBox(&scene, .{ .texture = .{ .image = .{ .width = 3, .height = 1, .pixels = &strip } }, .specular = 0 });
    scene.lighting_technique = .rayTraced;
    const drawn = TestDraw.render(&tracing_gpu.gpu, tracing_gpu.arena.allocator(), &scene) orelse return error.SkipZigTest;
    defer std.testing.allocator.free(drawn.pixels);
    // Sampled: green, a little red filtered in from the neighbours; the
    // average would be about 214 red, 156 green.
    const mirrored = try drawn.at(tracing_gpu.arena.allocator(), &scene, scenes.Vec3.zero);
    try std.testing.expect(mirrored[1] > 200 and mirrored[0] < 150);
}

test "a soft shadow sends 4 to 32 rays, in fours" {
    try std.testing.expectEqual(@as(u32, 4), SceneRenderer.softRays(0));
    try std.testing.expectEqual(@as(u32, 16), SceneRenderer.softRays(18));
    try std.testing.expectEqual(@as(u32, 32), SceneRenderer.softRays(1000));
}

test "two ray-traced scenes a frame keep one triangle buffer from frame to frame" {
    var tracing_gpu = try TracingGpu.init();
    defer tracing_gpu.deinit();
    // The second scene places the first's meshes and a sphere.
    var first = try scenes.Scene.init(std.testing.allocator);
    defer first.deinit();
    _ = try TestDraw.shadowedBox(&first);
    first.lighting_technique = .rayTraced;
    var second = try scenes.Scene.init(std.testing.allocator);
    defer second.deinit();
    _ = try TestDraw.shadowedBox(&second);
    _ = try second.addChild(second.root(), .{ .geometry = .{ .sphere = .{ .radius = 0.3 } }, .transform = .{ .position = scenes.Vec3.init(1.5, -0.7, 0) } });
    second.lighting_technique = .rayTraced;
    const commands = [_]renderer.DrawCommand{
        .{ .scene = .{ .rect = .{ .x = 0, .y = 0, .width = 32, .height = 64 }, .scene = &first, .ground = renderer.Color.black, .ink = renderer.Color.black } },
        .{ .scene = .{ .rect = .{ .x = 32, .y = 0, .width = 32, .height = 64 }, .scene = &second, .ground = renderer.Color.black, .ink = renderer.Color.black } },
    };
    var buffers: [3]@FieldType(sdl.SceneRayTracer, "triangles") = undefined;
    for (&buffers) |*buffer| {
        const pixels = tracing_gpu.gpu.renderToRgba(tracing_gpu.arena.allocator(), &commands, renderer.Color.black, TestDraw.side, TestDraw.side) orelse return error.SkipZigTest;
        std.testing.allocator.free(pixels);
        buffer.* = tracing_gpu.gpu.scene_renderer.?.ray_tracer.?.triangles;
    }
    try std.testing.expect(buffers[0] != null);
    try std.testing.expectEqual(buffers[0], buffers[1]);
    try std.testing.expectEqual(buffers[1], buffers[2]);
}

test "a scene drawn twice on its meshes' first frame is shadowed in both views" {
    var tracing_gpu = try TracingGpu.init();
    defer tracing_gpu.deinit();
    var scene = try scenes.Scene.init(std.testing.allocator);
    defer scene.deinit();
    _ = try TestDraw.shadowedBox(&scene);
    scene.lighting_technique = .rayTraced;
    // The first view builds the meshes' structures; the second places them
    // the same frame, before they were built if its instances went ahead.
    const half = TestDraw.side / 2;
    const commands = [_]renderer.DrawCommand{
        .{ .scene = .{ .rect = .{ .x = 0, .y = 0, .width = half, .height = TestDraw.side }, .scene = &scene, .ground = renderer.Color.black, .ink = renderer.Color.black } },
        .{ .scene = .{ .rect = .{ .x = half, .y = 0, .width = half, .height = TestDraw.side }, .scene = &scene, .ground = renderer.Color.black, .ink = renderer.Color.black } },
    };
    const pixels = tracing_gpu.gpu.renderToRgba(tracing_gpu.arena.allocator(), &commands, renderer.Color.black, TestDraw.side, TestDraw.side) orelse return error.SkipZigTest;
    defer std.testing.allocator.free(pixels);
    const frame = try scenes.SceneFrame.gather(tracing_gpu.arena.allocator(), &scene, 0.5);
    for ([_]usize{ 0, half }) |left| {
        const shaded = frame.projection.multiply(frame.view).transformPoint(scenes.Vec3.init(0, -1, 0.3));
        const x = left + @as(usize, @intFromFloat(std.math.clamp((shaded.x * 0.5 + 0.5) * half, 0, half - 1)));
        const y: usize = @intFromFloat(std.math.clamp((0.5 - shaded.y * 0.5) * TestDraw.side, 0, TestDraw.side - 1));
        try std.testing.expect(pixels[(y * TestDraw.side + x) * 4] < 100);
    }
}

test "a ray-traced frame's structure and buffers are used again once that frame is done" {
    var tracing_gpu = try TracingGpu.init();
    defer tracing_gpu.deinit();
    var scene = try scenes.Scene.init(std.testing.allocator);
    defer scene.deinit();
    _ = try TestDraw.shadowedBox(&scene);
    scene.lighting_technique = .rayTraced;
    var structures: [10]@FieldType(sdl.SceneRayTracer, "instance_structure") = undefined;
    for (&structures) |*structure| {
        const drawn = TestDraw.render(&tracing_gpu.gpu, tracing_gpu.arena.allocator(), &scene) orelse return error.SkipZigTest;
        std.testing.allocator.free(drawn.pixels);
        structure.* = tracing_gpu.gpu.scene_renderer.?.ray_tracer.?.instance_structure;
    }
    const ray_tracer = &tracing_gpu.gpu.scene_renderer.?.ray_tracer.?;
    // One set a frame in flight, each frame's structure the one a set held
    // `retire_frames` frames before, and nothing made anew to release.
    try std.testing.expectEqual(@as(usize, sdl.SceneRayTracer.retire_frames), ray_tracer.sets.items.len);
    for (structures[sdl.SceneRayTracer.retire_frames..], structures[0 .. structures.len - sdl.SceneRayTracer.retire_frames]) |later, earlier| {
        try std.testing.expectEqual(earlier, later);
    }
    try std.testing.expectEqual(@as(usize, 0), ray_tracer.retired.items.len);
}

test "a projection fitted to part of the rect puts each point on the pixel the whole rect would" {
    const projection = scenes.Mat4.perspective(1, 2, 0.1, 100);
    const rect = [4]f32{ -100, 50, 400, 200 };
    const viewport = [4]f32{ 0, 50, 250, 120 };
    const fitted = SceneRenderer.fittedProjection(projection, rect, viewport);
    for ([_]scenes.Vec3{ scenes.Vec3.init(0.3, -0.2, -2), scenes.Vec3.init(-1, 0.5, -5) }) |point| {
        const whole = projection.transformPoint(point);
        const part = fitted.transformPoint(point);
        const whole_pixel = [2]f32{ rect[0] + (whole.x + 1) / 2 * rect[2], rect[1] + (1 - whole.y) / 2 * rect[3] };
        const part_pixel = [2]f32{ viewport[0] + (part.x + 1) / 2 * viewport[2], viewport[1] + (1 - part.y) / 2 * viewport[3] };
        try std.testing.expectApproxEqAbs(whole_pixel[0], part_pixel[0], 1e-3);
        try std.testing.expectApproxEqAbs(whole_pixel[1], part_pixel[1], 1e-3);
        try std.testing.expectApproxEqAbs(whole.z, part.z, 1e-6);
    }
}

test "many uploads in one frame, small and large, each land where their own upload reads them" {
    if (!sdl_c.SDL_Init(sdl_c.SDL_INIT_VIDEO)) return error.SkipZigTest;
    defer sdl_c.SDL_Quit();
    var gpu = mod.Gpu.init(std.testing.allocator, null) orelse return error.SkipZigTest;
    defer gpu.deinit();
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    var scene = try scenes.Scene.init(std.testing.allocator);
    defer scene.deinit();
    scene.ambient_intensity = 0;
    // Six planes in two rows, each its own mesh and color: four small textures packed in the shared
    // buffer, two past `staging_limit` (the frame's first in `large_staging_buffer`, the second in its own).
    const colors = [6][4]u8{ .{ 255, 0, 0, 255 }, .{ 0, 255, 0, 255 }, .{ 0, 0, 255, 255 }, .{ 255, 255, 0, 255 }, .{ 0, 255, 255, 255 }, .{ 255, 0, 255, 255 } };
    const large_side = 1100;
    var pixels: [6][]u8 = undefined;
    var made: usize = 0;
    defer for (pixels[0..made]) |owned| std.testing.allocator.free(owned);
    for (colors, 0..) |color, index| {
        const side: u32 = if (index >= 4) large_side else 2;
        pixels[index] = try std.testing.allocator.alloc(u8, side * side * 4);
        made += 1;
        for (0..side * side) |texel| @memcpy(pixels[index][texel * 4 ..][0..4], &color);
        const x: f32 = @as(f32, @floatFromInt(index % 3)) - 1;
        const y: f32 = if (index < 3) 0.6 else -0.6;
        _ = try scene.addChild(scene.root(), .{
            .geometry = .{ .plane = .{ .width = 0.9 - 0.01 * @as(f32, @floatFromInt(index)), .height = 0.9 } },
            .material = .{ .texture = .{ .image = .{ .width = side, .height = side, .pixels = pixels[index] } }, .emission = 1, .specular = 0 },
            .transform = .{ .position = scenes.Vec3.init(x, y, 0) },
        });
    }
    try std.testing.expect(@as(u32, large_side * large_side * 4) > SceneRenderer.staging_limit);
    for (0..2) |_| {
        const drawn = TestDraw.render(&gpu, arena.allocator(), &scene) orelse return error.SkipZigTest;
        defer std.testing.allocator.free(drawn.pixels);
        for (colors, 0..) |color, index| {
            const x: f32 = @as(f32, @floatFromInt(index % 3)) - 1;
            const y: f32 = if (index < 3) 0.6 else -0.6;
            const pixel = try drawn.at(arena.allocator(), &scene, scenes.Vec3.init(x, y, 0));
            for (0..3) |channel| try std.testing.expect(if (color[channel] == 255) pixel[channel] > 200 else pixel[channel] < 50);
        }
    }
    try std.testing.expect(gpu.scene_renderer.?.large_staging_buffer != null);
    try std.testing.expectEqual(@as(usize, 6), gpu.scene_renderer.?.textures.count());
}

test "an invalid mesh is built and logged once while it is asked for, not every frame" {
    if (!sdl_c.SDL_Init(sdl_c.SDL_INIT_VIDEO)) return error.SkipZigTest;
    defer sdl_c.SDL_Quit();
    var gpu = mod.Gpu.init(std.testing.allocator, null) orelse return error.SkipZigTest;
    defer gpu.deinit();
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    var scene = try scenes.Scene.init(std.testing.allocator);
    defer scene.deinit();
    const positions = [_][3]f32{ .{ 0, 0, 0 }, .{ 1, 0, 0 }, .{ 0, 1, 0 } };
    const normals = [_][3]f32{ .{ 0, 0, 1 }, .{ 0, 0, 1 }, .{ 0, 0, 1 } };
    // An index past the positions.
    const indices = [_]u32{ 0, 1, 3 };
    _ = try scene.addChild(scene.root(), .{ .geometry = .{ .mesh = .{ .positions = &positions, .normals = &normals, .indices = &indices } } });
    _ = try scene.addChild(scene.root(), .{ .geometry = .{ .box = .{} } });
    for (0..3) |_| {
        const drawn = TestDraw.render(&gpu, arena.allocator(), &scene) orelse return error.SkipZigTest;
        std.testing.allocator.free(drawn.pixels);
        try std.testing.expectEqual(@as(usize, 1), gpu.scene_renderer.?.failed_meshes.count());
        try std.testing.expectEqual(@as(usize, 1), gpu.scene_renderer.?.meshes.count());
    }
    // Let go once no frame asks for it.
    for (0..SceneRenderer.idle_frames + 2) |_| gpu.scene_renderer.?.nextFrame();
    try std.testing.expectEqual(@as(usize, 0), gpu.scene_renderer.?.failed_meshes.count());
}

test "modifiers sharing their text at different addresses share one set of pipelines" {
    var tracing_gpu = try TracingGpu.init();
    defer tracing_gpu.deinit();
    if (!tracing_gpu.compilesMetal()) return error.SkipZigTest;
    var scene = try scenes.Scene.init(std.testing.allocator);
    defer scene.deinit();
    const text = "position.y += values[0].x;";
    const copy = try std.testing.allocator.dupe(u8, text);
    defer std.testing.allocator.free(copy);
    var first = scenes.SceneShaderModifier{ .geometry = text };
    var second = scenes.SceneShaderModifier{ .geometry = copy };
    _ = try scene.addChild(scene.root(), .{ .geometry = .{ .plane = .{} }, .material = .{ .shader_modifier = &first } });
    _ = try scene.addChild(scene.root(), .{ .geometry = .{ .plane = .{} }, .material = .{ .shader_modifier = &second } });
    const drawn = TestDraw.render(&tracing_gpu.gpu, tracing_gpu.arena.allocator(), &scene) orelse return error.SkipZigTest;
    std.testing.allocator.free(drawn.pixels);
    const scene_renderer = &tracing_gpu.gpu.scene_renderer.?;
    try std.testing.expectEqual(@as(usize, 1), scene_renderer.modified_pipelines.count());
    try std.testing.expectEqual(@as(usize, 2), scene_renderer.modifier_keys.count());
    try std.testing.expect(scene_renderer.modified_pipelines.values()[0].rasterized != null);
}
