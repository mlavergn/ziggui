//! What a scene's reflections show where they meet nothing.

const std = @import("std");
const log = std.log.scoped(.ziggui_scene_environment);
const mod = @import("module.zig");

/// What a scene's reflections see where they meet nothing, in every
/// direction (rather than `Scene.background`'s one color): an
/// equirectangular texture, u around the horizon from +X toward +Z, v down
/// from straight up (+Y) to `max_polar_deg` (a direction lower than that
/// sees its last row); and over it, in order, its `overlays`, each where the
/// ray crosses its plane ahead, by its texel's alpha, fading where the ray
/// grazes the plane and into what's behind it by the air crossed to it
/// (`Scene.atmosphere`, as a surface that far fades). Sampled a little
/// blurred (`blur` levels), so a rippled surface's reflection doesn't
/// sparkle. Ray-traced scenes on Metal only; elsewhere reflections see
/// `Scene.background`.
pub const SceneEnvironment = struct {
    const Self = @This();

    /// The most overlays drawn; those past it are left out.
    pub const max_overlays = 4;

    /// The texture.
    texture: mod.SceneTexture,
    /// How far down from straight up it reaches, in degrees.
    max_polar_deg: f32 = 180,
    /// What its colors and its overlays' are multiplied by (as
    /// `SceneMaterial.emission_strength`); 1 for one not a finite number above 0.
    strength: f32 = 1,
    /// The mipmap level reflections sample, for a soft sky.
    blur: f32 = 1.5,
    /// Textures on planes laid over it, later over earlier; the slice must
    /// outlive the frames that draw the scene.
    overlays: []const mod.ScenePlaneTexture = &.{},

    /// The strength as the shaders take it: 1 for one not a finite number
    /// above 0.
    ///
    /// - `self`: the environment.
    /// - Returns: the strength.
    pub fn effectiveStrength(self: *const Self) f32 {
        return if (self.strength > 0 and std.math.isFinite(self.strength)) self.strength else 1;
    }
};

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    // Nothing here does I/O to trace.
    _ = log;
}

test "an environment's strength is 1 unless it is a finite number above 0" {
    const pixels: [4]u8 = @splat(255);
    const texture = mod.SceneTexture{ .image = .{ .width = 1, .height = 1, .pixels = &pixels } };
    try std.testing.expectEqual(@as(f32, 2.5), (SceneEnvironment{ .texture = texture, .strength = 2.5 }).effectiveStrength());
    try std.testing.expectEqual(@as(f32, 1), (SceneEnvironment{ .texture = texture, .strength = 0 }).effectiveStrength());
    try std.testing.expectEqual(@as(f32, 1), (SceneEnvironment{ .texture = texture, .strength = -3 }).effectiveStrength());
    try std.testing.expectEqual(@as(f32, 1), (SceneEnvironment{ .texture = texture, .strength = std.math.nan(f32) }).effectiveStrength());
    try std.testing.expectEqual(@as(f32, 1), (SceneEnvironment{ .texture = texture, .strength = std.math.inf(f32) }).effectiveStrength());
}
