//! The light a scene's sky and surroundings shed on a surface by the way it faces.

const std = @import("std");
const log = std.log.scoped(.ziggui_scene_sky_light);
const mod = @import("module.zig");
const scenes = @import("../module.zig");
const renderer = @import("renderer");

/// Gathers the light arriving from each direction into a sky light.
pub const SceneSkyLightBuilder = struct {
    const Self = @This();

    /// The radiance projected onto each basis function, weighted by solid angle.
    sums: [9]scenes.Vec3 = @splat(scenes.Vec3.zero),

    /// Adds the light arriving from one direction over a solid angle.
    ///
    /// - `self`: the builder.
    /// - `direction`: where the light comes from, a unit vector.
    /// - `radiance`: its color, linear (as `Scene.ambient` would be).
    /// - `solid_angle`: the steradians it stands for; the samples should
    ///   cover the whole sphere (4π in all), else what's missing is dark.
    pub fn add(self: *Self, direction: scenes.Vec3, radiance: scenes.Vec3, solid_angle: f32) void {
        const values = SceneSkyLight.basis(direction);
        for (&self.sums, values) |*sum, value| sum.* = sum.add(radiance.scale(value * solid_angle));
    }

    /// The sky light the samples make.
    ///
    /// - `self`: the builder.
    /// - Returns: the sky light.
    pub fn finish(self: *const Self) SceneSkyLight {
        // Each band convolved with the cosine lobe (π, 2π/3, π/4), over π
        // (a surface's light as `ambient` gives it), times its basis
        // function's constant, so the shaders evaluate a bare polynomial.
        const scales = [9]f32{
            0.282095,
            0.488603 * 2.0 / 3.0,
            0.488603 * 2.0 / 3.0,
            0.488603 * 2.0 / 3.0,
            1.092548 / 4.0,
            1.092548 / 4.0,
            0.315392 / 4.0,
            1.092548 / 4.0,
            0.546274 / 4.0,
        };
        var result = SceneSkyLight{};
        for (&result.coefficients, self.sums, scales) |*coefficient, sum, scale| coefficient.* = sum.scale(scale);
        return result;
    }
};

/// The light that reaches a surface from every direction at once (a sky's,
/// the ground's bounce), by the way the surface faces: in place of
/// `Scene.ambient`'s one color, a roof lit by the blue overhead, a wall
/// toward the sunset warmer, the underside of a ledge by the sand below.
/// Held as the irradiance's nine spherical harmonics (Ramamoorthi and
/// Hanrahan), which keep its broad shape and lose only detail the cosine
/// lobe blurs away anyway. Built from samples of the light arriving from
/// each direction (`SceneSkyLightBuilder`), from an environment
/// (`fromEnvironment`), or even (`uniform`). A surface facing a sky of even radiance L gets L, as
/// `Scene.ambient` would light it. Metal only; elsewhere `Scene.ambient`.
pub const SceneSkyLight = struct {
    const Self = @This();

    /// The coefficients, linear, each scaled so the irradiance over π
    /// toward a unit normal n is c0 + c1·y + c2·z + c3·x + c4·xy + c5·yz +
    /// c6·(3z² − 1) + c7·xz + c8·(x² − y²).
    coefficients: [9]scenes.Vec3 = @splat(scenes.Vec3.zero),

    /// An even light from every direction: as `Scene.ambient` of that color.
    ///
    /// - `color`: the light, linear.
    /// - Returns: the sky light.
    pub fn uniform(color: scenes.Vec3) Self {
        var result = Self{};
        result.coefficients[0] = color;
        return result;
    }

    /// The light an environment sheds: its texture sampled over the sphere
    /// (`columns` around, half as many down), times its strength, its
    /// overlays left out. Directions past its last row (`max_polar_deg`) see
    /// `below`, or that row where `below` is null.
    ///
    /// - `environment`: the environment, its texture's pixels sRGB.
    /// - `below`: the light from under the environment's reach (the ground's
    ///   bounce), linear, or null.
    /// - `columns`: the samples around the horizon, at least 4.
    /// - Returns: the sky light; dark for a texture without whole sRGB pixels.
    pub fn fromEnvironment(environment: mod.SceneEnvironment, below: ?scenes.Vec3, columns: u32) Self {
        const texture = environment.texture;
        const image = texture.image;
        if (texture.format != .srgb8 or image.width == 0 or image.height == 0 or !texture.isWhole()) return .{};
        const around = @max(columns, 4);
        const down = around / 2;
        const strength = environment.effectiveStrength();
        const max_polar = std.math.degreesToRadians(std.math.clamp(environment.max_polar_deg, 1, 180));
        const step_polar = std.math.pi / @as(f32, @floatFromInt(down));
        const step_around = 2 * std.math.pi / @as(f32, @floatFromInt(around));
        var builder = SceneSkyLightBuilder{};
        for (0..down) |row| {
            const polar = (@as(f32, @floatFromInt(row)) + 0.5) * step_polar;
            const solid_angle = @sin(polar) * step_polar * step_around;
            for (0..around) |column| {
                const azimuth = (@as(f32, @floatFromInt(column)) + 0.5) * step_around;
                const direction = scenes.Vec3.init(@sin(polar) * @cos(azimuth), @cos(polar), @sin(polar) * @sin(azimuth));
                const radiance = if (polar > max_polar and below != null) below.? else seen: {
                    const horizontal_share = azimuth / (2 * std.math.pi);
                    const vertical_share = @min(polar / max_polar, 1);
                    const x: usize = @min(@as(usize, @intFromFloat(horizontal_share * @as(f32, @floatFromInt(image.width)))), image.width - 1);
                    const y: usize = @min(@as(usize, @intFromFloat(vertical_share * @as(f32, @floatFromInt(image.height)))), image.height - 1);
                    const pixel = image.pixels[(y * image.width + x) * 4 ..][0..4];
                    const color = renderer.Color{ .r = @as(f32, @floatFromInt(pixel[0])) / 255, .g = @as(f32, @floatFromInt(pixel[1])) / 255, .b = @as(f32, @floatFromInt(pixel[2])) / 255 };
                    break :seen mod.SceneFrame.linear(color).scale(strength);
                };
                builder.add(direction, radiance, solid_angle);
            }
        }
        return builder.finish();
    }

    /// The light a surface facing a direction gets, as `Scene.ambient` would
    /// give it: what the shaders compute (`sky_irradiance` in `scene.metal`,
    /// kept in step with this).
    ///
    /// - `self`: the sky light.
    /// - `normal`: the way the surface faces, a unit vector.
    /// - Returns: the light, linear, never below 0.
    pub fn irradiance(self: *const Self, normal: scenes.Vec3) scenes.Vec3 {
        const x = normal.x;
        const y = normal.y;
        const z = normal.z;
        const terms = [9]f32{ 1, y, z, x, x * y, y * z, 3 * z * z - 1, x * z, x * x - y * y };
        var sum = scenes.Vec3.zero;
        for (self.coefficients, terms) |coefficient, term| sum = sum.add(coefficient.scale(term));
        return sum.max(scenes.Vec3.zero);
    }

    /// Whether every coefficient is a finite number: one that isn't would
    /// light everything black or white, so the scene's ambient lights instead.
    ///
    /// - `self`: the sky light.
    /// - Returns: true when it is.
    pub fn isFinite(self: *const Self) bool {
        for (self.coefficients) |coefficient| {
            if (!std.math.isFinite(coefficient.x) or !std.math.isFinite(coefficient.y) or !std.math.isFinite(coefficient.z)) return false;
        }
        return true;
    }

    /// The real spherical harmonics up to the second band at a direction.
    ///
    /// - `direction`: a unit vector.
    /// - Returns: the nine values.
    fn basis(direction: scenes.Vec3) [9]f32 {
        const x = direction.x;
        const y = direction.y;
        const z = direction.z;
        return .{
            0.282095,
            0.488603 * y,
            0.488603 * z,
            0.488603 * x,
            1.092548 * x * y,
            1.092548 * y * z,
            0.315392 * (3 * z * z - 1),
            1.092548 * x * z,
            0.546274 * (x * x - y * y),
        };
    }
};

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    // Nothing here does I/O to trace.
    _ = log;
}

test "an even sky lights a surface the same whichever way it faces" {
    const sky = SceneSkyLight.uniform(scenes.Vec3.init(0.2, 0.4, 0.8));
    try std.testing.expect(sky.irradiance(scenes.Vec3.up).approxEql(scenes.Vec3.init(0.2, 0.4, 0.8), 1e-6));
    try std.testing.expect(sky.irradiance(scenes.Vec3.init(0, 0, -1)).approxEql(scenes.Vec3.init(0.2, 0.4, 0.8), 1e-6));
}

test "a sky gathered from an even environment lights as that environment's color" {
    const pixels: [4 * 4]u8 = @splat(255);
    const environment = mod.SceneEnvironment{ .texture = .{ .image = .{ .width = 2, .height = 2, .pixels = &pixels } }, .strength = 0.5 };
    const sky = SceneSkyLight.fromEnvironment(environment, null, 64);
    try std.testing.expect(sky.isFinite());
    for ([_]scenes.Vec3{ scenes.Vec3.up, scenes.Vec3.init(0, -1, 0), scenes.Vec3.init(1, 0, 0), scenes.Vec3.init(0.6, 0, -0.8) }) |normal| {
        try std.testing.expect(sky.irradiance(normal).approxEql(scenes.Vec3.init(0.5, 0.5, 0.5), 0.01));
    }
}

test "a bright sky over dark ground lights what faces up, barely what faces down" {
    const pixels: [4 * 4]u8 = @splat(255);
    // The texture reaches the horizon; below it, black.
    const environment = mod.SceneEnvironment{ .texture = .{ .image = .{ .width = 2, .height = 2, .pixels = &pixels } }, .max_polar_deg = 90 };
    const sky = SceneSkyLight.fromEnvironment(environment, scenes.Vec3.zero, 64);
    const up = sky.irradiance(scenes.Vec3.up);
    const side = sky.irradiance(scenes.Vec3.init(1, 0, 0));
    const down = sky.irradiance(scenes.Vec3.init(0, -1, 0));
    // A hemisphere of radiance 1 lights a surface facing it fully, one edge on by half.
    try std.testing.expectApproxEqAbs(@as(f32, 1), up.x, 0.06);
    try std.testing.expectApproxEqAbs(@as(f32, 0.5), side.x, 0.02);
    try std.testing.expect(down.x < 0.06);
}

test "a sky light that is not finite says so" {
    var sky = SceneSkyLight.uniform(scenes.Vec3.one);
    try std.testing.expect(sky.isFinite());
    sky.coefficients[4].y = std.math.nan(f32);
    try std.testing.expect(!sky.isFinite());
}
