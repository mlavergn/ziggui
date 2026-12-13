//! The Scenes section's 3D card: a `SceneView` of a spinning,
//! textured cube on a floor, lit by a directional light that casts its
//! shadow and a warm point light, beside a sphere, a translucent pane and an
//! open-fronted nook, with a toggle that ray traces it where the GPU can:
//! soft shadows from the sun and the lamp, and the floor and sphere
//! reflecting the scene; and one that shades the nook's walls as a room's
//! (`SceneMaterial.indirect`).

const std = @import("std");
const log = std.log.scoped(.ziggui_gallery_scene_demo);
const gallery = @import("module.zig");
const ziggui = @import("ziggui");

/// The side of the cube's checkerboard texture, in pixels.
const checker_side = 64;

/// The cube's texture: an 8 × 8 checkerboard in two tones of the accent's
/// blue, made at compile time so its pixels never move.
const checker_pixels: [checker_side * checker_side * 4]u8 = pixels: {
    @setEvalBranchQuota(100_000);
    var pixels: [checker_side * checker_side * 4]u8 = undefined;
    for (0..checker_side) |y| for (0..checker_side) |x| {
        const light = ((x / 8) + (y / 8)) % 2 == 0;
        const color = if (light) [4]u8{ 0xe8, 0xf0, 0xff, 0xff } else [4]u8{ 0x2f, 0x6f, 0xe4, 0xff };
        @memcpy(pixels[(y * checker_side + x) * 4 ..][0..4], &color);
    };
    break :pixels pixels;
};

/// A floor turned from facing +Z to facing up.
const floor_turn = ziggui.Quaternion{ .x = -std.math.sqrt1_2, .w = std.math.sqrt1_2 };

/// The Scenes section's scene and the cube it spins.
pub const SceneDemo = struct {
    const Self = @This();

    /// The cube's turn per millisecond of the frame clock, in radians.
    const spin_per_ms = 0.0006;
    /// The share of the ambient and shadowless light the nook's walls take
    /// while shaded (`SceneMaterial.indirect`).
    const nook_indirect: f32 = 0.25;
    /// The nook's walls' color.
    const nook_color = ziggui.Color.hex(0xe8dcc8);

    /// The card's names: what it can show, searched and recorded.
    pub const names = "ziggui.SceneView · ziggui.Scene · ziggui.SceneNode · ziggui.SceneCameraInput · Scene.lighting_technique · SceneMaterial.indirect";

    /// The scene the card shows.
    scene: ziggui.Scene,
    /// The spinning cube.
    cube: ziggui.SceneNodeId,
    /// The nook's back wall, sides and roof.
    nook_walls: [4]ziggui.SceneNodeId,
    /// Whether the scene asks to be ray traced (`Scene.lighting_technique`).
    ray_traced: ziggui.State(bool),
    /// Whether the nook's walls take only `nook_indirect` of the ambient and
    /// shadowless light, as a room's walls do, rather than all of it.
    nook_shaded: ziggui.State(bool),

    /// Builds the scene: the camera, floor, cube, sphere, pane, nook and lights.
    ///
    /// - `allocator`: what the scene keeps its nodes with.
    /// - Returns: the demo; propagates allocation failure.
    pub fn init(allocator: std.mem.Allocator) !Self {
        log.debug("{s}:{d} :: {s}", .{ @src().file, @src().line, @src().fn_name });
        var scene = try ziggui.Scene.init(allocator);
        errdefer scene.deinit();
        const root = scene.root();
        scene.background = ziggui.Color.hex(0x1f2430);
        scene.ambient_intensity = 0.3;
        scene.camera_target = ziggui.Vec3.init(0, 0.5, 0);

        var camera = ziggui.SceneNode{ .name = "camera", .camera = .{ .field_of_view = 45 }, .transform = .{ .position = ziggui.Vec3.init(0, 2.6, 6) } };
        camera.lookAt(scene.camera_target, ziggui.Vec3.up);
        scene.point_of_view = try scene.addChild(root, camera);

        _ = try scene.addChild(root, .{
            .name = "floor",
            .geometry = .{ .plane = .{ .width = 8, .height = 8 } },
            .material = .{ .base_color = ziggui.Color.hex(0xc9ccd3), .specular = 0.1, .reflectivity = 0.15 },
            .transform = .{ .rotation = floor_turn },
            .casts_shadows = false,
        });
        const cube = try scene.addChild(root, .{
            .name = "cube",
            .geometry = .{ .box = .{ .width = 1.2, .height = 1.2, .length = 1.2 } },
            .material = .{ .texture = .{ .image = .{ .width = checker_side, .height = checker_side, .pixels = &checker_pixels } }, .specular = 0.6, .shininess = 48 },
            .transform = .{ .position = ziggui.Vec3.init(0, 0.9, 0) },
        });
        _ = try scene.addChild(root, .{
            .name = "sphere",
            .geometry = .{ .sphere = .{ .radius = 0.45 } },
            .material = .{ .base_color = ziggui.Color.hex(0xe0533d), .specular = 0.8, .shininess = 64, .reflectivity = 0.35 },
            .transform = .{ .position = ziggui.Vec3.init(1.7, 0.45, 0.6) },
        });
        _ = try scene.addChild(root, .{
            .name = "pane",
            .geometry = .{ .plane = .{ .width = 1.6, .height = 1.2 } },
            .material = .{ .base_color = ziggui.Color.hex(0x5ab0ff).withAlpha(0.35), .specular = 0.9, .shininess = 96 },
            .transform = .{ .position = ziggui.Vec3.init(-1.6, 0.6, 0.9), .rotation = ziggui.Quaternion.fromAxisAngle(ziggui.Vec3.up, 0.5) },
        });

        // An open-fronted nook at the back, turned toward the camera: its inside
        // is lit by the ambient light and the lamp, which cast no shadow there.
        const nook = try scene.addChild(root, .{
            .name = "nook",
            .transform = .{ .position = ziggui.Vec3.init(2.3, 0, -1.8), .rotation = ziggui.Quaternion.fromAxisAngle(ziggui.Vec3.up, -0.3) },
        });
        const wall_material = ziggui.SceneMaterial{ .base_color = nook_color, .specular = 0.1, .indirect = nook_indirect };
        const nook_walls = [4]ziggui.SceneNodeId{
            try scene.addChild(nook, .{ .name = "nook back", .geometry = .{ .box = .{ .width = 1.6, .height = 1.2, .length = 0.08 } }, .material = wall_material, .transform = .{ .position = ziggui.Vec3.init(0, 0.6, -0.51) } }),
            try scene.addChild(nook, .{ .name = "nook left", .geometry = .{ .box = .{ .width = 0.08, .height = 1.2, .length = 1.1 } }, .material = wall_material, .transform = .{ .position = ziggui.Vec3.init(-0.76, 0.6, 0) } }),
            try scene.addChild(nook, .{ .name = "nook right", .geometry = .{ .box = .{ .width = 0.08, .height = 1.2, .length = 1.1 } }, .material = wall_material, .transform = .{ .position = ziggui.Vec3.init(0.76, 0.6, 0) } }),
            try scene.addChild(nook, .{ .name = "nook roof", .geometry = .{ .box = .{ .width = 1.76, .height = 0.08, .length = 1.24 } }, .material = wall_material, .transform = .{ .position = ziggui.Vec3.init(0, 1.24, 0.02) } }),
        };

        var sun = ziggui.SceneNode{ .name = "sun", .light = .{ .kind = .{ .directional = .{ .angular_diameter = 4 } }, .intensity = 0.9 }, .transform = .{ .position = ziggui.Vec3.init(3, 6, 4) } };
        sun.lookAt(ziggui.Vec3.zero, ziggui.Vec3.up);
        _ = try scene.addChild(root, sun);
        _ = try scene.addChild(root, .{
            .name = "lamp",
            .light = .{ .kind = .{ .point = .{ .range = 8, .casts_shadows = true, .radius = 0.25 } }, .color = ziggui.Color.hex(0xffc37a), .intensity = 0.8 },
            .transform = .{ .position = ziggui.Vec3.init(-2, 2, 2) },
        });

        const self = Self{
            .scene = scene,
            .cube = cube,
            .nook_walls = nook_walls,
            .ray_traced = ziggui.State(bool).init(allocator, false),
            .nook_shaded = ziggui.State(bool).init(allocator, true),
        };
        return self;
    }

    /// Frees the scene.
    ///
    /// - `self`: the demo.
    pub fn deinit(self: *Self) void {
        self.nook_shaded.deinit();
        self.ray_traced.deinit();
        self.scene.deinit();
    }

    /// The 3D card: the cube turned for the frame clock's time, drawn with
    /// camera control on (drag to orbit; pinch or ⌘-scroll to zoom), over a
    /// toggle between rasterized and ray-traced lighting, greyed out with a
    /// hint where the GPU cannot trace rays (`SystemInfo.ray_tracing`), and
    /// one that shades the nook's walls (`SceneMaterial.indirect`).
    ///
    /// - `self`: the demo.
    /// - `theme`: the theme this frame draws with.
    /// - Returns: the card.
    pub fn card(self: *Self, theme: ziggui.Theme) ziggui.View {
        if (self.scene.node(self.cube)) |cube| {
            // Whole turns dropped in f64, so the spin never jumps as the clock grows.
            const angle = @as(f64, @floatFromInt(ziggui.App.timestamp())) * spin_per_ms;
            const turn: f32 = @floatCast(@mod(angle, 2 * std.math.pi));
            cube.transform.rotation = ziggui.Quaternion.fromAxisAngle(ziggui.Vec3.init(0.3, 1, 0.1), turn);
        }
        self.scene.lighting_technique = if (self.ray_traced.get()) .rayTraced else .rasterized;
        const indirect: f32 = if (self.nook_shaded.get()) nook_indirect else 1;
        for (self.nook_walls) |wall| if (self.scene.node(wall)) |node| {
            node.material.indirect = indirect;
        };
        const traces = ziggui.SystemInfo.shared().ray_tracing;
        const hint = if (traces)
            "Trace rays for soft shadows from the sun and the lamp, and reflections in the floor and the sphere."
        else
            "Needs Metal ray tracing on Apple silicon: this GPU draws shadow maps and no reflections.";
        return gallery.Card.view(
            theme,
            "SceneView: a lit, textured cube casting a shadow, a translucent pane, a shaded nook (drag to orbit; pinch or ⌘-scroll to zoom)",
            names,
            ziggui.VStack(.{
                ziggui.SceneView(&self.scene, .{ .allows_camera_control = true, .animating = true }).frameMaxWidth().frameHeight(440),
                ziggui.HStack(.{
                    ziggui.Toggle("Ray tracing", self.ray_traced.binding()).toggleStyle(.checkbox).disabled(!traces).help(hint),
                    ziggui.Toggle("Shaded nook", self.nook_shaded.binding()).toggleStyle(.checkbox).help("The nook's walls take a quarter of the ambient light and of the lights that cast no shadow, as a room's walls do; off, they are lit as if outdoors (SceneMaterial.indirect)."),
                    ziggui.Spacer(),
                }).spacing(16),
            }).spacing(10).alignment(.leading),
        );
    }
};

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
}

test "the demo's scene holds its camera, shapes and lights, and casts the sun's shadow" {
    const allocator = std.testing.allocator;
    var demo = try SceneDemo.init(allocator);
    defer demo.deinit();
    var frame = try ziggui.SceneFrame.gather(allocator, &demo.scene, 2);
    defer frame.deinit(allocator);
    try std.testing.expectEqual(@as(usize, 7), frame.opaque_count);
    try std.testing.expectEqual(@as(usize, 8), frame.draws.len);
    try std.testing.expectEqual(@as(usize, 1), frame.directional_lights.len);
    try std.testing.expect(frame.directional_lights[0].shadow != null);
    try std.testing.expectEqual(@as(usize, 1), frame.point_lights.len);
    try std.testing.expect(frame.eye.approxEql(ziggui.Vec3.init(0, 2.6, 6), 1e-5));
}

test "the nook's walls are shaded as a room's until the toggle lights them as if outdoors" {
    const allocator = std.testing.allocator;
    var demo = try SceneDemo.init(allocator);
    defer demo.deinit();
    for (demo.nook_walls) |wall| try std.testing.expectEqual(SceneDemo.nook_indirect, demo.scene.node(wall).?.material.indirectShare());
    demo.nook_shaded.set(false);
    const window = try ziggui.TestWindow.create(allocator);
    defer window.destroy();
    window.begin(ziggui.MacosTheme.light);
    _ = demo.card(ziggui.MacosTheme.light);
    window.end();
    for (demo.nook_walls) |wall| try std.testing.expectEqual(@as(f32, 1), demo.scene.node(wall).?.material.indirectShare());
}
