//! The bookkeeping both ray tracers (`MetalSceneRayTracer`,
//! `VulkanSceneRayTracer`) share, over their structure handle: the kept
//! primitive structures found by mesh key, by structure and by source
//! (hash maps kept level with the tracer's list through every add and
//! removal), a replaced generation found and handed back for retiring, the
//! structures a frame places and their places, the triangles' layout, the
//! textures reflections sample, the textures' average colors, and each
//! instance's surface. What lives on the GPU (the structures, their buffers,
//! the laid-out triangles) stays the tracer's: the book hands back what it
//! lets go of, for the tracer to release once no frame in flight reads it.
//!
//! The tracer keeps its primitives' list itself (`primitives`, which its
//! tests read) and hands it to each call that reads or changes it.

const std = @import("std");
const log = std.log.scoped(.ziggui_scene_ray_book);
const mod = @import("module.zig");
const scenes = @import("scenes");
const sdl_c = @import("sdl_c");

/// A mesh's primitive structure as a ray tracer keeps it: its handle, what
/// else the backend keeps with it, and its triangles' normals.
///
/// - `Structure`: the backend's structure handle (an `id`, a `VkAccelerationStructureKHR`).
/// - `Resources`: what else the backend keeps with each structure (its storage, a refit's scratch).
/// - Returns: the entry type.
pub fn SceneRayPrimitive(comptime Structure: type, comptime Resources: type) type {
    return struct {
        const Self = @This();

        /// The mesh's key (`SceneRayShape.key`).
        key: u64,
        /// The structure, owned.
        structure: Structure,
        /// What else the backend keeps with it, owned.
        resources: Resources,
        /// Each triangle's vertex normals, owned (the book's allocator).
        triangles: []mod.SceneHitTriangle,
        /// The frame it was last placed in.
        used_in: u64,
        /// The mesh's arrays whatever their generation (`SceneRayShape.source`), 0 for a primitive.
        source: u64 = 0,
        /// Whether it was built to be refitted (`SceneRayShape.deforming`).
        deforming: bool = false,
    };
}

/// An instance's surface, as both tracers' shaders read it, before each
/// lays it out its own way.
pub const SceneRaySurface = struct {
    const Self = @This();

    /// The normal matrix's first three columns (w unused).
    normal_matrix: [3][4]f32,
    /// The color, linear (its texture's average in when `texture` is -1), and the highlight's brightness in w.
    color: [4]f32,
    /// Where its mesh's triangles start among the laid-out ones.
    first_triangle: u32,
    /// The highlight's Blinn-Phong exponent.
    shininess: f32,
    /// Which sampled texture it shows, -1 for none.
    texture: i32,
    /// How much of its color it gives off itself (`SceneMaterial.emissionShare`).
    emission: f32,
    /// How strongly it gives it off (`SceneMaterial.emissionStrength`).
    emission_strength: f32,
    /// The share of the indirect light it receives (`SceneMaterial.indirectShare`).
    indirect: f32,
    /// Its roughness (`SceneMaterial.roughnessShare`), 0 for a Blinn-Phong highlight.
    roughness: f32 = 0,
};

/// A texture's average color, which a reflection shows it as.
const SceneRayTint = struct {
    const Self = @This();

    /// Its pixels' average, linear.
    color: scenes.Vec3,
    /// The frame it was last used in.
    used_in: u64,
};

/// The bookkeeping of a ray tracer whose structures are `Structure`s.
///
/// - `Structure`: the backend's structure handle, compared and hashed by value.
/// - `Resources`: what else the backend keeps with each structure.
/// - Returns: the book type.
pub fn SceneRayBook(comptime Structure: type, comptime Resources: type) type {
    return struct {
        const Self = @This();

        /// A kept primitive structure, as the tracer's `primitives` list holds it.
        pub const Primitive = SceneRayPrimitive(Structure, Resources);
        /// Frames a primitive structure or tint outlives its last use before
        /// it is let go, as `SceneRenderer`'s meshes do.
        pub const idle_frames = 120;
        /// How many textures reflections sample; past them a texture shows as its average.
        pub const reflected_texture_count = 8;
        /// The most pixels a texture's average reads, spread across it.
        const tint_samples = 65536;

        /// Owns the lists, the maps and the primitives' triangles.
        allocator: std.mem.Allocator,
        /// The frame being drawn (`nextFrame`).
        frame_number: u64 = 0,
        /// Each kept primitive's index in the tracer's list, by its mesh's key.
        primitive_of_key: std.AutoHashMapUnmanaged(u64, u32) = .empty,
        /// Each kept primitive's index in the tracer's list, by its structure.
        primitive_of_structure: std.AutoHashMapUnmanaged(Structure, u32) = .empty,
        /// The newest kept primitive's index of each mesh's arrays, by `source`.
        primitive_of_source: std.AutoHashMapUnmanaged(u64, u32) = .empty,
        /// The textures' average colors, by `SceneTexture.key`.
        tints: std.AutoArrayHashMapUnmanaged(u64, SceneRayTint) = .empty,
        /// The primitive structures this frame places, each once (`placeIndex`).
        placed: std.ArrayList(Structure) = .empty,
        /// Each of `placed`'s index, by its structure.
        place_of: std.AutoHashMapUnmanaged(Structure, u32) = .empty,
        /// The textures this frame's reflections sample, each once, at most `reflected_texture_count`.
        sampled: std.ArrayList(*sdl_c.SDL_GPUTexture) = .empty,
        /// The structures the tracer's laid-out triangles hold the normals of, in order.
        layout: std.ArrayList(Structure) = .empty,
        /// Where each of `layout`'s meshes starts among the laid-out triangles.
        first_triangles: std.ArrayList(u32) = .empty,

        /// An empty book.
        ///
        /// - `allocator`: owns its lists, maps and triangles.
        /// - Returns: the book.
        pub fn init(allocator: std.mem.Allocator) Self {
            const self = Self{ .allocator = allocator };
            return self;
        }

        /// Frees its lists and maps, each kept primitive's triangles and the
        /// tracer's list; the tracer releases what each holds on the GPU first.
        ///
        /// - `self`: the book.
        /// - `primitives`: the tracer's primitives.
        pub fn deinit(self: *Self, primitives: *std.ArrayList(Primitive)) void {
            for (primitives.items) |primitive| self.allocator.free(primitive.triangles);
            primitives.deinit(self.allocator);
            self.primitive_of_key.deinit(self.allocator);
            self.primitive_of_structure.deinit(self.allocator);
            self.primitive_of_source.deinit(self.allocator);
            self.tints.deinit(self.allocator);
            self.placed.deinit(self.allocator);
            self.place_of.deinit(self.allocator);
            self.sampled.deinit(self.allocator);
            self.layout.deinit(self.allocator);
            self.first_triangles.deinit(self.allocator);
        }

        /// Starts a frame: nothing placed or sampled yet, and a tint unused
        /// for `idle_frames` let go.
        ///
        /// - `self`: the book.
        /// - `frame_number`: the frame now drawn.
        pub fn nextFrame(self: *Self, frame_number: u64) void {
            self.frame_number = frame_number;
            self.placed.clearRetainingCapacity();
            self.place_of.clearRetainingCapacity();
            self.sampled.clearRetainingCapacity();
            var index: usize = 0;
            while (index < self.tints.count()) {
                if (self.tints.values()[index].used_in + idle_frames >= frame_number) {
                    index += 1;
                    continue;
                }
                self.tints.swapRemoveAt(index);
            }
        }

        /// The next primitive unused for `idle_frames`, taken off the list
        /// for the tracer to release; call again with the same cursor until null.
        ///
        /// - `self`: the book.
        /// - `primitives`: the tracer's primitives.
        /// - `cursor`: where the search goes on from, 0 to start.
        /// - Returns: the primitive, owned by the caller (its triangles too); null when no more are idle.
        pub fn takeIdle(self: *Self, primitives: *std.ArrayList(Primitive), cursor: *usize) ?Primitive {
            while (cursor.* < primitives.items.len) {
                if (primitives.items[cursor.*].used_in + idle_frames < self.frame_number) return self.removeAt(primitives, cursor.*);
                cursor.* += 1;
            }
            return null;
        }

        /// The next earlier generation of a mesh's arrays not placed this
        /// frame, taken off the list for the tracer to retire once no frame
        /// in flight reads it: called after a new generation's structure is
        /// built, so a mesh changing every frame keeps one. Call again with
        /// the same cursor until null.
        ///
        /// - `self`: the book.
        /// - `primitives`: the tracer's primitives.
        /// - `source`: the mesh's arrays (`SceneRayShape.source`); 0 (a primitive) has no generations.
        /// - `cursor`: where the search goes on from, 0 to start.
        /// - Returns: the primitive, owned by the caller (its triangles too); null when no more are found.
        pub fn takeOlderGeneration(self: *Self, primitives: *std.ArrayList(Primitive), source: u64, cursor: *usize) ?Primitive {
            if (source == 0) return null;
            while (cursor.* < primitives.items.len) {
                const primitive = primitives.items[cursor.*];
                if (primitive.source == source and primitive.used_in != self.frame_number) return self.removeAt(primitives, cursor.*);
                cursor.* += 1;
            }
            return null;
        }

        /// The kept primitive of a mesh's key, marked used this frame.
        ///
        /// - `self`: the book.
        /// - `primitives`: the tracer's primitives.
        /// - `key`: the mesh's key.
        /// - Returns: the primitive, or null when none is kept.
        pub fn find(self: *Self, primitives: *std.ArrayList(Primitive), key: u64) ?*Primitive {
            const index = self.primitive_of_key.get(key) orelse return null;
            const primitive = &primitives.items[index];
            primitive.used_in = self.frame_number;
            return primitive;
        }

        /// The newest kept generation of a mesh's arrays when it was built to
        /// be refitted and is not placed yet this frame (another shape may
        /// still show it).
        ///
        /// - `self`: the book.
        /// - `primitives`: the tracer's primitives.
        /// - `source`: the mesh's arrays (`SceneRayShape.source`).
        /// - Returns: the primitive, or null when there is none to refit.
        pub fn deformingOf(self: *Self, primitives: *std.ArrayList(Primitive), source: u64) ?*Primitive {
            if (source == 0) return null;
            const index = self.primitive_of_source.get(source) orelse return null;
            const primitive = &primitives.items[index];
            if (!primitive.deforming or primitive.used_in == self.frame_number) return null;
            return primitive;
        }

        /// Keeps a new primitive, found from then on by its key, its
        /// structure and its source.
        ///
        /// - `self`: the book.
        /// - `primitives`: the tracer's primitives.
        /// - `primitive`: the entry, owned by the book once kept.
        /// - Returns: the kept entry, or null (logged) when it could not be listed: it stays the caller's.
        pub fn add(self: *Self, primitives: *std.ArrayList(Primitive), primitive: Primitive) ?*Primitive {
            self.reserve(primitives) catch |err| {
                log.warn("ray tracing structure not kept: {s}", .{@errorName(err)});
                return null;
            };
            const index: u32 = @intCast(primitives.items.len);
            primitives.appendAssumeCapacity(primitive);
            self.primitive_of_key.putAssumeCapacity(primitive.key, index);
            self.primitive_of_structure.putAssumeCapacity(primitive.structure, index);
            if (primitive.source != 0) self.primitive_of_source.putAssumeCapacity(primitive.source, index);
            return &primitives.items[index];
        }

        /// Gives a refitted primitive its new generation's key.
        ///
        /// - `self`: the book.
        /// - `primitives`: the tracer's primitives.
        /// - `primitive`: the kept entry.
        /// - `key`: the new key.
        /// - Returns: false (logged) when the key could not be listed or the structure is not kept; nothing changed then.
        pub fn rekey(self: *Self, primitives: *std.ArrayList(Primitive), primitive: *Primitive, key: u64) bool {
            self.primitive_of_key.ensureUnusedCapacity(self.allocator, 1) catch |err| {
                log.warn("deforming mesh built anew: {s}", .{@errorName(err)});
                return false;
            };
            const index = self.primitive_of_structure.get(primitive.structure) orelse {
                log.warn("deforming mesh built anew: its structure is not kept", .{});
                return false;
            };
            std.debug.assert(&primitives.items[index] == primitive);
            Self.forgetIndex(&self.primitive_of_key, primitive.key, index);
            self.primitive_of_key.putAssumeCapacity(key, index);
            primitive.key = key;
            return true;
        }

        /// The kept primitive that is `structure`.
        ///
        /// - `self`: the book.
        /// - `primitives`: the tracer's primitives.
        /// - `structure`: a structure this frame placed.
        /// - Returns: its entry, or null when none is kept (logged).
        pub fn primitiveOf(self: *const Self, primitives: *const std.ArrayList(Primitive), structure: Structure) ?*Primitive {
            const index = self.primitive_of_structure.get(structure) orelse {
                log.warn("scene not ray traced: a placed structure is not kept", .{});
                return null;
            };
            return &primitives.items[index];
        }

        /// Where a primitive structure sits among those this frame places,
        /// added the first time it is placed.
        ///
        /// - `self`: the book.
        /// - `structure`: the structure.
        /// - Returns: its index, or null when it could not be added (logged).
        pub fn placeIndex(self: *Self, structure: Structure) ?u32 {
            if (self.place_of.get(structure)) |place| return place;
            self.place_of.ensureUnusedCapacity(self.allocator, 1) catch |err| return Self.notPlaced(err);
            self.placed.append(self.allocator, structure) catch |err| return Self.notPlaced(err);
            const place: u32 = @intCast(self.placed.items.len - 1);
            self.place_of.putAssumeCapacity(structure, place);
            return place;
        }

        /// Whether the tracer's laid-out triangles already hold this frame's
        /// placed meshes: they do while the placed meshes are the laid-out
        /// ones or the first of them (a frame's second scene places its
        /// first's meshes and more, and the next frame's first scene its
        /// first again).
        ///
        /// - `self`: the book.
        /// - `has_buffer`: whether the tracer has laid-out triangles.
        /// - Returns: true when they need not be laid out again.
        pub fn laidOut(self: *const Self, has_buffer: bool) bool {
            return has_buffer and std.mem.startsWith(Structure, self.layout.items, self.placed.items);
        }

        /// Starts laying the placed meshes' triangles out again: where each
        /// starts (`first_triangles`), and how many there are in all.
        ///
        /// - `self`: the book.
        /// - `primitives`: the tracer's primitives.
        /// - Returns: the triangles in all, or null (logged) for want of memory or a placed structure not kept.
        pub fn measureLayout(self: *Self, primitives: *const std.ArrayList(Primitive)) ?usize {
            self.layout.clearRetainingCapacity();
            self.first_triangles.clearRetainingCapacity();
            self.first_triangles.ensureTotalCapacity(self.allocator, self.placed.items.len) catch |err| {
                log.warn("scene not ray traced: {s}", .{@errorName(err)});
                return null;
            };
            var count: usize = 0;
            for (self.placed.items) |structure| {
                self.first_triangles.appendAssumeCapacity(@intCast(count));
                const primitive = self.primitiveOf(primitives, structure) orelse return null;
                count += primitive.triangles.len;
            }
            return count;
        }

        /// Copies the placed meshes' triangles where `measureLayout` put
        /// them, and remembers the layout.
        ///
        /// - `self`: the book.
        /// - `primitives`: the tracer's primitives.
        /// - `contents`: the new buffer's contents, as many triangles as `measureLayout` counted.
        pub fn copyLayout(self: *Self, primitives: *const std.ArrayList(Primitive), contents: [*]mod.SceneHitTriangle) void {
            for (self.placed.items, self.first_triangles.items) |structure, first| {
                // Every placed structure was found as the layout was measured.
                const triangles = (self.primitiveOf(primitives, structure) orelse continue).triangles;
                @memcpy(contents[first..][0..triangles.len], triangles);
            }
            self.layout.appendSlice(self.allocator, self.placed.items) catch |err| {
                // Laid out but not remembered: laid out again next frame.
                self.layout.clearRetainingCapacity();
                log.warn("ray tracing layout not kept: {s}", .{@errorName(err)});
            };
        }

        /// Forgets the layout, so the next frame lays the triangles out
        /// again: what the laid-out triangles hold may no longer be what the
        /// kept primitives do.
        ///
        /// - `self`: the book.
        pub fn forgetLayout(self: *Self) void {
            self.layout.clearRetainingCapacity();
        }

        /// Each triangle's vertex normals of a shape's geometry: a mesh's
        /// read straight from its arrays, any other geometry built first.
        ///
        /// - `self`: the book.
        /// - `arena`: the frame's arena, for a geometry built.
        /// - `geometry`: the geometry.
        /// - Returns: the triangles, owned by the caller (the book's allocator); null (logged) when the geometry could not be had.
        pub fn triangleNormals(self: *Self, arena: std.mem.Allocator, geometry: scenes.SceneGeometry) ?[]mod.SceneHitTriangle {
            switch (geometry) {
                .mesh => |mesh| {
                    mesh.validate() catch |err| {
                        log.warn("ray tracing mesh not built: {s}", .{@errorName(err)});
                        return null;
                    };
                    const triangles = self.allocator.alloc(mod.SceneHitTriangle, mesh.indices.len / 3) catch |err| {
                        log.warn("ray tracing mesh not built: {s}", .{@errorName(err)});
                        return null;
                    };
                    if (mod.SceneHitTriangle.fromMesh(mesh, triangles)) return triangles;
                    self.allocator.free(triangles);
                    return null;
                },
                else => {
                    const data = geometry.build(arena) catch |err| {
                        log.warn("ray tracing mesh not built: {s}", .{@errorName(err)});
                        return null;
                    };
                    return self.trianglesOf(data);
                },
            }
        }

        /// Each triangle's vertex normals of a built geometry.
        ///
        /// - `self`: the book.
        /// - `data`: the built geometry.
        /// - Returns: the triangles, owned by the caller (the book's allocator); null (logged) for want of memory.
        pub fn trianglesOf(self: *Self, data: scenes.SceneGeometryData) ?[]mod.SceneHitTriangle {
            const triangles = self.allocator.alloc(mod.SceneHitTriangle, data.indices.len / 3) catch |err| {
                log.warn("ray tracing mesh not built: {s}", .{@errorName(err)});
                return null;
            };
            mod.SceneHitTriangle.fromData(data, triangles);
            return triangles;
        }

        /// A shape's instance surface: its normal matrix, its color (its
        /// texture's average in when the texture is not sampled), its
        /// highlight, its glow, and where its mesh's triangles start.
        ///
        /// - `self`: the book.
        /// - `shape`: the shape.
        /// - `place`: its mesh's index among the placed ones (`placeIndex`), laid out.
        /// - Returns: the surface.
        pub fn surface(self: *Self, shape: mod.SceneRayShape, place: u32) SceneRaySurface {
            var color = scenes.SceneFrame.linear(shape.material.base_color);
            const texture_index = if (shape.texture) |texture| self.samplerIndex(texture) else -1;
            if (texture_index < 0) if (shape.material.texture) |texture| {
                color = color.multiply(self.tintOf(texture));
            };
            const columns = shape.normal.columns;
            const result = SceneRaySurface{
                .normal_matrix = .{
                    .{ columns[0].x, columns[0].y, columns[0].z, 0 },
                    .{ columns[1].x, columns[1].y, columns[1].z, 0 },
                    .{ columns[2].x, columns[2].y, columns[2].z, 0 },
                },
                .color = .{ color.x, color.y, color.z, @max(shape.material.specular, 0) },
                .first_triangle = self.first_triangles.items[place],
                .shininess = shape.material.shininess,
                .texture = texture_index,
                .emission = shape.material.emissionShare(),
                .emission_strength = shape.material.emissionStrength(),
                .indirect = shape.material.indirectShare(),
                .roughness = shape.material.roughnessShare(),
            };
            return result;
        }

        /// Which of this frame's sampled textures a texture is, added the
        /// first time while there is room.
        ///
        /// - `self`: the book.
        /// - `texture`: the texture.
        /// - Returns: its index, or -1 past `reflected_texture_count` (or when it could not be added).
        pub fn samplerIndex(self: *Self, texture: *sdl_c.SDL_GPUTexture) i32 {
            if (std.mem.findScalar(*sdl_c.SDL_GPUTexture, self.sampled.items, texture)) |index| return @intCast(index);
            if (self.sampled.items.len >= reflected_texture_count) return -1;
            self.sampled.append(self.allocator, texture) catch |err| {
                log.warn("texture shown by its average in reflections: {s}", .{@errorName(err)});
                return -1;
            };
            return @intCast(self.sampled.items.len - 1);
        }

        /// A texture's average color, linear, worked out once and kept by
        /// its key: what a reflection shows a textured surface as.
        ///
        /// - `self`: the book.
        /// - `texture`: the texture.
        /// - Returns: the average (`SceneTexture.average`), white when it has no colors to read.
        pub fn tintOf(self: *Self, texture: scenes.SceneTexture) scenes.Vec3 {
            const key = texture.key();
            if (self.tints.getPtr(key)) |tint| {
                tint.used_in = self.frame_number;
                return tint.color;
            }
            const average = texture.average(tint_samples) orelse return scenes.Vec3.init(1, 1, 1);
            self.tints.put(self.allocator, key, .{ .color = average, .used_in = self.frame_number }) catch |err| {
                log.warn("texture's average not kept: {s}", .{@errorName(err)});
            };
            return average;
        }

        /// Makes room for one more primitive in the list and every map, so
        /// `add` changes nothing unless it can change everything.
        ///
        /// - `self`: the book.
        /// - `primitives`: the tracer's primitives.
        /// - Returns: nothing; propagates allocation failure.
        fn reserve(self: *Self, primitives: *std.ArrayList(Primitive)) std.mem.Allocator.Error!void {
            try primitives.ensureUnusedCapacity(self.allocator, 1);
            try self.primitive_of_key.ensureUnusedCapacity(self.allocator, 1);
            try self.primitive_of_structure.ensureUnusedCapacity(self.allocator, 1);
            try self.primitive_of_source.ensureUnusedCapacity(self.allocator, 1);
        }

        /// Takes a primitive off the list, the maps following the one moved
        /// into its place, and forgets the layout (it may hold its normals,
        /// and its structure's handle may come back as another's).
        ///
        /// - `self`: the book.
        /// - `primitives`: the tracer's primitives.
        /// - `index`: the primitive's index.
        /// - Returns: the primitive, owned by the caller.
        fn removeAt(self: *Self, primitives: *std.ArrayList(Primitive), index: usize) Primitive {
            const removed_primitive = primitives.items[index];
            const place: u32 = @intCast(index);
            Self.forgetIndex(&self.primitive_of_key, removed_primitive.key, place);
            Self.forgetIndex(&self.primitive_of_source, removed_primitive.source, place);
            _ = self.primitive_of_structure.remove(removed_primitive.structure);
            const last = primitives.items.len - 1;
            if (index != last) {
                const moved_primitive = primitives.items[last];
                const from: u32 = @intCast(last);
                Self.moveIndex(&self.primitive_of_key, moved_primitive.key, from, place);
                Self.moveIndex(&self.primitive_of_source, moved_primitive.source, from, place);
                if (self.primitive_of_structure.getPtr(moved_primitive.structure)) |found| found.* = place;
            }
            _ = primitives.swapRemove(index);
            self.forgetLayout();
            return removed_primitive;
        }

        /// Removes a map's entry when it names a given index (another may
        /// have taken the key since).
        ///
        /// - `map`: the map.
        /// - `key`: the entry's key.
        /// - `index`: the index it is removed for.
        fn forgetIndex(map: *std.AutoHashMapUnmanaged(u64, u32), key: u64, index: u32) void {
            const found = map.get(key) orelse return;
            if (found == index) _ = map.remove(key);
        }

        /// Points a map's entry at a primitive's new index when it named its old one.
        ///
        /// - `map`: the map.
        /// - `key`: the entry's key.
        /// - `from`: the old index.
        /// - `to`: the new index.
        fn moveIndex(map: *std.AutoHashMapUnmanaged(u64, u32), key: u64, from: u32, to: u32) void {
            const found = map.getPtr(key) orelse return;
            if (found.* == from) found.* = to;
        }

        /// Logs a structure not placed for want of memory.
        ///
        /// - `failure`: why.
        /// - Returns: null, for the caller to return.
        fn notPlaced(failure: anyerror) ?u32 {
            log.warn("scene not ray traced: {s}", .{@errorName(failure)});
            return null;
        }
    };
}

// -----------------------------------------------------------------------------
// Unit Tests

/// A book over a fake structure handle, for the tests below.
const TestBook = SceneRayBook(?*anyopaque, u32);

/// Test helpers over a `TestBook`.
const TestPrimitives = struct {
    const Self = @This();

    /// A fake structure handle.
    ///
    /// - `number`: which.
    /// - Returns: the handle.
    fn handle(number: usize) ?*anyopaque {
        return @ptrFromInt(0x1000 + number * 16);
    }

    /// Keeps a primitive of one triangle.
    ///
    /// - `book`: the book.
    /// - `primitives`: the list.
    /// - `key`: its key.
    /// - `number`: its handle's number.
    /// - `source`: its source.
    /// - Returns: nothing; propagates allocation failure.
    fn add(book: *TestBook, primitives: *std.ArrayList(TestBook.Primitive), key: u64, number: usize, source: u64) !void {
        const triangles = try book.allocator.alloc(mod.SceneHitTriangle, 1);
        triangles[0] = std.mem.zeroes(mod.SceneHitTriangle);
        triangles[0].uvs[0][0] = @floatFromInt(number);
        if (book.add(primitives, .{ .key = key, .structure = Self.handle(number), .resources = @intCast(number), .triangles = triangles, .used_in = book.frame_number, .source = source, .deforming = source != 0 }) == null) {
            book.allocator.free(triangles);
            return error.OutOfMemory;
        }
    }

    /// Checks every map names each kept primitive where the list holds it.
    ///
    /// - `book`: the book.
    /// - `primitives`: the list.
    /// - Returns: nothing; fails the test when a map disagrees.
    fn expectLevel(book: *const TestBook, primitives: *const std.ArrayList(TestBook.Primitive)) !void {
        try std.testing.expectEqual(primitives.items.len, book.primitive_of_structure.count());
        try std.testing.expectEqual(primitives.items.len, book.primitive_of_key.count());
        for (primitives.items, 0..) |primitive, index| {
            try std.testing.expectEqual(@as(?u32, @intCast(index)), book.primitive_of_structure.get(primitive.structure));
            try std.testing.expectEqual(@as(?u32, @intCast(index)), book.primitive_of_key.get(primitive.key));
            try std.testing.expectEqual(@as(f32, @floatFromInt(primitive.resources)), primitive.triangles[0].uvs[0][0]);
        }
        var sources = book.primitive_of_source.iterator();
        while (sources.next()) |entry| try std.testing.expectEqual(entry.key_ptr.*, primitives.items[entry.value_ptr.*].source);
    }
};

test {
    std.testing.refAllDecls(@This());
    std.testing.refAllDecls(TestBook);
}

test "a new generation retires the earlier ones not placed this frame, the maps kept level" {
    var book = TestBook.init(std.testing.allocator);
    var primitives: std.ArrayList(TestBook.Primitive) = .empty;
    defer book.deinit(&primitives);
    book.nextFrame(1);
    try TestPrimitives.add(&book, &primitives, 10, 0, 0);
    try TestPrimitives.add(&book, &primitives, 20, 1, 7);
    try TestPrimitives.add(&book, &primitives, 30, 2, 9);
    try std.testing.expectEqual(@as(?u32, 0), book.placeIndex(TestPrimitives.handle(0)));
    try std.testing.expectEqual(@as(?u32, 1), book.placeIndex(TestPrimitives.handle(1)));
    try std.testing.expectEqual(@as(?u32, 0), book.placeIndex(TestPrimitives.handle(0)));
    try std.testing.expect(book.measureLayout(&primitives) != null);
    var laid_out: [2]mod.SceneHitTriangle = undefined;
    book.copyLayout(&primitives, &laid_out);
    try std.testing.expect(book.laidOut(true));
    try TestPrimitives.expectLevel(&book, &primitives);

    // The next frame builds source 7's next generation: the earlier one goes, and the layout with it.
    book.nextFrame(2);
    try std.testing.expect(book.find(&primitives, 10) != null);
    try std.testing.expect(book.find(&primitives, 21) == null);
    try TestPrimitives.add(&book, &primitives, 21, 3, 7);
    var cursor: usize = 0;
    const older = book.takeOlderGeneration(&primitives, 7, &cursor) orelse return error.TestExpectedEqual;
    defer std.testing.allocator.free(older.triangles);
    try std.testing.expectEqual(TestPrimitives.handle(1), older.structure);
    try std.testing.expectEqual(null, book.takeOlderGeneration(&primitives, 7, &cursor));
    try std.testing.expectEqual(@as(usize, 0), book.layout.items.len);
    try std.testing.expectEqual(@as(usize, 3), primitives.items.len);
    try TestPrimitives.expectLevel(&book, &primitives);
    try std.testing.expectEqual(TestPrimitives.handle(3), primitives.items[book.primitive_of_source.get(7).?].structure);
    try std.testing.expect(book.find(&primitives, 21) != null);

    // A generation placed this frame stays while another shape may show it.
    try TestPrimitives.add(&book, &primitives, 22, 4, 7);
    cursor = 0;
    try std.testing.expectEqual(null, book.takeOlderGeneration(&primitives, 7, &cursor));
    // A primitive (no source) has no generations.
    cursor = 0;
    try std.testing.expectEqual(null, book.takeOlderGeneration(&primitives, 0, &cursor));

    // A deforming generation is found by its source until it is placed, and rekeyed.
    book.nextFrame(3);
    const deforming = book.deformingOf(&primitives, 7) orelse return error.TestExpectedEqual;
    try std.testing.expectEqual(TestPrimitives.handle(4), deforming.structure);
    try std.testing.expect(book.rekey(&primitives, deforming, 23));
    try std.testing.expect(book.find(&primitives, 22) == null);
    try std.testing.expect(book.find(&primitives, 23) != null);
    try std.testing.expectEqual(null, book.deformingOf(&primitives, 7));
    try TestPrimitives.expectLevel(&book, &primitives);

    // Unused past `idle_frames`, the rest go, the maps empty with the list.
    book.nextFrame(3 + TestBook.idle_frames + 1);
    cursor = 0;
    var idle: usize = 0;
    while (book.takeIdle(&primitives, &cursor)) |primitive| {
        std.testing.allocator.free(primitive.triangles);
        idle += 1;
        try TestPrimitives.expectLevel(&book, &primitives);
    }
    try std.testing.expectEqual(@as(usize, 4), idle);
    try std.testing.expectEqual(@as(usize, 0), primitives.items.len);
    try std.testing.expectEqual(@as(u32, 0), book.primitive_of_source.count());
}

test "a frame's placed structures are laid out in their order, kept while a later frame places their first" {
    var book = TestBook.init(std.testing.allocator);
    var primitives: std.ArrayList(TestBook.Primitive) = .empty;
    defer book.deinit(&primitives);
    book.nextFrame(1);
    for (0..3) |number| try TestPrimitives.add(&book, &primitives, number, number, 0);
    for ([_]usize{ 2, 0, 1 }) |number| _ = book.placeIndex(TestPrimitives.handle(number));
    try std.testing.expect(!book.laidOut(false));
    try std.testing.expectEqual(@as(?usize, 3), book.measureLayout(&primitives));
    var laid_out: [3]mod.SceneHitTriangle = undefined;
    book.copyLayout(&primitives, &laid_out);
    for (laid_out, [_]f32{ 2, 0, 1 }) |triangle, number| try std.testing.expectEqual(number, triangle.uvs[0][0]);
    try std.testing.expectEqualSlices(u32, &.{ 0, 1, 2 }, book.first_triangles.items);
    book.nextFrame(2);
    _ = book.placeIndex(TestPrimitives.handle(2));
    try std.testing.expect(book.laidOut(true));
    _ = book.placeIndex(TestPrimitives.handle(1));
    try std.testing.expect(!book.laidOut(true));
}
