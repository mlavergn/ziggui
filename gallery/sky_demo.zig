//! The Scenes section's sea card: a `SceneView` of a lighthouse on a sandy
//! island in the late afternoon, built to look like the place rather than a
//! diagram of it and to show what a scene can do beyond the cube card's
//! shapes and lights: shader modifiers (the sea's wind waves moved per
//! vertex and shaded per pixel, the sky's light by direction with the sun's
//! disc, the clouds lit by the low sun, the sand wet and glossy at the
//! waterline), emissive surfaces brighter than white (the sun, the lamp), a
//! drawing order (the sky behind its clouds), a shape that only casts its
//! shadow, microfacet materials (`SceneMaterial.roughness`), the sky's own
//! light by the way a surface faces (`SceneSkyLight`), haze toward the
//! horizon (`SceneAtmosphere`), a bloom around the sun, an eye adapting to
//! the view and a tone curve as the eye sees (`SceneToneMapping.natural`);
//! and, ray traced on Metal, the sun shining through a cloud cookie,
//! reflections of an environment with the clouds laid over it, ambient
//! occlusion at the rocks' feet and a point light whose shadows are traced
//! only near it; with a cap on the frame rate, and foam on the waves' crests
//! read from a two-channel data texture (`SceneTextureFormat.rg8`).

const std = @import("std");
const log = std.log.scoped(.ziggui_gallery_sky_demo);
const gallery = @import("module.zig");
const ziggui = @import("ziggui");

/// The turn that makes a plane, facing +Z, face down (the cloud layer).
const facing_down = ziggui.Quaternion{ .x = std.math.sqrt1_2, .w = std.math.sqrt1_2 };

/// One of the sea's wind waves: deep water, its speed its length's.
const SeaWave = struct {
    const Self = @This();

    /// Its heading from +Z (toward the camera) toward +X, in degrees.
    heading_deg: f32,
    /// Its length, crest to crest, in scene units.
    wavelength: f32,
    /// Its height above the mean, in scene units.
    amplitude: f32,

    /// The unit vector it travels along, on the water.
    ///
    /// - `self`: the wave.
    /// - Returns: its x and z.
    fn direction(self: *const Self) [2]f32 {
        const heading = std.math.degreesToRadians(self.heading_deg);
        return .{ @sin(heading), @cos(heading) };
    }
};

/// A rock at the island's waterline: a turned box, so its faces catch the
/// light as granite does.
const SkyRock = struct {
    const Self = @This();

    /// Where it sits from the island's middle.
    offset: ziggui.Vec3,
    /// Its width, height and depth.
    size: ziggui.Vec3,
    /// How far it is turned about its tilted axis, in radians.
    turn: f32,
};

/// A part of the lighthouse: a cylinder on the island's top.
const LighthousePart = struct {
    const Self = @This();

    /// Its node's name.
    name: []const u8,
    /// Its radius.
    radius: f32,
    /// Its height.
    height: f32,
    /// Its middle's height above the ground.
    center: f32,
    /// Its color.
    color: u24,
    /// Its roughness as microfacets.
    roughness: f32,
};

/// The sea's waves, longest first: a swell from the wind's quarter and
/// shorter waves spread within about thirty degrees of it, each about as
/// steep as the last (its height about a 160th of its length), down to
/// ripples a third of a unit long. The first two lift the sea's grid; all of
/// them shade it, each fading out once it is too short for the pixel.
const sea_waves = waves: {
    const headings = [_]f32{ 0, 14, -18, 27, -9, 33, -28, 6, -35, 21, -15, 38, -4, 30, -24, 12 };
    var waves: [headings.len]SeaWave = undefined;
    var wavelength: f32 = 40;
    for (&waves, headings) |*wave, heading| {
        wave.* = .{ .heading_deg = heading, .wavelength = wavelength, .amplitude = wavelength / 160 };
        wavelength *= 0.72;
    }
    break :waves waves;
};

/// The textures and the meshes the card draws, made at compile time so
/// their bytes never move and every screenshot holds.
const SkyAssets = struct {
    const Self = @This();

    /// The side of the cloud textures, in pixels.
    const cloud_side = 64;
    /// The sky's equirectangular texture's width, in pixels (its height is half).
    const sky_width = 128;
    /// What the sky's light is divided by to fit its texture's bytes, which
    /// the environment's strength multiplies back.
    const sky_scale: f32 = 2;
    /// How many cells the sea's grid has along each side.
    const sea_cells = 96;
    /// The sea's side, in scene units: far enough that the haze hides its edge.
    const sea_side: f32 = 320;
    /// How many vertices the sea's grid has along each side.
    const sea_points = sea_cells + 1;
    /// How many cells the island's grid has along each side.
    const island_cells = 40;
    /// The island's grid's side, in scene units.
    const island_side: f32 = 12;
    /// How many vertices the island's grid has along each side.
    const island_points = island_cells + 1;

    /// A vector of unit length.
    ///
    /// - `vector`: the vector, not zero.
    /// - Returns: it scaled to unit length.
    fn normalize(vector: [3]f32) [3]f32 {
        const length = @sqrt(vector[0] * vector[0] + vector[1] * vector[1] + vector[2] * vector[2]);
        return .{ vector[0] / length, vector[1] / length, vector[2] / length };
    }

    /// A lattice point's pseudo-random value, 0 to 1.
    ///
    /// - `x`: the point's column.
    /// - `y`: the point's row.
    /// - Returns: the value.
    fn lattice(x: u32, y: u32) f32 {
        var hash = x *% 0x27d4eb2d ^ y *% 0x165667b1;
        hash ^= hash >> 15;
        hash *%= 0x85ebca6b;
        hash ^= hash >> 13;
        return @as(f32, @floatFromInt(hash & 0xffff)) / 65535.0;
    }

    /// Value noise at a point, smoothly blended between lattice points that
    /// repeat every `period`, so a texture made of it tiles.
    ///
    /// - `x`: the point's x, in lattice cells, at least 0.
    /// - `y`: the point's y, in lattice cells, at least 0.
    /// - `period`: the cells after which the lattice repeats.
    /// - Returns: the noise, 0 to 1.
    fn noise(x: f32, y: f32, period: u32) f32 {
        const cell_x: u32 = @intFromFloat(@floor(x));
        const cell_y: u32 = @intFromFloat(@floor(y));
        const fraction_x = x - @floor(x);
        const fraction_y = y - @floor(y);
        const blend_x = fraction_x * fraction_x * (3 - 2 * fraction_x);
        const blend_y = fraction_y * fraction_y * (3 - 2 * fraction_y);
        const left = cell_x % period;
        const right = (cell_x + 1) % period;
        const top = cell_y % period;
        const bottom = (cell_y + 1) % period;
        const upper = Self.lattice(left, top) + (Self.lattice(right, top) - Self.lattice(left, top)) * blend_x;
        const lower = Self.lattice(left, bottom) + (Self.lattice(right, bottom) - Self.lattice(left, bottom)) * blend_x;
        return upper + (lower - upper) * blend_y;
    }

    /// How cloudy a texel of the cloud textures is: three octaves of noise
    /// thresholded into separate clouds.
    ///
    /// - `x`: the texel's column.
    /// - `y`: the texel's row.
    /// - Returns: the density, 0 to 1.
    fn density(x: usize, y: usize) f32 {
        var sum: f32 = 0;
        var weight: f32 = 0.55;
        var period: u32 = 4;
        while (period <= 16) : (period *= 2) {
            const scale = @as(f32, @floatFromInt(period)) / cloud_side;
            sum += weight * Self.noise(@as(f32, @floatFromInt(x)) * scale, @as(f32, @floatFromInt(y)) * scale, period);
            weight *= 0.5;
        }
        const normalized = sum / (0.55 + 0.275 + 0.1375);
        const edge = std.math.clamp((normalized - 0.45) / 0.25, 0, 1);
        return edge * edge * (3 - 2 * edge);
    }

    /// The clouds as the sky shows them: white, their density their alpha
    /// (the clouds' modifier colors them by the sun).
    ///
    /// - Returns: the pixels.
    fn clouds() [cloud_side * cloud_side * 4]u8 {
        @setEvalBranchQuota(4_000_000);
        var pixels: [cloud_side * cloud_side * 4]u8 = undefined;
        for (0..cloud_side) |y| for (0..cloud_side) |x| {
            const alpha: u8 = @intFromFloat(Self.density(x, y) * 235);
            @memcpy(pixels[(y * cloud_side + x) * 4 ..][0..4], &[4]u8{ 255, 255, 255, alpha });
        };
        return pixels;
    }

    /// The clouds as the sun's cookie: opaque, darker where they are thicker,
    /// scaling the light that passes them.
    ///
    /// - Returns: the pixels.
    fn shade() [cloud_side * cloud_side * 4]u8 {
        @setEvalBranchQuota(4_000_000);
        var pixels: [cloud_side * cloud_side * 4]u8 = undefined;
        for (0..cloud_side) |y| for (0..cloud_side) |x| {
            const gray: u8 = @intFromFloat((1 - 0.7 * Self.density(x, y)) * 255);
            @memcpy(pixels[(y * cloud_side + x) * 4 ..][0..4], &[4]u8{ gray, gray, gray, 255 });
        };
        return pixels;
    }

    /// The foam on the waves as data, two bytes a texel (`SceneTextureFormat.rg8`):
    /// red how frothy the water is, unthresholded noise; green where the
    /// froth gathers, the cloud pattern shifted so the two don't line up.
    ///
    /// - Returns: the pixels.
    fn foam() [cloud_side * cloud_side * 2]u8 {
        @setEvalBranchQuota(4_000_000);
        var pixels: [cloud_side * cloud_side * 2]u8 = undefined;
        for (0..cloud_side) |y| for (0..cloud_side) |x| {
            const fine = 0.6 * Self.noise(@as(f32, @floatFromInt(x)) * 16 / cloud_side, @as(f32, @floatFromInt(y)) * 16 / cloud_side, 16) + 0.4 * Self.noise(@as(f32, @floatFromInt(x)) * 32 / cloud_side, @as(f32, @floatFromInt(y)) * 32 / cloud_side, 32);
            const gathered = Self.density((x + 23) % cloud_side, (y + 41) % cloud_side);
            pixels[(y * cloud_side + x) * 2 ..][0..2].* = .{ @intFromFloat(fine * 255), @intFromFloat(gathered * 255) };
        };
        return pixels;
    }

    /// The sky's light from a direction, linear: a deep blue overhead paling
    /// to a hazy horizon, warmer toward the low sun, a halo about the sun
    /// (its disc is the sky's modifier's); below the horizon (the sky dome
    /// past the sea's edge) the haze a little darker. Kept in step with
    /// `sky_radiance` in `sky_declarations`.
    ///
    /// - `direction`: the unit direction looked along.
    /// - Returns: the light, red, green and blue.
    fn skyRadiance(direction: [3]f32) [3]f32 {
        const elevation = @max(direction[1], 0);
        const zenith = [3]f32{ 0.09, 0.2, 0.52 };
        const horizon = [3]f32{ 0.85, 0.8, 0.72 };
        const glow = [3]f32{ 0.95, 0.45, 0.12 };
        const halo = [3]f32{ 1, 0.72, 0.42 };
        const toward_sun = direction[0] * sun_direction[0] + direction[1] * sun_direction[1] + direction[2] * sun_direction[2];
        const height = if (elevation > 0) std.math.pow(f32, elevation, 0.4) else 0;
        const warmth = std.math.pow(f32, std.math.clamp(toward_sun * 0.5 + 0.5, 0, 1), 4) * @exp(-elevation * 8) * 0.8;
        const near_sun = @max(toward_sun, 0);
        const ring = std.math.pow(f32, near_sun, 600) * 4 + std.math.pow(f32, near_sun, 24) * 0.35;
        var color: [3]f32 = undefined;
        for (&color, zenith, horizon, glow, halo) |*channel, high, low, warm, bright| {
            channel.* = low + (high - low) * height + warm * warmth + bright * ring;
            if (direction[1] < 0) channel.* *= 0.85;
        }
        return color;
    }

    /// A linear channel as an sRGB byte, clamped to 1.
    ///
    /// - `linear`: the channel.
    /// - Returns: the byte.
    fn srgbByte(linear: f32) u8 {
        const clamped = std.math.clamp(linear, 0, 1);
        const encoded = if (clamped <= 0.0031308) clamped * 12.92 else 1.055 * std.math.pow(f32, clamped, 1.0 / 2.4) - 0.055;
        return @intFromFloat(@round(encoded * 255));
    }

    /// The sky reflections see and the sky light is gathered from: the
    /// half above the horizon, equirectangular (u around the horizon from +X
    /// toward +Z, v down from straight up to level, `SceneEnvironment.max_polar_deg`
    /// 90), `skyRadiance` over `sky_scale`. Below the horizon the sky light
    /// takes the dark sea's bounce instead, and a reflection the haze at the
    /// horizon.
    ///
    /// - Returns: the pixels, sRGB.
    fn sky() [sky_width * sky_width / 2 * 4]u8 {
        @setEvalBranchQuota(20_000_000);
        const height = sky_width / 2;
        var pixels: [sky_width * height * 4]u8 = undefined;
        for (0..height) |y| for (0..sky_width) |x| {
            const polar = (@as(f32, @floatFromInt(y)) + 0.5) / height * std.math.pi / 2;
            const azimuth = (@as(f32, @floatFromInt(x)) + 0.5) / sky_width * 2 * std.math.pi;
            const color = Self.skyRadiance(.{ @sin(polar) * @cos(azimuth), @cos(polar), @sin(polar) * @sin(azimuth) });
            pixels[(y * sky_width + x) * 4 ..][0..4].* = .{ Self.srgbByte(color[0] / sky_scale), Self.srgbByte(color[1] / sky_scale), Self.srgbByte(color[2] / sky_scale), 255 };
        };
        return pixels;
    }

    /// The sea's vertices' positions: a level grid centred on the origin.
    ///
    /// - Returns: the positions.
    fn seaPositions() [sea_points * sea_points][3]f32 {
        @setEvalBranchQuota(2_000_000);
        var positions: [sea_points * sea_points][3]f32 = undefined;
        for (0..sea_points) |row| for (0..sea_points) |column| {
            const x = (@as(f32, @floatFromInt(column)) / sea_cells - 0.5) * sea_side;
            const z = (@as(f32, @floatFromInt(row)) / sea_cells - 0.5) * sea_side;
            positions[row * sea_points + column] = .{ x, 0, z };
        };
        return positions;
    }

    /// The sea's vertices' texture coordinates, 0 to 1 across the grid.
    ///
    /// - Returns: the texture coordinates.
    fn seaUvs() [sea_points * sea_points][2]f32 {
        @setEvalBranchQuota(2_000_000);
        var uvs: [sea_points * sea_points][2]f32 = undefined;
        for (0..sea_points) |row| for (0..sea_points) |column| {
            uvs[row * sea_points + column] = .{ @as(f32, @floatFromInt(column)) / sea_cells, @as(f32, @floatFromInt(row)) / sea_cells };
        };
        return uvs;
    }

    /// A grid's triangles, two a cell, counter-clockwise seen from above.
    ///
    /// - `cells`: the cells along each side.
    /// - Returns: the indices.
    fn gridIndices(comptime cells: usize) [cells * cells * 6]u32 {
        @setEvalBranchQuota(2_000_000);
        var indices: [cells * cells * 6]u32 = undefined;
        for (0..cells) |row| for (0..cells) |column| {
            const corner: u32 = @intCast(row * (cells + 1) + column);
            const below: u32 = corner + cells + 1;
            const cell = (row * cells + column) * 6;
            indices[cell..][0..6].* = .{ corner, below, corner + 1, corner + 1, below, below + 1 };
        };
        return indices;
    }

    /// The island's ground at a point of its grid: a low mound, flat enough
    /// on top for the lighthouse, dunes rippling it, sloping under the water
    /// toward its edges.
    ///
    /// - `x`: the point's x from the island's middle.
    /// - `z`: its z.
    /// - Returns: the height, below 0 under the water.
    fn islandHeight(x: f32, z: f32) f32 {
        const reach = @sqrt(x * x + z * z * 1.4) / 5;
        const profile = @max(1 - reach * reach, 0);
        const dunes = (Self.noise(x * 0.8 + 64, z * 0.8 + 64, 16) - 0.5) * 0.35 * profile * (1 - profile);
        return 1.3 * std.math.pow(f32, profile, 1.5) - 0.35 + dunes;
    }

    /// The island's vertices' positions, around its middle.
    ///
    /// - Returns: the positions.
    fn islandPositions() [island_points * island_points][3]f32 {
        @setEvalBranchQuota(4_000_000);
        var positions: [island_points * island_points][3]f32 = undefined;
        for (0..island_points) |row| for (0..island_points) |column| {
            const x = (@as(f32, @floatFromInt(column)) / island_cells - 0.5) * island_side;
            const z = (@as(f32, @floatFromInt(row)) / island_cells - 0.5) * island_side;
            positions[row * island_points + column] = .{ x, Self.islandHeight(x, z), z };
        };
        return positions;
    }

    /// The island's vertices' normals, from its ground's slope.
    ///
    /// - Returns: the normals.
    fn islandNormals() [island_points * island_points][3]f32 {
        @setEvalBranchQuota(8_000_000);
        const step: f32 = 0.05;
        var normals: [island_points * island_points][3]f32 = undefined;
        for (0..island_points) |row| for (0..island_points) |column| {
            const x = (@as(f32, @floatFromInt(column)) / island_cells - 0.5) * island_side;
            const z = (@as(f32, @floatFromInt(row)) / island_cells - 0.5) * island_side;
            const along_x = Self.islandHeight(x + step, z) - Self.islandHeight(x - step, z);
            const along_z = Self.islandHeight(x, z + step) - Self.islandHeight(x, z - step);
            normals[row * island_points + column] = Self.normalize(.{ -along_x, 2 * step, -along_z });
        };
        return normals;
    }
};

/// The way toward the sun from the scene: ahead of the camera and to its
/// right, about ten degrees above the horizon, so its glitter runs across
/// the sea toward the eye.
const sun_direction = SkyAssets.normalize(.{ 0.42, 0.19, -1 });

/// The clouds as the sky shows them.
const cloud_pixels = SkyAssets.clouds();
/// The clouds as the sun's cookie.
const shade_pixels = SkyAssets.shade();
/// The sky reflections see.
const sky_pixels = SkyAssets.sky();
/// The foam's data, red and green.
const foam_pixels = SkyAssets.foam();
/// The sea's positions.
const sea_positions = SkyAssets.seaPositions();
/// The sea's normals: straight up (its modifiers write the real ones).
const sea_normals: [sea_positions.len][3]f32 = @splat(.{ 0, 1, 0 });
/// The sea's texture coordinates.
const sea_uvs = SkyAssets.seaUvs();
/// The sea's triangles.
const sea_indices = SkyAssets.gridIndices(SkyAssets.sea_cells);
/// The island's positions.
const island_positions = SkyAssets.islandPositions();
/// The island's normals.
const island_normals = SkyAssets.islandNormals();
/// The island's texture coordinates: none (its modifier colors it by height).
const island_uvs: [island_positions.len][2]f32 = @splat(.{ 0, 0 });
/// The island's triangles.
const island_indices = SkyAssets.gridIndices(SkyAssets.island_cells);

/// The sea's waves as Metal reads them: each wave's direction (x, z), length
/// and height.
const sea_wave_table = table: {
    var text: []const u8 = "constant float4 sea_waves[" ++ std.fmt.comptimePrint("{d}", .{sea_waves.len}) ++ "] = {\n";
    for (sea_waves) |wave| {
        const direction = wave.direction();
        text = text ++ std.fmt.comptimePrint("    float4({d}, {d}, {d}, {d}),\n", .{ direction[0], direction[1], wave.wavelength, wave.amplitude });
    }
    break :table text ++ "};\n";
};

/// The sky's light by direction (`SkyAssets.skyRadiance`, kept in step with
/// it), shared by the sky, the clouds and the sea that mirrors it.
const sky_declarations =
    \\static float3 sky_radiance(float3 direction, float3 sun) {
    \\    const float elevation = max(direction.y, 0.0);
    \\    const float toward_sun = dot(direction, sun);
    \\    const float height = elevation > 0.0 ? pow(elevation, 0.4) : 0.0;
    \\    const float warmth = pow(saturate(toward_sun * 0.5 + 0.5), 4.0) * exp(-elevation * 8.0) * 0.8;
    \\    const float near_sun = max(toward_sun, 0.0);
    \\    const float ring = pow(near_sun, 600.0) * 4.0 + pow(near_sun, 24.0) * 0.35;
    \\    float3 color = mix(float3(0.85, 0.8, 0.72), float3(0.09, 0.2, 0.52), height)
    \\                 + float3(0.95, 0.45, 0.12) * warmth + float3(1.0, 0.72, 0.42) * ring;
    \\    return direction.y < 0.0 ? color * 0.85 : color;
    \\}
    \\
;

/// The sea's waves: the swell that lifts its grid, and every wave's slope
/// for its normal per pixel, each fading out once shorter than a few pixels.
const wave_declarations = sea_wave_table ++
    \\static float sea_phase(float4 wave, float2 place, float time, int index) {
    \\    const float wavenumber = 6.2831853 / wave.z;
    \\    return wavenumber * dot(wave.xy, place) - sqrt(9.8 * wavenumber) * time + float(index) * 1.7;
    \\}
    \\// A wave's height at a phase, as a share of its own: e^(sin − 1), sharp crests over broad
    \\// troughs, about its mean (0.466), so the sea's level holds.
    \\static float sea_shape(float phase) {
    \\    return 2.0 * (exp(sin(phase) - 1.0) - 0.466);
    \\}
    \\static float sea_swell(float2 place, float time) {
    \\    return sea_waves[0].w * sea_shape(sea_phase(sea_waves[0], place, time, 0)) + sea_waves[1].w * sea_shape(sea_phase(sea_waves[1], place, time, 1));
    \\}
    \\static float2 sea_slope(float2 place, float time, float footprint, thread float &height) {
    \\    float2 slope = float2(0.0);
    \\    height = 0.0;
    \\    for (int index = 0; index <
++ std.fmt.comptimePrint("{d}", .{sea_waves.len}) ++
    \\; index++) {
    \\        const float4 wave = sea_waves[index];
    \\        const float phase = sea_phase(wave, place, time, index);
    \\        const float fade = saturate(wave.z / (6.0 * footprint) - 0.5);
    \\        const float crest = exp(sin(phase) - 1.0);
    \\        height += wave.w * 2.0 * (crest - 0.466) * fade;
    \\        slope += wave.xy * (wave.w * 2.0 * crest * cos(phase) * 6.2831853 / wave.z * fade);
    \\    }
    \\    return slope;
    \\}
    \\
;

/// The sea's vertices lifted onto the swell: values[0].x is the time.
const wave_geometry =
    \\position.y = sea_swell(position.xz, values[0].x);
;

/// The sea per pixel: its normal from every wave; the sky it mirrors, by
/// Fresnel's share, where no ray is traced (a traced reflection does it
/// then); and the light through the crests' thin water, seen looking
/// toward the sun. values[0] is (time, the waves' greatest height),
/// values[3] (the mirrored sky's and the crests' light's strengths).
const wave_surface =
    \\float time = values[0].x;
    \\float footprint = max(length(fwidth(world.xz)), 1e-4);
    \\float height;
    \\float2 slope = sea_slope(world.xz, time, footprint, height);
    \\normal = normalize(float3(-slope.x, 1.0, -slope.y));
    \\float3 to_eye = normalize(eye - world);
    \\float facing = saturate(dot(normal, to_eye));
    \\if (reflectivity <= 0.0) {
    \\    float3 mirrored = reflect(-to_eye, normal);
    \\    mirrored.y = abs(mirrored.y);
    \\    emitted += sky_radiance(mirrored, key_to_light) * (0.02 + 0.98 * pow(1.0 - facing, 5.0)) * values[3].x;
    \\}
    \\float toward = pow(saturate(dot(-to_eye, key_to_light)), 3.0);
    \\emitted += key_light * float3(0.03, 0.16, 0.14) * toward * saturate(height / values[0].y + 0.3) * values[3].y;
;

/// Foam on the waves' crests, after `wave_surface`: values[1] is (one over
/// the sea's linear color, the foam's tile), so the tint mixed toward it
/// makes the sea's color white; values[2].xy is the foam's drift, in tiles;
/// textures[0] is the foam's red and green.
const foam_surface =
    \\float2 froth = textures[0].sample(samplers[0], world.xz / values[1].w + values[2].xy).rg;
    \\float crest = saturate((height / values[0].y - 0.55) * 3.0);
    \\float cover = crest * smoothstep(0.45, 0.75, froth.r) * (0.3 + 0.7 * froth.g);
    \\tint.rgb = mix(tint.rgb, values[1].xyz, cover);
    \\roughness = roughness > 0.0 ? mix(roughness, 0.6, cover) : roughness;
;

/// The sky dome by direction, seen from the eye, and the sun's disc in it,
/// far brighter than the sky: values[0].x is how much brighter than the
/// sun's light on a facing surface.
const sky_surface =
    \\float3 direction = normalize(world - eye);
    \\tint = float4(sky_radiance(direction, key_to_light), 1.0);
    \\float off_sun = 1.0 - dot(direction, key_to_light);
    \\emitted = key_light * (1.0 - smoothstep(0.6e-5, 1.6e-5, off_sun)) * values[0].x;
;

/// The clouds laid on their plane in the scene's space, drifting, lit warm
/// on the sun's side and blue-gray away from it, fading into the haze far
/// off: values[0] is (origin x, origin z, tile, haze distance).
const cloud_surface =
    \\uv = (world.xz - values[0].xy) / values[0].z;
    \\float3 direction = normalize(world - eye);
    \\float fade = clamp(1.0 - length(world.xz - eye.xz) / values[0].w, 0.0, 1.0);
    \\float lit = pow(saturate(dot(direction, key_to_light) * 0.5 + 0.5), 5.0);
    \\tint = float4(mix(float3(0.58, 0.62, 0.72), float3(1.7, 1.2, 0.85), lit), fade * fade);
;

/// The island's sand by height: wet, darker and glossy at the waterline,
/// dry and dull above it, dune grass on the flat top.
const sand_surface =
    \\float wet = 1.0 - smoothstep(0.05, 0.3, world.y);
    \\float grass = smoothstep(0.62, 0.8, world.y) * smoothstep(0.85, 0.95, normal.y);
    \\float3 sand = mix(float3(0.62, 0.5, 0.33), float3(0.3, 0.24, 0.17), wet);
    \\tint.rgb = mix(sand, float3(0.2, 0.26, 0.1), grass * 0.85);
    \\if (roughness > 0.0) {
    \\    roughness = mix(0.92, 0.28, wet);
    \\    specular = mix(0.012, 0.02, wet);
    \\}
;

/// The Scenes section's sea scene, its modifiers and the controls over it.
pub const SkyDemo = struct {
    const Self = @This();

    /// How high the cloud layer is.
    const cloud_height: f32 = 14;
    /// One repeat of the clouds, each way.
    const cloud_tile: f32 = 30;
    /// How far off the clouds have faded away.
    const haze_distance: f32 = 110;
    /// How fast the clouds drift along +X, in units a second.
    const drift_per_second: f64 = 0.9;
    /// One repeat of the foam's texture, each way.
    const foam_tile: f32 = 6;
    /// How far the foam drifts across its tile each second, along X and Z.
    const foam_drift_per_second = [2]f64{ 0.03, 0.01 };
    /// The sea's color: deep water, dark, its light mostly what it mirrors.
    const sea_color = ziggui.Color.hex(0x0d3446);
    /// The sun's light, warm in the late afternoon.
    const sun_color = ziggui.Color.hex(0xffd9a6);
    /// How bright the sun's light is.
    const sun_intensity: f32 = 3;
    /// How much brighter the sun's disc is than its light on a facing surface.
    const sun_disc_strength: f32 = 40;
    /// How much brighter than white the lamp glows while the glow is on
    /// (`SceneMaterial.emission_strength`).
    const lamp_strength: f32 = 4;
    /// The middle of the island, on the water.
    const island_center = ziggui.Vec3.init(-4, 0, -6);
    /// The sea's roughness as microfacets: calm water's.
    const sea_roughness: f32 = 0.05;

    /// The card's names: what it can show, searched and recorded.
    pub const names = "ziggui.SceneShaderModifier · ziggui.ScenePlaneTexture · ziggui.SceneEnvironment · ziggui.SceneToneMapping · SceneToneMapping.natural · ziggui.SceneBloom · ziggui.SceneEyeAdaptation · ziggui.SceneSkyLight · ziggui.SceneAmbientOcclusion · ziggui.SceneAtmosphere · SceneMaterial.roughness · SceneMaterial.emission · SceneMaterial.emission_strength · SceneTextureFormat.rg8 · SceneNode.shadow_only · .reflected · .rendering_order · App.setFrameRateLimit";
    /// The tone curves the picker offers.
    const tone_choices = [_]ziggui.SceneToneMapping{ .none, .filmic, .natural };
    /// The soft-shadow ray counts the picker offers.
    const soft_ray_choices = [_]u32{ 4, 16, 32 };
    /// The frame-rate caps the picker offers, 0 for the display's own.
    const frame_rate_choices = [_]u32{ 0, 60, 30 };

    /// The scene the card shows.
    scene: ziggui.Scene,
    /// What the scene's lights and modifiers are kept with.
    allocator: std.mem.Allocator,
    /// The sea's modifier: the waves, per vertex and per pixel.
    waves: *ziggui.SceneShaderModifier,
    /// The sea's modifier with foam: the waves, and froth on their crests.
    foamy_waves: *ziggui.SceneShaderModifier,
    /// The sky dome's modifier: its light by direction and the sun's disc.
    sky: *ziggui.SceneShaderModifier,
    /// The cloud layer's modifier: its drift, light and haze.
    clouds: *ziggui.SceneShaderModifier,
    /// The island's modifier: dry, wet and grassy sand.
    sand: *ziggui.SceneShaderModifier,
    /// The environment's overlays: the clouds again, for reflections.
    overlays: *[1]ziggui.ScenePlaneTexture,
    /// The sky's light by the way a surface faces, gathered from the environment.
    sky_light: ziggui.SceneSkyLight,
    /// The air toward the horizon, its haze the sky's horizon all around.
    atmosphere: ziggui.SceneAtmosphere,
    /// The sun, whose cookie drifts with the clouds.
    sun: ziggui.SceneNodeId,
    /// The sea, whose modifier the foam toggle picks.
    sea: ziggui.SceneNodeId,
    /// The island, sand in microfacets or not.
    island: ziggui.SceneNodeId,
    /// The lighthouse's lamp, whose strength the glow toggle sets.
    lamp: ziggui.SceneNodeId,
    /// Whether the scene asks to be ray traced.
    ray_traced: ziggui.State(bool),
    /// Whether light brighter than white glows (`Scene.bloom`).
    bloom: ziggui.State(bool),
    /// Whether the exposure follows the view (`Scene.eye_adaptation`).
    eye: ziggui.State(bool),
    /// Whether the sky lights by the way a surface faces (`Scene.sky_light`), else an even ambient.
    sky_lit: ziggui.State(bool),
    /// Whether nooks keep out the sky's light (`Scene.ambient_occlusion`, ray traced).
    occlusion: ziggui.State(bool),
    /// Whether the air hazes the distance (`Scene.atmosphere`).
    haze: ziggui.State(bool),
    /// Whether the sea and the sand are microfacets (`SceneMaterial.roughness`), else Blinn-Phong.
    microfacets: ziggui.State(bool),
    /// The tone curve chosen, an index into `tone_choices`.
    tone: ziggui.State(i64),
    /// The scene's exposure (`Scene.exposure`).
    exposure: ziggui.State(f32),
    /// Whether a press is changing the exposure.
    exposure_editing: ziggui.State(bool),
    /// The soft-shadow ray count chosen, an index into `soft_ray_choices`.
    soft_rays: ziggui.State(i64),
    /// The frame-rate cap chosen, an index into `frame_rate_choices`.
    frame_rate: ziggui.State(i64),
    /// Whether the lamp glows `lamp_strength` times brighter than white.
    glow: ziggui.State(bool),
    /// Whether the waves' crests froth (`foamy_waves`).
    foam: ziggui.State(bool),

    /// Builds the scene: the camera, the sky, its clouds, the sea, the
    /// island, its rocks and lighthouse, an unseen post, the sun and the
    /// lamp, and the sky's light and the air from the sky.
    ///
    /// - `allocator`: what the scene keeps its nodes with, and its modifiers.
    /// - Returns: the demo; propagates allocation failure.
    pub fn init(allocator: std.mem.Allocator) !Self {
        log.debug("{s}:{d} :: {s}", .{ @src().file, @src().line, @src().fn_name });
        // Each wave's crest stands 2 × (1 − 0.466) of its height above the mean.
        var greatest_height: f32 = 0;
        for (sea_waves) |wave| greatest_height += wave.amplitude * 1.07;
        const waves = try allocator.create(ziggui.SceneShaderModifier);
        errdefer allocator.destroy(waves);
        waves.* = .{ .geometry = wave_geometry, .surface = wave_surface, .declarations = sky_declarations ++ wave_declarations };
        waves.values[0] = .{ 0, greatest_height, 0, 0 };
        waves.values[3] = .{ 1, 1, 0, 0 };
        const foamy_waves = try allocator.create(ziggui.SceneShaderModifier);
        errdefer allocator.destroy(foamy_waves);
        foamy_waves.* = .{ .geometry = wave_geometry, .surface = wave_surface ++ "\n" ++ foam_surface, .declarations = sky_declarations ++ wave_declarations };
        foamy_waves.values[0] = waves.values[0];
        foamy_waves.values[3] = waves.values[3];
        const sea_linear = ziggui.SceneFrame.linear(sea_color);
        foamy_waves.values[1] = .{ 0.8 / sea_linear.x, 0.8 / sea_linear.y, 0.8 / sea_linear.z, foam_tile };
        foamy_waves.textures[0] = .{ .image = .{ .width = SkyAssets.cloud_side, .height = SkyAssets.cloud_side, .pixels = &foam_pixels }, .format = .rg8 };
        const sky = try allocator.create(ziggui.SceneShaderModifier);
        errdefer allocator.destroy(sky);
        sky.* = .{ .surface = sky_surface, .declarations = sky_declarations };
        sky.values[0] = .{ sun_disc_strength, 0, 0, 0 };
        const clouds = try allocator.create(ziggui.SceneShaderModifier);
        errdefer allocator.destroy(clouds);
        clouds.* = .{ .surface = cloud_surface };
        clouds.values[0] = .{ 0, 0, cloud_tile, haze_distance };
        const sand = try allocator.create(ziggui.SceneShaderModifier);
        errdefer allocator.destroy(sand);
        sand.* = .{ .surface = sand_surface };
        const overlays = try allocator.create([1]ziggui.ScenePlaneTexture);
        errdefer allocator.destroy(overlays);
        overlays[0] = Self.cloudPlane(&cloud_pixels, true, 0);

        var scene = try ziggui.Scene.init(allocator);
        errdefer scene.deinit();
        const root = scene.root();
        scene.background = ziggui.Color.hex(0xa7b9cc);
        // Without the sky light: an even light of the sky's average color.
        scene.ambient = ziggui.Color.hex(0x9fb4d0);
        scene.ambient_intensity = 0.45;
        scene.camera_target = ziggui.Vec3.init(-1, 3.2, -6);
        scene.environment = .{ .texture = .{ .image = .{ .width = SkyAssets.sky_width, .height = SkyAssets.sky_width / 2, .pixels = &sky_pixels } }, .max_polar_deg = 90, .strength = SkyAssets.sky_scale, .overlays = overlays };
        // The ground's bounce from below: the dark sea's.
        const sky_light = ziggui.SceneSkyLight.fromEnvironment(scene.environment.?, ziggui.Vec3.init(0.03, 0.05, 0.06), 48);
        var horizon: [ziggui.SceneAtmosphere.horizon_colors]ziggui.Vec3 = undefined;
        for (&horizon, 0..) |*color, index| {
            const direction = ziggui.SceneAtmosphere.horizonDirection(index);
            const light = SkyAssets.skyRadiance(.{ direction.x, direction.y, direction.z });
            color.* = ziggui.Vec3.init(light[0], light[1], light[2]);
        }
        const atmosphere = ziggui.SceneAtmosphere{ .distance = 140, .scale_height = 30, .horizon = horizon };

        var camera = ziggui.SceneNode{ .name = "camera", .camera = .{ .field_of_view = 50, .far = 400 }, .transform = .{ .position = ziggui.Vec3.init(2, 2.4, 9) } };
        camera.lookAt(scene.camera_target, ziggui.Vec3.up);
        scene.point_of_view = try scene.addChild(root, camera);

        // The sky first (rendering order), never met by reflections: the environment stands in for it.
        _ = try scene.addChild(root, .{
            .name = "sky",
            .geometry = .{ .sphere = .{ .radius = 190 } },
            .material = .{ .specular = 0, .emission = 1, .shader_modifier = sky },
            .casts_shadows = false,
            .receives_shadows = false,
            .reflected = false,
            .rendering_order = -2,
        });
        _ = try scene.addChild(root, .{
            .name = "clouds",
            .geometry = .{ .plane = .{ .width = 180, .height = 180 } },
            .material = .{ .texture = .{ .image = .{ .width = SkyAssets.cloud_side, .height = SkyAssets.cloud_side, .pixels = &cloud_pixels }, .translucent = true }, .specular = 0, .emission = 1, .shader_modifier = clouds },
            .transform = .{ .position = ziggui.Vec3.init(0, cloud_height, 0), .rotation = facing_down },
            .receives_shadows = false,
            .reflected = false,
            .rendering_order = -1,
        });
        const sea_bounds = ziggui.SceneBounds.init(ziggui.Vec3.init(-SkyAssets.sea_side / 2, -1, -SkyAssets.sea_side / 2), ziggui.Vec3.init(SkyAssets.sea_side / 2, 1, SkyAssets.sea_side / 2));
        const sea = try scene.addChild(root, .{
            .name = "sea",
            .geometry = .{ .mesh = .{ .positions = &sea_positions, .normals = &sea_normals, .uvs = &sea_uvs, .indices = &sea_indices, .bounds = sea_bounds } },
            .material = .{ .base_color = sea_color, .specular = 0.02, .shininess = 120, .roughness = sea_roughness, .reflectivity = 0.02, .shader_modifier = waves },
            .casts_shadows = false,
            // Rays meet its mesh level, not lifted onto the swell: a trough's reflection would meet the flat sea above it.
            .reflected = false,
        });
        const island = try scene.addChild(root, .{
            .name = "island",
            .geometry = .{ .mesh = .{ .positions = &island_positions, .normals = &island_normals, .uvs = &island_uvs, .indices = &island_indices } },
            .material = .{ .specular = 0.012, .shininess = 8, .roughness = 0.9, .shader_modifier = sand },
            .transform = .{ .position = island_center },
        });
        // Rocks at the waterline: their feet darken where the sky can't reach (traced occlusion).
        const rocks = [_]SkyRock{
            .{ .offset = ziggui.Vec3.init(3.3, 0.05, 1.6), .size = ziggui.Vec3.init(1.5, 0.9, 1.1), .turn = 0.6 },
            .{ .offset = ziggui.Vec3.init(2.5, 0.0, 2.5), .size = ziggui.Vec3.init(0.8, 0.6, 0.7), .turn = 1.9 },
            .{ .offset = ziggui.Vec3.init(3.9, -0.1, 0.4), .size = ziggui.Vec3.init(0.9, 0.7, 0.8), .turn = 2.7 },
            .{ .offset = ziggui.Vec3.init(-3.5, 0.0, 1.2), .size = ziggui.Vec3.init(1.3, 0.8, 1.4), .turn = 4.1 },
            .{ .offset = ziggui.Vec3.init(-2.8, -0.05, 2.2), .size = ziggui.Vec3.init(0.7, 0.5, 0.6), .turn = 5.3 },
        };
        for (rocks) |rock| {
            _ = try scene.addChild(root, .{
                .name = "rock",
                .geometry = .{ .box = .{ .width = rock.size.x, .height = rock.size.y, .length = rock.size.z } },
                .material = .{ .base_color = ziggui.Color.hex(0x6b655d), .specular = 0.03, .shininess = 12, .roughness = 0.75 },
                .transform = .{ .position = island_center.add(rock.offset), .rotation = ziggui.Quaternion.fromAxisAngle(ziggui.Vec3.init(0.3, 1, 0.2).normalized(), rock.turn) },
            });
        }
        // The lighthouse on the island's top: a white tower with a red band, its gallery, lantern and cap.
        const ground = SkyAssets.islandHeight(0, 0);
        const parts = [_]LighthousePart{
            .{ .name = "tower", .radius = 0.42, .height = 4.2, .center = 2.1, .color = 0xefece4, .roughness = 0.55 },
            .{ .name = "band", .radius = 0.43, .height = 0.7, .center = 2.4, .color = 0xa8342a, .roughness = 0.5 },
            .{ .name = "gallery", .radius = 0.62, .height = 0.1, .center = 4.25, .color = 0x2b2d30, .roughness = 0.6 },
            .{ .name = "lantern", .radius = 0.32, .height = 0.6, .center = 4.6, .color = 0x23292e, .roughness = 0.12 },
        };
        for (parts) |part| {
            _ = try scene.addChild(root, .{
                .name = part.name,
                .geometry = .{ .cylinder = .{ .radius = part.radius, .height = part.height } },
                .material = .{ .base_color = ziggui.Color.hex(part.color), .specular = 0.04, .shininess = 24, .roughness = part.roughness },
                .transform = .{ .position = island_center.add(ziggui.Vec3.init(0, ground + part.center, 0)) },
            });
        }
        _ = try scene.addChild(root, .{
            .name = "cap",
            .geometry = .{ .sphere = .{ .radius = 0.4 } },
            .material = .{ .base_color = ziggui.Color.hex(0xa8342a), .specular = 0.04, .shininess = 24, .roughness = 0.5 },
            .transform = .{ .position = island_center.add(ziggui.Vec3.init(0, ground + 4.9, 0)), .scale = ziggui.Vec3.init(1, 0.6, 1) },
        });
        // Its lamp glows brighter than white, so a tone curve and a bloom show its form.
        const lamp_position = island_center.add(ziggui.Vec3.init(0, ground + 4.6, 0));
        const lamp = try scene.addChild(root, .{
            .name = "lamp",
            .geometry = .{ .sphere = .{ .radius = 0.2 } },
            .material = .{ .base_color = ziggui.Color.hex(0xffd38a), .emission = 1, .emission_strength = lamp_strength },
            .transform = .{ .position = lamp_position },
            .casts_shadows = false,
        });
        _ = try scene.addChild(root, .{
            .name = "lamp light",
            .light = .{ .kind = .{ .point = .{ .range = 16, .casts_shadows = true, .radius = 0.25, .shadow_range = 7, .shadow_rays = 8 } }, .color = ziggui.Color.hex(0xffc37a), .intensity = 1.5 },
            .transform = .{ .position = lamp_position },
        });
        // A post out of the frame: only its long shadow shows, across the sea.
        _ = try scene.addChild(root, .{
            .name = "unseen post",
            .geometry = .{ .box = .{ .width = 0.4, .height = 3, .length = 0.4 } },
            .transform = .{ .position = ziggui.Vec3.init(5.5, 1.5, -1) },
            .shadow_only = true,
        });

        var sun_node = ziggui.SceneNode{ .name = "sun", .light = .{ .kind = .{ .directional = .{ .angular_diameter = 0.53, .cookie = Self.cloudPlane(&shade_pixels, false, 0) } }, .intensity = sun_intensity, .color = sun_color }, .transform = .{ .position = ziggui.Vec3.init(sun_direction[0] * 30, sun_direction[1] * 30, sun_direction[2] * 30) } };
        sun_node.lookAt(ziggui.Vec3.zero, ziggui.Vec3.up);
        const sun = try scene.addChild(root, sun_node);

        const self = Self{
            .scene = scene,
            .allocator = allocator,
            .waves = waves,
            .foamy_waves = foamy_waves,
            .sky = sky,
            .clouds = clouds,
            .sand = sand,
            .overlays = overlays,
            .sky_light = sky_light,
            .atmosphere = atmosphere,
            .sun = sun,
            .sea = sea,
            .island = island,
            .lamp = lamp,
            .ray_traced = ziggui.State(bool).init(allocator, false),
            .bloom = ziggui.State(bool).init(allocator, true),
            .eye = ziggui.State(bool).init(allocator, true),
            .sky_lit = ziggui.State(bool).init(allocator, true),
            .occlusion = ziggui.State(bool).init(allocator, true),
            .haze = ziggui.State(bool).init(allocator, true),
            .microfacets = ziggui.State(bool).init(allocator, true),
            .tone = ziggui.State(i64).init(allocator, 2),
            .exposure = ziggui.State(f32).init(allocator, 1),
            .exposure_editing = ziggui.State(bool).init(allocator, false),
            .soft_rays = ziggui.State(i64).init(allocator, 1),
            .frame_rate = ziggui.State(i64).init(allocator, 0),
            .glow = ziggui.State(bool).init(allocator, true),
            .foam = ziggui.State(bool).init(allocator, false),
        };
        return self;
    }

    /// Frees the scene, its modifiers and the controls' state.
    ///
    /// - `self`: the demo.
    pub fn deinit(self: *Self) void {
        self.foam.deinit();
        self.glow.deinit();
        self.frame_rate.deinit();
        self.soft_rays.deinit();
        self.exposure_editing.deinit();
        self.exposure.deinit();
        self.tone.deinit();
        self.microfacets.deinit();
        self.haze.deinit();
        self.occlusion.deinit();
        self.sky_lit.deinit();
        self.eye.deinit();
        self.bloom.deinit();
        self.ray_traced.deinit();
        self.scene.deinit();
        self.allocator.destroy(self.overlays);
        self.allocator.destroy(self.sand);
        self.allocator.destroy(self.clouds);
        self.allocator.destroy(self.sky);
        self.allocator.destroy(self.foamy_waves);
        self.allocator.destroy(self.waves);
    }

    /// The sea card: the scene moved on to the frame clock's time (the waves,
    /// the clouds and their shadows drifting; still headless), its controls
    /// under it: ray tracing and each of the scene's lights and lenses, the
    /// tone curve, exposure, the soft-shadow rays and the frame-rate cap.
    ///
    /// - `self`: the demo.
    /// - `theme`: the theme this frame draws with.
    /// - Returns: the card.
    pub fn card(self: *Self, theme: ziggui.Theme) ziggui.View {
        self.update();
        const traces = ziggui.SystemInfo.shared().ray_tracing;
        const hint = if (traces)
            "Trace rays for the clouds' shadows, the sky and its clouds in the sea, the rocks' and the lighthouse's occlusion, and the lamp's soft shadows near it."
        else
            "Needs Metal ray tracing on Apple silicon: this GPU draws shadow maps and no reflections.";
        const allocator = ziggui.BuildScope.shared().allocator();
        const exposure = allocator.print("{d:.2}×{s}", .{ self.exposure.get(), if (self.exposure_editing.get()) " …" else "" }) catch @panic("oom");
        return gallery.Card.view(
            theme,
            "SceneView: a lighthouse on a sandy island in the late-afternoon sea, a low sun glittering on the waves (drag to orbit)",
            names,
            ziggui.VStack(.{
                ziggui.SceneView(&self.scene, .{ .allows_camera_control = true, .animating = true, .label = "A lighthouse on a sandy island in the sea, a low sun ahead" }).frameMaxWidth().frameHeight(420),
                ziggui.HStack(.{
                    ziggui.Toggle("Ray tracing", self.ray_traced.binding()).toggleStyle(.checkbox).disabled(!traces).help(hint),
                    ziggui.Toggle("Bloom", self.bloom.binding()).toggleStyle(.checkbox).help("Light brighter than white glows into what's around it: the sun's halo, the lamp, the glitter (Scene.bloom, Metal)."),
                    ziggui.Toggle("Adapting eye", self.eye.binding()).toggleStyle(.checkbox).help("The exposure follows the view: toward the sun it stops down, into the shade it opens (Scene.eye_adaptation, Metal)."),
                    ziggui.Toggle("Sky light", self.sky_lit.binding()).toggleStyle(.checkbox).help("The sky lights each surface by the way it faces, warm toward the sun, blue overhead; off, one even ambient (Scene.sky_light, Metal)."),
                    ziggui.Toggle("Occlusion", self.occlusion.binding()).toggleStyle(.checkbox).disabled(!traces or !self.ray_traced.get()).help("Rays find where the sky can't reach: the rocks' feet, under the lighthouse's gallery (Scene.ambient_occlusion, Metal ray tracing)."),
                    ziggui.Spacer(),
                }).spacing(16),
                ziggui.HStack(.{
                    ziggui.Toggle("Haze", self.haze.binding()).toggleStyle(.checkbox).help("The air pales the distance into the horizon's colors, so the sea meets the sky in a band of haze (Scene.atmosphere, Metal)."),
                    ziggui.Toggle("Microfacets", self.microfacets.binding()).toggleStyle(.checkbox).help("The sea, the sand and the lighthouse lit as microfacets: the sun's glitter on the water, wet sand's shine; off, Blinn-Phong (SceneMaterial.roughness, Metal)."),
                    ziggui.Toggle("Lamp glow", self.glow.binding()).toggleStyle(.checkbox).help("The lamp gives off four times white; off, white at most (SceneMaterial.emission_strength, Metal)."),
                    ziggui.Toggle("Foam (RG8)", self.foam.binding()).toggleStyle(.checkbox).help("Froth on the waves' crests, read by the sea's shader modifier from a two-channel data texture (SceneTextureFormat.rg8, Metal)."),
                    ziggui.Spacer(),
                }).spacing(16),
                Self.row("Tone", ziggui.Picker(self.tone.binding(), &.{ "Clamped", "Filmic", "Natural" }).pickerStyle(.segmented).help("How light brighter than white is shown: clipped, a film's curve on each color, or as the eye sees, hues kept (Scene.tone_mapping, Metal).")),
                Self.row("Exposure", ziggui.HStack(.{
                    ziggui.Slider(self.exposure.binding(), 0.25, 3).sliderStep(0.25).onEditingChanged(self.exposure_editing.binding()).frameMaxWidth(),
                    ziggui.Text(exposure).monospaced().foregroundStyle(theme.colors.secondary_label).frameWidth(64).frameAlign(.leading),
                }).spacing(12)),
                Self.row("Soft rays", ziggui.Picker(self.soft_rays.binding(), &.{ "4", "16", "32" }).pickerStyle(.segmented).help("The most rays a soft shadow sends a light (Metal ray tracing).")),
                Self.row("Frame rate", ziggui.Picker(self.frame_rate.binding(), &.{ "Display", "60 fps", "30 fps" }).pickerStyle(.segmented).help("Caps the frames the window draws while this section shows, saving power while scenes animate.")),
            }).spacing(10).alignment(.leading),
        );
    }

    /// Caps the window's frame rate as the picker says while the card shows,
    /// and lifts the cap otherwise, so it never outlives the section. Called
    /// every frame, whatever section shows.
    ///
    /// - `self`: the demo.
    /// - `shown`: whether the Scenes section shows.
    pub fn applyFrameRate(self: *const Self, shown: bool) void {
        const limit = if (shown) frame_rate_choices[Self.choice(self.frame_rate.get(), frame_rate_choices.len)] else 0;
        ziggui.App.setFrameRateLimit(limit);
    }

    /// Moves the scene on to the frame clock's time and applies the controls.
    ///
    /// - `self`: the demo.
    fn update(self: *Self) void {
        // Whole repeats dropped in f64, so the drift never jumps as the clock grows.
        const seconds = @as(f64, @floatFromInt(ziggui.App.timestamp())) / 1000;
        const drift: f32 = @floatCast(@mod(seconds * drift_per_second, cloud_tile));
        const waves_time: f32 = @floatCast(@mod(seconds, 1000 * std.math.pi));
        self.waves.values[0][0] = waves_time;
        self.foamy_waves.values[0][0] = waves_time;
        // Its own drift, whole tiles dropped in f64: wrapping the waves' time would make it jump.
        for (0..2) |axis| self.foamy_waves.values[2][axis] = @floatCast(@mod(seconds * foam_drift_per_second[axis], 1));
        const microfacets = self.microfacets.get();
        if (self.scene.node(self.sea)) |sea| {
            sea.material.shader_modifier = if (self.foam.get()) self.foamy_waves else self.waves;
            sea.material.roughness = if (microfacets) sea_roughness else null;
            // Blinn-Phong's highlight needs more than water's 2% to show.
            sea.material.specular = if (microfacets) 0.02 else 0.6;
        }
        if (self.scene.node(self.island)) |island| island.material.roughness = if (microfacets) 0.9 else null;
        if (self.scene.node(self.lamp)) |lamp| lamp.material.emission_strength = if (self.glow.get()) lamp_strength else 1;
        self.clouds.values[0][0] = drift;
        self.overlays[0] = Self.cloudPlane(&cloud_pixels, true, drift);
        if (self.scene.node(self.sun)) |sun| if (sun.light) |*light| switch (light.kind) {
            .directional => |*directional| directional.cookie = Self.cloudPlane(&shade_pixels, false, drift),
            else => {},
        };
        self.scene.lighting_technique = if (self.ray_traced.get()) .rayTraced else .rasterized;
        self.scene.exposure = self.exposure.get();
        self.scene.tone_mapping = tone_choices[Self.choice(self.tone.get(), tone_choices.len)];
        self.scene.soft_shadow_rays = soft_ray_choices[Self.choice(self.soft_rays.get(), soft_ray_choices.len)];
        self.scene.bloom = if (self.bloom.get()) ziggui.SceneBloom{ .strength = 0.05 } else null;
        self.scene.eye_adaptation = if (self.eye.get()) ziggui.SceneEyeAdaptation{} else null;
        self.scene.sky_light = if (self.sky_lit.get()) self.sky_light else null;
        self.scene.ambient_occlusion = if (self.occlusion.get()) ziggui.SceneAmbientOcclusion{ .rays = 6, .reach = 1.2 } else null;
        self.scene.atmosphere = if (self.haze.get()) self.atmosphere else null;
    }

    /// The cloud layer's plane carrying a texture, drifted along +X.
    ///
    /// - `pixels`: the texture's pixels, `SkyAssets.cloud_side` square.
    /// - `translucent`: whether any pixel is less than opaque.
    /// - `drift`: how far the clouds have drifted.
    /// - Returns: the plane texture.
    fn cloudPlane(pixels: []const u8, translucent: bool, drift: f32) ziggui.ScenePlaneTexture {
        const texture = ziggui.SceneTexture{ .image = .{ .width = SkyAssets.cloud_side, .height = SkyAssets.cloud_side, .pixels = pixels }, .translucent = translucent };
        return ziggui.ScenePlaneTexture.level(texture, ziggui.Vec3.init(drift, cloud_height, 0), cloud_tile);
    }

    /// A picker's index kept within its choices.
    ///
    /// - `index`: the index chosen.
    /// - `count`: how many choices there are.
    /// - Returns: the index, 0 to `count` - 1.
    fn choice(index: i64, count: usize) usize {
        return @intCast(std.math.clamp(index, 0, @as(i64, @intCast(count)) - 1));
    }

    /// A control under its title, the titles in one column.
    ///
    /// - `title`: the title.
    /// - `control`: the control.
    /// - Returns: the row.
    fn row(title: []const u8, control: ziggui.View) ziggui.View {
        return ziggui.HStack(.{ ziggui.Text(title).frameWidth(80).frameAlign(.leading), control.frameMaxWidth() }).spacing(12).frameMaxWidth();
    }
};

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
}

test "the sea scene draws its sky first, its clouds after it, and keeps the unseen post out of reflections" {
    const allocator = std.testing.allocator;
    var demo = try SkyDemo.init(allocator);
    defer demo.deinit();
    var frame = try ziggui.SceneFrame.gather(allocator, &demo.scene, 2);
    defer frame.deinit(allocator);
    try std.testing.expectEqual(@as(i32, -2), frame.draws[0].rendering_order);
    try std.testing.expect(!frame.draws[0].reflected);
    // The clouds are the one translucent shape, first among them.
    try std.testing.expectEqual(frame.opaque_count + 1, frame.draws.len);
    try std.testing.expectEqual(@as(i32, -1), frame.draws[frame.opaque_count].rendering_order);
    var shadow_only: usize = 0;
    for (frame.draws) |draw| if (draw.shadow_only) {
        shadow_only += 1;
        try std.testing.expect(!draw.reflected);
    };
    try std.testing.expectEqual(@as(usize, 1), shadow_only);
    try std.testing.expect(frame.directional_lights[0].cookie != null);
    try std.testing.expect(frame.environment != null);
    try std.testing.expectEqual(@as(f32, 7), frame.point_lights[0].shadow_range);
}

test "the sea card's frame-rate cap holds only while the Scenes section shows" {
    var demo = try SkyDemo.init(std.testing.allocator);
    defer demo.deinit();
    defer ziggui.App.setFrameRateLimit(0);
    demo.frame_rate.set(2);
    demo.applyFrameRate(true);
    try std.testing.expectEqual(@as(u32, 30), ziggui.App.frameRateLimit());
    demo.applyFrameRate(false);
    try std.testing.expectEqual(@as(u32, 0), ziggui.App.frameRateLimit());
}

test "the sea scene's textures tile, and its sea's and island's grids are whole" {
    // The noise repeats every period, so the textures' edges meet.
    try std.testing.expectApproxEqAbs(SkyAssets.noise(0, 1.75, 4), SkyAssets.noise(4, 1.75, 4), 1e-6);
    try std.testing.expectApproxEqAbs(SkyAssets.density(0, 7), SkyAssets.density(SkyAssets.cloud_side, 7), 1e-6);
    const sea_mesh = ziggui.SceneMesh{ .positions = &sea_positions, .normals = &sea_normals, .uvs = &sea_uvs, .indices = &sea_indices };
    try sea_mesh.validate();
    const island_mesh = ziggui.SceneMesh{ .positions = &island_positions, .normals = &island_normals, .uvs = &island_uvs, .indices = &island_indices };
    try island_mesh.validate();
    // Its top stands clear of the waves for the lighthouse; its edges sink under them.
    try std.testing.expect(SkyAssets.islandHeight(0, 0) > 0.8);
    try std.testing.expect(SkyAssets.islandHeight(SkyAssets.island_side / 2, 0) < -0.3);
}

test "the sky is brighter toward the low sun, warm at the horizon beside it, blue overhead" {
    const toward = SkyAssets.skyRadiance(sun_direction);
    const overhead = SkyAssets.skyRadiance(.{ 0, 1, 0 });
    const behind = SkyAssets.skyRadiance(SkyAssets.normalize(.{ -sun_direction[0], 0, -sun_direction[2] }));
    const beside_sun = SkyAssets.skyRadiance(SkyAssets.normalize(.{ sun_direction[0], 0, sun_direction[2] }));
    try std.testing.expect(toward[0] > 3);
    try std.testing.expect(overhead[2] > overhead[0] * 3);
    try std.testing.expect(beside_sun[0] > behind[0] + 0.3);
    // The texture keeps it over its scale; the sky light gathered from it is finite and lights from above.
    const sky_light = ziggui.SceneSkyLight.fromEnvironment(.{ .texture = .{ .image = .{ .width = SkyAssets.sky_width, .height = SkyAssets.sky_width / 2, .pixels = &sky_pixels } }, .max_polar_deg = 90, .strength = SkyAssets.sky_scale }, ziggui.Vec3.init(0.03, 0.05, 0.06), 48);
    try std.testing.expect(sky_light.isFinite());
    try std.testing.expect(sky_light.irradiance(ziggui.Vec3.up).z > sky_light.irradiance(ziggui.Vec3.init(0, -1, 0)).z);
}

test "the sea card's toggles set each of the scene's lights and lenses, dim the lamp and froth the sea" {
    const allocator = std.testing.allocator;
    var demo = try SkyDemo.init(allocator);
    defer demo.deinit();
    const texture = demo.foamy_waves.textures[0].?;
    try std.testing.expectEqual(ziggui.SceneTextureFormat.rg8, texture.format);
    try std.testing.expect(texture.isWhole());
    const window = try ziggui.TestWindow.create(allocator);
    defer window.destroy();
    window.begin(ziggui.MacosTheme.light);
    _ = demo.card(ziggui.MacosTheme.light);
    window.end();
    try std.testing.expect(demo.scene.bloom != null and demo.scene.eye_adaptation != null and demo.scene.sky_light != null);
    try std.testing.expect(demo.scene.ambient_occlusion != null and demo.scene.atmosphere != null);
    try std.testing.expectEqual(ziggui.SceneToneMapping.natural, demo.scene.tone_mapping);
    try std.testing.expectEqual(@as(?f32, 0.05), demo.scene.node(demo.sea).?.material.roughness);

    demo.glow.set(false);
    demo.foam.set(true);
    for ([_]*ziggui.State(bool){ &demo.bloom, &demo.eye, &demo.sky_lit, &demo.occlusion, &demo.haze, &demo.microfacets }) |toggle| toggle.set(false);
    demo.tone.set(0);
    window.begin(ziggui.MacosTheme.light);
    _ = demo.card(ziggui.MacosTheme.light);
    window.end();
    try std.testing.expectEqual(@as(f32, 1), demo.scene.node(demo.lamp).?.material.emission_strength);
    try std.testing.expectEqual(demo.foamy_waves, demo.scene.node(demo.sea).?.material.shader_modifier.?);
    try std.testing.expect(demo.scene.bloom == null and demo.scene.eye_adaptation == null and demo.scene.sky_light == null);
    try std.testing.expect(demo.scene.ambient_occlusion == null and demo.scene.atmosphere == null);
    try std.testing.expectEqual(ziggui.SceneToneMapping.none, demo.scene.tone_mapping);
    try std.testing.expect(demo.scene.node(demo.sea).?.material.roughness == null);
    try std.testing.expect(demo.scene.node(demo.island).?.material.roughness == null);
}
