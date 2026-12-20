// A scene's bloom (SceneBloom), Metal's alone: compiled appended to
// scene.metal (for `tone_map` and `encode_srgb`). The scene is drawn
// unclamped and exposed into a texture of half floats (`tone.w` 1); then
// `scene_bloom_prefilter` halves it, keeping the light past the threshold;
// `scene_bloom_down` halves each level into the next; `scene_bloom_up`
// adds each smaller level, blurred, onto the one above it; and
// `scene_post_composite` adds the first level to the scene, tone maps it
// and draws it over the target. With an eye adapting (SceneEyeAdaptation),
// `scene_eye_meter` first meters the scene into a 1 × 1 texture, the
// exposure's scale, which the composite multiplies by. Every pass draws one
// triangle over its target, no vertex buffer.

struct ScenePostVaryings {
    float4 position [[position]];
    float2 uv;
};

// x, y one over the source's size; z the threshold, w the knee (prefilter);
// or z the glow's strength (composite); or the eye's key, strength, lowest
// and highest scale (meter).
struct ScenePostUniforms {
    float4 parameters;
    // The composite's tone (as SceneLights.tone, its w 1 to scale by the
    // eye's adapted exposure, texture 2).
    float4 tone;
    // The composite's x 1 to encode sRGB; or the meter's share of the way
    // toward a lower scale this frame (x) and toward a higher (y).
    float4 output;
    // The part of the scene's texture the composite reads (u, v, width, height).
    float4 area;
};

// Past a texture's edge reads clear, as the slack past a view does: a bright
// shape at the view's edge glows as it would in a texture the target's size,
// rather than its edge pixels smearing outward.
constexpr sampler post_sampler(filter::linear, address::clamp_to_zero);

vertex ScenePostVaryings scene_post_vertex(uint vertex_id [[vertex_id]]) {
    ScenePostVaryings out;
    const float2 corner = float2(float((vertex_id << 1) & 2), float(vertex_id & 2));
    out.position = float4(corner * float2(2.0, -2.0) + float2(-1.0, 1.0), 0.0, 1.0);
    out.uv = corner;
    return out;
}

static float luminance_of(float3 color) {
    return dot(color, float3(0.2126, 0.7152, 0.0722));
}

// Jimenez's 13 taps (Call of Duty's): a box of 4 around the pixel and four
// boxes overlapping it, weighted to a smooth halving. With `karis`, each box
// weighted by one over one plus its luminance (Karis's average), so a lone
// blinding pixel (a glint) doesn't flicker into a blob.
static float3 downsample(texture2d<float> source, float2 uv, float2 texel, bool karis) {
    const float3 a = source.sample(post_sampler, uv + texel * float2(-2.0, -2.0)).rgb;
    const float3 b = source.sample(post_sampler, uv + texel * float2(0.0, -2.0)).rgb;
    const float3 c = source.sample(post_sampler, uv + texel * float2(2.0, -2.0)).rgb;
    const float3 d = source.sample(post_sampler, uv + texel * float2(-2.0, 0.0)).rgb;
    const float3 e = source.sample(post_sampler, uv).rgb;
    const float3 f = source.sample(post_sampler, uv + texel * float2(2.0, 0.0)).rgb;
    const float3 g = source.sample(post_sampler, uv + texel * float2(-2.0, 2.0)).rgb;
    const float3 h = source.sample(post_sampler, uv + texel * float2(0.0, 2.0)).rgb;
    const float3 i = source.sample(post_sampler, uv + texel * float2(2.0, 2.0)).rgb;
    const float3 j = source.sample(post_sampler, uv + texel * float2(-1.0, -1.0)).rgb;
    const float3 k = source.sample(post_sampler, uv + texel * float2(1.0, -1.0)).rgb;
    const float3 l = source.sample(post_sampler, uv + texel * float2(-1.0, 1.0)).rgb;
    const float3 m = source.sample(post_sampler, uv + texel * float2(1.0, 1.0)).rgb;
    const float3 boxes[5] = { (j + k + l + m) * 0.25, (a + b + d + e) * 0.25, (b + c + e + f) * 0.25, (d + e + g + h) * 0.25, (e + f + h + i) * 0.25 };
    const float weights[5] = { 0.5, 0.125, 0.125, 0.125, 0.125 };
    float3 sum = float3(0.0);
    float total = 0.0;
    for (int index = 0; index < 5; index++) {
        const float weight = weights[index] * (karis ? 1.0 / (1.0 + luminance_of(boxes[index])) : 1.0);
        sum += boxes[index] * weight;
        total += weight;
    }
    return sum / total;
}

fragment float4 scene_bloom_prefilter(ScenePostVaryings in [[stage_in]],
                                      constant ScenePostUniforms &post [[buffer(0)]],
                                      texture2d<float> source [[texture(0)]]) {
    const float3 color = downsample(source, in.uv, post.parameters.xy, true);
    // A soft threshold: the light past it kept, eased in over the knee below it.
    const float threshold = post.parameters.z;
    const float knee = post.parameters.w;
    const float brightest = max(color.r, max(color.g, color.b));
    float eased = clamp(brightest - threshold + knee, 0.0, 2.0 * knee);
    eased = eased * eased / (4.0 * knee + 1e-5);
    const float kept = max(eased, brightest - threshold) / max(brightest, 1e-5);
    return float4(color * kept, 1.0);
}

fragment float4 scene_bloom_down(ScenePostVaryings in [[stage_in]],
                                 constant ScenePostUniforms &post [[buffer(0)]],
                                 texture2d<float> source [[texture(0)]]) {
    return float4(downsample(source, in.uv, post.parameters.xy, false), 1.0);
}

// A 3×3 tent over the smaller level, added onto the larger by the pipeline's blend.
fragment float4 scene_bloom_up(ScenePostVaryings in [[stage_in]],
                               constant ScenePostUniforms &post [[buffer(0)]],
                               texture2d<float> source [[texture(0)]]) {
    const float2 texel = post.parameters.xy;
    float3 sum = source.sample(post_sampler, in.uv).rgb * 4.0;
    sum += (source.sample(post_sampler, in.uv + texel * float2(0.0, -1.0)).rgb + source.sample(post_sampler, in.uv + texel * float2(-1.0, 0.0)).rgb
          + source.sample(post_sampler, in.uv + texel * float2(1.0, 0.0)).rgb + source.sample(post_sampler, in.uv + texel * float2(0.0, 1.0)).rgb) * 2.0;
    sum += source.sample(post_sampler, in.uv + texel * float2(-1.0, -1.0)).rgb + source.sample(post_sampler, in.uv + texel * float2(1.0, -1.0)).rgb
         + source.sample(post_sampler, in.uv + texel * float2(-1.0, 1.0)).rgb + source.sample(post_sampler, in.uv + texel * float2(1.0, 1.0)).rgb;
    return float4(sum / 16.0, 1.0);
}

// The eye adapting (SceneEyeAdaptation): the scene metered over a 16 × 9
// grid of its area, the middle weighing most as the eye's center does, its
// geometric mean luminance setting the scale the exposure settles on,
// eased toward from the last frame's (`previous`, 1 × 1, its r) in stops.
// Written to a 1 × 1 texture, its r the scale. The settled scale is kept in
// step with SceneEyeAdaptation.settled, which the Zig tests check it by.
fragment float4 scene_eye_meter(ScenePostVaryings in [[stage_in]],
                                constant ScenePostUniforms &post [[buffer(0)]],
                                texture2d<float> scene [[texture(0)]],
                                texture2d<float> previous [[texture(1)]]) {
    float logged = 0.0;
    float total = 0.0;
    for (int row = 0; row < 9; row++) {
        for (int column = 0; column < 16; column++) {
            const float2 at = float2((float(column) + 0.5) / 16.0, (float(row) + 0.5) / 9.0);
            const float4 drawn = scene.sample(post_sampler, post.area.xy + at * post.area.zw, level(0.0));
            const float2 off = (at - 0.5) * float2(1.0, 0.5625);
            const float weight = (1.0 + 2.0 * exp(-dot(off, off) / 0.03)) * drawn.a;
            logged += weight * log(max(luminance_of(drawn.rgb), 1e-4));
            total += weight;
        }
    }
    const float key = post.parameters.x;
    const float mean = total > 0.0 ? exp(logged / total) : key;
    const float settled = clamp(pow(key / mean, post.parameters.y), post.parameters.z, post.parameters.w);
    const float before = previous.read(uint2(0, 0)).r;
    const float share = settled < before ? post.output.x : post.output.y;
    if (share >= 1.0 || !(before > 0.0) || !isfinite(before)) return float4(settled, 0.0, 0.0, 1.0);
    return float4(exp(mix(log(before), log(settled), share)), 0.0, 0.0, 1.0);
}

// The scene plus its glow, scaled by the eye's adapted exposure (`tone.w`
// 1; texture 2), tone mapped. The scene was drawn over clear, its colors
// times their alpha: each is tone mapped and encoded by its own color, as
// the lit shaders do, then taken by its alpha again, so a see-through shape
// shows as it does without a bloom; where nothing covers, the glow alone is
// added. Blended one over one minus alpha.
fragment float4 scene_post_composite(ScenePostVaryings in [[stage_in]],
                                     constant ScenePostUniforms &post [[buffer(0)]],
                                     texture2d<float> scene [[texture(0)]],
                                     texture2d<float> glow [[texture(1)]],
                                     texture2d<float> adapted [[texture(2)]]) {
    const float2 uv = post.area.xy + in.uv * post.area.zw;
    const float4 drawn = scene.sample(post_sampler, uv);
    const float3 bloom = glow.sample(post_sampler, uv).rgb * post.parameters.z;
    const float scale = post.tone.w > 0.5 ? adapted.read(uint2(0, 0)).r : 1.0;
    const float4 tone = float4(post.tone.xyz, 0.0);
    const float coverage = saturate(drawn.a);
    const float3 own = coverage > 0.0 ? drawn.rgb / coverage : float3(0.0);
    float3 covered = tone_map((own + bloom) * scale, tone);
    float3 uncovered = tone_map(bloom * scale, tone);
    if (post.output.x > 0.5) {
        covered = encode_srgb(covered);
        uncovered = encode_srgb(uncovered);
    }
    return float4(covered * coverage + uncovered * (1.0 - coverage), coverage);
}
