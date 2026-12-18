//! The Vulkan ray tracing behind a scene's `SceneLightingTechnique.rayTraced`
//! shadows and reflections, on SDL_GPU's own device and command buffers
//! (`VulkanInterop`), as `MetalSceneRayTracer` does it on Metal: a bottom-level
//! acceleration structure per mesh, built once from the mesh's vertices and
//! indices (uploaded to one buffer of their own, since SDL's lack the usage
//! a build reads, and retired once the build is recorded: a structure is
//! never refitted) and kept by its key with its triangles' vertex normals until it
//! goes unused or a newer generation of the same arrays replaces it (retired
//! then, once no frame in flight reads it, so a mesh changing every frame
//! keeps one), and each frame a top-level structure placing the opaque
//! shapes, which the traced fragment shader (`scene_traced.frag`) meets ray
//! queries against: shadow rays see only the shapes that cast shadows
//! (instance mask bit 0), reflection rays every opaque shape (bit 1), shaded
//! from each instance's surface and its triangle's normals and texture
//! coordinates. A frame's first `reflected_texture_count` textures are sampled
//! where a reflection meets them; past them a texture shows as its average.
//! The bookkeeping (structures by key, by structure and by source, the
//! frame's placed structures, the layout, the tints) is `SceneRayBook`'s,
//! shared with `MetalSceneRayTracer`.
//!
//! A frame builds its structures on SDL's command buffer between its passes
//! (`prepare`, no pass open), with a barrier between the meshes' builds and
//! the top-level one and another before the fragment shader reads it. SDL_GPU
//! binds no acceleration structure, so `bind` hands the top-level structure,
//! the surfaces and the triangles to the shader by GPU address in a uniform
//! block (slot 2) and the textures in the sampler slots after the base
//! texture. What a scene's frame needs for itself (its structure, scratch,
//! instance and surface buffers, and the scratch its meshes' builds share)
//! comes from a pool of `FrameSet`s, each used
//! again once the frame that used it is surely done (past any frame still in
//! flight); what a frame replaces is retired and freed as late.
//!
//! Only where SDL is built with `vulkan_interop.c` (`has_vulkan_interop`),
//! on SDL's Vulkan driver, on a device that interop made able to trace rays.

const std = @import("std");
const log = std.log.scoped(.ziggui_vulkan_scene_ray_tracer);
const mod = @import("module.zig");
const sdl = @import("../module.zig");
const scenes = @import("scenes");
const sdl_c = @import("sdl_c");
const vulkan_c = @import("vulkan_c");

/// An instance's surface, as `SceneHitInstance` in the shader (std430).
const HitInstance = extern struct {
    const Self = @This();

    /// The normal matrix's first three columns (w unused).
    normal_matrix: [3][4]f32,
    /// The color, linear (its texture's average in when `texture` is -1), and the highlight's brightness in w.
    color: [4]f32,
    /// Where its mesh's triangles start among the laid-out ones.
    first_triangle: u32,
    /// The highlight's Blinn-Phong exponent.
    shininess: f32,
    /// Which reflected texture it samples, -1 for none.
    texture: i32,
    /// How much of its color it gives off itself (`SceneMaterial.emissionShare`).
    emission: f32 = 0,
    /// The share of the ambient light and of the lights that cast no shadow
    /// it receives (`SceneMaterial.indirectShare`), so a reflected room's
    /// wall is as dark as one seen.
    indirect: f32 = 1,
    /// Padding to the shader's stride (std430 rounds the struct to 16 bytes).
    unused: [3]f32 = .{ 0, 0, 0 },
};

/// What the traced shader reads at uniform slot 2, as `SceneTracing` (std140:
/// each address a `uvec2`, low word first).
const Tracing = extern struct {
    const Self = @This();

    /// The sky, linear (w unused).
    sky: [4]f32,
    /// The top-level acceleration structure's address.
    shapes: u64,
    /// The instances' surfaces' address.
    instances: u64,
    /// The laid-out triangles' address.
    triangles: u64,
    /// Padding to a whole vec4.
    unused: u64 = 0,
};

/// One instance of a top-level structure, as Vulkan's
/// `VkAccelerationStructureInstanceKHR` (whose bit fields translate-c cannot
/// carry): a row-major 3×4 transform, then the custom index and mask, the
/// binding table offset and flags, and the bottom-level structure's address.
const InstanceRecord = extern struct {
    const Self = @This();

    /// The transform's three rows.
    transform: [3][4]f32,
    /// The custom index (low 24 bits, unused) and the mask (high 8).
    custom_index_and_mask: u32,
    /// The binding table offset (low 24 bits, unused) and the flags (high 8).
    offset_and_flags: u32,
    /// The bottom-level structure's device address.
    structure: u64,
};

/// What a bottom-level structure keeps beside it (`SceneRayPrimitive.resources`).
const StructureStorage = struct {
    const Self = @This();

    /// The structure's device address, which instances name.
    address: u64,
    /// The buffer holding it. The vertices and indices it was built from are
    /// not kept: a structure is never refitted, so they are retired once its
    /// build is recorded.
    storage: mod.VulkanBuffer,
};

/// What a frame made or replaced, freed once that frame is surely done.
const RetiredObject = struct {
    const Self = @This();

    /// A buffer, or null.
    buffer: ?mod.VulkanBuffer = null,
    /// An acceleration structure, or null.
    structure: vulkan_c.VkAccelerationStructureKHR = null,
    /// The frame it was retired in.
    retired_in: u64,
};

/// What one scene's frame needs for itself: its top-level structure and the
/// buffers it is built and read from, used again by a later frame once this
/// one is surely done, and grown when a frame needs more.
const FrameSet = struct {
    const Self = @This();

    /// The instances (`InstanceRecord`), shared.
    instances: ?mod.VulkanBuffer = null,
    /// The instances' surfaces (`HitInstance`), shared.
    surfaces: ?mod.VulkanBuffer = null,
    /// The buffer holding `structure`, private.
    storage: ?mod.VulkanBuffer = null,
    /// The top-level structure, over the whole of `storage`.
    structure: vulkan_c.VkAccelerationStructureKHR = null,
    /// Its device address.
    address: u64 = 0,
    /// The buffer `structure` is built with, private.
    scratch: ?mod.VulkanBuffer = null,
    /// The buffer the bottom-level structures this set's frame builds share
    /// for scratch, each in a part of its own, private; kept while frames
    /// taking the set go on building meshes, retired by one that builds none.
    mesh_scratch: ?mod.VulkanBuffer = null,
    /// How much of `mesh_scratch` this set's frame has handed out, in bytes.
    mesh_scratch_used: usize = 0,
    /// The frame that last used it.
    used_in: u64,

    /// Frees its structure and buffers. The GPU must be done with them.
    ///
    /// - `self`: the set.
    /// - `interop`: the device they were made on.
    fn deinit(self: *Self, interop: *mod.VulkanInterop) void {
        if (self.structure != null) interop.functions.vkDestroyAccelerationStructureKHR.?(interop.vulkan_device, self.structure, null);
        if (self.storage) |buffer| interop.releaseBuffer(buffer);
        if (self.instances) |buffer| interop.releaseBuffer(buffer);
        if (self.surfaces) |buffer| interop.releaseBuffer(buffer);
        if (self.scratch) |buffer| interop.releaseBuffer(buffer);
        if (self.mesh_scratch) |buffer| interop.releaseBuffer(buffer);
    }
};

/// Builds and binds the opaque shapes' acceleration structures of each
/// ray-traced scene's frame on SDL's Vulkan device (see the file's header).
pub const VulkanSceneRayTracer = struct {
    const Self = @This();

    /// The bookkeeping both tracers share, over `VkAccelerationStructureKHR`
    /// with each structure's storage beside it.
    const Book = mod.SceneRayBook(vulkan_c.VkAccelerationStructureKHR, StructureStorage);

    /// How many textures reflections sample (the shader's `reflected0` to `reflected7`, bindings 1 to 8).
    const reflected_texture_count = Book.reflected_texture_count;
    /// The uniform slot the shader reads `Tracing` at.
    const tracing_slot = 2;
    /// The instance mask bit shadow rays test (`shadow_mask` in the shader).
    const shadow_mask: u32 = 1;
    /// The instance mask bit reflection rays test (`reflection_mask`).
    const reflection_mask: u32 = 2;
    /// Frames a frame's own objects are kept before they are freed or used
    /// again: past the frames SDL lets be in flight.
    pub const retire_frames = 4;
    /// Whether `bind` reads a light's cookie and the scene's environment:
    /// not yet (Metal only), so they are never uploaded for it.
    pub const reads_planes = false;
    /// The most objects `prepare` retires for each shape: a new mesh's
    /// vertex and index buffer, the mesh scratch it outgrew, its structure
    /// and storage should it not be kept, and the earlier generation it
    /// replaces (4), with room to spare. A further earlier generation is
    /// retired only when room for it can be made, else left to go idle.
    const retires_per_shape = 5;
    /// The most objects `prepare` retires once a call: the old triangle
    /// buffer, the surface and instance buffers outgrown, the top-level
    /// structure's storage and scratch outgrown, and the mesh scratch of a
    /// frame that built nothing (6), with room to spare.
    const retires_per_call = 8;
    /// The least a pooled shared buffer is made, in bytes, so small scenes never grow one.
    const least_buffer_length = 4096;
    /// `VK_GEOMETRY_INSTANCE_TRIANGLE_FACING_CULL_DISABLE_BIT_KHR` and
    /// `VK_GEOMETRY_INSTANCE_FORCE_OPAQUE_BIT_KHR`: both faces meet a ray,
    /// and every hit is final.
    const instance_flags: u32 = vulkan_c.VK_GEOMETRY_INSTANCE_TRIANGLE_FACING_CULL_DISABLE_BIT_KHR | vulkan_c.VK_GEOMETRY_INSTANCE_FORCE_OPAQUE_BIT_KHR;
    /// What a build reads its vertices, indices and instances from.
    const input_usage = vulkan_c.VK_BUFFER_USAGE_ACCELERATION_STRUCTURE_BUILD_INPUT_READ_ONLY_BIT_KHR;
    /// What a structure is held in.
    const storage_usage = vulkan_c.VK_BUFFER_USAGE_ACCELERATION_STRUCTURE_STORAGE_BIT_KHR;
    /// What a build's scratch, and what the shader reads by address, are.
    const storage_buffer_usage = vulkan_c.VK_BUFFER_USAGE_STORAGE_BUFFER_BIT;

    /// Owns the lists.
    allocator: std.mem.Allocator,
    /// SDL_GPU's Vulkan device and its functions.
    interop: mod.VulkanInterop,
    /// The meshes' bottom-level structures, with their triangles' normals (the book's to find and change).
    primitives: std.ArrayList(Book.Primitive) = .empty,
    /// The kept structures' maps, this frame's placed structures and sampled
    /// textures, the triangles' layout and the textures' average colors.
    book: Book,
    /// What frames made or replaced, waiting to be freed.
    retired: std.ArrayList(RetiredObject) = .empty,
    /// The scenes' frames' own structures and buffers, used again once done.
    sets: std.ArrayList(FrameSet) = .empty,
    /// Every laid-out mesh's triangles (the book's `layout`), one shared buffer; null until a frame needs it.
    triangles: ?mod.VulkanBuffer = null,
    /// This frame's top-level structure, null until `prepare` builds one.
    instance_structure: vulkan_c.VkAccelerationStructureKHR = null,
    /// Its device address.
    instance_structure_address: u64 = 0,
    /// This frame's instances' surfaces, null until `prepare` makes them.
    surfaces: ?mod.VulkanBuffer = null,

    /// A ray tracer on a device that supports one.
    ///
    /// - `allocator`: owns its lists.
    /// - `device`: the SDL_GPU device.
    /// - Returns: the ray tracer, or null where `supported` is false or its functions are missing (logged).
    pub fn init(allocator: std.mem.Allocator, device: *sdl_c.SDL_GPUDevice) ?Self {
        log.debug("{s}:{d} :: {s}", .{ @src().file, @src().line, @src().fn_name });
        if (comptime !sdl.has_vulkan_interop) return null;
        const interop = mod.VulkanInterop.init(device) orelse return null;
        const self = Self{ .allocator = allocator, .interop = interop, .book = Book.init(allocator) };
        return self;
    }

    /// Frees every structure and buffer it holds, once the device is idle.
    ///
    /// - `self`: the ray tracer.
    pub fn deinit(self: *Self) void {
        if (comptime !sdl.has_vulkan_interop) return;
        _ = sdl_c.SDL_WaitForGPUIdle(self.interop.device);
        for (self.primitives.items) |primitive| self.releaseObjects(primitive);
        self.book.deinit(&self.primitives);
        for (self.retired.items) |retired_object| self.free(retired_object);
        self.retired.deinit(self.allocator);
        for (self.sets.items) |*frame_set| frame_set.deinit(&self.interop);
        self.sets.deinit(self.allocator);
        if (self.triangles) |buffer| self.interop.releaseBuffer(buffer);
    }

    /// Whether a device traces a scene's rays: SDL built with
    /// `vulkan_interop.c`, the Vulkan driver, and a device it made able to.
    ///
    /// - `device`: an SDL_GPU device.
    /// - Returns: true when `init` can make a ray tracer for it.
    pub fn supported(device: *sdl_c.SDL_GPUDevice) bool {
        if (comptime !sdl.has_vulkan_interop) return false;
        return mod.VulkanInterop.tracesRays(device);
    }

    /// Starts a frame: what this frame's predecessors retired is freed once
    /// `retire_frames` have passed, and a bottom-level structure, tint or
    /// frame set unused for `SceneRayBook.idle_frames` is freed.
    ///
    /// - `self`: the ray tracer.
    /// - `frame_number`: the frame now drawn (`SceneRenderer`'s count).
    pub fn nextFrame(self: *Self, frame_number: u64) void {
        if (comptime !sdl.has_vulkan_interop) return;
        self.book.nextFrame(frame_number);
        self.instance_structure = null;
        self.instance_structure_address = 0;
        self.surfaces = null;
        var index: usize = 0;
        while (index < self.retired.items.len) {
            const retired_object = self.retired.items[index];
            if (retired_object.retired_in + retire_frames > frame_number) {
                index += 1;
                continue;
            }
            self.free(retired_object);
            _ = self.retired.swapRemove(index);
        }
        var cursor: usize = 0;
        while (self.book.takeIdle(&self.primitives, &cursor)) |primitive| {
            // The laid-out triangles hold its normals: they go too, laid
            // out again when a frame next needs them. Unused this long, no
            // frame in flight reads it.
            if (self.triangles) |buffer| self.retire(.{ .buffer = buffer, .retired_in = frame_number });
            self.triangles = null;
            self.releaseObjects(primitive);
            self.allocator.free(primitive.triangles);
        }
        index = 0;
        while (index < self.sets.items.len) {
            if (self.sets.items[index].used_in + Book.idle_frames >= frame_number) {
                index += 1;
                continue;
            }
            self.sets.items[index].deinit(&self.interop);
            _ = self.sets.swapRemove(index);
        }
    }

    /// Builds this frame's structures on SDL's command buffer, no pass open:
    /// the bottom-level structure of each mesh that has none yet, the
    /// shapes' surfaces, and the top-level structure placing every shape,
    /// with the barriers that order them before the fragment shader.
    ///
    /// - `self`: the ray tracer.
    /// - `arena`: the frame's arena, for the meshes built again.
    /// - `command_buffer`: the frame's command buffer, no pass open.
    /// - `shapes`: the opaque shapes, at least one.
    /// - Returns: true when the structures are ready for `bind`; false (logged) when they could not be made, so the frame draws shadow maps.
    pub fn prepare(self: *Self, arena: std.mem.Allocator, command_buffer: *sdl_c.SDL_GPUCommandBuffer, shapes: []const mod.SceneRayShape) bool {
        if (comptime !sdl.has_vulkan_interop) return false;
        if (shapes.len == 0) return false;
        const vulkan_command_buffer = self.interop.commandBuffer(command_buffer);
        if (vulkan_command_buffer == null) {
            log.warn("scene not ray traced: a pass is open on the command buffer", .{});
            return false;
        }
        // Room on the retired list for everything this call may retire, made
        // before anything is recorded: an entry that could not be listed would
        // be freed at once, while commands recorded into this frame's command
        // buffer, not yet submitted, still use it.
        self.retired.ensureUnusedCapacity(self.allocator, shapes.len * retires_per_shape + retires_per_call) catch |err| return Self.notDrawn(err);
        const records = arena.alloc(InstanceRecord, shapes.len) catch |err| return Self.notDrawn(err);
        const places = arena.alloc(u32, shapes.len) catch |err| return Self.notDrawn(err);
        // Taken before the meshes: their builds share its mesh scratch.
        const set_index = self.takeSet() orelse return false;
        var built = false;
        for (shapes, records, places) |shape, *record, *place| {
            const primitive = self.primitiveFor(arena, vulkan_command_buffer, &self.sets.items[set_index], shape, &built) orelse return self.abandonBuilds(vulkan_command_buffer, built);
            place.* = self.book.placeIndex(primitive.structure) orelse return self.abandonBuilds(vulkan_command_buffer, built);
            const mask = (if (shape.reflected) reflection_mask else 0) | (if (shape.casts_shadows) shadow_mask else 0);
            record.* = .{
                .transform = Self.rowTransform(shape.world),
                .custom_index_and_mask = mask << 24,
                .offset_and_flags = instance_flags << 24,
                .structure = primitive.resources.address,
            };
        }
        // The top-level build reads the bottom-level structures built above.
        if (built) self.barrier(vulkan_command_buffer, vulkan_c.VK_PIPELINE_STAGE_ACCELERATION_STRUCTURE_BUILD_BIT_KHR);
        // A frame that built no mesh lets the set's mesh scratch go, so a
        // burst of new meshes holds no memory once it is over.
        if (!built) self.releaseMeshScratch(&self.sets.items[set_index]);
        if (!self.layOutTriangles()) return false;
        self.surfaces = self.makeSurfaces(arena, shapes, places, set_index);
        if (self.surfaces == null) return false;
        if (!self.buildInstances(vulkan_command_buffer, records, set_index)) return false;
        // The fragment shader's ray queries read the top-level structure.
        self.barrier(vulkan_command_buffer, vulkan_c.VK_PIPELINE_STAGE_FRAGMENT_SHADER_BIT);
        const frame_set = &self.sets.items[set_index];
        self.instance_structure = frame_set.structure;
        self.instance_structure_address = frame_set.address;
        return true;
    }

    /// Hands this frame's structures to the lit pass: the top-level
    /// structure's, the surfaces' and the triangles' addresses and the sky
    /// in the fragment uniforms at `tracing_slot`, and the sampled textures
    /// in the sampler slots after the base texture. Call after the pass
    /// begins and before it draws.
    ///
    /// - `self`: the ray tracer.
    /// - `command_buffer`: the frame's command buffer, the lit pass open on it.
    /// - `pass`: the lit pass.
    /// - `sky`: what a reflection that meets nothing shows, linear.
    /// - `cookie`: unused: cookies apply on Metal only.
    /// - `environment`: unused: environments apply on Metal only.
    /// - `soft_rays`: unused: Vulkan's shader sends 16.
    /// - `blank`: a texture bound in the slots no texture fills.
    /// - `sampler`: what the textures are sampled with.
    /// - Returns: false when nothing was prepared.
    pub fn bind(self: *Self, command_buffer: *sdl_c.SDL_GPUCommandBuffer, pass: *sdl_c.SDL_GPURenderPass, sky: scenes.Vec3, cookie: ?mod.SceneRayCookie, environment: ?mod.SceneRayEnvironment, soft_rays: u32, blank: *sdl_c.SDL_GPUTexture, sampler: *sdl_c.SDL_GPUSampler) bool {
        _ = soft_rays;
        _ = environment;
        _ = cookie;
        if (comptime !sdl.has_vulkan_interop) return false;
        if (self.instance_structure == null) return false;
        const surfaces = self.surfaces orelse return false;
        const triangles = self.triangles orelse return false;
        const tracing = Tracing{
            .sky = .{ sky.x, sky.y, sky.z, 0 },
            .shapes = self.instance_structure_address,
            .instances = surfaces.address,
            .triangles = triangles.address,
        };
        sdl_c.SDL_PushGPUFragmentUniformData(command_buffer, tracing_slot, &tracing, @sizeOf(Tracing));
        var bindings: [reflected_texture_count]sdl_c.SDL_GPUTextureSamplerBinding = undefined;
        for (&bindings, 0..) |*binding, index| {
            binding.* = .{ .texture = if (index < self.book.sampled.items.len) self.book.sampled.items[index] else blank, .sampler = sampler };
        }
        sdl_c.SDL_BindGPUFragmentSamplers(pass, 1, &bindings, bindings.len);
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

    /// Gives up on a frame's structures part way through the meshes: still
    /// records the barrier after the bottom-level builds recorded so far, since
    /// they are kept and a later top-level build (another scene this frame, or
    /// the next frame) reads them as built.
    ///
    /// - `self`: the ray tracer.
    /// - `vulkan_command_buffer`: the frame's `VkCommandBuffer`, no pass open.
    /// - `built`: whether a bottom-level build was recorded this call.
    /// - Returns: false, for `prepare` to return.
    fn abandonBuilds(self: *Self, vulkan_command_buffer: vulkan_c.VkCommandBuffer, built: bool) bool {
        if (built) self.barrier(vulkan_command_buffer, vulkan_c.VK_PIPELINE_STAGE_ACCELERATION_STRUCTURE_BUILD_BIT_KHR);
        return false;
    }

    /// A shape's mesh's bottom-level structure: the one kept by its key, else
    /// one built now, from its vertices and indices uploaded to one buffer
    /// that is retired once the build is recorded, with scratch from the
    /// frame set's mesh scratch; the mesh's earlier generations not placed
    /// this frame are then retired.
    ///
    /// - `self`: the ray tracer.
    /// - `arena`: the frame's arena, for the mesh built again.
    /// - `vulkan_command_buffer`: the `VkCommandBuffer`, no pass open.
    /// - `frame_set`: the call's frame set, whose mesh scratch the build uses.
    /// - `shape`: the shape whose mesh it is.
    /// - `built`: set when a structure is built.
    /// - Returns: the structure's entry, or null when it could not be made (logged).
    fn primitiveFor(self: *Self, arena: std.mem.Allocator, vulkan_command_buffer: vulkan_c.VkCommandBuffer, frame_set: *FrameSet, shape: mod.SceneRayShape, built: *bool) ?*const Book.Primitive {
        if (self.book.find(&self.primitives, shape.key)) |primitive| return primitive;
        const data = shape.geometry.build(arena) catch |err| {
            log.warn("ray tracing mesh not built: {s}", .{@errorName(err)});
            return null;
        };
        if (data.indices.len < 3 or data.vertices.len == 0) {
            log.warn("ray tracing mesh not built: no triangles", .{});
            return null;
        }
        const triangles = self.book.trianglesOf(data) orelse return null;
        const vertex_bytes = std.mem.sliceAsBytes(data.vertices);
        const index_bytes = std.mem.sliceAsBytes(data.indices);
        // The indices after the vertices, at a multiple of their size.
        const index_offset = std.mem.alignForward(usize, vertex_bytes.len, @sizeOf(u32));
        const inputs = self.interop.makeBuffer(index_offset + index_bytes.len, input_usage, .shared) orelse {
            self.allocator.free(triangles);
            return null;
        };
        @memcpy(inputs.mapped.?[0..vertex_bytes.len], vertex_bytes);
        @memcpy(inputs.mapped.?[index_offset..][0..index_bytes.len], index_bytes);
        const geometry: vulkan_c.VkAccelerationStructureGeometryKHR = .{
            .sType = vulkan_c.VK_STRUCTURE_TYPE_ACCELERATION_STRUCTURE_GEOMETRY_KHR,
            .geometryType = vulkan_c.VK_GEOMETRY_TYPE_TRIANGLES_KHR,
            .geometry = .{ .triangles = .{
                .sType = vulkan_c.VK_STRUCTURE_TYPE_ACCELERATION_STRUCTURE_GEOMETRY_TRIANGLES_DATA_KHR,
                .vertexFormat = vulkan_c.VK_FORMAT_R32G32B32_SFLOAT,
                .vertexData = .{ .deviceAddress = inputs.address + @offsetOf(scenes.SceneVertex, "position") },
                .vertexStride = @sizeOf(scenes.SceneVertex),
                .maxVertex = @intCast(data.vertices.len - 1),
                .indexType = vulkan_c.VK_INDEX_TYPE_UINT32,
                .indexData = .{ .deviceAddress = inputs.address + index_offset },
            } },
            .flags = vulkan_c.VK_GEOMETRY_OPAQUE_BIT_KHR,
        };
        const triangle_count: u32 = @intCast(data.indices.len / 3);
        var structure: vulkan_c.VkAccelerationStructureKHR = null;
        var storage: mod.VulkanBuffer = undefined;
        if (!self.build(vulkan_command_buffer, frame_set, &geometry, triangle_count, &structure, &storage)) {
            self.interop.releaseBuffer(inputs);
            self.allocator.free(triangles);
            return null;
        }
        built.* = true;
        // Read by the build just recorded, then never again.
        self.retire(.{ .buffer = inputs, .retired_in = self.book.frame_number });
        const primitive: Book.Primitive = .{
            .key = shape.key,
            .structure = structure,
            .resources = .{ .address = self.structureAddress(structure), .storage = storage },
            .triangles = triangles,
            .used_in = self.book.frame_number,
            .source = shape.source,
            .deforming = shape.deforming,
        };
        if (self.book.add(&self.primitives, primitive) == null) {
            // Built already: freed once its build is surely done.
            self.allocator.free(triangles);
            self.retire(.{ .structure = structure, .buffer = storage, .retired_in = self.book.frame_number });
            return null;
        }
        // A mesh built anew each generation keeps one structure, not one a
        // generation until they go idle. Retired only into room made first,
        // as what `prepare` retires must never be freed at once.
        var cursor: usize = 0;
        while (true) {
            self.retired.ensureUnusedCapacity(self.allocator, 1) catch |err| {
                log.warn("earlier mesh generation kept until idle: {s}", .{@errorName(err)});
                break;
            };
            const older_primitive = self.book.takeOlderGeneration(&self.primitives, shape.source, &cursor) orelse break;
            self.retire(.{ .structure = older_primitive.structure, .buffer = older_primitive.resources.storage, .retired_in = self.book.frame_number });
            self.allocator.free(older_primitive.triangles);
        }
        return self.book.primitiveOf(&self.primitives, structure);
    }

    /// Records a bottom-level structure's build on the command buffer: its
    /// sizes asked, a private buffer made to hold it, the structure made over
    /// that buffer, and a part of the frame set's mesh scratch to build it with.
    ///
    /// - `self`: the ray tracer.
    /// - `vulkan_command_buffer`: the `VkCommandBuffer`, no pass open.
    /// - `frame_set`: the call's frame set, whose mesh scratch the build uses.
    /// - `geometry`: what it is built from.
    /// - `count`: its triangles.
    /// - `structure`: receives the structure, owned by the caller.
    /// - `storage`: receives the buffer holding it, owned by the caller.
    /// - Returns: false (logged) when it could not be made.
    fn build(self: *Self, vulkan_command_buffer: vulkan_c.VkCommandBuffer, frame_set: *FrameSet, geometry: *const vulkan_c.VkAccelerationStructureGeometryKHR, count: u32, structure: *vulkan_c.VkAccelerationStructureKHR, storage: *mod.VulkanBuffer) bool {
        const kind = vulkan_c.VK_ACCELERATION_STRUCTURE_TYPE_BOTTOM_LEVEL_KHR;
        var info = Self.buildInfo(kind, geometry);
        const sizes = self.buildSizes(&info, count);
        storage.* = self.interop.makeBuffer(sizes.accelerationStructureSize, storage_usage, .private) orelse return false;
        structure.* = self.makeStructure(storage.*, kind) orelse {
            self.interop.releaseBuffer(storage.*);
            return false;
        };
        const scratch = self.meshScratch(frame_set, sizes.buildScratchSize) orelse {
            self.interop.functions.vkDestroyAccelerationStructureKHR.?(self.interop.vulkan_device, structure.*, null);
            self.interop.releaseBuffer(storage.*);
            return false;
        };
        info.dstAccelerationStructure = structure.*;
        info.scratchData = .{ .deviceAddress = scratch };
        self.recordBuild(vulkan_command_buffer, &info, count);
        return true;
    }

    /// A part of the frame set's mesh scratch for one build, aligned for
    /// scratch and apart from every other part this frame handed out, so the
    /// frame's builds run at once. When the rest is too small the buffer is
    /// made anew, half as large again (at least `least_buffer_length`), the
    /// old one retired, since builds recorded this frame still use it.
    ///
    /// - `self`: the ray tracer.
    /// - `frame_set`: the call's frame set.
    /// - `size`: the scratch the build needs, in bytes.
    /// - Returns: the part's device address, or null (logged) when no buffer could be made.
    fn meshScratch(self: *Self, frame_set: *FrameSet, size: u64) ?u64 {
        const needed: usize = @intCast(size +| self.interop.scratch_alignment);
        const fits = if (frame_set.mesh_scratch) |buffer| buffer.size - frame_set.mesh_scratch_used >= needed else false;
        if (!fits) {
            const grown = if (frame_set.mesh_scratch) |old| old.size +| old.size / 2 else 0;
            self.releaseMeshScratch(frame_set);
            frame_set.mesh_scratch = self.interop.makeBuffer(@max(needed, grown, least_buffer_length), storage_buffer_usage, .private) orelse return null;
        }
        const buffer = frame_set.mesh_scratch.?;
        const address = self.alignedScratch(buffer.address + frame_set.mesh_scratch_used);
        frame_set.mesh_scratch_used = @intCast(address + size - buffer.address);
        return address;
    }

    /// Retires a frame set's mesh scratch: builds recorded this frame may
    /// still use it.
    ///
    /// - `self`: the ray tracer.
    /// - `frame_set`: the set.
    fn releaseMeshScratch(self: *Self, frame_set: *FrameSet) void {
        if (frame_set.mesh_scratch) |old| self.retire(.{ .buffer = old, .retired_in = self.book.frame_number });
        frame_set.mesh_scratch = null;
        frame_set.mesh_scratch_used = 0;
    }

    /// A build's description, for a fresh build preferring fast tracing.
    ///
    /// - `kind`: bottom- or top-level.
    /// - `geometry`: what it is built from.
    /// - Returns: the description, its structure and scratch still to fill.
    fn buildInfo(kind: vulkan_c.VkAccelerationStructureTypeKHR, geometry: *const vulkan_c.VkAccelerationStructureGeometryKHR) vulkan_c.VkAccelerationStructureBuildGeometryInfoKHR {
        return .{
            .sType = vulkan_c.VK_STRUCTURE_TYPE_ACCELERATION_STRUCTURE_BUILD_GEOMETRY_INFO_KHR,
            .type = kind,
            .flags = vulkan_c.VK_BUILD_ACCELERATION_STRUCTURE_PREFER_FAST_TRACE_BIT_KHR,
            .mode = vulkan_c.VK_BUILD_ACCELERATION_STRUCTURE_MODE_BUILD_KHR,
            .geometryCount = 1,
            .pGeometries = geometry,
        };
    }

    /// How large a structure and its build's scratch must be.
    ///
    /// - `self`: the ray tracer.
    /// - `info`: the build.
    /// - `count`: its triangles, or its instances.
    /// - Returns: the sizes.
    fn buildSizes(self: *Self, info: *const vulkan_c.VkAccelerationStructureBuildGeometryInfoKHR, count: u32) vulkan_c.VkAccelerationStructureBuildSizesInfoKHR {
        var sizes: vulkan_c.VkAccelerationStructureBuildSizesInfoKHR = .{ .sType = vulkan_c.VK_STRUCTURE_TYPE_ACCELERATION_STRUCTURE_BUILD_SIZES_INFO_KHR };
        self.interop.functions.vkGetAccelerationStructureBuildSizesKHR.?(self.interop.vulkan_device, vulkan_c.VK_ACCELERATION_STRUCTURE_BUILD_TYPE_DEVICE_KHR, info, &count, &sizes);
        return sizes;
    }

    /// Makes a structure over the whole of a buffer.
    ///
    /// - `self`: the ray tracer.
    /// - `storage`: the buffer.
    /// - `kind`: bottom- or top-level.
    /// - Returns: the structure, owned by the caller; null (logged) when it could not be made.
    fn makeStructure(self: *Self, storage: mod.VulkanBuffer, kind: vulkan_c.VkAccelerationStructureTypeKHR) vulkan_c.VkAccelerationStructureKHR {
        const create_info: vulkan_c.VkAccelerationStructureCreateInfoKHR = .{
            .sType = vulkan_c.VK_STRUCTURE_TYPE_ACCELERATION_STRUCTURE_CREATE_INFO_KHR,
            .buffer = storage.buffer,
            .size = storage.size,
            .type = kind,
        };
        var structure: vulkan_c.VkAccelerationStructureKHR = null;
        if (self.interop.functions.vkCreateAccelerationStructureKHR.?(self.interop.vulkan_device, &create_info, null, &structure) != vulkan_c.VK_SUCCESS) {
            log.warn("scene not ray traced: no acceleration structure of {d} bytes", .{storage.size});
            return null;
        }
        return structure;
    }

    /// Records one build of `count` triangles or instances.
    ///
    /// - `self`: the ray tracer.
    /// - `vulkan_command_buffer`: the `VkCommandBuffer`, no pass open.
    /// - `info`: the build, its structure and scratch filled.
    /// - `count`: its triangles, or its instances.
    fn recordBuild(self: *Self, vulkan_command_buffer: vulkan_c.VkCommandBuffer, info: *const vulkan_c.VkAccelerationStructureBuildGeometryInfoKHR, count: u32) void {
        const range: vulkan_c.VkAccelerationStructureBuildRangeInfoKHR = .{ .primitiveCount = count };
        const ranges = [_]*const vulkan_c.VkAccelerationStructureBuildRangeInfoKHR{&range};
        self.interop.functions.vkCmdBuildAccelerationStructuresKHR.?(vulkan_command_buffer, 1, info, &ranges);
    }

    /// A structure's device address.
    ///
    /// - `self`: the ray tracer.
    /// - `structure`: the structure.
    /// - Returns: its address.
    fn structureAddress(self: *Self, structure: vulkan_c.VkAccelerationStructureKHR) u64 {
        const info: vulkan_c.VkAccelerationStructureDeviceAddressInfoKHR = .{
            .sType = vulkan_c.VK_STRUCTURE_TYPE_ACCELERATION_STRUCTURE_DEVICE_ADDRESS_INFO_KHR,
            .accelerationStructure = structure,
        };
        return self.interop.functions.vkGetAccelerationStructureDeviceAddressKHR.?(self.interop.vulkan_device, &info);
    }

    /// A scratch buffer's address rounded up to the alignment builds need
    /// (the buffer is made that much larger).
    ///
    /// - `self`: the ray tracer.
    /// - `address`: the buffer's address.
    /// - Returns: the aligned address.
    fn alignedScratch(self: *const Self, address: u64) u64 {
        return std.mem.alignForward(u64, address, self.interop.scratch_alignment);
    }

    /// Records a barrier making every acceleration structure built before it
    /// readable by `stage`.
    ///
    /// - `self`: the ray tracer.
    /// - `vulkan_command_buffer`: the `VkCommandBuffer`, no pass open.
    /// - `stage`: what reads the structures next: a build, or the fragment shader.
    fn barrier(self: *Self, vulkan_command_buffer: vulkan_c.VkCommandBuffer, stage: vulkan_c.VkPipelineStageFlags) void {
        const memory_barrier: vulkan_c.VkMemoryBarrier = .{
            .sType = vulkan_c.VK_STRUCTURE_TYPE_MEMORY_BARRIER,
            .srcAccessMask = vulkan_c.VK_ACCESS_ACCELERATION_STRUCTURE_WRITE_BIT_KHR,
            .dstAccessMask = vulkan_c.VK_ACCESS_ACCELERATION_STRUCTURE_READ_BIT_KHR,
        };
        self.interop.functions.vkCmdPipelineBarrier.?(vulkan_command_buffer, vulkan_c.VK_PIPELINE_STAGE_ACCELERATION_STRUCTURE_BUILD_BIT_KHR, stage, 0, 1, &memory_barrier, 0, null, 0, null);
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
        const buffer = self.interop.makeBuffer(@max(count, 1) * @sizeOf(mod.SceneHitTriangle), storage_buffer_usage, .shared) orelse return false;
        const contents: [*]mod.SceneHitTriangle = @ptrCast(@alignCast(buffer.mapped.?));
        self.book.copyLayout(&self.primitives, contents);
        if (self.triangles) |old| self.retire(.{ .buffer = old, .retired_in = self.book.frame_number });
        self.triangles = buffer;
        return true;
    }

    /// This frame's instances' surfaces, in the shapes' order, in the frame
    /// set's surface buffer.
    ///
    /// - `self`: the ray tracer.
    /// - `arena`: the frame's arena.
    /// - `shapes`: the shapes.
    /// - `places`: each shape's mesh's index among the placed ones.
    /// - `set_index`: the frame set's index (`takeSet`).
    /// - Returns: the buffer, or null when it could not be made (logged).
    fn makeSurfaces(self: *Self, arena: std.mem.Allocator, shapes: []const mod.SceneRayShape, places: []const u32, set_index: usize) ?mod.VulkanBuffer {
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
                .indirect = surface.indirect,
            };
        }
        const frame_set = &self.sets.items[set_index];
        return self.fill(&frame_set.surfaces, std.mem.sliceAsBytes(hit_instances), storage_buffer_usage);
    }

    /// Records this frame's top-level build from its instances, into the
    /// frame set's structure with its scratch buffer (each made larger first
    /// when this frame needs more, the old ones retired).
    ///
    /// - `self`: the ray tracer.
    /// - `vulkan_command_buffer`: the `VkCommandBuffer`, no pass open.
    /// - `records`: one instance per shape.
    /// - `set_index`: the frame set's index (`takeSet`).
    /// - Returns: false (logged) when it could not be made.
    fn buildInstances(self: *Self, vulkan_command_buffer: vulkan_c.VkCommandBuffer, records: []const InstanceRecord, set_index: usize) bool {
        const frame_set = &self.sets.items[set_index];
        const instances = self.fill(&frame_set.instances, std.mem.sliceAsBytes(records), input_usage) orelse return false;
        const geometry: vulkan_c.VkAccelerationStructureGeometryKHR = .{
            .sType = vulkan_c.VK_STRUCTURE_TYPE_ACCELERATION_STRUCTURE_GEOMETRY_KHR,
            .geometryType = vulkan_c.VK_GEOMETRY_TYPE_INSTANCES_KHR,
            .geometry = .{ .instances = .{
                .sType = vulkan_c.VK_STRUCTURE_TYPE_ACCELERATION_STRUCTURE_GEOMETRY_INSTANCES_DATA_KHR,
                .arrayOfPointers = vulkan_c.VK_FALSE,
                .data = .{ .deviceAddress = instances.address },
            } },
            .flags = vulkan_c.VK_GEOMETRY_OPAQUE_BIT_KHR,
        };
        const count: u32 = @intCast(records.len);
        var info = Self.buildInfo(vulkan_c.VK_ACCELERATION_STRUCTURE_TYPE_TOP_LEVEL_KHR, &geometry);
        const sizes = self.buildSizes(&info, count);
        if (frame_set.storage == null or frame_set.storage.?.size < sizes.accelerationStructureSize) {
            if (frame_set.storage) |storage| self.retire(.{ .structure = frame_set.structure, .buffer = storage, .retired_in = self.book.frame_number });
            frame_set.storage = null;
            frame_set.structure = null;
            const storage = self.interop.makeBuffer(sizes.accelerationStructureSize, storage_usage, .private) orelse return false;
            const structure = self.makeStructure(storage, vulkan_c.VK_ACCELERATION_STRUCTURE_TYPE_TOP_LEVEL_KHR) orelse {
                self.interop.releaseBuffer(storage);
                return false;
            };
            frame_set.storage = storage;
            frame_set.structure = structure;
            frame_set.address = self.structureAddress(structure);
        }
        const scratch_needed = sizes.buildScratchSize + self.interop.scratch_alignment;
        if (frame_set.scratch == null or frame_set.scratch.?.size < scratch_needed) {
            if (frame_set.scratch) |scratch| self.retire(.{ .buffer = scratch, .retired_in = self.book.frame_number });
            frame_set.scratch = self.interop.makeBuffer(scratch_needed, storage_buffer_usage, .private) orelse return false;
        }
        info.dstAccelerationStructure = frame_set.structure;
        info.scratchData = .{ .deviceAddress = self.alignedScratch(frame_set.scratch.?.address) };
        self.recordBuild(vulkan_command_buffer, &info, count);
        return true;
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
            // No frame still in flight uses its mesh scratch: handed out afresh.
            frame_set.mesh_scratch_used = 0;
            return index;
        }
        self.sets.append(self.allocator, .{ .used_in = self.book.frame_number }) catch |err| {
            log.warn("scene not ray traced: {s}", .{@errorName(err)});
            return null;
        };
        return self.sets.items.len - 1;
    }

    /// Copies `bytes` into a pooled shared buffer, made anew half as large
    /// again (at least `least_buffer_length`) when they do not fit, the old
    /// one retired.
    ///
    /// - `self`: the ray tracer.
    /// - `slot`: the pooled buffer, null until first made.
    /// - `bytes`: what it is to hold.
    /// - `usage`: its `VkBufferUsageFlags`.
    /// - Returns: the buffer, or null when it could not be made (logged).
    fn fill(self: *Self, slot: *?mod.VulkanBuffer, bytes: []const u8, usage: vulkan_c.VkBufferUsageFlags) ?mod.VulkanBuffer {
        if (slot.* == null or slot.*.?.size < bytes.len) {
            if (slot.*) |old| self.retire(.{ .buffer = old, .retired_in = self.book.frame_number });
            slot.* = self.interop.makeBuffer(@max(bytes.len +| bytes.len / 2, least_buffer_length), usage, .shared);
        }
        const buffer = slot.* orelse return null;
        @memcpy(buffer.mapped.?[0..bytes.len], bytes);
        return buffer;
    }

    /// Frees a bottom-level structure and its storage. The GPU must be done
    /// with them. Its triangles stay the caller's to free.
    ///
    /// - `self`: the ray tracer.
    /// - `primitive`: the entry.
    fn releaseObjects(self: *Self, primitive: Book.Primitive) void {
        self.interop.functions.vkDestroyAccelerationStructureKHR.?(self.interop.vulkan_device, primitive.structure, null);
        self.interop.releaseBuffer(primitive.resources.storage);
    }

    /// Frees what a retired entry holds.
    ///
    /// - `self`: the ray tracer.
    /// - `retired_object`: the entry.
    fn free(self: *Self, retired_object: RetiredObject) void {
        if (retired_object.structure != null) self.interop.functions.vkDestroyAccelerationStructureKHR.?(self.interop.vulkan_device, retired_object.structure, null);
        if (retired_object.buffer) |buffer| self.interop.releaseBuffer(buffer);
    }

    /// Keeps what this frame made or replaced until `retire_frames` have
    /// passed. `prepare` reserves the room first, so what it retires is always
    /// listed; elsewhere (an eviction between frames, nothing recorded since),
    /// an entry that cannot be listed waits for the device and is freed now.
    ///
    /// - `self`: the ray tracer.
    /// - `retired_object`: the entry, owned.
    fn retire(self: *Self, retired_object: RetiredObject) void {
        self.retired.append(self.allocator, retired_object) catch |err| {
            log.warn("ray tracing object freed early: {s}", .{@errorName(err)});
            _ = sdl_c.SDL_WaitForGPUIdle(self.interop.device);
            self.free(retired_object);
        };
    }

    /// A column-major transform as Vulkan's `VkTransformMatrixKHR`: the
    /// first three rows of its four columns (the last row of an affine
    /// transform is 0, 0, 0, 1).
    ///
    /// - `world`: the transform.
    /// - Returns: the rows.
    fn rowTransform(world: scenes.Mat4) [3][4]f32 {
        const columns = world.columns;
        return .{
            .{ columns[0].x, columns[1].x, columns[2].x, columns[3].x },
            .{ columns[0].y, columns[1].y, columns[2].y, columns[3].y },
            .{ columns[0].z, columns[1].z, columns[2].z, columns[3].z },
        };
    }
};

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
}

test "the instance, surface and tracing records have the shader's layout, and a transform packs by rows" {
    try std.testing.expectEqual(@as(usize, 64), @sizeOf(InstanceRecord));
    try std.testing.expectEqual(@as(usize, 48), @offsetOf(InstanceRecord, "custom_index_and_mask"));
    try std.testing.expectEqual(@as(usize, 56), @offsetOf(InstanceRecord, "structure"));
    try std.testing.expectEqual(@as(usize, 96), @sizeOf(HitInstance));
    try std.testing.expectEqual(@as(usize, 80), @offsetOf(HitInstance, "indirect"));
    try std.testing.expectEqual(@as(usize, 64), @offsetOf(HitInstance, "first_triangle"));
    try std.testing.expectEqual(@as(usize, 72), @offsetOf(HitInstance, "texture"));
    try std.testing.expectEqual(@as(usize, 16), @offsetOf(Tracing, "shapes"));
    try std.testing.expectEqual(@as(usize, 32), @offsetOf(Tracing, "triangles"));
    const moved = scenes.Mat4.translation(scenes.Vec3.init(1, 2, 3));
    const rows = VulkanSceneRayTracer.rowTransform(moved);
    try std.testing.expectEqualSlices(f32, &.{ 1, 0, 0, 1 }, &rows[0]);
    try std.testing.expectEqualSlices(f32, &.{ 0, 1, 0, 2 }, &rows[1]);
    try std.testing.expectEqualSlices(f32, &.{ 0, 0, 1, 3 }, &rows[2]);
}
