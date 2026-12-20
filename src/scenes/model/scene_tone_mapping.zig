//! How a scene's light is brought into the display's range.

const std = @import("std");
const log = std.log.scoped(.ziggui_scene_tone_mapping);

/// How a scene's light, after its exposure (`Scene.exposure`), is brought
/// into what a display shows.
pub const SceneToneMapping = enum {
    const Self = @This();

    /// Clamped at white: what's brighter clips (the light's own colors kept below).
    none,
    /// A film's curve (ACES, Narkowicz's fit): a toe darkening the deepest
    /// shadows, a shoulder rolling highlights off toward white rather than
    /// clipping them, so light brighter than white still shows its form.
    filmic,
    /// As the eye sees: the film's curve on a color's brightest channel, its
    /// hue kept (a film's curve on each channel turns a bright orange
    /// yellow), and past white paling toward white the brighter it is, as
    /// the eye's cones saturate: a sunset cloud stays orange, the sun white.
    /// Metal, as every curve is; elsewhere clamped.
    natural,

    /// The curve as Metal's shaders take it (`SceneLights.tone.y`): 0 none,
    /// 1 filmic, 2 natural; the other backends' shaders never read it.
    ///
    /// - `self`: the tone mapping.
    /// - Returns: the number.
    pub fn shaderValue(self: Self) f32 {
        return switch (self) {
            .none => 0,
            .filmic => 1,
            .natural => 2,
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

test "a tone mapping's shader value is the number Metal's shaders branch on" {
    try std.testing.expectEqual(@as(f32, 0), SceneToneMapping.none.shaderValue());
    try std.testing.expectEqual(@as(f32, 1), SceneToneMapping.filmic.shaderValue());
    // `tone_map` takes past 1.5 as natural, past 0.5 as filmic.
    try std.testing.expectEqual(@as(f32, 2), SceneToneMapping.natural.shaderValue());
}
