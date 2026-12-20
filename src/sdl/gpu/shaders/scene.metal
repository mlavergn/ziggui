// 3D scene shaders for Metal (compiled at runtime by SDL_GPU): the lit
// vertex and fragment functions and the shadow map's depth-only pair. Keep
// in sync with scene.vert, scene.frag, scene_shadow.vert, scene_shadow.frag
// and scene.hlsl. scene_traced.metal, Metal's alone, is compiled appended to
// this file (it uses `shade`). SDL_GPU binding model: vertex attributes via
// [[stage_in]], uniforms at [[buffer(n)]], textures and samplers at
// [[texture(n)]] and [[sampler(n)]].

#include <metal_stdlib>
using namespace metal;

struct SceneVertexIn {
    float3 position [[attribute(0)]];
    float3 normal   [[attribute(1)]];
    float2 uv       [[attribute(2)]];
};

struct SceneVertexUniforms {
    float4x4 model;
    float4x4 normal_matrix;
    float4x4 view_projection;
};

struct SceneShadowUniforms {
    float4x4 model;
    float4x4 light;
};

struct SceneLights {
    float4 eye;
    float4 ambient;
    float4 directional_direction[4];
    float4 directional_color[4];
    float4 point_position[8];
    float4 point_color[8];
    float4x4 shadow[4];
    float4 shadow_parameters;
    // x the exposure, y the tone curve (0 clamped, 1 filmic, 2 natural), z the saturation, w 1 to
    // write the exposed light unclamped instead (for a bloom pass to finish); appended, so
    // the other backends' shaders, which don't read it, keep their layout.
    float4 tone;
    // Each point light's shadow range (x) and soft rays (y), when traced, and its source's radius (z).
    float4 point_shadow[8];
    // Appended likewise, Metal's alone: the sky light's nine coefficients
    // (SceneSkyLight, as `sky_irradiance` sums them; sky[0].w 1 when it lights
    // in place of `ambient`), and the ambient occlusion's rays (x, 0 for none),
    // reach (y) and strength (z), traced.
    float4 sky[9];
    float4 occlusion;
    // Appended likewise: the atmosphere's density along the ground (x, 0 for
    // none), scale height (y, 0 for even air) and base height (z), and its
    // haze's colors around the horizon (SceneAtmosphere).
    float4 atmosphere;
    float4 horizon[8];
    // Appended likewise: the target pixel the drawing's corner stands for
    // (xy), when a bloom draws the view at its own textures' corner.
    float4 pixel_origin;
};

// `emission.w` is the roughness (SceneMaterial.roughnessShare), 0 for
// Blinn-Phong's highlight: Metal's alone, the other backends never read it.
struct SceneSurface {
    float4 base_color;
    float4 surface;
    float4 emission;
};

// `tint` multiplies the surface's color and alpha: white but where a
// geometry modifier sets it; `custom` and `custom2` are what a modifier's
// geometry body hands its surface body (zero otherwise).
struct SceneVaryings {
    float4 position [[position]];
    float3 world;
    float3 normal;
    float2 uv;
    float4 tint;
    float4 custom;
    float4 custom2;
};

vertex SceneVaryings scene_vertex(SceneVertexIn in [[stage_in]],
                                  constant SceneVertexUniforms &u [[buffer(0)]]) {
    SceneVaryings out;
    float4 world = u.model * float4(in.position, 1.0);
    out.world = world.xyz;
    float3x3 normal_matrix = float3x3(u.normal_matrix[0].xyz, u.normal_matrix[1].xyz, u.normal_matrix[2].xyz);
    out.normal = normal_matrix * in.normal;
    out.uv = in.uv;
    out.tint = float4(1.0);
    out.custom = float4(0.0);
    out.custom2 = float4(0.0);
    out.position = u.view_projection * world;
    return out;
}

// How lit a point is by a shadow map: the share of a 3×3 patch of its
// texels the point is not behind.
static float soft_shadow(depth2d<float> map, sampler smp, float4x4 projection, float3 world, float4 parameters) {
    float4 clip = projection * float4(world, 1.0);
    float3 ndc = clip.xyz / clip.w;
    float2 uv = float2(ndc.x * 0.5 + 0.5, 0.5 - ndc.y * 0.5);
    if (uv.x < 0.0 || uv.x > 1.0 || uv.y < 0.0 || uv.y > 1.0 || ndc.z > 1.0) return 1.0;
    float depth = ndc.z - parameters.y;
    float lit = 0.0;
    for (int dy = -1; dy <= 1; dy++) {
        for (int dx = -1; dx <= 1; dx++) {
            float nearest = map.sample(smp, uv + float2(float(dx), float(dy)) * parameters.x);
            lit += depth <= nearest ? 1.0 : 0.0;
        }
    }
    return lit / 9.0;
}

// The most a pixel drawn unclamped holds: under a half float's largest, so
// a blinding glint stays a number through the bloom's blurs.
constant float unclamped_limit = 60000.0;

// A film's curve (ACES, Narkowicz's fit).
static float3 aces_curve(float3 x) {
    return (x * (2.51 * x + 0.03)) / (x * (2.43 * x + 0.59) + 0.14);
}

// The light shown: exposed, then brought into the display's range (`tone.y`:
// 1 the filmic curve on each channel; 2 the natural, the curve on the
// brightest channel with the hue kept, paling toward white past it), clamped;
// or, for a bloom pass to finish (`tone.w`), exposed alone, unclamped.
static float3 tone_map(float3 color, float4 tone) {
    float3 exposed = max(color * tone.x, 0.0);
    if (tone.w > 0.5) return min(exposed, float3(unclamped_limit));
    if (tone.y > 1.5) {
        const float peak = max(exposed.r, max(exposed.g, exposed.b));
        if (peak > 1e-6) {
            // Past white the eye's cones saturate: the color pales toward white, the more the brighter.
            const float pale = 1.0 - exp(-max(peak - 1.0, 0.0) * 0.35);
            exposed = mix(exposed / peak, float3(1.0), pale) * aces_curve(float3(peak)).x;
        }
    } else if (tone.y > 0.5) {
        exposed = aces_curve(exposed);
    }
    // Saturation about the color's luminance (Rec. 709), after the curve.
    const float luminance = dot(exposed, float3(0.2126, 0.7152, 0.0722));
    return clamp(mix(float3(luminance), exposed, tone.z), 0.0, 1.0);
}

static float3 encode_srgb(float3 linear) {
    float3 low = linear * 12.92;
    float3 high = 1.055 * pow(linear, float3(1.0 / 2.4)) - 0.055;
    return select(high, low, linear <= float3(0.0031308));
}

// How lit a point is by each directional light's shadow map (its
// `directional_direction.w` names its map, -1 for a light with none); point
// lights cast no shadow from a map, and nothing reflects.
struct MappedLighting {
    depth2d<float> map0;
    sampler sampler0;
    depth2d<float> map1;
    sampler sampler1;
    depth2d<float> map2;
    sampler sampler2;
    depth2d<float> map3;
    sampler sampler3;

    float directional(constant SceneLights &lights, int index, float3 to_light, float3 world, float3 normal, float2 pixel) const {
        int map = int(lights.directional_direction[index].w);
        if (map == 0) return soft_shadow(map0, sampler0, lights.shadow[0], world, lights.shadow_parameters);
        if (map == 1) return soft_shadow(map1, sampler1, lights.shadow[1], world, lights.shadow_parameters);
        if (map == 2) return soft_shadow(map2, sampler2, lights.shadow[2], world, lights.shadow_parameters);
        if (map == 3) return soft_shadow(map3, sampler3, lights.shadow[3], world, lights.shadow_parameters);
        return 1.0;
    }

    float point(constant SceneLights &lights, int index, float3 world, float3 normal, float2 pixel) const {
        return 1.0;
    }

    float occlusion(constant SceneLights &lights, float3 world, float3 normal, float2 pixel) const {
        return 1.0;
    }

    float3 reflected(constant SceneLights &lights, float reflectivity, float roughness, float3 color, float3 world, float3 normal, float3 to_eye, float2 pixel) const {
        return color;
    }
};

// The light from every direction a surface facing `normal` gets: the sky
// light's (SceneSkyLight.irradiance) where the scene has one, else the
// ambient's even color. Kept in step with SceneSkyLight.irradiance, which
// the Zig tests check this math by.
static float3 sky_irradiance(constant SceneLights &lights, float3 normal) {
    if (lights.sky[0].w < 0.5) return lights.ambient.rgb;
    const float x = normal.x;
    const float y = normal.y;
    const float z = normal.z;
    const float3 sum = lights.sky[0].rgb + lights.sky[1].rgb * y + lights.sky[2].rgb * z + lights.sky[3].rgb * x
                     + lights.sky[4].rgb * (x * y) + lights.sky[5].rgb * (y * z) + lights.sky[6].rgb * (3.0 * z * z - 1.0)
                     + lights.sky[7].rgb * (x * z) + lights.sky[8].rgb * (x * x - y * y);
    return max(sum, float3(0.0));
}

// A light's highlight, as a share of its light (added to the diffuse
// albedo × cosine): Blinn-Phong's where `alpha` is 0; else a microfacet
// surface's (GGX's distribution, Smith's height-correlated visibility,
// Schlick's Fresnel from `specular` head on, rising at grazing angles to
// all of it, or less for a `specular` under 0.02: 50 times it, as no
// surface reflects so little unless its own shadowing hides it), times π (the lights are
// scaled so Lambert's is albedo × cosine), its width `alpha` (the roughness
// squared) widened by the light's source (`spread`, its angular radius's
// tangent) with the energy kept (Karis's normalization).
static float highlight_of(float3 normal, float3 to_light, float3 to_eye, float specular, float shininess, float alpha, float spread, float facing_light) {
    const float3 halfway = normalize(to_light + to_eye);
    const float facing_half = max(dot(normal, halfway), 0.0);
    if (alpha <= 0.0) return pow(facing_half, shininess) * specular;
    const float facing_eye = max(dot(normal, to_eye), 1e-4);
    const float widened = min(alpha + 0.5 * spread, 1.0);
    const float widened2 = widened * widened;
    const float denominator = facing_half * facing_half * (widened2 - 1.0) + 1.0;
    const float alpha2 = alpha * alpha;
    // D at the widened alpha times (alpha / widened)², its widened² cancelling.
    const float distribution = alpha2 / (M_PI_F * denominator * denominator);
    const float visibility = 0.5 / (facing_light * sqrt(facing_eye * facing_eye * (1.0 - alpha2) + alpha2) + facing_eye * sqrt(facing_light * facing_light * (1.0 - alpha2) + alpha2));
    const float grazing = 1.0 - saturate(dot(halfway, to_eye));
    const float edge = saturate(50.0 * specular);
    const float fresnel = specular + (edge - specular) * grazing * grazing * grazing * grazing * grazing;
    return M_PI_F * distribution * visibility * fresnel * facing_light;
}

// The light a point of a surface sends toward the eye from the scene's
// lights, unclamped: ambient (`sky_irradiance`), then each directional and
// point light's diffuse and highlight (`highlight_of`; `alpha` 0 for
// Blinn-Phong's), each dimmed by its shadow (`lighting.directional`,
// a share or a color a cookie tints, and `lighting.point`) where the
// surface `receives` shadows, and by `direct`, the share of direct light
// the surface lets reach the point (its own fine shadows, a modifier's), on
// the lights that cast shadows only (a sky's fill casts none, so a dent's
// floor keeps it), and by `indirect`, the share of the ambient light and of
// the lights that cast no shadow the surface receives (a room's walls, kept
// from the sky's fill that has no shadow to keep it out), that share kept
// out further where the point's nook hides the sky (`lighting.occlusion`).
// `normal` faces the eye; `pixel` turns the samples of a soft ray-traced shadow.
template <typename Lighting>
static float3 light_point(constant SceneLights &lights, thread const Lighting &lighting, float3 albedo,
                          float3 world, float3 normal, float3 to_eye, float specular, float shininess, float alpha,
                          bool receives, float2 pixel, float direct, float indirect) {
    if (indirect > 0.0) indirect *= lighting.occlusion(lights, world, normal, pixel);
    float3 color = sky_irradiance(lights, normal) * albedo * indirect;
    int directional_count = int(lights.eye.w);
    for (int index = 0; index < 4; index++) {
        if (index >= directional_count) break;
        float3 to_light = -normalize(lights.directional_direction[index].xyz);
        float diffuse = max(dot(normal, to_light), 0.0);
        if (diffuse <= 0.0) continue;
        float highlight = highlight_of(normal, to_light, to_eye, specular, shininess, alpha, max(lights.directional_color[index].w, 0.0), diffuse);
        float3 lit = float3(1.0);
        if (receives) lit = float3(lighting.directional(lights, index, to_light, world, normal, pixel));
        const float own = lights.directional_direction[index].w >= 0.0 ? direct : indirect;
        color += (albedo * diffuse + highlight) * lights.directional_color[index].rgb * lit * own;
    }
    int point_count = int(lights.ambient.w);
    for (int index = 0; index < 8; index++) {
        if (index >= point_count) break;
        float3 offset = lights.point_position[index].xyz - world;
        float separation = length(offset);
        float range = lights.point_position[index].w;
        if (separation >= range || separation <= 0.0) continue;
        float3 to_light = offset / separation;
        float diffuse = max(dot(normal, to_light), 0.0);
        if (diffuse <= 0.0) continue;
        float fade = 1.0 - separation / range;
        float highlight = highlight_of(normal, to_light, to_eye, specular, shininess, alpha, max(lights.point_shadow[index].z, 0.0) / max(separation, 1e-4), diffuse);
        float lit = 1.0;
        if (receives) lit = lighting.point(lights, index, world, normal, pixel);
        const float own = lights.point_color[index].w >= 0.0 ? direct : indirect;
        color += (albedo * diffuse + highlight) * lights.point_color[index].rgb * fade * fade * lit * own;
    }
    return color;
}

// The scene's first directional light, the key a surface body may light by
// itself: the unit vector toward it, and its color times its intensity
// (black with no directional light).
static void key_light_of(constant SceneLights &lights, thread float3 &to_light, thread float3 &color) {
    to_light = float3(0.0, 1.0, 0.0);
    color = float3(0.0);
    if (lights.eye.w < 0.5) return;
    to_light = -normalize(lights.directional_direction[0].xyz);
    color = lights.directional_color[0].rgb;
}

// How much light crosses the air from one point to another (SceneAtmosphere):
// e^−depth, its density integrated along the line (thinning with height); 1
// with no atmosphere. Kept in step with SceneAtmosphere.transmittance,
// which the Zig tests check this math by.
static float air_kept(constant SceneLights &lights, float3 from, float3 to) {
    const float density = lights.atmosphere.x;
    if (density <= 0.0) return 1.0;
    const float3 offset = to - from;
    const float scale_height = lights.atmosphere.y;
    float depth = density * length(offset);
    if (scale_height > 0.0) {
        const float base = lights.atmosphere.z;
        const float start = exp(-(from.y - base) / scale_height);
        const float rise = offset.y;
        depth *= abs(rise) < 1e-3 * scale_height ? start : scale_height * (start - exp(-(to.y - base) / scale_height)) / rise;
    }
    return exp(-depth);
}

// A lit point's light as seen from `from` across the air (SceneAtmosphere):
// dimmed by the air between, its density integrated along the line
// (thinning with height), and the horizon's haze in the line's direction
// (mixed between the colors either side of it) taking its place.
static float3 through_air_between(constant SceneLights &lights, float3 color, float3 from, float3 world) {
    if (lights.atmosphere.x <= 0.0) return color;
    const float3 offset = world - from;
    const float kept = air_kept(lights, from, world);
    // Around the horizon from +X toward +Z, in eighths.
    float turn = atan2(offset.z, offset.x) / (2.0 * M_PI_F);
    turn = (turn - floor(turn)) * 8.0;
    const int first = int(floor(turn)) % 8;
    const float3 haze = mix(lights.horizon[first].rgb, lights.horizon[(first + 1) % 8].rgb, fract(turn));
    return color * kept + haze * (1.0 - kept);
}

// A lit point's light as the eye sees it across the air (`through_air_between`).
static float3 through_air(constant SceneLights &lights, float3 color, float3 world) {
    return through_air_between(lights, color, lights.eye.xyz, world);
}

// How wide a microfacet surface's highlight is drawn (GGX's alpha, its
// roughness squared), widened where its normal turns within the pixel
// (Tokuyoshi and Kaplanyan's specular antialiasing), so detail finer than a
// pixel roughens the highlight rather than sparkling; 0 for Blinn-Phong's.
static float drawn_alpha(float roughness, float3 normal) {
    if (roughness <= 0.0) return 0.0;
    const float3 across = dfdx(normal);
    const float3 down = dfdy(normal);
    const float variance = 0.25 * (dot(across, across) + dot(down, down));
    const float alpha = roughness * roughness;
    return sqrt(min(alpha * alpha + min(2.0 * variance, 0.18), 1.0));
}

// The lit color of a point: its light (`light_point`), then what the
// surface reflects. `Lighting` says how a shadow is found and what is
// reflected (`MappedLighting`; Metal's ray-traced variant,
// scene_traced.metal, traces rays). `roughness` (0 for Blinn-Phong's
// highlight), `reflectivity` and `specular` are the surface's, or what a
// modifier's surface body made of them at this pixel; `emitted` is light a
// surface body adds of its own (0 otherwise), before the air and the tone curve.
template <typename Lighting>
static float4 shade_with(SceneVaryings in, constant SceneLights &lights, constant SceneSurface &surface,
                         texture2d<float> base_texture, sampler base_sampler, thread const Lighting &lighting, float direct,
                         float roughness, float reflectivity, float specular, float3 emitted) {
    float3 normal = normalize(in.normal);
    float3 to_eye = normalize(lights.eye.xyz - in.world);
    // Lit from the side the camera sees, so a plane seen from behind is lit too.
    if (dot(normal, to_eye) < 0.0) normal = -normal;
    // Before any branch, as derivatives are taken across the pixels drawn together.
    const float alpha_drawn = drawn_alpha(roughness, normal);
    float4 texel = base_texture.sample(base_sampler, in.uv);
    float3 albedo = surface.base_color.rgb * texel.rgb * in.tint.rgb;
    float alpha = surface.base_color.a * texel.a * in.tint.a;
    // Wholly emissive: its own color and the light a surface body adds, without the lighting it would discard.
    if (surface.emission.x >= 1.0) {
        float3 shown = tone_map(albedo * surface.emission.y + emitted, lights.tone);
        if (lights.shadow_parameters.z > 0.5) shown = encode_srgb(shown);
        return float4(shown, alpha);
    }
    float shininess = max(surface.surface.y, 1.0);
    bool receives = surface.surface.z > 0.5;

    // The target's pixel, as without a bloom (which draws the view at its own textures' corner).
    const float2 pixel = in.position.xy + lights.pixel_origin.xy;
    float3 color = light_point(lights, lighting, albedo, in.world, normal, to_eye, specular, shininess, alpha_drawn, receives, pixel, direct, surface.emission.z);
    color = lighting.reflected(lights, reflectivity, roughness, color, in.world, normal, to_eye, pixel);

    // An emissive surface shows its own color, unlit, by its share.
    color = mix(color, albedo * surface.emission.y, surface.emission.x);
    color += emitted;
    color = through_air(lights, color, in.world);
    color = tone_map(color, lights.tone);
    if (lights.shadow_parameters.z > 0.5) color = encode_srgb(color);
    return float4(color, alpha);
}

// `shade_with` the surface's own roughness, reflectivity and specular.
template <typename Lighting>
static float4 shade(SceneVaryings in, constant SceneLights &lights, constant SceneSurface &surface,
                    texture2d<float> base_texture, sampler base_sampler, thread const Lighting &lighting, float direct) {
    return shade_with(in, lights, surface, base_texture, base_sampler, lighting, direct, surface.emission.w, surface.surface.w, surface.surface.x, float3(0.0));
}

fragment float4 scene_fragment(SceneVaryings in [[stage_in]],
                               constant SceneLights &lights [[buffer(0)]],
                               constant SceneSurface &surface [[buffer(1)]],
                               texture2d<float> base_texture [[texture(0)]],
                               sampler base_sampler [[sampler(0)]],
                               depth2d<float> shadow_map0 [[texture(1)]],
                               sampler shadow_sampler0 [[sampler(1)]],
                               depth2d<float> shadow_map1 [[texture(2)]],
                               sampler shadow_sampler1 [[sampler(2)]],
                               depth2d<float> shadow_map2 [[texture(3)]],
                               sampler shadow_sampler2 [[sampler(3)]],
                               depth2d<float> shadow_map3 [[texture(4)]],
                               sampler shadow_sampler3 [[sampler(4)]]) {
    MappedLighting lighting = { shadow_map0, shadow_sampler0, shadow_map1, shadow_sampler1,
                                shadow_map2, shadow_sampler2, shadow_map3, shadow_sampler3 };
    return shade(in, lights, surface, base_texture, base_sampler, lighting, 1.0);
}

struct SceneShadowVaryings {
    float4 position [[position]];
};

vertex SceneShadowVaryings scene_shadow_vertex(SceneVertexIn in [[stage_in]],
                                               constant SceneShadowUniforms &u [[buffer(0)]]) {
    SceneShadowVaryings out;
    out.position = u.light * (u.model * float4(in.position, 1.0));
    return out;
}

fragment void scene_shadow_fragment() {
}
