//! The Metal ray tracing behind a scene's `SceneLightingTechnique.rayTraced`
//! shadows and reflections, on SDL_GPU's own device and command buffers
//! (`MetalInterop`): a primitive acceleration structure per mesh, built from
//! the mesh's SDL buffers once and kept by its key (with its triangles'
//! vertex normals, read straight from a mesh's arrays) until it goes unused
//! or a newer generation of the same arrays replaces it (retired then, once
//! no frame in flight reads it), and each frame an instance
//! acceleration structure placing the opaque shapes, which the traced
//! fragment shader (`scene_traced.metal`) meets rays against: shadow rays see
//! only the shapes that cast shadows (instance mask bit 0), reflection rays
//! every opaque shape (bit 1), shaded from each instance's surface (normal
//! matrix, color, highlight, texture) and its triangle's normals and texture
//! coordinates. A deforming mesh's (`SceneMesh.deforming`) new generation
//! refits its structure in place instead, with a scratch buffer of its own
//! kept beside it, its normals copied into the laid-out triangles on the GPU
//! from the frame set's staging buffer, so cloth can move every frame
//! without a build, a buffer made, or every mesh's normals laid out again.
//! The bookkeeping (structures by key, by structure and by source, the
//! frame's placed structures, the layout, the tints) is `SceneRayBook`'s,
//! shared with `VulkanSceneRayTracer`. A frame's first
//! `reflected_texture_count` textures are sampled where a reflection meets
//! them; past them a texture shows as its average color.
//!
//! A frame builds its structures between SDL's passes (`prepare`, after the
//! meshes' upload), then binds them on SDL's render encoder once the lit pass
//! begins (`bind`), past the slots SDL_GPU binds: the instance structure at
//! fragment buffer 16 (each primitive structure made resident), the
//! instances' surfaces at 17, the triangles at 18, the sky (and a light's
//! cookie's and the environment's overlays' planes) at 19, the textures at
//! fragment textures 8 to 15, the cookie's texture at 16, and the
//! environment's at 17 and its overlays' from 18.
//! Metal orders the builds after the uploads and before the pass, since SDL's
//! resources are hazard-tracked. The instance structure is built in a command
//! buffer of its own on SDL's queue, committed at once, so it runs before the
//! whole frame rather than stalling the scene's pass in the frame's middle;
//! only a frame that builds a mesh's structure (after that mesh's upload),
//! for any of its scenes, builds its instance structures in SDL's. What a
//! scene's frame needs for itself (its instance structure, its scratch,
//! instance, surface and staging buffers) comes from a pool of
//! `FrameSet`s, each used again once the frame that used it is surely done
//! (past any frame still in flight) and grown only when a frame needs more:
//! a structure or buffer made anew stalls the frame as a mid-frame build does.
//!
//! Only on Apple silicon (the Objective-C bridge returns structs larger than
//! 16 bytes, as `accelerationStructureSizesWithDescriptor:` does, the arm64
//! way), with SDL built from the release (`has_metal_interop`), on a device
//! that traces rays from a render pipeline. macOS only: other targets reach
//! it only behind `os_tag == .macos`, and `supported` is false there.

const std = @import("std");
const log = std.log.scoped(.ziggui_metal_scene_ray_tracer);
const mod = @import("module.zig");
const sdl = @import("../module.zig");
const renderer = @import("renderer");
const scenes = @import("scenes");
const sdl_c = @import("sdl_c");

/// An instance's surface, as `SceneHitInstance` in the shader.
const HitInstance = extern struct {
    const Self = @This();

    /// The normal matrix's first three columns (w unused).
    normal_matrix: [3][4]f32,
    /// The color, linear (its texture's average in when `texture` is -1), and the highlight's brightness in w.
    color: [4]f32,
    /// Where its mesh's triangles start among the bound ones.
    first_triangle: u32,
    /// The highlight's Blinn-Phong exponent.
    shininess: f32,
    /// Which bound texture it samples, -1 for none.
    texture: i32,
    /// How much of its color it gives off itself (`SceneMaterial.emissionShare`).
    emission: f32 = 0,
    /// x how strongly (`SceneMaterial.emissionStrength`), so a reflected flame is as bright as one seen;
    /// y the indirect share (`SceneMaterial.indirectShare`), so a reflected room's wall is as dark as one seen;
    /// z the roughness (`SceneMaterial.roughnessShare`), so its highlight is as one seen; w unused.
    glow: [4]f32 = .{ 1, 1, 0, 0 },
};

/// What a reflection that meets nothing shows, as `SceneTracing` in the shader.
const Tracing = extern struct {
    const Self = @This();

    /// The sky, linear; w the most rays a soft shadow sends.
    sky: [4]f32,
    /// The environment: bound, max polar, strength, blur (`SceneRayEnvironment.uniforms`).
    environment: [4]f32,
    /// x the cookie's light (-1 for none), y how many overlays; z, w unused.
    planes: [4]f32,
    /// The cookie's plane's equations (`ScenePlaneTexture.equations`).
    cookie: [3][4]f32,
    /// The environment's overlays' planes' equations.
    overlays: [sdl.gpu.SceneRayEnvironment.max_overlays][3][4]f32,
};

/// What a deforming mesh's primitive structure keeps beside it to be
/// refitted each generation (`SceneRayPrimitive.resources`): the private
/// buffer its refits share, made on its first refit and grown as needed
/// (Metal orders each refit after the last one using it).
const RefitScratch = struct {
    const Self = @This();

    /// The refits' scratch buffer, private, owned; null until the first refit.
    buffer: mod.Id = null,
    /// `buffer`'s length, in bytes.
    size: usize = 0,
};

/// An object a frame made for itself, released once that frame is surely done.
const RetiredObject = struct {
    const Self = @This();

    /// The object, owned.
    object: mod.Id,
    /// The frame it was retired in.
    retired_in: u64,
};

/// What one scene's frame needs for itself: its instance structure and the
/// buffers it is built and read from, used again by a later frame once this
/// one is surely done, and grown when a frame needs more.
const FrameSet = struct {
    const Self = @This();

    /// The instances' descriptors (`InstanceDescriptor`), shared, owned.
    instances: mod.Id = null,
    /// `instances`' length, in bytes.
    instances_capacity: usize = 0,
    /// The instances' surfaces (`HitInstance`), shared, owned.
    surfaces: mod.Id = null,
    /// `surfaces`' length, in bytes.
    surfaces_capacity: usize = 0,
    /// The instance acceleration structure, owned.
    structure: mod.Id = null,
    /// `structure`'s size, in bytes.
    structure_size: usize = 0,
    /// The private buffer `structure` is built with, owned.
    scratch: mod.Id = null,
    /// `scratch`'s length, in bytes.
    scratch_capacity: usize = 0,
    /// The refitted meshes' new normals (`SceneHitTriangle`), shared, owned,
    /// copied from into the laid-out triangles (`patchTriangles`).
    staging: mod.Id = null,
    /// `staging`'s length, in bytes.
    staging_capacity: usize = 0,
    /// The frame that last used it.
    used_in: u64,

    /// Releases its structure and buffers.
    ///
    /// - `self`: the set.
    fn deinit(self: *Self) void {
        mod.ObjectiveC.release(self.instances);
        mod.ObjectiveC.release(self.surfaces);
        mod.ObjectiveC.release(self.structure);
        mod.ObjectiveC.release(self.scratch);
        mod.ObjectiveC.release(self.staging);
    }
};

/// What a pooled object is made as (`MetalSceneRayTracer.grown`).
const PooledKind = enum {
    const Self = @This();

    /// A buffer the CPU writes and the GPU reads, made half as large again
    /// as asked (at least `MetalSceneRayTracer.least_buffer_length`), so a
    /// growing scene seldom makes it anew.
    sharedBuffer,
    /// A buffer only the GPU uses (a build's scratch), made as large as asked.
    privateBuffer,
    /// An acceleration structure, made as large as asked.
    structure,
};

/// Metal's `MTLAccelerationStructureSizes`.
const AccelerationStructureSizes = extern struct {
    const Self = @This();

    /// `accelerationStructureSize`.
    acceleration_structure_size: usize,
    /// `buildScratchBufferSize`.
    build_scratch_buffer_size: usize,
    /// `refitScratchBufferSize`.
    refit_scratch_buffer_size: usize,
};

/// Metal's `MTLAccelerationStructureInstanceDescriptor` (the default type).
const InstanceDescriptor = extern struct {
    const Self = @This();

    /// `transformationMatrix`: a `MTLPackedFloat4x3`, four columns of three.
    transformation_matrix: [4][3]f32,
    /// `options`.
    options: u32,
    /// `mask`.
    mask: u32,
    /// `intersectionFunctionTableOffset`.
    intersection_function_table_offset: u32,
    /// `accelerationStructureIndex`.
    acceleration_structure_index: u32,
};

/// Builds and binds the acceleration structures of a scene's opaque shapes.
pub const MetalSceneRayTracer = struct {
    const Self = @This();

    /// The bookkeeping both tracers share, over `id<MTLAccelerationStructure>`
    /// with a deforming mesh's refit scratch beside each.
    const Book = sdl.gpu.SceneRayBook(mod.Id, RefitScratch);

    /// Whether this build traces rays at all: SDL built with `MetalInterop`,
    /// on Apple silicon (the bridge returns structs larger than 16 bytes the
    /// arm64 way). Every method is a no-op without it.
    const enabled = sdl.has_metal_interop and sdl.cpu_arch == .aarch64;
    /// The fragment buffer slot the traced shader reads the instance
    /// structure from (`[[buffer(16)]]` in `scene_traced.metal`); the
    /// instances' surfaces, the triangles and the sky follow it.
    pub const shapes_slot = 16;
    /// The first fragment texture slot reflections sample from (`[[texture(8)]]`).
    const reflected_texture_slot = 8;
    /// How many textures reflections sample (`[[texture(8)]]` to `[[texture(15)]]`).
    const reflected_texture_count = Book.reflected_texture_count;
    /// The fragment texture slot a light's cookie is bound at (`[[texture(16)]]`).
    const cookie_texture_slot = reflected_texture_slot + reflected_texture_count;
    /// The fragment texture slot the environment's texture is bound at (`[[texture(17)]]`), its overlays' the next.
    const environment_texture_slot = cookie_texture_slot + 1;
    /// The instance mask bit shadow rays test (`shadow_mask` in the shader).
    const shadow_mask: u32 = 1;
    /// The instance mask bit reflection rays test (`reflection_mask`).
    const reflection_mask: u32 = 2;
    /// Frames a frame's own objects are kept before they are released or
    /// used again: past the frames SDL lets be in flight.
    pub const retire_frames = 4;
    /// Whether `bind` reads a light's cookie and the scene's environment.
    pub const reads_planes = true;
    /// The least a pooled buffer is made, in bytes, so small scenes never grow one.
    const least_buffer_length = 4096;
    /// `MTLResourceStorageModeShared`.
    const storage_shared: usize = 0;
    /// `MTLResourceStorageModePrivate`.
    const storage_private: usize = 2 << 4;
    /// `MTLIndexTypeUInt32`.
    const index_type_uint32: usize = 1;
    /// `MTLAccelerationStructureInstanceOptionDisableTriangleCulling` and
    /// `…Opaque`: both faces meet a ray, and no intersection function runs.
    const instance_options: u32 = (1 << 0) | (1 << 2);
    /// `MTLResourceUsageRead`.
    const usage_read: usize = 1;
    /// `MTLAccelerationStructureUsageRefit`.
    const usage_refit: usize = 1 << 0;
    /// `MTLRenderStageFragment`.
    const stage_fragment: usize = 2;

    /// Owns the lists.
    allocator: std.mem.Allocator,
    /// SDL_GPU's Metal objects.
    interop: mod.MetalInterop,
    /// The `id<MTLDevice>`, SDL's.
    device: mod.Id,
    /// The meshes' primitive structures, with their triangles' normals (the book's to find and change).
    primitives: std.ArrayList(Book.Primitive) = .empty,
    /// The kept structures' maps, this frame's placed structures and sampled
    /// textures, the triangles' layout and the textures' average colors.
    book: Book,
    /// What frames made for themselves, waiting to be released.
    retired: std.ArrayList(RetiredObject) = .empty,
    /// The scenes' frames' own structures and buffers, used again once done.
    sets: std.ArrayList(FrameSet) = .empty,
    /// Every laid-out mesh's triangles (the book's `layout`), one buffer, owned; null until a frame needs it.
    triangles: mod.Id = null,
    /// The deforming meshes' structures refitted this frame, whose normals
    /// `triangles` still holds as they were (`patchTriangles`).
    patched: std.ArrayList(mod.Id) = .empty,
    /// This frame's instance structure, null until `prepare` builds one.
    instance_structure: mod.Id = null,
    /// This frame's instances' surfaces, null until `prepare` makes them.
    surfaces: mod.Id = null,
    /// Whether a mesh's structure was built this frame, in SDL's command
    /// buffer: every instance structure this frame then follows it there,
    /// since one built ahead of the frame would run before it.
    built_this_frame: bool = false,

    /// A ray tracer on a device that supports one.
    ///
    /// - `allocator`: owns its lists.
    /// - `device`: the SDL_GPU device.
    /// - Returns: the ray tracer, or null where `supported` is false.
    pub fn init(allocator: std.mem.Allocator, device: *sdl_c.SDL_GPUDevice) ?Self {
        log.debug("{s}:{d} :: {s}", .{ @src().file, @src().line, @src().fn_name });
        if (comptime !enabled) return null;
        if (!Self.supported(device)) return null;
        const interop = mod.MetalInterop.init(device) orelse return null;
        const self = Self{ .allocator = allocator, .interop = interop, .device = interop.metalDevice(), .book = Book.init(allocator) };
        return self;
    }

    /// Releases every structure and buffer it holds, once the device is idle.
    ///
    /// - `self`: the ray tracer.
    pub fn deinit(self: *Self) void {
        if (comptime !enabled) return;
        _ = sdl_c.SDL_WaitForGPUIdle(self.interop.device);
        for (self.primitives.items) |primitive| Self.releaseObjects(primitive);
        self.book.deinit(&self.primitives);
        for (self.retired.items) |retired_object| mod.ObjectiveC.release(retired_object.object);
        self.retired.deinit(self.allocator);
        for (self.sets.items) |*frame_set| frame_set.deinit();
        self.sets.deinit(self.allocator);
        self.patched.deinit(self.allocator);
        mod.ObjectiveC.release(self.triangles);
    }

    /// Whether a device traces a scene's rays: Apple silicon, SDL built
    /// with `MetalInterop`, the Metal driver, and a device that traces rays
    /// from a render pipeline.
    ///
    /// - `device`: an SDL_GPU device.
    /// - Returns: true when `init` makes a ray tracer for it.
    pub fn supported(device: *sdl_c.SDL_GPUDevice) bool {
        if (comptime !enabled) return false;
        const interop = mod.MetalInterop.init(device) orelse return false;
        const metal_device = interop.metalDevice();
        return Self.answers(metal_device, "supportsRaytracing") and Self.answers(metal_device, "supportsRaytracingFromRender");
    }

    /// Starts a frame: what this frame's predecessors made is released once
    /// `retire_frames` have passed, and a primitive structure, tint or frame
    /// set unused for `SceneRayBook.idle_frames` is freed.
    ///
    /// - `self`: the ray tracer.
    /// - `frame_number`: the frame now drawn (`SceneRenderer`'s count).
    pub fn nextFrame(self: *Self, frame_number: u64) void {
        if (comptime !enabled) return;
        self.book.nextFrame(frame_number);
        self.built_this_frame = false;
        self.instance_structure = null;
        self.surfaces = null;
        self.patched.clearRetainingCapacity();
        var index: usize = 0;
        while (index < self.retired.items.len) {
            const retired_object = self.retired.items[index];
            if (retired_object.retired_in + retire_frames > frame_number) {
                index += 1;
                continue;
            }
            mod.ObjectiveC.release(retired_object.object);
            _ = self.retired.swapRemove(index);
        }
        var cursor: usize = 0;
        while (self.book.takeIdle(&self.primitives, &cursor)) |primitive| {
            // The laid-out triangles hold its normals: they go too, laid
            // out again when a frame next needs them. Unused this long, no
            // frame in flight reads it.
            if (self.triangles != null) self.retire(self.triangles);
            self.triangles = null;
            Self.releaseObjects(primitive);
            self.allocator.free(primitive.triangles);
        }
        index = 0;
        while (index < self.sets.items.len) {
            if (self.sets.items[index].used_in + Book.idle_frames >= frame_number) {
                index += 1;
                continue;
            }
            self.sets.items[index].deinit();
            _ = self.sets.swapRemove(index);
        }
    }

    /// Builds this frame's structures, outside any of SDL's passes: the
    /// primitive structure of each mesh that has none yet on SDL's command
    /// buffer (its buffers uploaded on it), a deforming mesh's refitted
    /// there instead and its normals patched in, the shapes' surfaces, and the
    /// instance structure placing every shape, ahead of SDL's command buffer
    /// when no mesh's structure was built this frame (see the file's header).
    /// A frame that fails after refitting a mesh lays the triangles out again
    /// next time, as the laid-out ones may still hold its old normals.
    ///
    /// - `self`: the ray tracer.
    /// - `arena`: the frame's arena, for the meshes built again.
    /// - `command_buffer`: the frame's command buffer, no pass open.
    /// - `shapes`: the opaque shapes, at least one.
    /// - Returns: true when the structures are ready for `bind`; false (logged) when they could not be made, so the frame draws shadow maps.
    pub fn prepare(self: *Self, arena: std.mem.Allocator, command_buffer: *sdl_c.SDL_GPUCommandBuffer, shapes: []const sdl.gpu.SceneRayShape) bool {
        if (comptime !enabled) return false;
        if (shapes.len == 0) return false;
        const metal_command_buffer = self.interop.commandBuffer(command_buffer);
        if (metal_command_buffer == null) {
            log.warn("scene not ray traced: a pass is open on the command buffer", .{});
            return false;
        }
        const pool = mod.ObjectiveC.pushPool();
        defer mod.ObjectiveC.popPool(pool);
        if (self.prepareStructures(arena, metal_command_buffer, shapes)) return true;
        // Refitted meshes' new normals that never reached the laid-out triangles.
        if (self.patched.items.len > 0) self.book.forgetLayout();
        self.patched.clearRetainingCapacity();
        return false;
    }

    /// Binds this frame's structures on the lit pass's render encoder: the
    /// instance structure at `shapes_slot` (each primitive structure it
    /// places made resident for the fragment stage), the instances' surfaces
    /// and the triangles after it, and the sky. Call after the pass begins
    /// and before it draws.
    ///
    /// - `self`: the ray tracer.
    /// - `command_buffer`: the frame's command buffer, the lit pass open on it.
    /// - `pass`: the lit pass (unused: Metal binds on its encoder).
    /// - `sky`: what a reflection that meets nothing shows, linear.
    /// - `cookie`: a directional light's cookie, bound at `cookie_texture_slot`; null for none.
    /// - `environment`: what reflections see where they meet nothing, bound at `environment_texture_slot` and its overlays at the next; null for the sky color alone.
    /// - `soft_rays`: the most rays a soft shadow sends (`Scene.soft_shadow_rays`), already 4 to 32 in fours (`SceneRenderer.softRays`).
    /// - `blank`: a texture bound in the texture slots no texture fills.
    /// - `sampler`: unused: the shader samples with its own (`reflected_sampler`).
    /// - Returns: false when nothing was prepared or no render pass is open.
    pub fn bind(self: *Self, command_buffer: *sdl_c.SDL_GPUCommandBuffer, pass: *sdl_c.SDL_GPURenderPass, sky: scenes.Vec3, cookie: ?sdl.gpu.SceneRayCookie, environment: ?sdl.gpu.SceneRayEnvironment, soft_rays: u32, blank: *sdl_c.SDL_GPUTexture, sampler: *sdl_c.SDL_GPUSampler) bool {
        _ = pass;
        _ = sampler;
        if (comptime !enabled) return false;
        if (self.instance_structure == null or self.surfaces == null or self.triangles == null) return false;
        const encoder = self.interop.renderEncoder(command_buffer);
        if (encoder == null) {
            log.warn("scene not ray traced: no render encoder", .{});
            return false;
        }
        const placed = self.book.placed.items;
        mod.ObjectiveC.send(void, encoder, "useResources:count:usage:stages:", .{ @as([*]const mod.Id, placed.ptr), placed.len, usage_read, stage_fragment });
        mod.ObjectiveC.send(void, encoder, "setFragmentAccelerationStructure:atBufferIndex:", .{ self.instance_structure, @as(usize, shapes_slot) });
        mod.ObjectiveC.send(void, encoder, "setFragmentBuffer:offset:atIndex:", .{ self.surfaces, @as(usize, 0), @as(usize, shapes_slot + 1) });
        mod.ObjectiveC.send(void, encoder, "setFragmentBuffer:offset:atIndex:", .{ self.triangles, @as(usize, 0), @as(usize, shapes_slot + 2) });
        const rays: f32 = @floatFromInt(soft_rays);
        var tracing = std.mem.zeroes(Tracing);
        tracing.sky = .{ sky.x, sky.y, sky.z, rays };
        tracing.environment = sdl.gpu.SceneRayEnvironment.uniforms(environment);
        tracing.planes = .{ sdl.gpu.SceneRayCookie.lightOf(cookie), sdl.gpu.SceneRayEnvironment.overlaysOf(environment), 0, 0 };
        if (cookie) |light_cookie| tracing.cookie = light_cookie.plane.equations;
        const sky_texture = if (environment) |found| found.texture else blank;
        mod.ObjectiveC.send(void, encoder, "setFragmentTexture:atIndex:", .{ self.interop.texture(sky_texture), @as(usize, environment_texture_slot) });
        for (0..sdl.gpu.SceneRayEnvironment.max_overlays) |index| {
            var overlay_texture = blank;
            if (environment) |found| if (index < found.overlay_count) {
                overlay_texture = found.overlays[index].texture;
                tracing.overlays[index] = found.overlays[index].equations;
            };
            mod.ObjectiveC.send(void, encoder, "setFragmentTexture:atIndex:", .{ self.interop.texture(overlay_texture), @as(usize, environment_texture_slot + 1 + index) });
        }
        const cookie_texture = if (cookie) |light_cookie| light_cookie.plane.texture else blank;
        mod.ObjectiveC.send(void, encoder, "setFragmentTexture:atIndex:", .{ self.interop.texture(cookie_texture), @as(usize, cookie_texture_slot) });
        mod.ObjectiveC.send(void, encoder, "setFragmentBytes:length:atIndex:", .{ @as(*const anyopaque, &tracing), @as(usize, @sizeOf(Tracing)), @as(usize, shapes_slot + 3) });
        for (0..reflected_texture_count) |index| {
            const texture = if (index < self.book.sampled.items.len) self.book.sampled.items[index] else blank;
            mod.ObjectiveC.send(void, encoder, "setFragmentTexture:atIndex:", .{ self.interop.texture(texture), @as(usize, reflected_texture_slot + index) });
        }
        return true;
    }

    /// Logs a frame drawn without rays for want of memory.
    ///
    /// - `failure`: why.
    /// - Returns: false, for the caller to return.
    fn notDrawn(failure: anyerror) bool {
        log.warn("scene not ray traced: {s}", .{@errorName(failure)});
        return false;
    }

    /// Whether an object answers a `BOOL` property with YES, false when it
    /// does not know the property.
    ///
    /// - `object`: the object.
    /// - `property`: the property's getter.
    /// - Returns: the property's value.
    fn answers(object: mod.Id, property: [*:0]const u8) bool {
        if (object == null) return false;
        if (mod.ObjectiveC.send(u8, object, "respondsToSelector:", .{mod.ObjectiveC.selectorNamed(property)}) == 0) return false;
        return mod.ObjectiveC.send(u8, object, property, .{}) != 0;
    }

    /// Builds this frame's structures (see `prepare`), the autorelease pool
    /// open.
    ///
    /// - `self`: the ray tracer.
    /// - `arena`: the frame's arena, for the meshes built again.
    /// - `metal_command_buffer`: the frame's `id<MTLCommandBuffer>`, no pass open.
    /// - `shapes`: the opaque shapes, at least one.
    /// - Returns: true when the structures are ready for `bind`; false (logged) when they could not be made.
    fn prepareStructures(self: *Self, arena: std.mem.Allocator, metal_command_buffer: mod.Id, shapes: []const sdl.gpu.SceneRayShape) bool {
        const descriptors = arena.alloc(InstanceDescriptor, shapes.len) catch |err| return Self.notDrawn(err);
        const places = arena.alloc(u32, shapes.len) catch |err| return Self.notDrawn(err);
        var build_encoder: mod.Id = null;
        for (shapes, descriptors, places) |shape, *descriptor, *place| {
            const structure = self.primitiveFor(arena, metal_command_buffer, &build_encoder, shape) orelse return Self.endBuilds(build_encoder, false);
            place.* = self.book.placeIndex(structure) orelse return Self.endBuilds(build_encoder, false);
            descriptor.* = .{
                .transformation_matrix = Self.packedTransform(shape.world),
                .options = instance_options,
                .mask = (if (shape.reflected) reflection_mask else 0) | (if (shape.casts_shadows) shadow_mask else 0),
                .intersection_function_table_offset = 0,
                .acceleration_structure_index = place.*,
            };
        }
        // The instance structure is built in an encoder after the primitive
        // ones', so Metal orders it after them.
        _ = Self.endBuilds(build_encoder, true);
        if (!self.layOutTriangles()) return false;
        const set_index = self.takeSet() orelse return false;
        if (!self.patchTriangles(metal_command_buffer, set_index)) return false;
        self.surfaces = self.makeSurfaces(arena, shapes, places, set_index);
        if (self.surfaces == null) return false;
        // With no mesh structure built this frame (by this scene or an
        // earlier one), the instance structure depends on nothing SDL's
        // command buffer does: built in a command buffer of its own on SDL's
        // queue, committed now, it runs before the whole frame instead of
        // stalling the scene's pass in its middle.
        const early_command_buffer = if (!self.built_this_frame) mod.ObjectiveC.send(mod.Id, mod.ObjectiveC.send(mod.Id, metal_command_buffer, "commandQueue", .{}), "commandBuffer", .{}) else null;
        self.instance_structure = self.buildInstances(if (early_command_buffer != null) early_command_buffer else metal_command_buffer, descriptors, set_index);
        if (early_command_buffer != null) mod.ObjectiveC.send(void, early_command_buffer, "commit", .{});
        return self.instance_structure != null;
    }

    /// A mesh's primitive structure: the one kept by its key, else a
    /// deforming mesh's earlier generation refitted, else one built on
    /// `build_encoder` (an acceleration structure encoder opened on first
    /// need) with its triangles' normals, the mesh's earlier generations
    /// not placed this frame then retired.
    ///
    /// - `self`: the ray tracer.
    /// - `arena`: the frame's arena, for a geometry other than a mesh built again.
    /// - `metal_command_buffer`: the `id<MTLCommandBuffer>`.
    /// - `build_encoder`: the open build encoder, or null until one is needed.
    /// - `shape`: the shape whose mesh it is.
    /// - Returns: the structure, or null when it could not be made (logged).
    fn primitiveFor(self: *Self, arena: std.mem.Allocator, metal_command_buffer: mod.Id, build_encoder: *mod.Id, shape: sdl.gpu.SceneRayShape) mod.Id {
        if (self.book.find(&self.primitives, shape.key)) |primitive| return primitive.structure;
        if (shape.deforming) if (self.refitted(metal_command_buffer, build_encoder, shape)) |structure| return structure;
        const triangles = self.book.triangleNormals(arena, shape.geometry) orelse return null;
        const descriptor = self.primitiveDescriptor(shape);
        if (build_encoder.* == null) build_encoder.* = mod.ObjectiveC.send(mod.Id, metal_command_buffer, "accelerationStructureCommandEncoder", .{});
        self.built_this_frame = true;
        const structure = self.build(build_encoder.*, descriptor) orelse {
            self.allocator.free(triangles);
            return null;
        };
        const primitive: Book.Primitive = .{ .key = shape.key, .structure = structure, .resources = .{}, .triangles = triangles, .used_in = self.book.frame_number, .source = shape.source, .deforming = shape.deforming };
        if (self.book.add(&self.primitives, primitive) == null) {
            // Built already: released once its build is surely done.
            self.allocator.free(triangles);
            self.retire(structure);
            return null;
        }
        var cursor: usize = 0;
        while (self.book.takeOlderGeneration(&self.primitives, shape.source, &cursor)) |older_primitive| self.retirePrimitive(older_primitive);
        return structure;
    }

    /// A deforming mesh's new generation: its earlier generation's structure
    /// (the same arrays and triangle count, built to be refitted, not placed
    /// yet this frame) refitted in place from the new vertices on
    /// `build_encoder` with its own refit scratch, its triangles' normals
    /// written anew from the mesh's arrays and listed for `patchTriangles`.
    ///
    /// - `self`: the ray tracer.
    /// - `metal_command_buffer`: the `id<MTLCommandBuffer>`.
    /// - `build_encoder`: the open build encoder, or null until one is needed.
    /// - `shape`: the shape whose mesh it is.
    /// - Returns: the refitted structure, or null when there is none to refit (or it could not be: built anew instead).
    fn refitted(self: *Self, metal_command_buffer: mod.Id, build_encoder: *mod.Id, shape: sdl.gpu.SceneRayShape) mod.Id {
        const mesh = switch (shape.geometry) {
            .mesh => |mesh| mesh,
            else => return null,
        };
        const primitive = self.book.deformingOf(&self.primitives, shape.source) orelse return null;
        if (mesh.indices.len != primitive.triangles.len * 3 or shape.index_count != mesh.indices.len) return null;
        // Checked before the refit is encoded, so its normals are sure to follow it.
        mesh.validate() catch |err| {
            log.warn("deforming mesh not refitted: {s}", .{@errorName(err)});
            return null;
        };
        self.patched.append(self.allocator, primitive.structure) catch |err| {
            log.warn("deforming mesh built anew: {s}", .{@errorName(err)});
            return null;
        };
        const descriptor = self.primitiveDescriptor(shape);
        const sizes = mod.ObjectiveC.send(AccelerationStructureSizes, self.device, "accelerationStructureSizesWithDescriptor:", .{descriptor});
        if (!self.grown(&primitive.resources.buffer, &primitive.resources.size, sizes.refit_scratch_buffer_size, .privateBuffer, "refit scratch buffer")) {
            _ = self.patched.pop();
            return null;
        }
        if (build_encoder.* == null) build_encoder.* = mod.ObjectiveC.send(mod.Id, metal_command_buffer, "accelerationStructureCommandEncoder", .{});
        if (build_encoder.* == null) {
            _ = self.patched.pop();
            log.warn("deforming mesh built anew: no acceleration structure encoder", .{});
            return null;
        }
        if (!self.book.rekey(&self.primitives, primitive, shape.key)) {
            _ = self.patched.pop();
            return null;
        }
        // Refitted in place: Metal orders it after the frames still reading
        // it, and after the last refit using the same scratch.
        mod.ObjectiveC.send(void, build_encoder.*, "refitAccelerationStructure:descriptor:destination:scratchBuffer:scratchBufferOffset:", .{ primitive.structure, descriptor, primitive.structure, primitive.resources.buffer, @as(usize, 0) });
        self.built_this_frame = true;
        // Validated above, and as many triangles: it cannot fail.
        _ = sdl.gpu.SceneHitTriangle.fromMesh(mesh, primitive.triangles);
        primitive.used_in = self.book.frame_number;
        return primitive.structure;
    }

    /// What a mesh's primitive structure is built (or refitted) from: its
    /// SDL buffers' triangles, opaque, built to be refitted when it deforms.
    ///
    /// - `self`: the ray tracer.
    /// - `shape`: the shape whose mesh it is.
    /// - Returns: the `MTLPrimitiveAccelerationStructureDescriptor`, autoreleased.
    fn primitiveDescriptor(self: *Self, shape: sdl.gpu.SceneRayShape) mod.Id {
        const geometry = mod.ObjectiveC.send(mod.Id, mod.ObjectiveC.class("MTLAccelerationStructureTriangleGeometryDescriptor"), "descriptor", .{});
        mod.ObjectiveC.send(void, geometry, "setVertexBuffer:", .{self.interop.buffer(shape.vertex_buffer)});
        mod.ObjectiveC.send(void, geometry, "setVertexBufferOffset:", .{@as(usize, @offsetOf(scenes.SceneVertex, "position"))});
        mod.ObjectiveC.send(void, geometry, "setVertexStride:", .{@as(usize, @sizeOf(scenes.SceneVertex))});
        mod.ObjectiveC.send(void, geometry, "setIndexBuffer:", .{self.interop.buffer(shape.index_buffer)});
        mod.ObjectiveC.send(void, geometry, "setIndexType:", .{index_type_uint32});
        mod.ObjectiveC.send(void, geometry, "setTriangleCount:", .{@as(usize, shape.index_count / 3)});
        mod.ObjectiveC.send(void, geometry, "setOpaque:", .{@as(u8, 1)});
        const descriptor = mod.ObjectiveC.send(mod.Id, mod.ObjectiveC.class("MTLPrimitiveAccelerationStructureDescriptor"), "descriptor", .{});
        mod.ObjectiveC.send(void, descriptor, "setGeometryDescriptors:", .{Self.array(&.{geometry})});
        if (shape.deforming) mod.ObjectiveC.send(void, descriptor, "setUsage:", .{usage_refit});
        return descriptor;
    }

    /// Ends a build encoder, if one was opened.
    ///
    /// - `build_encoder`: the encoder, or null.
    /// - `result`: what the caller returns.
    /// - Returns: `result`.
    fn endBuilds(build_encoder: mod.Id, result: bool) bool {
        if (build_encoder != null) mod.ObjectiveC.send(void, build_encoder, "endEncoding", .{});
        return result;
    }

    /// Makes sure `triangles` holds the normals of this frame's placed
    /// meshes, in their order: kept while the book says they are laid out
    /// (`SceneRayBook.laidOut`), else laid out again in a new buffer (the
    /// old one retired).
    ///
    /// - `self`: the ray tracer.
    /// - Returns: false (logged) when the buffer could not be made.
    fn layOutTriangles(self: *Self) bool {
        if (self.book.laidOut(self.triangles != null)) return true;
        const count = self.book.measureLayout(&self.primitives) orelse return false;
        const buffer = mod.ObjectiveC.send(mod.Id, self.device, "newBufferWithLength:options:", .{ @max(count, 1) * @sizeOf(sdl.gpu.SceneHitTriangle), storage_shared });
        if (buffer == null) {
            log.warn("scene not ray traced: no triangle buffer", .{});
            return false;
        }
        const contents: [*]sdl.gpu.SceneHitTriangle = @ptrCast(@alignCast(mod.ObjectiveC.send(?*anyopaque, buffer, "contents", .{}).?));
        self.book.copyLayout(&self.primitives, contents);
        if (self.triangles != null) self.retire(self.triangles);
        self.triangles = buffer;
        // Laid out from the refitted meshes' new normals already.
        self.patched.clearRetainingCapacity();
        return true;
    }

    /// Copies the refitted meshes' new normals into the laid-out `triangles`
    /// on SDL's command buffer, a blit from the frame set's staging buffer
    /// (used again once the frame is surely done, grown as needed), so Metal
    /// orders the copy after the frames still reading the old ones and
    /// before this frame's pass.
    ///
    /// - `self`: the ray tracer.
    /// - `metal_command_buffer`: the `id<MTLCommandBuffer>`.
    /// - `set_index`: the frame set's index (`takeSet`).
    /// - Returns: false (logged) when the copy could not be made.
    fn patchTriangles(self: *Self, metal_command_buffer: mod.Id, set_index: usize) bool {
        if (self.patched.items.len == 0) return true;
        var length: usize = 0;
        for (self.patched.items) |structure| {
            const primitive = self.book.primitiveOf(&self.primitives, structure) orelse return false;
            length += primitive.triangles.len * @sizeOf(sdl.gpu.SceneHitTriangle);
        }
        const frame_set = &self.sets.items[set_index];
        if (!self.grown(&frame_set.staging, &frame_set.staging_capacity, length, .sharedBuffer, "staging buffer")) return false;
        const contents: [*]u8 = @ptrCast(mod.ObjectiveC.send(?*anyopaque, frame_set.staging, "contents", .{}).?);
        const blit_encoder = mod.ObjectiveC.send(mod.Id, metal_command_buffer, "blitCommandEncoder", .{});
        if (blit_encoder == null) {
            log.warn("scene not ray traced: no blit encoder", .{});
            return false;
        }
        defer mod.ObjectiveC.send(void, blit_encoder, "endEncoding", .{});
        var offset: usize = 0;
        for (self.patched.items) |structure| {
            // Laid out (`layOutTriangles`): a placed structure's place is its place in the layout.
            const place = self.book.place_of.get(structure) orelse continue;
            // Every patched structure was found above.
            const primitive = self.book.primitiveOf(&self.primitives, structure) orelse continue;
            const bytes = std.mem.sliceAsBytes(primitive.triangles);
            if (bytes.len == 0) continue;
            @memcpy(contents[offset..][0..bytes.len], bytes);
            const destination = @as(usize, self.book.first_triangles.items[place]) * @sizeOf(sdl.gpu.SceneHitTriangle);
            mod.ObjectiveC.send(void, blit_encoder, "copyFromBuffer:sourceOffset:toBuffer:destinationOffset:size:", .{ frame_set.staging, offset, self.triangles, destination, bytes.len });
            offset += bytes.len;
        }
        self.patched.clearRetainingCapacity();
        return true;
    }

    /// This frame's instances' surfaces, in the shapes' order, in the
    /// frame set's surface buffer.
    ///
    /// - `self`: the ray tracer.
    /// - `arena`: the frame's arena.
    /// - `shapes`: the shapes.
    /// - `places`: each shape's mesh's index among the placed ones.
    /// - `set_index`: the frame set's index (`takeSet`).
    /// - Returns: the buffer, or null when it could not be made (logged).
    fn makeSurfaces(self: *Self, arena: std.mem.Allocator, shapes: []const sdl.gpu.SceneRayShape, places: []const u32, set_index: usize) mod.Id {
        const hit_instances = arena.alloc(HitInstance, shapes.len) catch |err| {
            log.warn("scene not ray traced: {s}", .{@errorName(err)});
            return null;
        };
        for (hit_instances, shapes, places) |*hit_instance, shape, place| {
            const surface = self.book.surface(shape, place);
            hit_instance.* = .{
                .normal_matrix = surface.normal_matrix,
                .color = surface.color,
                .first_triangle = surface.first_triangle,
                .shininess = surface.shininess,
                .texture = surface.texture,
                .emission = surface.emission,
                .glow = .{ surface.emission_strength, surface.indirect, surface.roughness, 0 },
            };
        }
        const frame_set = &self.sets.items[set_index];
        return self.fill(&frame_set.surfaces, &frame_set.surfaces_capacity, std.mem.sliceAsBytes(hit_instances), "surface buffer");
    }

    /// Builds this frame's instance structure from its instances, in an
    /// encoder of its own, into the frame set's structure with its scratch
    /// buffer (each made larger first when this frame needs more).
    ///
    /// - `self`: the ray tracer.
    /// - `metal_command_buffer`: the `id<MTLCommandBuffer>`.
    /// - `descriptors`: one instance per shape.
    /// - `set_index`: the frame set's index (`takeSet`).
    /// - Returns: the structure, or null when it could not be made (logged).
    fn buildInstances(self: *Self, metal_command_buffer: mod.Id, descriptors: []const InstanceDescriptor, set_index: usize) mod.Id {
        const frame_set = &self.sets.items[set_index];
        const buffer = self.fill(&frame_set.instances, &frame_set.instances_capacity, std.mem.sliceAsBytes(descriptors), "instance buffer");
        if (buffer == null) return null;
        const descriptor = mod.ObjectiveC.send(mod.Id, mod.ObjectiveC.class("MTLInstanceAccelerationStructureDescriptor"), "descriptor", .{});
        mod.ObjectiveC.send(void, descriptor, "setInstancedAccelerationStructures:", .{Self.array(self.book.placed.items)});
        mod.ObjectiveC.send(void, descriptor, "setInstanceCount:", .{descriptors.len});
        mod.ObjectiveC.send(void, descriptor, "setInstanceDescriptorBuffer:", .{buffer});
        const sizes = mod.ObjectiveC.send(AccelerationStructureSizes, self.device, "accelerationStructureSizesWithDescriptor:", .{descriptor});
        if (!self.grown(&frame_set.structure, &frame_set.structure_size, sizes.acceleration_structure_size, .structure, "acceleration structure")) return null;
        if (!self.grown(&frame_set.scratch, &frame_set.scratch_capacity, sizes.build_scratch_buffer_size, .privateBuffer, "scratch buffer")) return null;
        const encoder = mod.ObjectiveC.send(mod.Id, metal_command_buffer, "accelerationStructureCommandEncoder", .{});
        if (encoder == null) {
            log.warn("scene not ray traced: no acceleration structure encoder", .{});
            return null;
        }
        mod.ObjectiveC.send(void, encoder, "buildAccelerationStructure:descriptor:scratchBuffer:scratchBufferOffset:", .{ frame_set.structure, descriptor, frame_set.scratch, @as(usize, 0) });
        mod.ObjectiveC.send(void, encoder, "endEncoding", .{});
        return frame_set.structure;
    }

    /// A frame set for this scene's frame: one no frame still in flight
    /// uses, else a new, empty one.
    ///
    /// - `self`: the ray tracer.
    /// - Returns: the set's index, or null when a new one could not be listed (logged).
    fn takeSet(self: *Self) ?usize {
        for (self.sets.items, 0..) |*frame_set, index| {
            if (frame_set.used_in + retire_frames > self.book.frame_number) continue;
            frame_set.used_in = self.book.frame_number;
            return index;
        }
        self.sets.append(self.allocator, .{ .used_in = self.book.frame_number }) catch |err| {
            log.warn("scene not ray traced: {s}", .{@errorName(err)});
            return null;
        };
        return self.sets.items.len - 1;
    }

    /// Copies `bytes` into a pooled shared buffer, made larger first when
    /// they do not fit (`grown`).
    ///
    /// - `self`: the ray tracer.
    /// - `buffer`: the pooled buffer, null until first made.
    /// - `capacity`: its length, in bytes.
    /// - `bytes`: what it is to hold.
    /// - `what`: what it is, for the log.
    /// - Returns: the buffer, or null when it could not be made (logged).
    fn fill(self: *Self, buffer: *mod.Id, capacity: *usize, bytes: []const u8, what: []const u8) mod.Id {
        if (!self.grown(buffer, capacity, bytes.len, .sharedBuffer, what)) return null;
        const contents: [*]u8 = @ptrCast(mod.ObjectiveC.send(?*anyopaque, buffer.*, "contents", .{}).?);
        @memcpy(contents[0..bytes.len], bytes);
        return buffer.*;
    }

    /// Makes sure a pooled object holds at least `needed` bytes: kept when
    /// it does, else made anew as `kind` says, the old one retired.
    ///
    /// - `self`: the ray tracer.
    /// - `object`: the pooled object, null until first made (and after a failure).
    /// - `size`: its size, in bytes (0 while it is null).
    /// - `needed`: the least size this frame needs.
    /// - `kind`: what it is made as.
    /// - `what`: what it is, for the log.
    /// - Returns: false (logged) when it could not be made.
    fn grown(self: *Self, object: *mod.Id, size: *usize, needed: usize, kind: PooledKind, what: []const u8) bool {
        if (object.* != null and size.* >= needed) return true;
        if (object.* != null) self.retire(object.*);
        size.* = 0;
        const length = switch (kind) {
            .sharedBuffer => @max(needed +| needed / 2, least_buffer_length),
            .privateBuffer => @max(needed, 16),
            .structure => needed,
        };
        object.* = switch (kind) {
            .sharedBuffer => mod.ObjectiveC.send(mod.Id, self.device, "newBufferWithLength:options:", .{ length, storage_shared }),
            .privateBuffer => mod.ObjectiveC.send(mod.Id, self.device, "newBufferWithLength:options:", .{ length, storage_private }),
            .structure => mod.ObjectiveC.send(mod.Id, self.device, "newAccelerationStructureWithSize:", .{length}),
        };
        if (object.* == null) {
            log.warn("scene not ray traced: no {s} of {d} bytes", .{ what, length });
            return false;
        }
        size.* = length;
        return true;
    }

    /// Builds a mesh's primitive acceleration structure on an encoder, with
    /// a scratch buffer kept until the frame is surely done.
    ///
    /// - `self`: the ray tracer.
    /// - `encoder`: the open `id<MTLAccelerationStructureCommandEncoder>`.
    /// - `descriptor`: what it is built from.
    /// - Returns: the structure, owned by the caller; null when it could not be made (logged).
    fn build(self: *Self, encoder: mod.Id, descriptor: mod.Id) mod.Id {
        if (encoder == null) {
            log.warn("scene not ray traced: no acceleration structure encoder", .{});
            return null;
        }
        const sizes = mod.ObjectiveC.send(AccelerationStructureSizes, self.device, "accelerationStructureSizesWithDescriptor:", .{descriptor});
        const structure = mod.ObjectiveC.send(mod.Id, self.device, "newAccelerationStructureWithSize:", .{sizes.acceleration_structure_size});
        if (structure == null) {
            log.warn("scene not ray traced: no acceleration structure of {d} bytes", .{sizes.acceleration_structure_size});
            return null;
        }
        const scratch = mod.ObjectiveC.send(mod.Id, self.device, "newBufferWithLength:options:", .{ @max(sizes.build_scratch_buffer_size, 16), storage_private });
        if (scratch == null) {
            log.warn("scene not ray traced: no scratch buffer of {d} bytes", .{sizes.build_scratch_buffer_size});
            mod.ObjectiveC.release(structure);
            return null;
        }
        mod.ObjectiveC.send(void, encoder, "buildAccelerationStructure:descriptor:scratchBuffer:scratchBufferOffset:", .{ structure, descriptor, scratch, @as(usize, 0) });
        // Retired once encoded: a retire that cannot list it releases it at once.
        self.retire(scratch);
        return structure;
    }

    /// Releases a primitive structure and its refit scratch now: no frame
    /// may still use them. Its triangles stay the caller's to free.
    ///
    /// - `primitive`: the entry.
    fn releaseObjects(primitive: Book.Primitive) void {
        mod.ObjectiveC.release(primitive.structure);
        mod.ObjectiveC.release(primitive.resources.buffer);
    }

    /// Retires a replaced primitive structure and its refit scratch,
    /// released once any frame in flight using them is surely done, and
    /// frees its triangles' normals (the laid-out triangles keep their own copy).
    ///
    /// - `self`: the ray tracer.
    /// - `primitive`: the entry, taken off the book.
    fn retirePrimitive(self: *Self, primitive: Book.Primitive) void {
        self.retire(primitive.structure);
        if (primitive.resources.buffer != null) self.retire(primitive.resources.buffer);
        self.allocator.free(primitive.triangles);
    }

    /// Keeps an object this frame made until `retire_frames` have passed; if
    /// it cannot be listed, waits for the device instead and releases it now.
    ///
    /// - `self`: the ray tracer.
    /// - `object`: the object, owned.
    fn retire(self: *Self, object: mod.Id) void {
        self.retired.append(self.allocator, .{ .object = object, .retired_in = self.book.frame_number }) catch |err| {
            log.warn("ray tracing object released early: {s}", .{@errorName(err)});
            _ = sdl_c.SDL_WaitForGPUIdle(self.interop.device);
            mod.ObjectiveC.release(object);
        };
    }

    /// An autoreleased `NSArray` of objects.
    ///
    /// - `objects`: the objects.
    /// - Returns: the array.
    fn array(objects: []const mod.Id) mod.Id {
        return mod.ObjectiveC.send(mod.Id, mod.ObjectiveC.class("NSArray"), "arrayWithObjects:count:", .{ @as([*]const mod.Id, objects.ptr), objects.len });
    }

    /// A column-major transform as Metal's `MTLPackedFloat4x3`: its four
    /// columns' first three rows (the last row of an affine transform is
    /// 0, 0, 0, 1).
    ///
    /// - `world`: the transform.
    /// - Returns: the packed columns.
    fn packedTransform(world: scenes.Mat4) [4][3]f32 {
        var columns: [4][3]f32 = undefined;
        for (&columns, world.columns) |*column, world_column| column.* = .{ world_column.x, world_column.y, world_column.z };
        return columns;
    }
};

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
}

test "the instance and surface records have the shader's layout, and a transform packs by columns" {
    try std.testing.expectEqual(@as(usize, 64), @sizeOf(InstanceDescriptor));
    try std.testing.expectEqual(@as(usize, 48), @offsetOf(InstanceDescriptor, "options"));
    try std.testing.expectEqual(@as(usize, 24), @sizeOf(AccelerationStructureSizes));
    try std.testing.expectEqual(@as(usize, 96), @sizeOf(HitInstance));
    // `SceneTracing`'s layout, as the shader reads it through `setFragmentBytes`.
    try std.testing.expectEqual(@as(usize, 288), @sizeOf(Tracing));
    try std.testing.expectEqual(@as(usize, 48), @offsetOf(Tracing, "cookie"));
    try std.testing.expectEqual(@as(usize, 96), @offsetOf(Tracing, "overlays"));
    try std.testing.expectEqual(@as(usize, 64), @offsetOf(HitInstance, "first_triangle"));
    try std.testing.expectEqual(@as(usize, 72), @offsetOf(HitInstance, "texture"));
    try std.testing.expectEqual(@as(usize, 76), @offsetOf(HitInstance, "emission"));
    try std.testing.expectEqual(@as(usize, 80), @offsetOf(HitInstance, "glow"));
    const moved = scenes.Mat4.translation(scenes.Vec3.init(1, 2, 3));
    const columns = MetalSceneRayTracer.packedTransform(moved);
    try std.testing.expectEqualSlices(f32, &.{ 1, 2, 3 }, &columns[3]);
    try std.testing.expectEqualSlices(f32, &.{ 1, 0, 0 }, &columns[0]);
}

test "a mesh whose arrays change every frame keeps one structure, and a deforming one its structure and refit scratch" {
    if (comptime sdl.os_tag != .macos) return error.SkipZigTest;
    if (!sdl_c.SDL_Init(sdl_c.SDL_INIT_VIDEO)) return error.SkipZigTest;
    defer sdl_c.SDL_Quit();
    var gpu = sdl.gpu.Gpu.init(std.testing.allocator, null) orelse return error.SkipZigTest;
    defer gpu.deinit();
    if (!MetalSceneRayTracer.supported(gpu.device)) return error.SkipZigTest;
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    var scene = try scenes.Scene.init(std.testing.allocator);
    defer scene.deinit();
    scene.lighting_technique = .rayTraced;
    var camera = scenes.SceneNode{ .camera = .{}, .transform = .{ .position = scenes.Vec3.init(0, 3, 5) } };
    camera.lookAt(scenes.Vec3.zero, scenes.Vec3.up);
    scene.point_of_view = try scene.addChild(scene.root(), camera);
    const down = scenes.Quaternion.fromAxisAngle(scenes.Vec3.init(1, 0, 0), -std.math.pi / 2.0);
    _ = try scene.addChild(scene.root(), .{ .geometry = .{ .plane = .{ .width = 6, .height = 6 } }, .transform = .{ .position = scenes.Vec3.init(0, -1, 0), .rotation = down } });
    _ = try scene.addChild(scene.root(), .{ .light = .{}, .transform = .{ .rotation = down } });
    // Two sheets over the floor: one built anew each generation, one refitted.
    var rebuilt_positions = [_][3]f32{ .{ -1.6, 0, -0.5 }, .{ -1.6, 0, 0.5 }, .{ -0.4, 0, 0.5 }, .{ -0.4, 0, -0.5 } };
    var deformed_positions = [_][3]f32{ .{ 0.4, 0, -0.5 }, .{ 0.4, 0, 0.5 }, .{ 1.6, 0, 0.5 }, .{ 1.6, 0, -0.5 } };
    const normals = [_][3]f32{ .{ 0, 1, 0 }, .{ 0, 1, 0 }, .{ 0, 1, 0 }, .{ 0, 1, 0 } };
    const indices = [_]u32{ 0, 1, 2, 0, 2, 3 };
    const rebuilt = try scene.addChild(scene.root(), .{ .geometry = .{ .mesh = .{ .positions = &rebuilt_positions, .normals = &normals, .indices = &indices } } });
    const deformed = try scene.addChild(scene.root(), .{ .geometry = .{ .mesh = .{ .positions = &deformed_positions, .normals = &normals, .indices = &indices, .deforming = true } } });
    const whole = renderer.Rect{ .x = 0, .y = 0, .width = 32, .height = 32 };
    const commands = [_]renderer.DrawCommand{.{ .scene = .{ .rect = whole, .scene = &scene, .ground = renderer.Color.black, .ink = renderer.Color.black } }};
    var refitted: mod.Id = null;
    var scratch: mod.Id = null;
    for (0..8) |frame| {
        for ([_]scenes.SceneNodeId{ rebuilt, deformed }) |sheet| switch (scene.node(sheet).?.geometry.?) {
            .mesh => |*mesh| mesh.generation += 1,
            else => unreachable,
        };
        for (&rebuilt_positions, &deformed_positions) |*rebuilt_position, *deformed_position| {
            rebuilt_position[1] = 0.05 * @as(f32, @floatFromInt(frame));
            deformed_position[1] = rebuilt_position[1];
        }
        const pixels = gpu.renderToRgba(arena.allocator(), &commands, renderer.Color.black, 32, 32) orelse return error.SkipZigTest;
        std.testing.allocator.free(pixels);
        const ray_tracer: *MetalSceneRayTracer = &gpu.scene_renderer.?.ray_tracer.?;
        // The floor and each sheet's newest generation, the earlier ones retired.
        try std.testing.expectEqual(@as(usize, 3), ray_tracer.primitives.items.len);
        const sheet = for (ray_tracer.primitives.items) |primitive| {
            if (primitive.deforming) break primitive;
        } else return error.TestExpectedEqual;
        if (frame == 1) {
            refitted = sheet.structure;
            scratch = sheet.resources.buffer;
            try std.testing.expect(scratch != null);
        } else if (frame > 1) {
            try std.testing.expectEqual(refitted, sheet.structure);
            try std.testing.expectEqual(scratch, sheet.resources.buffer);
        }
        // Released as frames pass: what each frame retires stays bounded.
        try std.testing.expect(ray_tracer.retired.items.len <= 8 * MetalSceneRayTracer.retire_frames);
    }
}
