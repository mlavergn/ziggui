//! The air a scene's distant surfaces fade into.

const std = @import("std");
const log = std.log.scoped(.ziggui_scene_atmosphere);
const scenes = @import("../module.zig");

/// The air between the eye and what it sees (aerial perspective): a lit
/// surface's light dims with the air it crosses and the haze's light takes
/// its place, so distant hills pale toward the horizon's color and a sea
/// meets the sky in a band of haze rather than a line. The air thins with
/// height, so a ray climbing toward a hilltop crosses less of it than one
/// along the ground. The haze's color is the horizon's in the ray's
/// direction, from `horizon`'s colors around it, so it can match a sky
/// painted brighter toward the sun. Surfaces giving off their whole color
/// (`SceneMaterial.emission` 1: a sky, the sun) are left as they are, as a
/// painted sky holds its own haze. Metal only; elsewhere no haze.
pub const SceneAtmosphere = struct {
    const Self = @This();

    /// How many colors the horizon is described by.
    pub const horizon_colors = 8;

    /// How far light travels along the ground (at `base_height`) before the
    /// haze has taken 63% of it (1 − 1/e), in the scene's units.
    distance: f32 = 2600,
    /// How quickly the air thins with height: its density falls by e every
    /// this much higher, in the scene's units; 0 or less (or not finite) for
    /// air as dense at every height.
    scale_height: f32 = 1200,
    /// The height the air is `distance` dense at.
    base_height: f32 = 0,
    /// The haze's color, linear (as a light, before `Scene.exposure`),
    /// looking toward each of `horizon_colors` directions around the
    /// horizon: the first along +X, then on toward +Z (as
    /// `SceneEnvironment`'s texture runs), each the next an eighth of a turn
    /// on; mixed between the two either side of a ray.
    horizon: [horizon_colors]scenes.Vec3 = @splat(scenes.Vec3.one),

    /// An atmosphere whose haze is one color all around.
    ///
    /// - `color`: the haze, linear.
    /// - `distance`: as `distance`.
    /// - Returns: the atmosphere.
    pub fn even(color: scenes.Vec3, distance: f32) Self {
        return .{ .distance = distance, .horizon = @splat(color) };
    }

    /// The direction of one of the horizon's colors.
    ///
    /// - `index`: which, 0 to `horizon_colors` − 1.
    /// - Returns: the unit vector, level.
    pub fn horizonDirection(index: usize) scenes.Vec3 {
        const angle = @as(f32, @floatFromInt(index)) * 2 * std.math.pi / @as(f32, horizon_colors);
        return scenes.Vec3.init(@cos(angle), 0, @sin(angle));
    }

    /// One over the distance, as the shaders take it: 0 (no haze) for a
    /// distance not a finite number above 0.
    ///
    /// - `self`: the atmosphere.
    /// - Returns: the density along the ground.
    pub fn density(self: *const Self) f32 {
        return if (self.distance > 0 and std.math.isFinite(self.distance)) 1 / self.distance else 0;
    }

    /// The scale height as the shaders take it: 0 for air even at every height.
    ///
    /// - `self`: the atmosphere.
    /// - Returns: the scale height.
    pub fn effectiveScaleHeight(self: *const Self) f32 {
        return if (self.scale_height > 0 and std.math.isFinite(self.scale_height)) self.scale_height else 0;
    }

    /// How much of a surface's light reaches the eye across the air: what
    /// the shaders compute (`air_kept` in `scene.metal`, kept in step with this).
    ///
    /// - `self`: the atmosphere.
    /// - `eye`: where it's seen from.
    /// - `point`: the surface's point.
    /// - Returns: the share, 0 to 1.
    pub fn transmittance(self: *const Self, eye: scenes.Vec3, point: scenes.Vec3) f32 {
        const reach = point.sub(eye).length();
        return @exp(-Self.opticalDepth(self.density(), self.effectiveScaleHeight(), self.base_height, eye.y, point.y, reach));
    }

    /// The air crossed between two heights over a distance, as a multiple of
    /// `distance`: its density integrated along the straight line.
    ///
    /// - `ground_density`: one over the distance.
    /// - `scale_height`: as `effectiveScaleHeight`.
    /// - `base_height`: as `base_height`.
    /// - `from`: the eye's height.
    /// - `to`: the point's height.
    /// - `reach`: the distance between them.
    /// - Returns: the optical depth.
    fn opticalDepth(ground_density: f32, scale_height: f32, base_height: f32, from: f32, to: f32, reach: f32) f32 {
        if (scale_height <= 0) return ground_density * reach;
        const start = @exp(-(from - base_height) / scale_height);
        const rise = to - from;
        // Climbing hardly at all: the density where it starts.
        if (@abs(rise) < 1e-3 * scale_height) return ground_density * reach * start;
        const end = @exp(-(to - base_height) / scale_height);
        return ground_density * reach * scale_height * (start - end) / rise;
    }
};

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    // Nothing here does I/O to trace.
    _ = log;
}

test "the air dims a surface by e at its distance, and none with no distance" {
    const air = SceneAtmosphere{ .distance = 1000, .scale_height = 0 };
    try std.testing.expectApproxEqAbs(@as(f32, @exp(-1.0)), air.transmittance(scenes.Vec3.zero, scenes.Vec3.init(1000, 0, 0)), 1e-5);
    try std.testing.expectEqual(@as(f32, 1), (SceneAtmosphere{ .distance = 0 }).transmittance(scenes.Vec3.zero, scenes.Vec3.init(1000, 0, 0)));
    try std.testing.expectEqual(@as(f32, 1), (SceneAtmosphere{ .distance = std.math.inf(f32) }).transmittance(scenes.Vec3.zero, scenes.Vec3.init(1000, 0, 0)));
}

test "thinner air above lets more of a hilltop's light through than of a shore as far off" {
    const air = SceneAtmosphere{ .distance = 1000, .scale_height = 500 };
    const shore = air.transmittance(scenes.Vec3.zero, scenes.Vec3.init(1000, 0, 0));
    const hilltop = air.transmittance(scenes.Vec3.zero, scenes.Vec3.init(1000, 300, 0));
    try std.testing.expectApproxEqAbs(@as(f32, @exp(-1.0)), shore, 1e-5);
    try std.testing.expect(hilltop > shore + 0.05);
    // Level but higher up: thinner all the way.
    try std.testing.expect(air.transmittance(scenes.Vec3.init(0, 300, 0), scenes.Vec3.init(1000, 300, 0)) > shore + 0.05);
}

test "the horizon's colors run from +X toward +Z" {
    try std.testing.expect(SceneAtmosphere.horizonDirection(0).approxEql(scenes.Vec3.init(1, 0, 0), 1e-6));
    try std.testing.expect(SceneAtmosphere.horizonDirection(2).approxEql(scenes.Vec3.init(0, 0, 1), 1e-6));
    const air = SceneAtmosphere.even(scenes.Vec3.init(0.5, 0.6, 0.7), 300);
    try std.testing.expectEqual(@as(f32, 300), air.distance);
    try std.testing.expect(air.horizon[5].approxEql(scenes.Vec3.init(0.5, 0.6, 0.7), 0));
}
