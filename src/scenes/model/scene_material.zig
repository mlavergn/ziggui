//! How a node's surface looks: its color, texture and shine.

const std = @import("std");
const log = std.log.scoped(.ziggui_scene_material);
const mod = @import("module.zig");
const scenes = @import("../module.zig");
const renderer = @import("renderer");

/// How a texture's pixels are stored.
pub const SceneTextureFormat = enum(u8) {
    const Self = @This();

    /// Four bytes a pixel, RGBA in sRGB: a picture's colors.
    srgb8,
    /// Four 16-bit floats a pixel (eight bytes), RGBA, linear and unclamped:
    /// data a shader modifier reads (heights, slopes) rather than colors.
    float16,
    /// Two bytes a pixel, R and G, linear 0 to 1 (a shader reads them as
    /// red and green, blue 0, alpha 1): compact data, a height and a mask.
    rg8,

    /// The bytes a pixel takes.
    ///
    /// - `self`: the format.
    /// - Returns: 2, 4 or 8.
    pub fn bytesPerPixel(self: *const Self) u64 {
        return switch (self.*) {
            .srgb8 => 4,
            .float16 => 8,
            .rg8 => 2,
        };
    }
};

/// A rectangle of a texture's pixels.
pub const SceneTextureRegion = struct {
    const Self = @This();

    /// Its left column.
    x: u32,
    /// Its top row.
    y: u32,
    /// Its width, in pixels.
    width: u32,
    /// Its height, in pixels.
    height: u32,

    /// Whether it lies within a size and covers something.
    ///
    /// - `self`: the region.
    /// - `width`: the texture's width.
    /// - `height`: the texture's height.
    /// - Returns: true when it does.
    pub fn fits(self: *const Self, width: u32, height: u32) bool {
        return self.width > 0 and self.height > 0 and self.x < width and self.y < height and self.width <= width - self.x and self.height <= height - self.y;
    }
};

/// A texture: an RGBA image (sRGB bytes, or for a shader modifier's data
/// half floats or two linear bytes: `format`), in the app's memory, which
/// must outlive every frame that draws it. The GPU keeps a copy (with
/// mipmaps) keyed by the pixels and `generation`: change `generation` after
/// changing the pixels in place.
pub const SceneTexture = struct {
    const Self = @This();

    /// The pixels.
    image: renderer.Image,
    /// Changes when the pixels change in place: the GPU's copy is refreshed
    /// in place, not made anew, so a texture rewritten every frame (a
    /// simulation's) costs its upload alone.
    generation: u64 = 0,
    /// Whether any pixel is less than opaque, so the material blends.
    translucent: bool = false,
    /// How its pixels are stored.
    format: SceneTextureFormat = .srgb8,
    /// The part of its pixels a new generation changed, or null for all:
    /// refreshed in place, only that part is uploaded (a footprint, not the
    /// whole map). It must hold every change since the generation the GPU
    /// last saw (the app's own, drawn every frame, does).
    dirty: ?SceneTextureRegion = null,

    /// What identifies the texture on the GPU.
    ///
    /// - `self`: the texture.
    /// - Returns: the key.
    pub fn key(self: *const Self) u64 {
        const identity = [_]u64{ @intFromPtr(self.image.pixels.ptr), self.image.width, self.image.height, self.generation, @backingInt(self.format) };
        return std.hash.Wyhash.hash(0, std.mem.asBytes(&identity));
    }

    /// What identifies its pixels whatever their generation: a texture
    /// whose key changed but whose source did not is refreshed in place.
    ///
    /// - `self`: the texture.
    /// - Returns: the source.
    pub fn source(self: *const Self) u64 {
        const identity = [_]u64{ @intFromPtr(self.image.pixels.ptr), self.image.width, self.image.height, @backingInt(self.format) };
        return std.hash.Wyhash.hash(1, std.mem.asBytes(&identity));
    }

    /// The bytes its pixels take.
    ///
    /// - `self`: the texture.
    /// - Returns: the size; for one past what a `u64` holds, a size larger
    ///   than any buffer (`isWhole` is then false).
    pub fn byteLength(self: *const Self) u64 {
        return self.image.byteLength() *| self.format.bytesPerPixel() / 4;
    }

    /// Whether its pixels hold every pixel the size says.
    ///
    /// - `self`: the texture.
    /// - Returns: true when they do.
    pub fn isWhole(self: *const Self) bool {
        return self.byteLength() <= self.image.pixels.len;
    }

    /// Its average color, linear, from at most `max_samples` pixels spread
    /// across it: what a reflection that cannot sample it shows it as.
    ///
    /// - `self`: the texture.
    /// - `max_samples`: the most pixels read.
    /// - Returns: the average, or null when it has no pixels to read or
    ///   they are not colors (`format` other than `.srgb8`).
    pub fn average(self: *const Self, max_samples: usize) ?scenes.Vec3 {
        const image = self.image;
        if (self.format != .srgb8 or image.width == 0 or image.height == 0 or !self.isWhole()) return null;
        const pixel_count: usize = @as(usize, image.width) * image.height;
        const step = @max(pixel_count / @max(max_samples, 1), 1);
        var sum = scenes.Vec3.zero;
        var samples: f32 = 0;
        var index: usize = 0;
        while (index < pixel_count) : (index += step) {
            const pixel = image.pixels[index * 4 ..][0..4];
            const color = renderer.Color{ .r = @as(f32, @floatFromInt(pixel[0])) / 255, .g = @as(f32, @floatFromInt(pixel[1])) / 255, .b = @as(f32, @floatFromInt(pixel[2])) / 255 };
            sum = sum.add(mod.SceneFrame.linear(color));
            samples += 1;
        }
        return sum.scale(1 / samples);
    }
};

/// A surface lit as Blinn-Phong: a diffuse base color (times the texture's)
/// and a white specular highlight; or, with a `roughness`, as microfacets
/// (GGX); or giving off its own color (`emission`).
pub const SceneMaterial = struct {
    const Self = @This();

    /// The surface's color, in sRGB; its alpha below 1 blends the surface.
    base_color: renderer.Color = renderer.Color.white,
    /// A texture its color is multiplied by, or null for none.
    texture: ?SceneTexture = null,
    /// How bright the highlight is, 0 for none. With a `roughness`, the
    /// share of light the surface reflects head on (its Fresnel reflectance:
    /// about 0.02 for water, 0.04 for most other things that aren't metal),
    /// rising toward all of it at grazing angles; below 0.02, toward 50
    /// times it (specular occlusion: a surface whose own grains hide its
    /// sheen, as dry sand's do).
    specular: f32 = 0.5,
    /// How tight the highlight is: the Blinn-Phong exponent. Unused with a `roughness`.
    shininess: f32 = 32,
    /// How rough the surface is, 0 (a mirror, kept at 0.02) to 1 (chalk), to
    /// light it as microfacets (GGX, Smith's shadowing, Schlick's Fresnel)
    /// in place of `shininess`'s Blinn-Phong highlight; or null for that.
    /// A light's source size (`SceneDirectionalLight.angular_diameter`) widens
    /// its highlight, a smooth surface's tiny one keeping its energy (a sun's
    /// glitter on water, the shine of wet sand); detail finer than a pixel
    /// roughens the highlight rather than sparkling. Traced reflections blur
    /// with it and rise less at grazing angles. Metal; elsewhere Blinn-Phong.
    roughness: ?f32 = null,
    /// How much of the scene the surface mirrors, 0 to 1, more at grazing
    /// angles: only when ray traced (`SceneLightingTechnique.rayTraced`), the
    /// opaque shapes reflected lit but unshadowed; ignored otherwise.
    reflectivity: f32 = 0,
    /// How much of its color the surface gives off itself, 0 to 1 (SceneKit's
    /// `emission`, as a share of the base color times the texture): at 1 it
    /// shows that color whatever the light, unlit and unshadowed (a sky, a
    /// screen, a lamp's shade), and reflections show it so; between, its lit
    /// color mixes toward it.
    emission: f32 = 0,
    /// What its own color is multiplied by where it gives it off: above 1
    /// for a light brighter than white (a sky, a flame), shown as such through
    /// the scene's exposure and tone mapping. Metal; elsewhere 1.
    emission_strength: f32 = 1,
    /// The share, 0 to 1, of the ambient light and of the lights that cast no
    /// shadow the surface receives: below 1 for a surface those lights'
    /// missing shadows would light too brightly (a room's walls, which the
    /// sky's fill, shadowless, would light as if outdoors). The lights that
    /// cast shadows, and emission, are unaffected; traced reflections show
    /// the surface so. A light counts as casting a shadow only where one is
    /// drawn: rasterized, no point light does (only ray tracing shadows
    /// them), so a lamp `casts_shadows` dims by this share unless the scene
    /// is ray traced. Every backend.
    indirect: f32 = 1,
    /// GPU code that moves the surface's vertices, or recomputes its
    /// texture coordinates, normal and tint per pixel, as it is drawn, or
    /// null for none; it must outlive the frames that draw the material, and
    /// its values may change between them.
    shader_modifier: ?*const mod.SceneShaderModifier = null,

    /// The emission kept between 0 and 1; 0 for one that is not a number
    /// (`clamp` would make NaN 1, fully unlit).
    ///
    /// - `self`: the material.
    /// - Returns: the share.
    pub fn emissionShare(self: *const Self) f32 {
        return if (self.emission > 0) @min(self.emission, 1) else 0;
    }

    /// How much of the scene the surface mirrors, kept between 0 and 1; 0
    /// for one that is not a number (`clamp` would make NaN 1, a mirror).
    ///
    /// - `self`: the material.
    /// - Returns: the share.
    pub fn reflectivityShare(self: *const Self) f32 {
        return if (self.reflectivity > 0) @min(self.reflectivity, 1) else 0;
    }

    /// The emission strength as the shaders take it: 1 for one not a
    /// finite number above 0.
    ///
    /// - `self`: the material.
    /// - Returns: the strength.
    pub fn emissionStrength(self: *const Self) f32 {
        return if (self.emission_strength > 0 and std.math.isFinite(self.emission_strength)) self.emission_strength else 1;
    }

    /// The roughness as the shaders take it: 0 for none (Blinn-Phong), else
    /// kept between 0.02 and 1; 1 for one that is not a number.
    ///
    /// - `self`: the material.
    /// - Returns: the roughness.
    pub fn roughnessShare(self: *const Self) f32 {
        const roughness = self.roughness orelse return 0;
        if (std.math.isNan(roughness)) return 1;
        return std.math.clamp(roughness, 0.02, 1);
    }

    /// The indirect share kept between 0 and 1; 1 for one that is not a
    /// number (lit as by default).
    ///
    /// - `self`: the material.
    /// - Returns: the share.
    pub fn indirectShare(self: *const Self) f32 {
        if (std.math.isNan(self.indirect)) return 1;
        return std.math.clamp(self.indirect, 0, 1);
    }

    /// Whether the surface blends with what is behind it: drawn after the
    /// opaque ones, back to front, casting no shadow.
    ///
    /// - `self`: the material.
    /// - Returns: true when it blends.
    pub fn isTranslucent(self: *const Self) bool {
        if (self.base_color.a < 1) return true;
        if (self.texture) |texture| return texture.translucent;
        return false;
    }
};

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    // Nothing here does I/O to trace.
    _ = log;
    _ = mod;
}

test "a material blends when its color or its texture is less than opaque" {
    try std.testing.expect(!(SceneMaterial{}).isTranslucent());
    try std.testing.expect((SceneMaterial{ .base_color = renderer.Color.white.withAlpha(0.5) }).isTranslucent());
    const pixels: [4]u8 = @splat(255);
    const image = renderer.Image{ .width = 1, .height = 1, .pixels = &pixels };
    try std.testing.expect(!(SceneMaterial{ .texture = .{ .image = image } }).isTranslucent());
    try std.testing.expect((SceneMaterial{ .texture = .{ .image = image, .translucent = true } }).isTranslucent());
}

test "a material's emission is kept between 0 and 1, and one that is not a number gives off nothing" {
    try std.testing.expectEqual(@as(f32, 0), (SceneMaterial{}).emissionShare());
    try std.testing.expectEqual(@as(f32, 0.25), (SceneMaterial{ .emission = 0.25 }).emissionShare());
    try std.testing.expectEqual(@as(f32, 1), (SceneMaterial{ .emission = 4 }).emissionShare());
    try std.testing.expectEqual(@as(f32, 0), (SceneMaterial{ .emission = std.math.nan(f32) }).emissionShare());
}

test "a material's indirect share is kept between 0 and 1, and one that is not a number is lit as by default" {
    try std.testing.expectEqual(@as(f32, 1), (SceneMaterial{}).indirectShare());
    try std.testing.expectEqual(@as(f32, 0.3), (SceneMaterial{ .indirect = 0.3 }).indirectShare());
    try std.testing.expectEqual(@as(f32, 0), (SceneMaterial{ .indirect = -2 }).indirectShare());
    try std.testing.expectEqual(@as(f32, 1), (SceneMaterial{ .indirect = 4 }).indirectShare());
    try std.testing.expectEqual(@as(f32, 1), (SceneMaterial{ .indirect = std.math.nan(f32) }).indirectShare());
}

test "a material's emission strength is kept above 0, and one that is not a finite number is 1" {
    try std.testing.expectEqual(@as(f32, 1), (SceneMaterial{}).emissionStrength());
    try std.testing.expectEqual(@as(f32, 3), (SceneMaterial{ .emission_strength = 3 }).emissionStrength());
    try std.testing.expectEqual(@as(f32, 1), (SceneMaterial{ .emission_strength = 0 }).emissionStrength());
    try std.testing.expectEqual(@as(f32, 1), (SceneMaterial{ .emission_strength = -2 }).emissionStrength());
    try std.testing.expectEqual(@as(f32, 1), (SceneMaterial{ .emission_strength = std.math.inf(f32) }).emissionStrength());
    try std.testing.expectEqual(@as(f32, 1), (SceneMaterial{ .emission_strength = std.math.nan(f32) }).emissionStrength());
}

test "a material's reflectivity is kept between 0 and 1, and one that is not a number reflects nothing" {
    try std.testing.expectEqual(@as(f32, 0.5), (SceneMaterial{ .reflectivity = 0.5 }).reflectivityShare());
    try std.testing.expectEqual(@as(f32, 1), (SceneMaterial{ .reflectivity = 3 }).reflectivityShare());
    try std.testing.expectEqual(@as(f32, 0), (SceneMaterial{ .reflectivity = -1 }).reflectivityShare());
    try std.testing.expectEqual(@as(f32, 0), (SceneMaterial{ .reflectivity = std.math.nan(f32) }).reflectivityShare());
}

test "a material's roughness is 0 without one, else kept between 0.02 and 1" {
    try std.testing.expectEqual(@as(f32, 0), (SceneMaterial{}).roughnessShare());
    try std.testing.expectEqual(@as(f32, 0.02), (SceneMaterial{ .roughness = 0 }).roughnessShare());
    try std.testing.expectEqual(@as(f32, 0.4), (SceneMaterial{ .roughness = 0.4 }).roughnessShare());
    try std.testing.expectEqual(@as(f32, 1), (SceneMaterial{ .roughness = 7 }).roughnessShare());
    try std.testing.expectEqual(@as(f32, 1), (SceneMaterial{ .roughness = std.math.nan(f32) }).roughnessShare());
}

test "a texture's average reads only colors it holds whole" {
    const pixels = [_]u8{ 255, 0, 0, 255, 255, 0, 0, 255 };
    const image = renderer.Image{ .width = 2, .height = 1, .pixels = &pixels };
    const red = (SceneTexture{ .image = image }).average(16).?;
    try std.testing.expectEqual(@as(f32, 1), red.x);
    try std.testing.expectEqual(@as(f32, 0), red.y);
    // Two pixels of RG data, or one of half floats: not colors.
    try std.testing.expect((SceneTexture{ .image = image, .format = .rg8 }).average(16) == null);
    try std.testing.expect((SceneTexture{ .image = .{ .width = 1, .height = 1, .pixels = &pixels }, .format = .float16 }).average(16) == null);
    // Short of its pixels.
    try std.testing.expect((SceneTexture{ .image = .{ .width = 2, .height = 2, .pixels = &pixels } }).average(16) == null);
}
