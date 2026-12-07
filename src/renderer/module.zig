//! The renderer: geometry, layout, color, the display list and its rasterizers,
//! text, themes, state and animation. Pure Zig, no C, no views.

const std = @import("std");
const log = std.log.scoped(.ziggui_renderer_module);

// -----------------------------------------------------------------------------
// Geometry

/// A 2D point in logical coordinates.
pub const Point = @import("geometry/module.zig").Point;
/// A 2D extent in logical coordinates.
pub const Size = @import("geometry/module.zig").Size;
/// An axis-aligned, half-open rectangle.
pub const Rect = @import("geometry/module.zig").Rect;
/// Per-side spacing (top, leading, bottom, trailing).
pub const EdgeInsets = @import("geometry/module.zig").EdgeInsets;
/// A horizontal and a vertical alignment guide together.
pub const Alignment = @import("geometry/module.zig").Alignment;
/// A horizontal alignment guide.
pub const HorizontalAlignment = @import("geometry/module.zig").HorizontalAlignment;
/// A vertical alignment guide.
pub const VerticalAlignment = @import("geometry/module.zig").VerticalAlignment;
/// The two layout axes.
pub const Axis = @import("geometry/module.zig").Axis;

// -----------------------------------------------------------------------------
// Drawing

/// An RGBA color with f32 channels.
pub const Color = @import("render/module.zig").Color;
/// A color as four 8-bit channels.
pub const Rgba8 = @import("render/module.zig").Rgba8;
/// An 8-bit coverage mask.
pub const Coverage = @import("render/module.zig").Coverage;
/// An RGBA8 image.
pub const Image = @import("render/module.zig").Image;
/// One drawing operation.
pub const DrawCommand = @import("render/module.zig").DrawCommand;
/// A `DrawCommand.fillRoundedRect` payload.
pub const FillRoundedRectCommand = @import("render/module.zig").FillRoundedRectCommand;
/// A `DrawCommand.strokeRoundedRect` payload.
pub const StrokeRoundedRectCommand = @import("render/module.zig").StrokeRoundedRectCommand;
/// A `DrawCommand.linearGradient` payload.
pub const LinearGradientCommand = @import("render/module.zig").LinearGradientCommand;
/// A `DrawCommand.line` payload.
pub const LineCommand = @import("render/module.zig").LineCommand;
/// A `DrawCommand.glyph` payload.
pub const GlyphCommand = @import("render/module.zig").GlyphCommand;
/// A `DrawCommand.image` payload.
pub const ImageCommand = @import("render/module.zig").ImageCommand;
/// Draw a picture that changes every frame, uncached.
pub const VideoFrameCommand = @import("render/module.zig").VideoFrameCommand;
/// A `DrawCommand.scene` payload: a 3D scene drawn into a rect.
pub const SceneCommand = @import("render/module.zig").SceneCommand;
/// A `DrawCommand.blurRect` payload.
pub const BlurRectCommand = @import("render/module.zig").BlurRectCommand;
/// A `DrawCommand.eraseRect` payload.
pub const EraseRectCommand = @import("render/module.zig").EraseRectCommand;
/// A `DrawCommand.pushClip` payload.
pub const PushClipCommand = @import("render/module.zig").PushClipCommand;
/// A retained list of draw commands.
pub const DisplayList = @import("render/module.zig").DisplayList;
/// A CPU pixel buffer.
pub const Framebuffer = @import("render/module.zig").Framebuffer;
/// Paints draw commands into a framebuffer on the CPU.
pub const Rasterizer = @import("render/module.zig").Rasterizer;
/// The software rasterizer split across a worker pool, band by band of rows.
pub const ParallelRasterizer = @import("render/module.zig").ParallelRasterizer;
/// A command list flattened for the rasterizer, each command with its clips.
pub const RasterPlan = @import("render/module.zig").RasterPlan;
/// A drawing command of a `RasterPlan` and the clips around it.
pub const RasterItem = @import("render/module.zig").RasterItem;
/// One clip region on a `RasterItem`'s clip stack.
pub const RasterClip = @import("render/module.zig").RasterClip;
/// One instanced quad of the GPU scene.
pub const Instance = @import("render/module.zig").Instance;
/// What a GPU instance draws (`Instance.parameters[0]`), as the shaders read it.
pub const InstanceKind = @import("render/module.zig").InstanceKind;
/// A run of the GPU scene's instances, or a blur break.
pub const Step = @import("render/module.zig").Step;
/// A `Step.draw` payload.
pub const DrawStep = @import("render/module.zig").DrawStep;
/// A `Step.blur` payload.
pub const BlurStep = @import("render/module.zig").BlurStep;
/// Draw a picture from a texture of its own, uploaded this frame.
pub const FrameStep = @import("render/module.zig").FrameStep;
/// A `Step.scene` payload: a 3D scene drawn into a rect.
pub const SceneStep = @import("render/module.zig").SceneStep;
/// A pending texture-atlas region upload.
pub const AtlasUpload = @import("render/module.zig").AtlasUpload;
/// The GPU scene's texture atlas bookkeeping.
pub const TextureAtlas = @import("render/module.zig").TextureAtlas;
/// A display list translated for the GPU.
pub const GpuScene = @import("render/module.zig").GpuScene;

// -----------------------------------------------------------------------------
// State and animation

/// Something notified when state it depends on changes.
pub const Observer = @import("state/module.zig").Observer;
/// An observable value (`State(T)`).
pub const State = @import("state/module.zig").State;
/// A type-erased two-way handle into a value (`Binding(T)`).
pub const Binding = @import("state/module.zig").Binding;
/// A timing curve.
pub const Easing = @import("state/module.zig").Easing;
/// One value animation.
pub const Tween = @import("state/module.zig").Tween;
/// The in-flight tweens of an app.
pub const Animator = @import("state/module.zig").Animator;

// -----------------------------------------------------------------------------
// Layout

/// A size a parent proposes to a child.
pub const Proposal = @import("layout/module.zig").Proposal;
/// The intrinsic sizing of a layout leaf.
pub const SizingHints = @import("layout/module.zig").SizingHints;
/// The direction a stack runs in.
pub const Direction = @import("layout/module.zig").Direction;
/// A stack in the layout tree.
pub const StackNode = @import("layout/module.zig").StackNode;
/// Padding around a child in the layout tree.
pub const PaddingNode = @import("layout/module.zig").PaddingNode;
/// A frame modifier in the layout tree.
pub const FrameNode = @import("layout/module.zig").FrameNode;
/// A spacer in the layout tree.
pub const SpacerNode = @import("layout/module.zig").SpacerNode;
/// A leaf that measures itself against the live proposal.
pub const MeasuredNode = @import("layout/module.zig").MeasuredNode;
/// A node of the layout tree.
pub const Node = @import("layout/module.zig").Node;
/// The placement the arrange pass produces for a node.
pub const LayoutResult = @import("layout/module.zig").LayoutResult;
/// One stack child's main-axis bounds.
pub const FlexItem = @import("layout/module.zig").FlexItem;
/// Per-call scratch storage for a stack's children.
pub const Scratch = @import("layout/module.zig").Scratch;
/// Shares a stack's main-axis length among its children.
pub const SpaceDistributor = @import("layout/module.zig").SpaceDistributor;
/// Measures and arranges layout trees.
pub const LayoutEngine = @import("layout/module.zig").LayoutEngine;
/// Measures and arranges a grid's rows and columns.
pub const GridLayout = @import("layout/module.zig").GridLayout;

// -----------------------------------------------------------------------------
// Text

/// A parsed TrueType face.
pub const TtfFont = @import("text/module.zig").TtfFont;
/// Why a blob failed to parse as a TrueType font.
pub const TtfParseError = @import("text/module.zig").TtfParseError;
/// A codepoint resolved to the face that carries its glyph.
pub const ResolvedGlyph = @import("text/module.zig").ResolvedGlyph;
/// A glyph's coverage bitmap and its placement.
pub const RasterGlyph = @import("text/module.zig").RasterGlyph;
/// The callbacks of a face another engine reads.
pub const ExternalFace = @import("text/module.zig").ExternalFace;
/// Rasterized glyphs of a face, by glyph and pixel size.
pub const GlyphCache = @import("text/module.zig").GlyphCache;
/// A glyph and its pen position on a line.
pub const PositionedGlyph = @import("text/module.zig").PositionedGlyph;
/// One line of word-wrapped text.
pub const WrappedLine = @import("text/module.zig").WrappedLine;
/// Measures, lays out and wraps text in one face.
pub const TextShaper = @import("text/module.zig").TextShaper;
/// A font file's face and its metrics.
pub const FontFile = @import("text/module.zig").FontFile;
/// Paints text and icon glyphs into a display list (`TextPainter.shared()`).
pub const TextPainter = @import("text/module.zig").TextPainter;
/// A text style's face selection (weight, italic, monospace).
pub const FontStyle = @import("text/module.zig").FontStyle;
/// The bundled faces and a glyph cache for each.
pub const FontSet = @import("text/module.zig").FontSet;
/// A font family an app registers: a TrueType face per style.
pub const FontFamily = @import("text/module.zig").FontFamily;
/// The process's registered font families, by name.
pub const FontRegistry = @import("text/module.zig").FontRegistry;
/// A Lucide icon, valued by its codepoint in the icon font.
pub const IconName = @import("text/module.zig").IconName;

// -----------------------------------------------------------------------------
// Themes

/// Light or dark.
pub const ColorScheme = @import("theme/module.zig").ColorScheme;
/// A font weight.
pub const FontWeight = @import("theme/module.zig").FontWeight;
/// A point size, weight and line-height multiple.
pub const TextStyle = @import("theme/module.zig").TextStyle;
/// The semantic appearance of a control.
pub const ButtonRole = @import("theme/module.zig").ButtonRole;
/// What a floating panel is for.
pub const PanelKind = @import("theme/module.zig").PanelKind;
/// The interaction state of a control.
pub const ControlState = @import("theme/module.zig").ControlState;
/// Semantic color roles for one color scheme.
pub const Palette = @import("theme/module.zig").Palette;
/// A theme's text styles.
pub const Typography = @import("theme/module.zig").Typography;
/// A theme's spacing, sizing, and radius metrics.
pub const Metrics = @import("theme/module.zig").Metrics;
/// How a theme family draws a menu-style picker and opens its menu.
pub const MenuPickerLook = @import("theme/module.zig").MenuPickerLook;
/// How a theme family draws a settings window's toolbar of tabs.
pub const ToolbarTabLook = @import("theme/module.zig").ToolbarTabLook;
/// What a menu-style picker is drawn as: a button or a field.
pub const MenuPickerChrome = @import("theme/module.zig").MenuPickerChrome;
/// The mark at a menu-style picker's trailing edge.
pub const MenuPickerIndicator = @import("theme/module.zig").MenuPickerIndicator;
/// Everything a painter needs to draw chrome.
pub const Surface = @import("theme/module.zig").Surface;
/// A theme's vtable of chrome-drawing functions.
pub const Painter = @import("theme/module.zig").Painter;
/// The named text styles `Theme.font` takes.
pub const TextStyleName = @import("theme/module.zig").TextStyleName;
/// A fully-resolved theme for one color scheme (`Theme.default` is macOS light).
pub const Theme = @import("theme/module.zig").Theme;
/// The built-in theme families (`ThemeFamily.all`, `forScheme`, `forLook`).
pub const ThemeFamily = @import("theme/module.zig").ThemeFamily;
/// The macOS themes, in their Liquid Glass and flat looks.
pub const MacosTheme = @import("theme/module.zig").MacosTheme;
/// Which look the macOS themes draw in: as the Mac draws, Liquid Glass, or flat.
pub const MacosLook = @import("theme/module.zig").MacosLook;
/// The look macOS draws in on this machine, which `MacosLook.automatic` follows.
pub const MacosSystemLook = @import("theme/module.zig").MacosSystemLook;
/// The Windows 2000 chiseled themes.
pub const Win2000Theme = @import("theme/module.zig").Win2000Theme;
/// The Windows 10 flat themes.
pub const Windows10Theme = @import("theme/module.zig").Windows10Theme;
/// The KDE Plasma Breeze themes.
pub const KdeTheme = @import("theme/module.zig").KdeTheme;
/// The Material themes.
pub const MuiTheme = @import("theme/module.zig").MuiTheme;

// -----------------------------------------------------------------------------
// Concurrency

/// Persistent worker threads that split a job's tasks between them and the caller.
pub const WorkerPool = @import("parallel/module.zig").WorkerPool;
/// A range of whole rows of an image.
pub const RowBand = @import("parallel/module.zig").RowBand;
/// An image's rows split into bands for a number of workers.
pub const RowBands = @import("parallel/module.zig").RowBands;

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    // Nothing here does I/O to trace.
    _ = log;
    _ = @import("geometry/module.zig");
    _ = @import("layout/module.zig");
    _ = @import("render/module.zig");
    _ = @import("parallel/module.zig");
    _ = @import("state/module.zig");
    _ = @import("text/module.zig");
    _ = @import("theme/module.zig");
}
