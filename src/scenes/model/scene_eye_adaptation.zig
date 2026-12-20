//! How a scene's exposure follows what the eye is looking at.

const std = @import("std");
const log = std.log.scoped(.ziggui_scene_eye_adaptation);

/// The eye adapting to what it looks at: each frame the scene drawn
/// (exposed by `Scene.exposure`) is metered, its geometric mean luminance
/// (the middle of the view weighing most, as the eye's center does), and
/// the exposure eased part way toward bringing that mean to `key`: looking
/// toward a low sun's bright sky stops it down, so the sky keeps its
/// gradations and the ground darkens; looking into shade opens it. The eye
/// follows a brighter view quickly and a darker one slowly. Drawn through
/// the bloom's passes (`Scene.bloom`, a glow of none when there's no
/// bloom). Metal only; elsewhere the exposure stays as set.
pub const SceneEyeAdaptation = struct {
    const Self = @This();

    /// The mean luminance, exposed, a view is brought toward.
    key: f32 = 0.18,
    /// How far toward it: 0 not at all, 1 wholly (each view as bright as
    /// any other); the eye goes part way, so a bright view still looks bright.
    strength: f32 = 0.5,
    /// The least the exposure is scaled by: how far it stops down.
    lowest: f32 = 0.5,
    /// The most: how far it opens.
    highest: f32 = 2,
    /// How long it takes to follow a view grown brighter, in seconds (to 63%).
    brightening_seconds: f32 = 0.4,
    /// How long to follow one grown darker, in seconds.
    darkening_seconds: f32 = 2.5,

    /// The scale the exposure settles on for a view of a mean luminance:
    /// (key / mean) ^ strength, kept between `lowest` and `highest`: what the
    /// shaders compute (`scene_eye_meter` in `scene_post.metal`, kept in step with this).
    ///
    /// - `self`: the adaptation.
    /// - `mean`: the view's geometric mean luminance, exposed.
    /// - Returns: the scale.
    pub fn settled(self: *const Self, mean: f32) f32 {
        const strength = std.math.clamp(self.strength, 0, 1);
        const target = std.math.pow(f32, self.key / @max(mean, 1e-4), strength);
        return std.math.clamp(target, @min(self.lowest, 1), @max(self.highest, 1));
    }

    /// How much of the way from the scale now to the one settled on a frame
    /// takes: 1 − e^(−seconds / time), the time the brightening's when the
    /// scale is falling (the view grew brighter), else the darkening's.
    ///
    /// - `self`: the adaptation.
    /// - `seconds`: the frame's length.
    /// - `falling`: whether the settled scale is below the scale now.
    /// - Returns: the share, 0 to 1.
    pub fn share(self: *const Self, seconds: f32, falling: bool) f32 {
        const time = if (falling) self.brightening_seconds else self.darkening_seconds;
        if (!(time > 0) or !std.math.isFinite(time)) return 1;
        return 1 - @exp(-@max(seconds, 0) / time);
    }

    /// Whether its numbers are usable: finite, the key and the bounds above 0.
    ///
    /// - `self`: the adaptation.
    /// - Returns: true when they are.
    pub fn isUsable(self: *const Self) bool {
        inline for (.{ self.key, self.strength, self.lowest, self.highest, self.brightening_seconds, self.darkening_seconds }) |value| {
            if (!std.math.isFinite(value)) return false;
        }
        return self.key > 0 and self.lowest > 0 and self.highest > 0;
    }
};

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    // Nothing here does I/O to trace.
    _ = log;
}

test "an eye stops down for a bright view and opens for a dark one, part way and within its bounds" {
    const eye = SceneEyeAdaptation{};
    try std.testing.expectApproxEqAbs(@as(f32, 1), eye.settled(0.18), 1e-5);
    // Four times too bright: halfway, in stops, to the key.
    try std.testing.expectApproxEqAbs(@as(f32, 0.5), eye.settled(0.72), 1e-5);
    try std.testing.expectApproxEqAbs(@as(f32, 2), eye.settled(0.045), 1e-5);
    // Far past either way: held.
    try std.testing.expectEqual(@as(f32, 0.5), eye.settled(100));
    try std.testing.expectEqual(@as(f32, 2), eye.settled(0));
}

test "an eye follows a brighter view faster than a darker one" {
    const eye = SceneEyeAdaptation{};
    const frame: f32 = 1.0 / 60.0;
    try std.testing.expect(eye.share(frame, true) > 4 * eye.share(frame, false));
    // Over its time, 63% of the way.
    try std.testing.expectApproxEqAbs(@as(f32, 1 - @exp(-1.0)), eye.share(eye.darkening_seconds, false), 1e-5);
    // No time to follow in: at once.
    try std.testing.expectEqual(@as(f32, 1), (SceneEyeAdaptation{ .brightening_seconds = 0 }).share(frame, true));
}

test "an eye adaptation is usable only with finite numbers and a key above 0" {
    try std.testing.expect((SceneEyeAdaptation{}).isUsable());
    try std.testing.expect(!(SceneEyeAdaptation{ .key = 0 }).isUsable());
    try std.testing.expect(!(SceneEyeAdaptation{ .strength = std.math.nan(f32) }).isUsable());
}
