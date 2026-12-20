//! How much of the sky's light a ray-traced scene's nooks keep out.

const std = @import("std");
const log = std.log.scoped(.ziggui_scene_ambient_occlusion);

/// How a ray-traced scene finds how much of the sky each point sees: a few
/// short rays from it over the hemisphere its surface faces (more toward
/// straight out, as the sky lights it), each meeting a shadow caster within
/// `reach` keeping out a share of the ambient light (`Scene.sky_light` or
/// `Scene.ambient`) and of the lights that cast no shadow, the less the
/// farther it meets it. Corners, a rock's foot, the sand under a towel
/// darken; open ground is as lit. Each pixel turns its rays, so few of them
/// dither rather than band. Metal with ray tracing only; elsewhere none.
pub const SceneAmbientOcclusion = struct {
    const Self = @This();

    /// The most rays a point sends.
    pub const max_rays = 32;

    /// The rays each point sends, 1 to `max_rays`: more is smoother and costs more.
    rays: u32 = 6,
    /// How far a ray looks for what keeps the sky out, in the scene's units.
    reach: f32 = 1.5,
    /// How much of the occlusion found is applied, 0 to 1.
    strength: f32 = 1,

    /// The rays as the shaders take them: between 1 and `max_rays`.
    ///
    /// - `self`: the occlusion.
    /// - Returns: the rays.
    pub fn rayCount(self: *const Self) u32 {
        return std.math.clamp(self.rays, 1, max_rays);
    }

    /// The reach as the shaders take it: 0 (no occlusion) for one not a
    /// finite number above 0.
    ///
    /// - `self`: the occlusion.
    /// - Returns: the reach.
    pub fn effectiveReach(self: *const Self) f32 {
        return if (self.reach > 0 and std.math.isFinite(self.reach)) self.reach else 0;
    }

    /// The strength kept between 0 and 1; 0 for one that is not a number.
    ///
    /// - `self`: the occlusion.
    /// - Returns: the strength.
    pub fn strengthShare(self: *const Self) f32 {
        return if (self.strength > 0) @min(self.strength, 1) else 0;
    }
};

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    // Nothing here does I/O to trace.
    _ = log;
}

test "ambient occlusion keeps its rays, reach and strength in range" {
    try std.testing.expectEqual(@as(u32, 1), (SceneAmbientOcclusion{ .rays = 0 }).rayCount());
    try std.testing.expectEqual(@as(u32, 32), (SceneAmbientOcclusion{ .rays = 100 }).rayCount());
    try std.testing.expectEqual(@as(f32, 0), (SceneAmbientOcclusion{ .reach = -1 }).effectiveReach());
    try std.testing.expectEqual(@as(f32, 0), (SceneAmbientOcclusion{ .reach = std.math.inf(f32) }).effectiveReach());
    try std.testing.expectEqual(@as(f32, 1), (SceneAmbientOcclusion{ .strength = 3 }).strengthShare());
    try std.testing.expectEqual(@as(f32, 0), (SceneAmbientOcclusion{ .strength = std.math.nan(f32) }).strengthShare());
}
