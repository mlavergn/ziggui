//! A scene's model: the graph of nodes, what they carry, and one frame of
//! it gathered for drawing.

const std = @import("std");
const log = std.log.scoped(.ziggui_model_module);

/// A 3D scene: a graph of nodes under a root.
pub const Scene = @import("scene.zig").Scene;
/// A node reached by walking a scene's graph.
pub const SceneVisit = @import("scene.zig").SceneVisit;
/// A node of a scene.
pub const SceneNode = @import("scene_node.zig").SceneNode;
/// A stable handle to a scene's node.
pub const SceneNodeId = @import("scene_node_id.zig").SceneNodeId;
/// A node's place in its parent's space.
pub const SceneTransform = @import("scene_transform.zig").SceneTransform;
/// A node's shape.
pub const SceneGeometry = @import("scene_geometry.zig").SceneGeometry;
/// A box primitive.
pub const SceneBox = @import("scene_geometry.zig").SceneBox;
/// A sphere primitive.
pub const SceneSphere = @import("scene_geometry.zig").SceneSphere;
/// A rectangle primitive facing +Z.
pub const ScenePlane = @import("scene_geometry.zig").ScenePlane;
/// A capped cylinder primitive.
pub const SceneCylinder = @import("scene_geometry.zig").SceneCylinder;
/// Triangles the app supplies.
pub const SceneMesh = @import("scene_geometry.zig").SceneMesh;
/// One vertex as the scene shaders read it.
pub const SceneVertex = @import("scene_geometry.zig").SceneVertex;
/// The vertices and triangles a geometry is drawn with.
pub const SceneGeometryData = @import("scene_geometry.zig").SceneGeometryData;
/// An axis-aligned box holding geometry.
pub const SceneBounds = @import("scene_bounds.zig").SceneBounds;
/// How a node's surface looks.
pub const SceneMaterial = @import("scene_material.zig").SceneMaterial;
/// A material's base-color texture.
pub const SceneTexture = @import("scene_material.zig").SceneTexture;
/// How a texture's pixels are stored.
pub const SceneTextureFormat = @import("scene_material.zig").SceneTextureFormat;
/// A rectangle of a texture's pixels.
pub const SceneTextureRegion = @import("scene_material.zig").SceneTextureRegion;
/// GPU code that moves a material's vertices, or shades its pixels, as it is drawn.
pub const SceneShaderModifier = @import("scene_shader_modifier.zig").SceneShaderModifier;
/// A light a node carries.
pub const SceneLight = @import("scene_light.zig").SceneLight;
/// What kind of light it is.
pub const SceneLightKind = @import("scene_light.zig").SceneLightKind;
/// A directional light's settings.
pub const SceneDirectionalLight = @import("scene_light.zig").SceneDirectionalLight;
/// A texture laid on a plane: a light's cookie, an environment's overlay.
pub const ScenePlaneTexture = @import("scene_plane_texture.zig").ScenePlaneTexture;
/// How a scene's light is brought into the display's range.
pub const SceneToneMapping = @import("scene_tone_mapping.zig").SceneToneMapping;
/// What a scene's reflections see where they meet nothing.
pub const SceneEnvironment = @import("scene_environment.zig").SceneEnvironment;
/// The glow a scene's brightest light spreads into what's around it.
pub const SceneBloom = @import("scene_bloom.zig").SceneBloom;
/// How a scene's exposure follows what the eye is looking at.
pub const SceneEyeAdaptation = @import("scene_eye_adaptation.zig").SceneEyeAdaptation;
/// The light a scene's sky sheds on a surface by the way it faces.
pub const SceneSkyLight = @import("scene_sky_light.zig").SceneSkyLight;
/// Gathers the light arriving from each direction into a `SceneSkyLight`.
pub const SceneSkyLightBuilder = @import("scene_sky_light.zig").SceneSkyLightBuilder;
/// How much of the sky's light a ray-traced scene's nooks keep out.
pub const SceneAmbientOcclusion = @import("scene_ambient_occlusion.zig").SceneAmbientOcclusion;
/// The air a scene's distant surfaces fade into.
pub const SceneAtmosphere = @import("scene_atmosphere.zig").SceneAtmosphere;
/// A point light's settings.
pub const ScenePointLight = @import("scene_light.zig").ScenePointLight;
/// A camera a node carries.
pub const SceneCamera = @import("scene_camera.zig").SceneCamera;
/// Where a view last drew a scene.
pub const SceneViewport = @import("scene_viewport.zig").SceneViewport;
/// How a scene's shadows and reflections are drawn: rasterized, or by tracing rays.
pub const SceneLightingTechnique = @import("scene_lighting_technique.zig").SceneLightingTechnique;
/// One frame of a scene as the GPU draws it.
pub const SceneFrame = @import("scene_frame.zig").SceneFrame;
/// A shape a frame draws.
pub const SceneDraw = @import("scene_frame.zig").SceneDraw;
/// A directional light as the shaders read it.
pub const SceneFrameDirectionalLight = @import("scene_frame.zig").SceneFrameDirectionalLight;
/// A point light as the shaders read it.
pub const SceneFramePointLight = @import("scene_frame.zig").SceneFramePointLight;

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    // Nothing here does I/O to trace.
    _ = log;
}
