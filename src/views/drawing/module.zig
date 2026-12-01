//! Images and drawing: `Canvas` with its `GraphicsContext`, the markers and
//! annotations drawn over a picture, `Image`, `ZoomableImage`, the shapes,
//! `LinearGradient`, `Icon`, and `SceneView` for a 3D scene.

const std = @import("std");
const log = std.log.scoped(.ziggui_drawing_module);

/// What a `Canvas` draws with (SwiftUI's `GraphicsContext`).
pub const GraphicsContext = @import("graphics_context.zig").GraphicsContext;
/// Markers a `Canvas` draws over a picture, and the hit test that finds one.
pub const CanvasMarkers = @import("canvas_markers.zig").CanvasMarkers;
/// The marks an app places on a picture: a segment's two clicks, a marker held under a drag.
pub const AnnotationState = @import("annotation_state.zig").AnnotationState;
/// A segment an `AnnotationState`'s two clicks made.
pub const AnnotationSegment = @import("annotation_state.zig").AnnotationSegment;
/// A view that paints itself through a callback.
pub const Canvas = @import("canvas.zig").Canvas;
/// An image of RGBA pixels.
pub const Image = @import("image.zig").Image;
/// A picture that zooms and pans, with an overlay drawn through its geometry.
pub const ZoomableImage = @import("zoomable_image.zig").ZoomableImage;
/// The picture a `ZoomableImage` shows.
pub const ZoomPicture = @import("zoom_picture.zig").ZoomPicture;
/// A filled rectangle.
pub const Rectangle = @import("shapes.zig").Rectangle;
/// A filled rounded rectangle.
pub const RoundedRectangle = @import("shapes.zig").RoundedRectangle;
/// A filled circle.
pub const Circle = @import("shapes.zig").Circle;
/// A filled capsule.
pub const Capsule = @import("shapes.zig").Capsule;
/// A filled ellipse.
pub const Ellipse = @import("shapes.zig").Ellipse;
/// A gradient that fills its frame.
pub const LinearGradient = @import("linear_gradient.zig").LinearGradient;
/// A glyph from the icon font.
pub const Icon = @import("icon.zig").Icon;
/// A borderless tappable glyph.
pub const IconButton = @import("icon.zig").IconButton;
/// An app-owned 3D scene, drawn on the GPU.
pub const SceneView = @import("scene_view.zig").SceneView;

// -----------------------------------------------------------------------------
// From the views module

/// The build arena, published theme and tokens, viewport, wrap cache and link handler (`BuildScope.shared()`) (from the views module).
pub const BuildScope = @import("../module.zig").BuildScope;
/// How a button draws its chrome (from the views module).
pub const ButtonStyle = @import("../module.zig").ButtonStyle;
/// A tap handler (`init` wraps a method, `action` a function, `select` a selection) (from the views module).
pub const Callback = @import("../module.zig").Callback;
/// What a frame is painted with (from the views module).
pub const Context = @import("../module.zig").Context;
/// How a `SceneView` draws its scene (from the views module).
pub const SceneViewOptions = @import("../module.zig").SceneViewOptions;
/// A headless frame for the view engine's unit tests (from the views module).
pub const TestEnvironment = @import("../module.zig").TestEnvironment;
/// A headless window for the unit tests (from the views module).
pub const TestWindow = @import("../module.zig").TestWindow;
/// A node of the view tree (from the views module).
pub const View = @import("../module.zig").View;
/// A zoomed picture's layout (from the views module).
pub const ZoomGeometry = @import("../module.zig").ZoomGeometry;
/// A `ZoomableImage`'s zoom and pan (from the views module).
pub const ZoomState = @import("../module.zig").ZoomState;

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    // Nothing here does I/O to trace.
    _ = log;
    _ = @import("graphics_context.zig");
    _ = @import("canvas_markers.zig");
    _ = @import("annotation_state.zig");
    _ = @import("canvas.zig");
    _ = @import("image.zig");
    _ = @import("zoomable_image.zig");
    _ = @import("zoom_picture.zig");
    _ = @import("shapes.zig");
    _ = @import("linear_gradient.zig");
    _ = @import("icon.zig");
    _ = @import("scene_view.zig");
}
