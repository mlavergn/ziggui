//! A mesh triangle as both ray tracers' shaders read it where a ray meets
//! it (`SceneHitTriangle` in `scene_traced.metal` and, std430, in
//! `scene_traced.frag`): its vertices' normals and texture coordinates.

const std = @import("std");
const log = std.log.scoped(.ziggui_scene_hit_triangle);
const scenes = @import("scenes");

/// A mesh triangle's vertex normals and texture coordinates, as
/// `SceneHitTriangle` in the shaders.
pub const SceneHitTriangle = extern struct {
    const Self = @This();

    /// The three vertices' normals, in the mesh's space (w unused).
    normals: [3][4]f32,
    /// The three vertices' texture coordinates.
    uvs: [3][2]f32,
    /// Padding to the shaders' layout.
    unused: [2]f32 = .{ 0, 0 },

    /// Writes each triangle of a mesh straight from its arrays, with no
    /// copy of the mesh between: uvs are zero where it has none.
    ///
    /// - `mesh`: the mesh, its indices in range (`SceneMesh.validate`).
    /// - `triangles`: one per three of the mesh's indices.
    /// - Returns: false (logged) when the mesh does not fit `triangles` or an index is out of range; `triangles` is then partly written.
    pub fn fromMesh(mesh: scenes.SceneMesh, triangles: []Self) bool {
        if (mesh.indices.len != triangles.len * 3 or mesh.normals.len != mesh.positions.len) {
            log.warn("ray tracing mesh not built: {d} indices for {d} triangles", .{ mesh.indices.len, triangles.len });
            return false;
        }
        const uvs: []const [2]f32 = mesh.uvs orelse &.{};
        for (triangles, 0..) |*triangle, index| {
            triangle.unused = .{ 0, 0 };
            for (&triangle.normals, &triangle.uvs, mesh.indices[index * 3 ..][0..3]) |*normal, *uv, vertex_index| {
                if (vertex_index >= mesh.normals.len) {
                    log.warn("ray tracing mesh not built: index {d} past {d} vertices", .{ vertex_index, mesh.normals.len });
                    return false;
                }
                const mesh_normal = mesh.normals[vertex_index];
                normal.* = .{ mesh_normal[0], mesh_normal[1], mesh_normal[2], 0 };
                uv.* = if (vertex_index < uvs.len) uvs[vertex_index] else .{ 0, 0 };
            }
        }
        return true;
    }

    /// Writes each triangle of a built geometry from its vertices.
    ///
    /// - `data`: the built geometry, its indices in range (`SceneGeometry.build` checks them).
    /// - `triangles`: one per three of its indices.
    pub fn fromData(data: scenes.SceneGeometryData, triangles: []Self) void {
        for (triangles, 0..) |*triangle, index| {
            triangle.unused = .{ 0, 0 };
            for (&triangle.normals, &triangle.uvs, data.indices[index * 3 ..][0..3]) |*normal, *uv, vertex_index| {
                const vertex = data.vertices[vertex_index];
                normal.* = .{ vertex.normal[0], vertex.normal[1], vertex.normal[2], 0 };
                uv.* = vertex.uv;
            }
        }
    }
};

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    // Nothing here does I/O to trace.
    _ = log;
}

test "a hit triangle has the shaders' layout" {
    try std.testing.expectEqual(@as(usize, 80), @sizeOf(SceneHitTriangle));
    try std.testing.expectEqual(@as(usize, 48), @offsetOf(SceneHitTriangle, "uvs"));
}

test "a mesh's triangles are read from its arrays as a built mesh's are, and a bad index is refused" {
    const allocator = std.testing.allocator;
    const positions = [_][3]f32{ .{ 0, 0, 0 }, .{ 1, 0, 0 }, .{ 0, 1, 0 }, .{ 1, 1, 0 } };
    const normals = [_][3]f32{ .{ 0, 0, 1 }, .{ 0, 1, 0 }, .{ 1, 0, 0 }, .{ 0, 0, -1 } };
    const uvs = [_][2]f32{ .{ 0, 0 }, .{ 1, 0 }, .{ 0, 1 }, .{ 1, 1 } };
    const indices = [_]u32{ 0, 1, 2, 2, 1, 3 };
    const mesh = scenes.SceneMesh{ .positions = &positions, .normals = &normals, .uvs = &uvs, .indices = &indices };
    var direct: [2]SceneHitTriangle = undefined;
    try std.testing.expect(SceneHitTriangle.fromMesh(mesh, &direct));
    var data = try (scenes.SceneGeometry{ .mesh = mesh }).build(allocator);
    defer data.deinit(allocator);
    var built: [2]SceneHitTriangle = undefined;
    SceneHitTriangle.fromData(data, &built);
    try std.testing.expectEqualSlices(u8, std.mem.sliceAsBytes(&built), std.mem.sliceAsBytes(&direct));
    try std.testing.expectEqualSlices(f32, &.{ 0, 1, 0, 0 }, &direct[1].normals[1]);
    try std.testing.expectEqualSlices(f32, &.{ 1, 1 }, &direct[1].uvs[2]);
    // Without uvs, zero; an index past the vertices, or the wrong count, refused.
    var plain = mesh;
    plain.uvs = null;
    try std.testing.expect(SceneHitTriangle.fromMesh(plain, &direct));
    try std.testing.expectEqualSlices(f32, &.{ 0, 0 }, &direct[0].uvs[1]);
    var past = plain;
    past.indices = &.{ 0, 1, 4, 0, 1, 2 };
    try std.testing.expect(!SceneHitTriangle.fromMesh(past, &direct));
    try std.testing.expect(!SceneHitTriangle.fromMesh(plain, direct[0..1]));
}
