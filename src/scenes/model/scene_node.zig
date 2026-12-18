//! A node of a scene: its place, and what it shows, lights or sees from.

const std = @import("std");
const log = std.log.scoped(.ziggui_scene_node);
const mod = @import("module.zig");
const scenes = @import("../module.zig");

/// A node of a `Scene` (SceneKit's `SCNNode`): a transform in its parent's
/// space and, each optional, a shape with its material, a light and a
/// camera, all moving with it and its children. The scene keeps its parent.
pub const SceneNode = struct {
    const Self = @This();

    /// A name for the app's own use.
    name: []const u8 = "",
    /// Its place in its parent's space.
    transform: mod.SceneTransform = .{},
    /// The shape it shows, or null for none.
    geometry: ?mod.SceneGeometry = null,
    /// How its shape's surface looks.
    material: mod.SceneMaterial = .{},
    /// A light it carries, or null for none.
    light: ?mod.SceneLight = null,
    /// A camera it carries, or null for none.
    camera: ?mod.SceneCamera = null,
    /// Whether its shape casts shadows from directional lights.
    casts_shadows: bool = true,
    /// Whether its shape shows the shadows cast onto it.
    receives_shadows: bool = true,
    /// Whether it and its children are left out of the scene.
    hidden: bool = false,
    /// Whether its shape only casts its shadow: not drawn, nor shown in
    /// reflections (the body of a first-person viewer, say, whose eyes
    /// are inside it).
    shadow_only: bool = false,
    /// Whether its shape is left out of what the camera sees, though it
    /// casts its shadow (in shadow maps and to rays) and shows in traced
    /// reflections: a first-person viewer's head, seen in a window but never
    /// from inside. Only its own shape; its children are drawn as they say.
    camera_hidden: bool = false,
    /// Whether reflection rays meet its shape (a sky dome an environment
    /// stands in for need not be met).
    reflected: bool = true,
    /// How opaque its shape and its children's are, 0 to 1, multiplied down
    /// the tree (SceneKit's `opacity`): below 1 its shape blends as a
    /// translucent one (drawn back to front, casting no shadow), at 0 it is
    /// not drawn. Its light and camera are unaffected.
    opacity: f32 = 1,
    /// When its shape draws among the others (SceneKit's `renderingOrder`):
    /// lower first. Translucent shapes draw by it, then back to front among
    /// those of one order, so a sky's layers (stars behind clouds) keep their
    /// order whatever their distance; opaque shapes draw by it too (their
    /// depth test settles what shows). Not inherited by its children.
    rendering_order: i32 = 0,

    /// Turns the node so its -Z looks at a point, its +Y leaning up, both in
    /// its parent's space (SceneKit's `look(at:)`). A point at the node's own
    /// position leaves it as it is.
    ///
    /// - `self`: the node.
    /// - `target`: the point, in the parent's space.
    /// - `up`: the direction up should lean toward.
    pub fn lookAt(self: *Self, target: scenes.Vec3, up: scenes.Vec3) void {
        const forward = target.sub(self.transform.position);
        if (forward.length() == 0) return;
        self.transform.rotation = scenes.Quaternion.lookRotation(forward, up);
    }
};

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    // Nothing here does I/O to trace.
    _ = log;
}

test "look-at turns a node's -Z toward the point" {
    var node = SceneNode{ .transform = .{ .position = scenes.Vec3.init(3, 0, 0) } };
    node.lookAt(scenes.Vec3.zero, scenes.Vec3.up);
    const forward = node.transform.rotation.rotate(scenes.Vec3.init(0, 0, -1));
    try std.testing.expect(forward.approxEql(scenes.Vec3.init(-1, 0, 0), 1e-5));
    // Looking at its own position changes nothing.
    const before = node.transform.rotation;
    node.lookAt(node.transform.position, scenes.Vec3.up);
    try std.testing.expectEqual(before, node.transform.rotation);
}
