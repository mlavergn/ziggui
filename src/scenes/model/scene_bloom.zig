//! The glow a scene's brightest light spreads into what's around it.

const std = @import("std");
const log = std.log.scoped(.ziggui_scene_bloom);

/// The glow light brighter than white spreads over the picture, as a lens
/// and an eye scatter it: a low sun haloed, its glitter on water blooming.
/// The scene is drawn unclamped into a texture of half floats, the light
/// past `threshold` blurred over a chain of halving sizes (`levels`), and
/// that glow added back before the tone curve (`Scene.tone_mapping`).
/// Metal only; elsewhere no glow.
pub const SceneBloom = struct {
    const Self = @This();

    /// The most levels the glow is blurred over.
    pub const max_levels = 8;

    /// How much of the glow is added, 0 for none: a few hundredths for a
    /// lens's faint halo, more for a hazy, dazzled look.
    strength: f32 = 0.05,
    /// The exposed light (after `Scene.exposure`, where 1 is white) a pixel
    /// must pass to glow, eased in over half of it so the glow has no edge.
    threshold: f32 = 1,
    /// How many halvings the glow is blurred over at a pixel to the point, 1
    /// to `max_levels`: each more doubles how far it reaches, about 2 to the
    /// levels points (64 at 6). A display with more pixels to the point
    /// blurs over a level more for each doubling, so the glow reaches as far
    /// on it (`levelCount`).
    levels: u32 = 6,

    /// The strength as the shaders take it: 0 for one not a finite number
    /// above 0.
    ///
    /// - `self`: the bloom.
    /// - Returns: the strength.
    pub fn effectiveStrength(self: *const Self) f32 {
        return if (self.strength > 0 and std.math.isFinite(self.strength)) self.strength else 0;
    }

    /// The threshold as the shaders take it: 0 (all light glows) for one not
    /// a finite number above 0.
    ///
    /// - `self`: the bloom.
    /// - Returns: the threshold.
    pub fn effectiveThreshold(self: *const Self) f32 {
        return if (self.threshold > 0 and std.math.isFinite(self.threshold)) self.threshold else 0;
    }

    /// How many levels a target of a size is blurred over: `levels`, a level
    /// more for each doubling of the pixels to the point (rounded), kept
    /// between 1 and `max_levels`, and fewer where the smallest would be
    /// under two pixels across.
    ///
    /// - `self`: the bloom.
    /// - `width`: the target's width, in pixels.
    /// - `height`: the target's height, in pixels.
    /// - `pixels_per_point`: the target's pixels to a point (2 on a Retina display).
    /// - Returns: the levels, 0 for a target too small to glow.
    pub fn levelCount(self: *const Self, width: u32, height: u32, pixels_per_point: f32) u32 {
        const doublings: u32 = if (pixels_per_point > 1 and std.math.isFinite(pixels_per_point)) @intFromFloat(@round(@log2(pixels_per_point))) else 0;
        const wanted = std.math.clamp(self.levels +| doublings, 1, max_levels);
        var count: u32 = 0;
        var side = @min(width, height);
        while (count < wanted and side >= 4) : (count += 1) side /= 2;
        return count;
    }
};

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    // Nothing here does I/O to trace.
    _ = log;
}

test "a bloom's strength and threshold are kept finite and above 0" {
    try std.testing.expectEqual(@as(f32, 0.05), (SceneBloom{}).effectiveStrength());
    try std.testing.expectEqual(@as(f32, 0), (SceneBloom{ .strength = -1 }).effectiveStrength());
    try std.testing.expectEqual(@as(f32, 0), (SceneBloom{ .strength = std.math.nan(f32) }).effectiveStrength());
    try std.testing.expectEqual(@as(f32, 0), (SceneBloom{ .strength = std.math.inf(f32) }).effectiveStrength());
    try std.testing.expectEqual(@as(f32, 2), (SceneBloom{ .threshold = 2 }).effectiveThreshold());
    try std.testing.expectEqual(@as(f32, 0), (SceneBloom{ .threshold = std.math.nan(f32) }).effectiveThreshold());
}

test "a bloom blurs over fewer levels on a small view, never below two pixels" {
    try std.testing.expectEqual(@as(u32, 6), (SceneBloom{}).levelCount(1920, 1080, 1));
    try std.testing.expectEqual(@as(u32, 8), (SceneBloom{ .levels = 40 }).levelCount(4096, 4096, 1));
    try std.testing.expectEqual(@as(u32, 1), (SceneBloom{ .levels = 0 }).levelCount(1920, 1080, 1));
    // 16 → 8 → 4 → 2: three halvings leave two pixels.
    try std.testing.expectEqual(@as(u32, 3), (SceneBloom{}).levelCount(16, 300, 1));
    try std.testing.expectEqual(@as(u32, 0), (SceneBloom{}).levelCount(3, 300, 1));
}

test "a bloom blurs over a level more for each doubling of the pixels to the point, so it reaches as far" {
    const bloom = SceneBloom{};
    try std.testing.expectEqual(@as(u32, 6), bloom.levelCount(3840, 2160, 1));
    try std.testing.expectEqual(@as(u32, 7), bloom.levelCount(3840, 2160, 2));
    try std.testing.expectEqual(@as(u32, 8), bloom.levelCount(3840, 2160, 4));
    // Capped, and a scale not a number above 1 counts as 1.
    try std.testing.expectEqual(@as(u32, 8), (SceneBloom{ .levels = 8 }).levelCount(3840, 2160, 2));
    try std.testing.expectEqual(@as(u32, 6), bloom.levelCount(3840, 2160, std.math.nan(f32)));
}
