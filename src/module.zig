//! The ziggui barrel: the event loop's signal, background tasks, the
//! renderer, the 3D scenes, the views, the charts, the components, the
//! window and, in an app build,
//! the SDL runtime, behind one import.
//!
//! Consumers import `ziggui` and write `ziggui.X`. Two builds share this file:
//! the core one (`config.with_sdl = false`, for tests and libraries) and the
//! app one `linkApp` returns, which adds the SDL runtime as `ziggui.sdl` and
//! its app-facing types (`App`, `AppConfig`, `MenuBarExtra`, ...) at the top
//! level (`void` in the core build). Both sit on the same `events`, `task`, `zigrx`, `observable`,
//! `renderer`, `scenes`, `views`, `charts`, `components` and `window` modules, so their types agree.
//!
//! Every public name of the two is re-exported here flat, each from the module
//! that owns it (`Binding` is the renderer's, which the views re-export). The
//! root `Icon` and `Image` are the views; the renderer's types of those names
//! are `IconName` and `ImagePixels` here.

const std = @import("std");
const log = std.log.scoped(.ziggui_module);
const builtin = @import("builtin");
const config = @import("config");
const task = @import("task");
const zigrx = @import("zigrx");
const events = @import("events");
const app = @import("app");
const observable = @import("observable");
const renderer = @import("renderer");
const scenes = @import("scenes");
const views = @import("views");
const charts = @import("charts");

/// Whether this is a debug build.
pub const is_debug = builtin.mode == .debug;

/// The library version, from `build.zig.zon` (checked when the module compiles).
pub const version = std.SemanticVersion.parse(config.version) catch
    @compileError("build.zig.zon's .version is not a semantic version");

/// The SDL runtime: the window, its event loop, menus and tray. Present only
/// in the app build (`linkApp`); empty in the core one. Its app-facing types
/// are also below under "App runtime" (`void` in the core build).
pub const sdl = if (config.with_sdl) @import("sdl") else struct {};

/// The terminal (`TerminalView` over zigtty): present only when the build
/// asks for it (`-Dterminal`, `b.dependency("ziggui", .{ .terminal = true })`);
/// empty otherwise. Its names are also below under "Terminal" (`void` without it).
pub const terminal = if (config.with_terminal) @import("terminal") else struct {};

/// Whether this build has the terminal (`TerminalView`), so code built either
/// way can ask.
pub const has_terminal = config.with_terminal;

/// Markdown (`MarkdownView` over zigmarkgfm): present only when the build
/// asks for it (`-Dmarkdown`, `b.dependency("ziggui", .{ .markdown = true })`);
/// empty otherwise. Its names are also below under "Markdown" (`void` without it).
pub const markdown = if (config.with_markdown) @import("markdown") else struct {};

/// Whether this build has Markdown (`MarkdownView`), so code built either way can ask.
pub const has_markdown = config.with_markdown;

// -----------------------------------------------------------------------------
// Geometry

/// A point in points.
pub const Point = renderer.Point;
/// A size in points.
pub const Size = renderer.Size;
/// A rectangle in points.
pub const Rect = renderer.Rect;
/// Per-side spacing (top, leading, bottom, trailing).
pub const EdgeInsets = renderer.EdgeInsets;
/// A horizontal and a vertical alignment guide together.
pub const Alignment = renderer.Alignment;
/// A horizontal alignment guide.
pub const HorizontalAlignment = renderer.HorizontalAlignment;
/// A vertical alignment guide.
pub const VerticalAlignment = renderer.VerticalAlignment;
/// Horizontal or vertical.
pub const Axis = renderer.Axis;

// -----------------------------------------------------------------------------
// Color and drawing

/// An RGBA color.
pub const Color = renderer.Color;
/// A color as four 8-bit channels.
pub const Rgba8 = renderer.Rgba8;
/// An 8-bit coverage mask (a rasterized glyph).
pub const Coverage = renderer.Coverage;
/// The RGBA8 pixels an `Image` draws, rows top-down.
pub const ImagePixels = renderer.Image;
/// One drawing operation.
pub const DrawCommand = renderer.DrawCommand;
/// A `DrawCommand.fillRoundedRect` payload.
pub const FillRoundedRectCommand = renderer.FillRoundedRectCommand;
/// A `DrawCommand.strokeRoundedRect` payload.
pub const StrokeRoundedRectCommand = renderer.StrokeRoundedRectCommand;
/// A `DrawCommand.linearGradient` payload.
pub const LinearGradientCommand = renderer.LinearGradientCommand;
/// A `DrawCommand.line` payload.
pub const LineCommand = renderer.LineCommand;
/// A `DrawCommand.glyph` payload.
pub const GlyphCommand = renderer.GlyphCommand;
/// A `DrawCommand.image` payload.
pub const ImageCommand = renderer.ImageCommand;
/// Draw a picture that changes every frame, uncached.
pub const VideoFrameCommand = renderer.VideoFrameCommand;
/// A `DrawCommand.blurRect` payload.
pub const BlurRectCommand = renderer.BlurRectCommand;
/// A `DrawCommand.eraseRect` payload.
pub const EraseRectCommand = renderer.EraseRectCommand;
/// A `DrawCommand.pushClip` payload.
pub const PushClipCommand = renderer.PushClipCommand;
/// The draw commands a frame emits.
pub const DisplayList = renderer.DisplayList;
/// Pixels the rasterizer draws into.
pub const Framebuffer = renderer.Framebuffer;
/// The software rasterizer.
pub const Rasterizer = renderer.Rasterizer;
/// The software rasterizer split across a worker pool, band by band of rows.
pub const ParallelRasterizer = renderer.ParallelRasterizer;
/// A command list flattened for the rasterizer, each command with its clips.
pub const RasterPlan = renderer.RasterPlan;
/// A drawing command of a `RasterPlan` and the clips around it.
pub const RasterItem = renderer.RasterItem;
/// One clip region on a `RasterItem`'s clip stack.
pub const RasterClip = renderer.RasterClip;
/// Persistent worker threads that split a job's tasks between them and the caller.
pub const WorkerPool = renderer.WorkerPool;
/// A range of whole rows of an image.
pub const RowBand = renderer.RowBand;
/// An image's rows split into bands for a number of workers.
pub const RowBands = renderer.RowBands;
/// One instanced quad of the GPU scene.
pub const Instance = renderer.Instance;
/// What a GPU instance draws (`Instance.parameters[0]`), as the shaders read it.
pub const InstanceKind = renderer.InstanceKind;
/// A run of the GPU scene's instances, or a blur break.
pub const Step = renderer.Step;
/// A `Step.draw` payload.
pub const DrawStep = renderer.DrawStep;
/// A `Step.blur` payload.
pub const BlurStep = renderer.BlurStep;
/// Draw a picture from a texture of its own, uploaded this frame.
pub const FrameStep = renderer.FrameStep;
/// A pending texture-atlas region upload.
pub const AtlasUpload = renderer.AtlasUpload;
/// The GPU scene's texture atlas bookkeeping.
pub const TextureAtlas = renderer.TextureAtlas;
/// A display list translated for the GPU backend.
pub const GpuScene = renderer.GpuScene;

// -----------------------------------------------------------------------------
// Layout

/// A size a parent proposes to a child.
pub const Proposal = renderer.Proposal;
/// The intrinsic sizing of a layout leaf.
pub const SizingHints = renderer.SizingHints;
/// The direction a layout stack runs in.
pub const Direction = renderer.Direction;
/// A stack in the layout tree.
pub const StackNode = renderer.StackNode;
/// Padding around a child in the layout tree.
pub const PaddingNode = renderer.PaddingNode;
/// A frame modifier in the layout tree.
pub const FrameNode = renderer.FrameNode;
/// A spacer in the layout tree.
pub const SpacerNode = renderer.SpacerNode;
/// A leaf that measures itself against the live proposal.
pub const MeasuredNode = renderer.MeasuredNode;
/// A node of the layout tree.
pub const Node = renderer.Node;
/// The placement the arrange pass produces for a node.
pub const LayoutResult = renderer.LayoutResult;
/// One stack child's main-axis bounds.
pub const FlexItem = renderer.FlexItem;
/// Per-call scratch storage for a stack's children.
pub const Scratch = renderer.Scratch;
/// Shares a stack's main-axis length among its children.
pub const SpaceDistributor = renderer.SpaceDistributor;
/// Measures and arranges layout trees (`LayoutEngine.shared()`).
pub const LayoutEngine = renderer.LayoutEngine;
/// Measures and arranges a grid's rows and columns (a `Grid`'s layout).
pub const GridLayout = renderer.GridLayout;

// -----------------------------------------------------------------------------
// State and animation

/// Something notified when state it depends on changes.
pub const Observer = renderer.Observer;
/// A value views observe.
pub const State = renderer.State;
/// A read/write handle on a `State`.
pub const Binding = renderer.Binding;
/// A timing curve.
pub const Easing = renderer.Easing;
/// One value animation.
pub const Tween = renderer.Tween;
/// The in-flight tweens of an app.
pub const Animator = renderer.Animator;

// -----------------------------------------------------------------------------
// Text

/// A parsed TrueType face (system fonts reach text through `TtfFont.fromExternal`).
pub const TtfFont = renderer.TtfFont;
/// Why a blob failed to parse as a TrueType font.
pub const TtfParseError = renderer.TtfParseError;
/// A codepoint resolved to the face that carries its glyph.
pub const ResolvedGlyph = renderer.ResolvedGlyph;
/// A glyph's coverage bitmap and its placement.
pub const RasterGlyph = renderer.RasterGlyph;
/// The callbacks of a face another engine (stb_truetype) reads.
pub const ExternalFace = renderer.ExternalFace;
/// Rasterized glyphs of a face.
pub const GlyphCache = renderer.GlyphCache;
/// A glyph and its pen position on a line.
pub const PositionedGlyph = renderer.PositionedGlyph;
/// One line of word-wrapped text.
pub const WrappedLine = renderer.WrappedLine;
/// Measures, lays out and wraps text in one face.
pub const TextShaper = renderer.TextShaper;
/// A font file's face and its metrics (the bundled faces, or bytes read), what a `FontFamily` and the text painter draw from.
pub const FontFile = renderer.FontFile;
/// Paints text and icon glyphs into a display list; `TextPainter.shared().setGamma` sets the coverage gamma.
pub const TextPainter = renderer.TextPainter;
/// A text style's face selection (weight, italic, monospace).
pub const FontStyle = renderer.FontStyle;
/// The fallback faces text draws with.
pub const FontSet = renderer.FontSet;
/// A font family an app registers: a TrueType face per style.
pub const FontFamily = renderer.FontFamily;
/// The process's registered font families, by name (`.font(.custom(name, size))`).
pub const FontRegistry = renderer.FontRegistry;

// -----------------------------------------------------------------------------
// Themes

/// Light or dark.
pub const ColorScheme = renderer.ColorScheme;
/// A font weight.
pub const FontWeight = renderer.FontWeight;
/// A point size, weight and line-height multiple.
pub const TextStyle = renderer.TextStyle;
/// What a floating panel is for.
pub const PanelKind = renderer.PanelKind;
/// The interaction state of a control.
pub const ControlState = renderer.ControlState;
/// Semantic color roles for one color scheme.
pub const Palette = renderer.Palette;
/// A theme's text styles.
pub const Typography = renderer.Typography;
/// A theme's spacing, sizing, and radius metrics.
pub const Metrics = renderer.Metrics;
/// How a theme family draws a menu-style picker and opens its menu.
pub const MenuPickerLook = renderer.MenuPickerLook;
/// How a theme family draws a settings window's toolbar of tabs.
pub const ToolbarTabLook = renderer.ToolbarTabLook;
/// What a menu-style picker is drawn as: a button or a field.
pub const MenuPickerChrome = renderer.MenuPickerChrome;
/// The mark at a menu-style picker's trailing edge.
pub const MenuPickerIndicator = renderer.MenuPickerIndicator;
/// Everything a painter needs to draw chrome.
pub const Surface = renderer.Surface;
/// A theme's vtable of chrome-drawing functions.
pub const Painter = renderer.Painter;
/// The named text styles `Theme.font` takes.
pub const TextStyleName = renderer.TextStyleName;
/// A theme: palette, metrics and painter (`Theme.default` is the one apps start with).
pub const Theme = renderer.Theme;
/// A theme family (macOS, Windows, KDE, Material): `ThemeFamily.all`, `forScheme` for its theme (macOS in the Mac's own look), `forLook` for macOS in a chosen `MacosLook`.
pub const ThemeFamily = renderer.ThemeFamily;
/// The macOS themes, in their Liquid Glass and flat looks.
pub const MacosTheme = renderer.MacosTheme;
/// Which look the macOS themes draw in: as the Mac draws, Liquid Glass, or flat.
pub const MacosLook = renderer.MacosLook;
/// The look macOS draws in on this machine, which `MacosLook.automatic` follows.
pub const MacosSystemLook = renderer.MacosSystemLook;
/// The Windows 2000 themes.
pub const Win2000Theme = renderer.Win2000Theme;
/// The Windows 10 themes.
pub const Windows10Theme = renderer.Windows10Theme;
/// The KDE Plasma themes.
pub const KdeTheme = renderer.KdeTheme;
/// The Material themes.
pub const MuiTheme = renderer.MuiTheme;
/// An app's accent, a setting: the brand's orange or one of macOS's (`theme` applies it, the macOS Liquid Glass dark on black; `themeForLook` for a chosen `MacosLook`).
pub const Accent = views.Accent;
/// What the pointer looks like over a view (`.pointerStyle()`).
pub const PointerStyle = views.PointerStyle;
/// Where stateless scroll views keep their positions between frames.
pub const ScrollMemory = views.ScrollMemory;

// -----------------------------------------------------------------------------
// Icons

/// The icon font's glyph names (the renderer's `Icon`; the root `Icon` is the view).
pub const IconName = renderer.IconName;

// -----------------------------------------------------------------------------
// View engine

/// A node of the view tree.
pub const View = views.View;
/// What a view is: one variant per kind of view.
pub const Kind = views.Kind;
/// A `Text`'s payload.
pub const TextData = views.TextData;
/// A `WrappedText`'s payload.
pub const WrappedTextData = views.WrappedTextData;
/// A `RichText`'s payload.
pub const RichTextData = views.RichTextData;
/// A `Spacer`'s payload.
pub const SpacerData = views.SpacerData;
/// A shape's payload.
pub const ShapeData = views.ShapeData;
/// A stack's payload.
pub const StackData = views.StackData;
/// A button's payload.
pub const ButtonData = views.ButtonData;
/// A switch's payload.
pub const ToggleData = views.ToggleData;
/// A slider's payload.
pub const SliderData = views.SliderData;
/// A stepper's payload.
pub const StepperData = views.StepperData;
/// A progress bar's payload.
pub const ProgressData = views.ProgressData;
/// An image's payload.
pub const ImageData = views.ImageData;
/// A label's payload.
pub const LabelData = views.LabelData;
/// An icon's payload.
pub const IconData = views.IconData;
/// An icon button's payload.
pub const IconButtonData = views.IconButtonData;
/// A fixed-offset scroll view's payload.
pub const ScrollData = views.ScrollData;
/// A text field's payload.
pub const TextFieldData = views.TextFieldData;
/// A text editor's payload.
pub const TextEditorData = views.TextEditorData;
/// A state-driven scroll view's payload.
pub const ScrollStateData = views.ScrollStateData;
/// A `GeometryReader`'s payload.
pub const GeometryData = views.GeometryData;
/// A picker's payload.
pub const PickerData = views.PickerData;
/// A `Canvas`'s payload.
pub const CanvasData = views.CanvasData;
/// A `VideoPlayer`'s payload.
pub const VideoPlayerData = views.VideoPlayerData;
/// A `NativeView`'s payload.
pub const NativeViewData = views.NativeViewData;
/// The modifiers applied around a view's content.
pub const Modifiers = views.Modifiers;
/// How a `Toggle` draws: a switch or a checkbox (`.toggleStyle()`).
pub const ToggleStyle = views.ToggleStyle;
/// How a checkbox `Toggle` draws its box: rounded, square, circular or compact (`.checkboxStyle()`).
pub const CheckboxStyle = views.CheckboxStyle;
/// The colors a `TextEditor` draws its caret, selection, gutter and matches in.
pub const TextEditorColors = views.TextEditorColors;
/// How a `Picker` draws: segmented or a pop-up menu (`.pickerStyle()`).
pub const PickerStyle = views.PickerStyle;
/// Whether scroll views draw their scrollbars (`.scrollIndicators()`).
pub const ScrollIndicatorVisibility = views.ScrollIndicatorVisibility;
/// A `.sheet`/`.alert`/`.popover` modifier.
pub const OverlayModifier = views.OverlayModifier;
/// A `.frame(...)` modifier's sizes and alignment.
pub const FrameSpecification = views.FrameSpecification;
/// What a background or shape is filled with.
pub const Fill = views.Fill;
/// A two-color linear gradient fill.
pub const GradientFill = views.GradientFill;
/// A translucent, blurred background.
pub const Material = views.Material;
/// A material's tint scale and blur.
pub const MaterialSpecification = views.MaterialSpecification;
/// How a presented overlay is drawn.
pub const OverlayStyle = views.OverlayStyle;
/// Where a sheet or alert stands in its window: centred, or its top held still (`View.presentationPlacement`).
pub const PresentationPlacement = views.PresentationPlacement;
/// Named typographic styles.
pub const FontToken = views.FontToken;
/// The font a view draws in (SwiftUI's `Font`): what `.font()` takes, a semantic size or `.custom(name, size)`.
pub const Font = views.Font;
/// A family by name at a size.
pub const CustomFont = views.CustomFont;
/// Whether a view's text can be selected (`.textSelection()`).
pub const TextSelectability = views.TextSelectability;
/// How a `TextField` draws its chrome (`.textFieldStyle()`).
pub const TextFieldStyle = views.TextFieldStyle;
/// How a `Button` or `IconButton` draws its chrome (`.buttonStyle()`).
pub const ButtonStyle = views.ButtonStyle;
/// How a `WrappedText` lines up its lines (`.multilineTextAlignment()`).
pub const TextAlignment = views.TextAlignment;
/// Where a `Text` too long for its width is cut (`.truncationMode()`).
pub const TruncationMode = views.TruncationMode;
/// How a `TextEditor` draws its chrome (`.textEditorStyle()`).
pub const TextEditorStyle = views.TextEditorStyle;
/// The outline a shape view fills.
pub const ShapeKind = views.ShapeKind;
/// The semantic appearance of a button.
pub const ButtonRole = renderer.ButtonRole;
/// A tap handler (`init` wraps a method, `action` a function, `select` a selection).
pub const Callback = views.Callback;
/// What `View.onHover` calls: true on entering a view, false on leaving it.
pub const HoverCallback = views.HoverCallback;
/// What `View.onDrag` and `PointerInput.armDrag` call as the pointer moves.
pub const DragCallback = views.DragCallback;
/// A span of rows `ScrollState.revealAfterLayout` brings into view once the viewport is measured.
pub const ScrollReveal = views.ScrollReveal;
/// A scroll view's app-owned offset and extents.
pub const ScrollState = views.ScrollState;
/// A scroll view's frame and state, collected while painting.
pub const ScrollRegion = views.ScrollRegion;
/// The overlay scrollbars a scroll view draws and drags.
pub const Scrollbar = views.Scrollbar;
/// A scrollbar thumb along one axis.
pub const Thumb = views.Thumb;
/// What a frame is painted with.
pub const Context = views.Context;
/// Where the input sinks stood before clipped content painted.
pub const InputMarks = views.InputMarks;
/// What a tap region does.
pub const HitAction = views.HitAction;
/// A slider track's tap action.
pub const SliderTrack = views.SliderTrack;
/// A stepper half's tap action.
pub const StepAction = views.StepAction;
/// A picker segment's tap action.
pub const SelectValue = views.SelectValue;
/// A text field's or editor's clickable text geometry.
pub const TextClick = views.TextClick;
/// A tap region registered while painting.
pub const HitRegion = views.HitRegion;
/// An `onHover` region registered while painting.
pub const HoverRegion = views.HoverRegion;
/// A `VideoPlayer`'s frame registered while painting.
pub const VideoRegion = views.VideoRegion;
/// A `NativeView`'s frame registered while painting.
pub const NativeRegion = views.NativeRegion;
/// An accessibility role.
pub const A11yRole = views.A11yRole;
/// One node of the accessibility tree.
pub const A11yNode = views.A11yNode;
/// A view's accessibility traits (`.isButton`, `.isSelected`), after SwiftUI's.
pub const AccessibilityTraits = views.AccessibilityTraits;
/// A popover or sheet waiting to be drawn.
pub const OverlayRequest = views.OverlayRequest;
/// A selectable paragraph's geometry for one frame.
pub const SelectHit = views.SelectHit;
/// What a `Canvas` draws with (SwiftUI's `GraphicsContext`).
pub const GraphicsContext = views.GraphicsContext;
/// Markers a `Canvas` draws over a picture, and the hit test that finds one.
pub const CanvasMarkers = views.CanvasMarkers;
/// A `ZoomableImage`'s app-owned zoom, pan and last layout.
pub const ZoomState = views.ZoomState;
/// The marks an app places on a picture: a segment's two clicks, a marker held under a drag.
pub const AnnotationState = views.AnnotationState;
/// A segment an `AnnotationState`'s two clicks made.
pub const AnnotationSegment = views.AnnotationSegment;
/// Where a zoomed picture was laid out, and how its content maps into it.
pub const ZoomGeometry = views.ZoomGeometry;
/// Which window's frame drew a view (`BuildScope.stamp`, `isLatest`).
pub const FrameStamp = views.FrameStamp;
/// The subscriptions `.onReceive` keeps, per window (`ReceiveTable.shared()`; `clear()` ends them all, as a test ends).
pub const ReceiveTable = views.ReceiveTable;
/// What an `.onReceive` subscription calls with each value: the view's callback.
pub const ReceiveCall = views.ReceiveCall;
/// What a frame's views ask of their window's width (`BuildScope.requestWindowWidth`).
pub const WindowWidthRequest = views.WindowWidthRequest;
/// Whether a part of a view shows (`.automatic`, `.visible`, `.hidden`), as SwiftUI's `Visibility`.
pub const Visibility = views.Visibility;
/// The leading or trailing side of a view, as SwiftUI's `HorizontalEdge`.
pub const HorizontalEdge = views.HorizontalEdge;
/// A drawer column's min, ideal and max widths.
pub const ColumnWidth = views.ColumnWidth;
/// The build arena, published theme and tokens, viewport, wrap cache and link
/// handler: `BuildScope.shared().begin(arena)`/`end()`, `allocator()`,
/// `setTheme(theme)`, `theme()`, `tokens()`, `viewport()`, `print(...)`.
pub const BuildScope = views.BuildScope;
/// The build-time theme colors, `label`, `separator`, `added` and `removed`
/// included: `BuildScope.shared().tokens()`.
pub const BuildTokens = views.BuildTokens;
/// SwiftUI's standard colors in one scheme.
pub const SystemColors = views.SystemColors;
/// A cache of wrapped-text and rich-text layouts.
pub const WrapCache = views.WrapCache;
/// Builds stack views from tuples or slices (`StackBuilder.fromSlice` keeps its slice).
pub const StackBuilder = views.StackBuilder;
/// Builds `Grid` views from tuples or slices of rows (`GridBuilder.fromSlice` keeps its slice).
pub const GridBuilder = views.GridBuilder;
/// A grid's alignment and gaps, SwiftUI's `Grid(alignment:horizontalSpacing:verticalSpacing:)`.
pub const GridOptions = views.GridOptions;
/// Builds `GridRow` views from slices of cells (`GridRowBuilder.fromSlice` keeps its slice).
pub const GridRowBuilder = views.GridRowBuilder;
/// The built-in controls' geometry.
pub const ControlMetrics = views.ControlMetrics;
/// What a checkbox measures in one style (`ControlMetrics.checkbox`).
pub const CheckboxMeasures = views.CheckboxMeasures;
/// Lowers views to layout nodes.
pub const ViewLowering = views.ViewLowering;
/// Paints laid-out views.
pub const ViewPainter = views.ViewPainter;
/// Paints the built-in controls.
pub const ControlPainter = views.ControlPainter;
/// Paints the text views.
pub const TextViewPainter = views.TextViewPainter;
/// Lays out and paints a view tree: `render`, `renderInto`, `renderScaled`, `measure`.
pub const ViewRenderer = views.ViewRenderer;
/// A view tree drawn headless, for `--screenshot` and tests:
/// `Screenshot.render(allocator, state, State.body, options)` to RGBA8, `Screenshot.bmp` to a BMP file's bytes.
pub const Screenshot = views.Screenshot;
/// What `Screenshot.render` draws: `width`, `height`, `theme`, and `frames` (2) built before the last is drawn.
pub const ScreenshotOptions = views.ScreenshotOptions;
/// A headless frame: fonts and caches, `build` (a view tree to draw commands, settled as a window would), `rasterize` (software); under `Screenshot.render`, and the gallery's `--gpu`.
pub const ScreenshotFrame = views.ScreenshotFrame;
/// Routes the app's pointer events to a frame's regions: `PointerInput.shared().tap(...)`,
/// `drag`, `hover`, `scrollBoth`, `tapCount`, `clickShift`, `clickCommand`, `armDrag`, `endDrag`.
pub const PointerInput = views.PointerInput;
/// The keyboard focus: `Focus.shared().set(field)`, `clear()`, `focused()`, `submit()`;
/// `setResponder` for a view that reads the keys itself; `park`/`unpark` per window.
pub const Focus = views.Focus;
/// A view that takes the keys and typed text itself while it holds the focus (a terminal).
pub const KeyResponder = views.KeyResponder;
/// The view holding the keyboard focus in place of a field (`Focus.focusedView`), and whether focus came from the keyboard.
pub const FocusedView = views.FocusedView;
/// A view that takes part in keyboard focus, as one frame drew it (`.focusable`, `.onKeyPress`, …).
pub const FocusRegion = views.FocusRegion;
/// Which arrow a move command is (SwiftUI's `MoveCommandDirection`): what `.onMoveCommand` hears.
pub const MoveCommandDirection = views.MoveCommandDirection;
/// What a key press handler did with the key (SwiftUI's `KeyPress.Result`): `.handled`, `.ignored`.
pub const KeyPressResult = views.KeyPressResult;
/// Where a list's selection goes for a motion key (↑↓, Page Up/Down, Home/End), as every ziggui list moves it.
pub const RowMotion = views.RowMotion;
/// A row for a `List` to scroll into sight as it builds next, asked under its focus identity (an app-owned `ListOptions.scroll`'s address).
pub const ScrollTarget = views.ScrollTarget;
/// What `.onKeyPress` calls (`init` wraps a method taking the key).
pub const KeyPressCallback = views.KeyPressCallback;
/// What `.onMoveCommand` calls (`init` wraps a method taking the direction).
pub const MoveCommandCallback = views.MoveCommandCallback;
/// A view's keyboard-focus modifiers, behind `Modifiers.focus`.
pub const FocusModifiers = views.FocusModifiers;
/// How a focusable view takes the keyboard focus (SwiftUI's `FocusInteractions`): `.automatic`, `.activate`, `.edit`.
pub const FocusInteractions = views.FocusInteractions;
/// Work started from the UI on a background thread (`Task.init`, canceled with its owner; `Task.detached`), and work scheduled back onto the UI thread (`Task.main`).
pub const Task = task.Task;
/// A value the UI reads that any thread may set, the latest one kept, a change waking the loop: `Observable(u32).init(0)`, `set`, `get`; over data that owns memory, `Observable(*Lines)` with `set` and `borrow`.
pub const Observable = observable.Observable;
/// zigrx, ReactiveX streams between threads (RxJS 7's API), as ziggui runs it: `ziggui.rx.Observable(T, E)`, `ziggui.rx.Subject`, `ziggui.rx.Scheduler`.
pub const rx = zigrx;
/// The process's zigrx runtime (`Rx.shared().runtime()`), which `App.run` starts from the app's `std.Io`; its subjects deliver synchronously and its default scheduler is the main run loop's.
pub const Rx = events.Rx;
/// The main run loop (`RunLoop.main`): `RunLoop.main.scheduler()` delivers a stream on the UI thread (`.observeOn(ziggui.RunLoop.main.scheduler(), .{})`), Combine's `.receive(on: RunLoop.main)`.
pub const RunLoop = events.RunLoop;
/// A stream any thread sends values into (`send`), subscribers taking `publisher()`: Combine's `PassthroughSubject`.
pub const PassthroughSubject = events.PassthroughSubject;
/// A value any thread sets (`send`) and anyone reads (`value`) or follows (`publisher()`): Combine's `CurrentValueSubject`.
pub const CurrentValueSubject = events.CurrentValueSubject;
/// The live selection in selectable rich text: `TextSelection.shared().selectedText()`.
pub const TextSelection = views.TextSelection;
/// A selection's byte range in a selectable view.
pub const SelectionSpan = views.SelectionSpan;
/// The text-field context menu: `TextContextMenu.shared().open(field, point)`, `close()`, `isOpen()`.
pub const TextContextMenu = views.TextContextMenu;
/// The open menu of a menu-style `Picker`: one at a time, drawn over everything.
pub const PickerMenu = views.PickerMenu;
/// The hover hint a view's `.help(text)` shows (`HelpTip.shared()`, `HelpTip.delay_ms`).
pub const HelpTip = views.HelpTip;
/// The clipboard the context menu copies to and pastes from.
pub const ClipboardOperations = views.ClipboardOperations;

// -----------------------------------------------------------------------------
// Controls

/// One line of text.
pub const Text = views.Text;
/// Text that wraps to the width it is given.
pub const WrappedText = views.WrappedText;
/// A wrapped paragraph of styled spans.
pub const RichText = views.RichText;
/// Preformatted spans: leading spaces survive and lines do not wrap.
pub const RichTextPreformatted = views.RichTextPreformatted;
/// A wrapped paragraph of styled spans at a given line height.
pub const RichTextSpaced = views.RichTextSpaced;
/// One line of text with runs of it marked, as search results mark a match.
pub const HighlightedText = views.HighlightedText;
/// A filled rectangle.
pub const Rectangle = views.Rectangle;
/// A filled rounded rectangle.
pub const RoundedRectangle = views.RoundedRectangle;
/// A filled circle.
pub const Circle = views.Circle;
/// A filled capsule.
pub const Capsule = views.Capsule;
/// A filled ellipse.
pub const Ellipse = views.Ellipse;
/// A gradient that fills its frame.
pub const LinearGradient = views.LinearGradient;
/// Three bouncing dots.
pub const LoadingDots = views.LoadingDots;
/// A ring of dots turning: a small indeterminate busy mark.
pub const Spinner = views.Spinner;
/// A push button.
pub const Button = views.Button;
/// A push button with a role (default, cancel, destructive).
pub const ButtonRoled = views.ButtonRoled;
/// A push button with an icon.
pub const ButtonIcon = views.ButtonIcon;
/// A push button with an icon and a role.
pub const ButtonIconRoled = views.ButtonIconRoled;
/// A switch over a `Binding(bool)`.
pub const Toggle = views.Toggle;
/// A slider over a range.
pub const Slider = views.Slider;
/// A stepper over a range.
pub const Stepper = views.Stepper;
/// A progress bar.
pub const ProgressView = views.ProgressView;
/// A picker over a selection binding: segmented or a pop-up menu (`.pickerStyle()`).
pub const Picker = views.Picker;
/// A one-line text field.
pub const TextField = views.TextField;
/// A one-line field that shows dots instead of its text.
pub const SecureField = views.SecureField;
/// A multi-line text editor.
pub const TextEditor = views.TextEditor;
/// A title behind a color swatch.
pub const Label = views.Label;
/// An image of RGBA pixels (`.scaledToFit()` to draw it at a frame's size).
pub const Image = views.Image;
/// Encoded images (PNG, JPEG, through SDL's stb_image; none headless) into RGBA pixels, scaled down to a largest side: `decode`, `free`.
pub const ImageDecoder = views.ImageDecoder;
/// An encoded image's size, as its header gives it (`ImageDecoder.headerSize`, PNG and BMP).
pub const ImageDecoderSize = views.ImageDecoderSize;
/// The platform's image decoder, installed by the SDL runtime.
pub const ImageDecoderBackend = views.ImageDecoderBackend;
/// Images by key (a URL), fetched by the app's function and decoded off the UI thread in batches, kept once loaded: SwiftUI's `AsyncImage`, the fetching the app's.
pub const ImageLoader = views.ImageLoader;
/// How an `ImageLoader` gets an image's bytes: the app's function, run off the UI thread.
pub const ImageLoaderFetch = views.ImageLoaderFetch;
/// An icon from the icon font.
pub const Icon = views.Icon;
/// A borderless icon button.
pub const IconButton = views.IconButton;
/// A view that paints itself through a callback.
pub const Canvas = views.Canvas;
/// A view that redraws on a schedule, its content built with the entry its frame falls in (SwiftUI's `TimelineView`): `TimelineView(.{ .periodic = .{ .by_ms = 1000 } }, Self, self, Self.clock)`.
pub const TimelineView = views.TimelineView;
/// When a `TimelineView` redraws: `.{ .periodic = .{ .by_ms = … } }`, `.everyMinute`, `.{ .animation = .{} }`, `.{ .explicit = &times }`.
pub const TimelineSchedule = views.TimelineSchedule;
/// A periodic `TimelineSchedule`'s start and period.
pub const TimelinePeriod = views.TimelinePeriod;
/// An animation `TimelineSchedule`'s least interval and pause.
pub const TimelineAnimation = views.TimelineAnimation;
/// What a `TimelineView` hands its content: `time_ms`, the entry its frame falls in.
pub const TimelineContext = views.TimelineContext;
/// A picture that zooms and pans, with an overlay drawn through its geometry.
pub const ZoomableImage = views.ZoomableImage;
/// The picture a `ZoomableImage` shows.
pub const ZoomPicture = views.ZoomPicture;
/// A push button with its keyboard shortcut in a key cap after the label.
pub const ButtonKeyed = views.ButtonKeyed;
/// What a `Badge` says: its soft ground and strong text (`ground`, `text`).
pub const BadgeTone = views.BadgeTone;
/// A short label on a soft ground in its tone's strong color.
pub const Badge = views.Badge;
/// A keyboard key's glyph in a small cap.
pub const KeyCap = views.KeyCap;
/// A segmented control of equal segments, a neutral thumb on a track.
pub const SegmentedControl = views.SegmentedControl;
/// A segmented control of icons, each segment a Lucide icon with a title.
pub const IconSegmentedControl = views.IconSegmentedControl;
/// One segment of an `IconSegmentedControl`: its icon and title.
pub const IconSegment = views.IconSegment;
/// A pill around related controls (SwiftUI's `ControlGroup`).
pub const ControlGroup = views.ControlGroup;
/// How a `ControlGroup` lays its items out.
pub const ControlGroupOptions = views.ControlGroupOptions;
/// An icon button in a `ControlGroup`.
pub const ControlButton = views.ControlButton;
/// An on/off icon in a `ControlGroup`.
pub const ControlToggle = views.ControlToggle;
/// One of several icons in a `ControlGroup`.
pub const ControlChoice = views.ControlChoice;
/// An app's appearance setting: follow the system, light or dark.
pub const Appearance = views.Appearance;
/// A settings page's appearance choice: Auto, Light and Dark as little windows.
pub const AppearancePicker = views.AppearancePicker;
/// A settings page's theme choice: a little window per theme family, then the accent swatches.
pub const ThemePicker = components.settings.ThemePicker;
/// A color picker: a title and a row of swatches.
pub const ColorPicker = views.ColorPicker;
/// An editor's settings as one plain value an app keeps and saves.
pub const TextEditorSettings = views.TextEditorSettings;
/// An app's look as one plain value it keeps and saves: appearance, high contrast, theme family, accent and macOS look.
pub const AppearanceSettings = views.AppearanceSettings;
/// The theme families alone, as mini renderings with their names as hover hints.
pub const ThemeFamilyPicker = views.ThemeFamilyPicker;
/// A settings page's theme family choice: `ThemePicker`'s titled little windows without the accent swatches.
pub const ThemeFamilyChoices = views.ThemeFamilyChoices;
/// `ThemeFamilyChoices` drawn in high contrast while the app draws in it.
pub const ThemeFamilyChoicesWithContrast = views.ThemeFamilyChoicesWithContrast;
/// A settings page's accent choice: a swatch for the theme family's own accent, then one per `Accent`, and the chosen one's name.
pub const AccentPicker = views.AccentPicker;
/// An app's fonts as one plain value it keeps and saves: the interface's family and size, the monospaced family and size.
pub const FontSettings = views.FontSettings;
/// Which of `FontSettings`' two faces a size belongs to.
pub const FontKind = views.FontKind;
/// A label renamed in place: a click while it is selected makes it a field.
pub const EditableText = views.EditableText;
/// An `EditableText`'s text, edit and armed click; app-owned.
pub const EditableTextState = views.EditableTextState;

// -----------------------------------------------------------------------------
// Charts

/// A line chart of series in data coordinates, drawn into its frame.
pub const LineChart = charts.LineChart;
/// One line of a `LineChart`: its points, emphasis and color.
pub const ChartSeries = charts.ChartSeries;
/// How strongly a `ChartSeries` is drawn: primary or secondary.
pub const ChartEmphasis = charts.ChartEmphasis;
/// The range of data values one axis of a chart (`LineChart`, `BarChart`) spans.
pub const ChartDomain = charts.ChartDomain;
/// How an axis of a chart maps its values: linear, or a log scale (`LineChartOptions.y_scale_type`).
pub const ChartScaleType = charts.ChartScaleType;
/// What a `LineChart` shows besides its series: scales, baseline and labels.
pub const LineChartOptions = charts.LineChartOptions;
/// A bar chart of labelled values, drawn into its frame.
pub const BarChart = charts.BarChart;
/// One bar of a `BarChart`: its label, value and color.
pub const BarMark = charts.BarMark;
/// What a `BarChart` shows besides its bars: its scale, grid, line and caption.
pub const BarChartOptions = charts.BarChartOptions;

// -----------------------------------------------------------------------------
// Components (a Settings window and its panes)

/// The components module, each group a namespace (`components.settings`),
/// for tooling that walks its names (the gallery's coverage test); apps
/// write each name flat, as below.
pub const components = @import("components");
/// The window module, for tooling that walks its names (the gallery's
/// coverage test); apps write each name flat.
pub const window = @import("window");
/// A Settings pane over an `AppearanceSettings`: appearance, high contrast, theme family, accent and macOS look (`section`, `page`, `tab`).
pub const AppearancePane = components.settings.AppearancePane;
/// A Settings pane over a `FontSettings`: the interface's and the monospaced families and sizes (`section`, `page`, `tab`).
pub const FontsPane = components.settings.FontsPane;
/// A Settings pane over a `TextEditorSettings`: the editor's faces, indentation, line endings, gutter, wrapping and colors (`section`, `page`, `tab`).
pub const EditingPane = components.settings.EditingPane;
/// One of the colors an `EditingPane` sets, each the theme's while unset.
pub const EditingColor = components.settings.EditingColor;
/// A Settings pane over a `PowerSettings`: Allow screensaver and Allow sleep (both on by default), applied as they change (`row`, `section`, `page`, `tab`).
pub const PowerPane = components.settings.PowerPane;
/// The shape every Settings pane takes, checked at compile time; an app's own pane can be checked too.
pub const SettingsPaneShape = components.settings.SettingsPaneShape;
/// A note under a Settings control: callout text in the secondary label color, wrapped.
pub const SettingsNote = components.settings.SettingsNote;
/// The Restore Defaults row a Settings page ends with, disabled at the defaults.
pub const SettingsRestoreRow = components.settings.SettingsRestoreRow;
/// A font row: a family's pop-up and a size's stepper over a preview line.
pub const SettingsFontRow = components.settings.SettingsFontRow;
/// Which families a font row's pop-up offers, and a family's index in them.
pub const SettingsFontFamily = components.settings.SettingsFontFamily;
/// What a `SettingsFontRow` shows and binds.
pub const SettingsFontRowOptions = components.settings.SettingsFontRowOptions;
/// A Settings window's tab, sheet and width; app-owned.
pub const SettingsWindowState = window.SettingsWindowState;
/// An app's Settings window: `Settings` over panes' and the app's tabs, at its width.
pub const SettingsWindow = window.SettingsWindow;
/// A view presenting the Settings window in a sheet with Done.
pub const SettingsSheet = window.SettingsSheet;

// -----------------------------------------------------------------------------
// 3D scenes

/// An app-owned 3D scene, drawn on the GPU (SwiftUI's SceneKit `SceneView`).
pub const SceneView = views.SceneView;
/// How a `SceneView` draws its scene and takes gestures.
pub const SceneViewOptions = views.SceneViewOptions;
/// A `SceneView`'s payload.
pub const SceneViewData = views.SceneViewData;
/// The wheel and pinch that zoom a `SceneView`'s camera.
pub const SceneCameraInput = views.SceneCameraInput;
/// A 3D scene: a graph of nodes under a root (SceneKit's `SCNScene`).
pub const Scene = scenes.Scene;
/// A node reached by walking a scene's graph.
pub const SceneVisit = scenes.SceneVisit;
/// A node of a scene (SceneKit's `SCNNode`).
pub const SceneNode = scenes.SceneNode;
/// A stable handle to a scene's node.
pub const SceneNodeId = scenes.SceneNodeId;
/// A node's place in its parent's space.
pub const SceneTransform = scenes.SceneTransform;
/// A node's shape.
pub const SceneGeometry = scenes.SceneGeometry;
/// A box primitive.
pub const SceneBox = scenes.SceneBox;
/// A sphere primitive.
pub const SceneSphere = scenes.SceneSphere;
/// A rectangle primitive facing +Z.
pub const ScenePlane = scenes.ScenePlane;
/// A capped cylinder primitive.
pub const SceneCylinder = scenes.SceneCylinder;
/// Triangles the app supplies.
pub const SceneMesh = scenes.SceneMesh;
/// One vertex as the scene shaders read it.
pub const SceneVertex = scenes.SceneVertex;
/// The vertices and triangles a geometry is drawn with.
pub const SceneGeometryData = scenes.SceneGeometryData;
/// An axis-aligned box holding geometry.
pub const SceneBounds = scenes.SceneBounds;
/// How a node's surface looks.
pub const SceneMaterial = scenes.SceneMaterial;
/// A material's base-color texture.
pub const SceneTexture = scenes.SceneTexture;
/// How a texture's pixels are stored.
pub const SceneTextureFormat = scenes.SceneTextureFormat;
/// A rectangle of a texture's pixels.
pub const SceneTextureRegion = scenes.SceneTextureRegion;
/// GPU code that moves a material's vertices, or shades its pixels, as it is drawn (SceneKit's shader modifiers).
pub const SceneShaderModifier = scenes.SceneShaderModifier;
/// A light a node carries (SceneKit's `SCNLight`).
pub const SceneLight = scenes.SceneLight;
/// What kind of light it is.
pub const SceneLightKind = scenes.SceneLightKind;
/// A directional light's settings.
pub const SceneDirectionalLight = scenes.SceneDirectionalLight;
/// A texture laid on a plane: a light's cookie, an environment's overlay.
pub const ScenePlaneTexture = scenes.ScenePlaneTexture;
/// How a scene's light is brought into the display's range.
pub const SceneToneMapping = scenes.SceneToneMapping;
/// What a scene's reflections see where they meet nothing.
pub const SceneEnvironment = scenes.SceneEnvironment;
/// The glow a scene's brightest light spreads into what's around it.
pub const SceneBloom = scenes.SceneBloom;
/// How a scene's exposure follows what the eye is looking at.
pub const SceneEyeAdaptation = scenes.SceneEyeAdaptation;
/// The light a scene's sky sheds on a surface by the way it faces.
pub const SceneSkyLight = scenes.SceneSkyLight;
/// Gathers the light arriving from each direction into a `SceneSkyLight`.
pub const SceneSkyLightBuilder = scenes.SceneSkyLightBuilder;
/// How much of the sky's light a ray-traced scene's nooks keep out.
pub const SceneAmbientOcclusion = scenes.SceneAmbientOcclusion;
/// The air a scene's distant surfaces fade into.
pub const SceneAtmosphere = scenes.SceneAtmosphere;
/// A point light's settings.
pub const ScenePointLight = scenes.ScenePointLight;
/// A camera a node carries (SceneKit's `SCNCamera`).
pub const SceneCamera = scenes.SceneCamera;
/// Where a view last drew a scene.
pub const SceneViewport = scenes.SceneViewport;
/// How a scene's shadows and reflections are drawn: rasterized, or by tracing rays.
pub const SceneLightingTechnique = scenes.SceneLightingTechnique;
/// One frame of a scene as the GPU draws it.
pub const SceneFrame = scenes.SceneFrame;
/// A shape a frame draws.
pub const SceneDraw = scenes.SceneDraw;
/// A directional light as the shaders read it.
pub const SceneFrameDirectionalLight = scenes.SceneFrameDirectionalLight;
/// A point light as the shaders read it.
pub const SceneFramePointLight = scenes.SceneFramePointLight;
/// Orbits and zooms a scene's point of view about its camera target.
pub const SceneCameraControl = scenes.SceneCameraControl;
/// A point or a direction in a scene.
pub const Vec3 = scenes.Vec3;
/// A point in homogeneous coordinates, or a matrix column.
pub const Vec4 = scenes.Vec4;
/// A 4×4 column-major matrix.
pub const Mat4 = scenes.Mat4;
/// A rotation as a unit quaternion.
pub const Quaternion = scenes.Quaternion;

// -----------------------------------------------------------------------------
// Containers

/// Children stacked vertically.
pub const VStack = views.VStack;
/// Children side by side.
pub const HStack = views.HStack;
/// Children layered front to back.
pub const ZStack = views.ZStack;
/// Children side by side, wrapping into rows as wide as offered.
pub const FlowStack = views.FlowStack;
/// A slice mapped to views, spliced into the enclosing stack.
pub const ForEach = views.ForEach;
/// Flexible space in a stack.
pub const Spacer = views.Spacer;
/// Flexible space with a least length.
pub const MinSpacer = views.MinSpacer;
/// A hairline across a stack.
pub const Divider = views.Divider;
/// A vertical hairline.
pub const VDivider = views.VDivider;
/// A view that draws nothing.
pub const Empty = views.Empty;
/// A scrolling viewport at the top.
pub const ScrollView = views.ScrollView;
/// A scrolling viewport at a fixed offset.
pub const ScrollViewOffset = views.ScrollViewOffset;
/// A scrolling viewport whose offset lives in a `ScrollState`.
pub const ScrollViewState = views.ScrollViewState;
/// A viewport that scrolls both ways, its offsets in a `ScrollState`.
pub const ScrollViewStateBoth = views.ScrollViewStateBoth;
/// Content built from the size it is laid out at.
pub const GeometryReader = views.GeometryReader;
/// A scrolling list of rows, divider-separated or a sidebar's source list.
pub const List = views.List;
/// A `List`'s section, as SwiftUI's `Section(header:)`: a header view (a title, an accessory beside it) over rows; the header is never selected.
pub const ListSection = views.ListSection;
/// How a `List` draws (SwiftUI's `.listStyle`): `.plain`, or `.sidebar` (inset, rounded rows, no hairlines), set as `ListOptions.style`.
pub const ListStyle = views.ListStyle;
/// Rows whose cells share columns, as SwiftUI's `Grid`.
pub const Grid = views.Grid;
/// A `Grid`'s row of cells, as SwiftUI's `GridRow`.
pub const GridRow = views.GridRow;
/// A grid that fills rows of a fixed column count.
pub const LazyVGrid = views.LazyVGrid;
/// A grid that fills columns of a fixed row count.
pub const LazyHGrid = views.LazyHGrid;
/// One tab of a `TabView`.
pub const Tab = views.Tab;
/// Tabs over one shown page.
pub const TabView = views.TabView;
/// One tab of a `TabBar`.
pub const TabBarItem = window.TabBarItem;
/// A browser's tab bar: a tab per document, close buttons, a new-tab button.
pub const TabBar = window.TabBar;
/// What a `TabBar` keeps across frames to reorder its tabs by dragging.
pub const TabBarState = window.TabBarState;
/// A navigation stack of routes.
pub const NavigationPath = views.NavigationPath;
/// A sidebar | detail split, the sidebar a drawer that shows and hides.
pub const NavigationSplitView = views.NavigationSplitView;
/// A `NavigationSplitView`'s visibility, style, fill and detail minimum.
pub const NavigationSplitViewOptions = views.NavigationSplitViewOptions;
/// Which of a `NavigationSplitView`'s columns show, as SwiftUI's `NavigationSplitViewVisibility`.
pub const NavigationSplitViewVisibility = views.NavigationSplitViewVisibility;
/// How a `NavigationSplitView` draws its sidebar: a column or an inset glass panel.
pub const NavigationSplitViewStyle = views.NavigationSplitViewStyle;
/// What a drawer keeps across frames: shown, its dragged width, its slide.
pub const DrawerState = views.DrawerState;
/// The round button that shows and hides a drawer.
pub const DrawerToggle = views.DrawerToggle;
/// A list row that pushes a route: its title and a trailing chevron.
pub const NavigationLink = views.NavigationLink;
/// A `NavigationLink` row led by an icon.
pub const NavigationLinkIcon = views.NavigationLinkIcon;
/// A button that pops a route.
pub const NavigationBackButton = views.NavigationBackButton;
/// A button that opens a popover of items.
pub const Menu = views.Menu;
/// A trigger view that opens a popover of items.
pub const ContextMenu = views.ContextMenu;
/// One entry of a pop-up menu, filled under the pointer.
pub const MenuItem = views.MenuItem;
/// A pop-up menu's panel: its entries stacked at a fixed width.
pub const MenuList = views.MenuList;
/// One option of a check list: a checkmark column before its content.
pub const CheckRow = views.CheckRow;
/// A choice's rows in a rounded group, hairlines between them.
pub const CheckList = views.CheckList;
/// An empty pane's message: a quiet title over a wrapped detail, centered.
pub const EmptyState = views.EmptyState;
/// A grouped settings form (`.formStyle(.grouped)`): sections one above the other.
pub const GroupedForm = views.GroupedForm;
/// A grouped form's section: a bold header over a rounded card of rows.
pub const GroupedSection = views.GroupedSection;
/// A grouped form's section with a note wrapped below its card.
pub const GroupedSectionFooter = views.GroupedSectionFooter;
/// SwiftUI's `ContentUnavailableView`: a glyph, a bold title, a description and actions, centered.
pub const ContentUnavailableView = views.ContentUnavailableView;
/// The notice strip: a busy mark, the last notice, and an optional action.
pub const NoticeBar = window.NoticeBar;
/// A pane's title row over a divider, in the accent while the pane has the keys.
pub const PaneTitle = views.PaneTitle;
/// A form field: its label over the control, and a line of help under it.
pub const LabeledField = views.LabeledField;
/// A question an app asks before something it cannot undo.
pub const Confirm = views.Confirm;
/// A yes-or-no question's panel, the refusal first.
pub const ConfirmAlert = views.ConfirmAlert;
/// The last thing an action said, kept for the notice strip.
pub const NoticeText = views.NoticeText;
/// One key press as an app's screens read it.
pub const Key = views.Key;
/// A key that is not a character.
pub const KeyName = views.KeyName;
/// An SDL key-down as ziggui's key handler passes it.
pub const SdlKeyEvent = views.SdlKeyEvent;
/// One native (macOS) menu-bar entry.
pub const CommandItem = views.CommandItem;
/// One native (macOS) menu-bar menu.
pub const CommandMenu = views.CommandMenu;
/// Whether a menu entry can be chosen now, asked as its menu opens.
pub const EnabledCallback = views.EnabledCallback;
/// Which systems a menu entry shows on.
pub const MenuOnly = views.MenuOnly;
/// One entry a listing menu entry lists (File → Open Recent's repositories).
pub const ListedMenuItem = views.ListedMenuItem;
/// An app's menus as one table, built into either menu bar.
pub const MenuTable = views.MenuTable;
/// Where the running executable's freedesktop entry stands.
pub const DesktopEntryState = views.DesktopEntryState;
/// What an app's platform layer answers with no window: tests and headless runs.
pub const HeadlessPlatform = views.HeadlessPlatform;
/// A window's frame: its measures, its top band and drawn title bar, and how its menu bar spells a key.
pub const WindowChrome = window.WindowChrome;
/// What a window's top bar holds besides its title: side views and drawer toggles.
pub const TopBarOptions = window.TopBarOptions;
/// Where a window was and how big: what an app saves to reopen it there
/// (`App.shared().mainWindow().place()`, `AppConfig.restoring`).
pub const WindowPlace = views.WindowPlace;
/// Which of the app's windows: `.main` (`App.run`'s) or one `App.openWindow` opened.
pub const WindowId = views.WindowId;
/// Holds a window's place and its dragged dividers for the app to save once
/// they rest (`noteWindow`, `notePanes`, `due`, `flush` as the loop ends, `restore`).
pub const WindowMemory = views.WindowMemory;
/// A vertical group of radio buttons.
pub const RadioGroup = views.RadioGroup;
/// A settings form in columns: labels right-aligned in one column, sections divided.
pub const Form = views.Form;
/// A group of a `Form`'s rows.
pub const Section = views.Section;
/// A `Form` row: a label in the form's label column, its controls beside it.
pub const LabeledContent = views.LabeledContent;
/// An app's settings: a toolbar of tabs over the selected page.
pub const Settings = views.Settings;
/// The order a column is sorted in (`.forward`, `.reverse`), as SwiftUI's `SortOrder`.
pub const SortOrder = views.SortOrder;
/// A `Table`'s sort column and order.
pub const SortColumn = views.SortColumn;
/// One column of a `Table`.
pub const TableColumn = views.TableColumn;
/// What a `Table` selects: nothing, rows or a cell.
pub const TableSelectionMode = views.TableSelectionMode;
/// A `Table` cell, by position.
pub const TableCell = views.TableCell;
/// A ⇧-range of a `Table`'s rows, by position.
pub const TableSpan = views.TableSpan;
/// A `Table`'s row IDs, type-erased.
pub const TableIdSource = views.TableIdSource;
/// What a `Table` keeps between frames (`handleKey`, `invalidate`, the selection).
pub const TableState = views.TableState;
/// How a `Table` lays out, selects, sorts and draws its header.
pub const TableOptions = views.TableOptions;
/// How a `Table` lays its rows out: `.scrolling` or `.fitted`.
pub const TableLayout = views.TableLayout;
/// A `Table`'s context over rows of text, and the cell function that reads them.
pub const TableRows = views.TableRows;
/// A table: a header over rows built while in view (or laid inline), with sortable, resizable columns and selection.
pub const Table = views.Table;
/// The colors a `SelectableRow`'s content is drawn in (`selectionText`).
pub const SelectableRowStyle = views.SelectableRowStyle;
/// A list row showing its selection and whether its list has the focus.
pub const SelectableRow = views.SelectableRow;
/// A `SelectableRow` for a dense list: 22pt (a file tree, a sidebar).
pub const SelectableCompactRow = views.SelectableCompactRow;
/// A `SelectableRow` of an icon, a title and a trailing value (`LabeledContent`).
pub const SelectableLabeledRow = views.SelectableLabeledRow;
/// The press-then-drag `ReorderState` and `SwapState` share (their `drag` field): `pressed`, `dragging`, `travel`.
pub const DragTracker = views.DragTracker;
/// A finished reorder: `from`, `to` (`apply` makes it on a slice).
pub const ReorderMove = views.ReorderMove;
/// What a list of `ReorderableRow`s drags: `ReorderState.init()`, `dropIndex`, `isDragging`, `takeMove`, `cancel`.
pub const ReorderState = views.ReorderState;
/// A list row dragged up or down to reorder its list: `ReorderableRow(content, &state, index, count, row_height)`.
pub const ReorderableRow = views.ReorderableRow;
/// What a `.draggable` view carries and a `.dropDestination` takes, after SwiftUI's `Transferable`: `index`, `kind`, `takes_any` (a folder any kind drops into).
pub const Transferable = views.Transferable;
/// A finished swap: `from` (the cell dragged), `to` (the cell it was dropped on).
pub const SwapMove = views.SwapMove;
/// What a set of `.draggable` views drags: `SwapState.init()`, `isActive`, `isDragging`, `isTarget`, `offset`, `takeMove`, `cancel`.
pub const SwapState = views.SwapState;
/// One node of an outline, in pre-order: `key` (a stable name, a path), `depth`, `has_children`.
pub const OutlineNode = views.OutlineNode;
/// What a list of `OutlineRow`s folds: `OutlineState.init(allocator, expanded)`, `isExpanded`, `toggle`, `setExpanded`, `expandAll`, `collapseAll`, `reset`, `visible(allocator, nodes)`, `shownNode(nodes, index)`, `parent(nodes, index)`.
pub const OutlineState = views.OutlineState;
/// One row of an outline, after SwiftUI's `OutlineGroup`: `OutlineRow(depth, expandable, expanded, tint, on_toggle, content)`.
pub const OutlineRow = views.OutlineRow;
/// A pane's title block: a title, a one-line description, an accessory.
pub const PaneHeader = views.PaneHeader;
/// A settings row: a label and its description, a control at the far edge.
pub const SettingRow = views.SettingRow;

// -----------------------------------------------------------------------------
// Text editing

/// One styled run of a `RichText`.
pub const Span = views.Span;
/// A run of a text's bytes, as `HighlightedText` marks them.
pub const TextRange = views.TextRange;
/// A laid-out piece of one span on one line of a rich paragraph.
pub const RichRun = views.RichRun;
/// One laid-out line of a rich paragraph.
pub const RichLine = views.RichLine;
/// A laid-out rich paragraph (`RichLayout.layOut` makes one).
pub const RichLayout = views.RichLayout;
/// The faces a rich paragraph's spans are measured and drawn in.
pub const RichFaces = views.RichFaces;
/// A text field's buffer, caret and selection.
pub const TextFieldState = views.TextFieldState;
/// Text made safe to draw: each invalid UTF-8 byte becomes U+FFFD.
pub const DisplayText = views.DisplayText;
/// Line and column geometry over a UTF-8 buffer.
pub const TextLines = views.TextLines;
/// Tab-aware widths of edited text (caret, selection, click).
pub const EditorMetrics = views.EditorMetrics;
/// A text field's undo and redo steps.
pub const TextHistory = views.TextHistory;
/// What a recorded edit was, which decides whether it joins the undo step before it.
pub const TextEditKind = views.TextEditKind;
/// One recorded edit's removed and inserted bytes.
pub const TextEdit = views.TextEdit;
/// One undo step's edits.
pub const TextEditGroup = views.TextEditGroup;
/// An edit as a field reports it to its history.
pub const TextEditRecord = views.TextEditRecord;
/// How an editor indents: tabs or spaces, and a level's width.
pub const TextIndentation = views.TextIndentation;
/// What Tab inserts: spaces or a tab character.
pub const IndentationStyle = views.IndentationStyle;
/// How a document's lines end on disk: LF or CRLF.
pub const LineEnding = views.LineEnding;
/// Plain-text search over a buffer.
pub const TextSearch = views.TextSearch;
/// How a text search matches: case, and where against the words around it.
pub const TextSearchOptions = views.TextSearchOptions;
/// Where a search's match must stand against the words around it.
pub const TextMatch = views.TextMatch;

// -----------------------------------------------------------------------------
// Window

/// What a press in a window does for the window manager (pure; `WindowHitTest` maps it to SDL).
pub const WindowHit = views.WindowHit;
/// The window state a `WindowHit` is found from.
pub const WindowHitArea = views.WindowHitArea;
/// Escaped values for a freedesktop desktop entry (`.desktop`).
pub const DesktopEntry = views.DesktopEntry;
/// What `WindowButtons` do: minimize, maximize or restore, close.
pub const WindowActions = views.WindowActions;
/// A `TitleBar`'s height, in points.
pub const title_bar_height = window.title_bar_height;
/// Which platform's window buttons `WindowButtons` draws.
pub const WindowButtonStyle = window.WindowButtonStyle;
/// An app-drawn title bar: leading content, a centered middle, trailing content.
pub const TitleBar = window.TitleBar;
/// Minimize, maximize or restore, and close, in the platform's look.
pub const WindowButtons = window.WindowButtons;

// -----------------------------------------------------------------------------
// App runtime (the SDL runtime's app-facing types; `void` in the core build,
// but `App`, whose statics both builds have)

/// The running app, after AppKit's `NSApplication`. In both builds its
/// statics are what app code asks of the loop and its clock
/// (`App.timestamp()`, `App.setWindowsNeedUpdate(ms)`, `App.postEvent()`,
/// `App.waker(Hook)`, `App.setFrameRateLimit(n)`, `App.isRunning()`,
/// `App.accessibilityReduceMotion()`, and for tests `App.setTimestamp(ms)`,
/// `App.frameDueIn(now)`, `App.nextEvent()` and
/// `App.setAccessibilityReduceMotion(on)`);
/// in the app build `App.shared()` is NSApp: the windows (`mainWindow`,
/// `keyWindow`, `windows`, `openWindow`), `terminate`, handlers and `run`.
pub const App = if (config.with_sdl) sdl.App else app.AppRuntime;
/// One of the app's windows, as AppKit's `NSWindow`: `App.shared().mainWindow()`, `keyWindow()`, `windows()`, `openWindow(...)` hand them out (app build only).
pub const Window = if (config.with_sdl) sdl.window.Window else void;
/// How `App.run` opens the window and renders (app build only).
pub const AppConfig = if (config.with_sdl) sdl.AppConfig else void;
/// Why the runtime could not start (app build only).
pub const AppError = if (config.with_sdl) sdl.AppError else void;
/// One running copy of an app: an OS file lock, and bringing the running copy forward (app build only).
pub const AppInstance = if (config.with_sdl) sdl.AppInstance else void;
/// What `AppInstance.claim` found (app build only).
pub const AppInstanceClaim = if (config.with_sdl) sdl.AppInstanceClaim else void;
/// A window or tray icon as RGBA8 pixels (app build only).
pub const WindowIcon = if (config.with_sdl) sdl.window.WindowIcon else void;
/// The main window's position and size, in points (app build only).
pub const WindowFrame = if (config.with_sdl) sdl.window.WindowFrame else void;
/// A main-window mouse event in points, as `App.mousePublisher` sees it (app build only).
pub const MouseEvent = if (config.with_sdl) sdl.MouseEvent else void;
/// What a `MouseEvent` reports: a press, a release, a move or a wheel turn (app build only).
pub const MouseEventKind = if (config.with_sdl) sdl.MouseEventKind else void;
/// A key going down in the main window, as `App.keyPublisher` sends it; `reply.handle()` consumes it (app build only).
pub const KeyDownEvent = if (config.with_sdl) sdl.KeyDownEvent else void;
/// A key coming up in the main window, as `App.keyUpPublisher` sends it (app build only).
pub const KeyUpEvent = if (config.with_sdl) sdl.KeyUpEvent else void;
/// Text typed into the main window, as `App.textPublisher` sends it; `reply.handle()` consumes it (app build only).
pub const TextInputEvent = if (config.with_sdl) sdl.TextInputEvent else void;
/// A main-window mouse event, as `App.mousePublisher` sends it; `reply.handle()` consumes it (app build only).
pub const MouseInputEvent = if (config.with_sdl) sdl.MouseInputEvent else void;
/// A quit asked for, as `App.quitPublisher` sends it; `cancel()` keeps the loop running (app build only).
pub const QuitRequest = if (config.with_sdl) sdl.QuitRequest else void;
/// The answer an event asks of whoever hears it (`handle`, `isHandled`), carried in a key, text, mouse or quit event.
pub const EventReply = events.EventReply;
/// A stream of events that ask for an answer (`ask`, `publisher`).
pub const ReplySubject = events.ReplySubject;
/// The OS light/dark preference (app build only).
pub const SystemTheme = if (config.with_sdl) sdl.backends.SystemTheme else void;
/// The popover window a status-item click opens (app build only).
pub const PopoverWindow = if (config.with_sdl) sdl.window.PopoverWindow else void;
/// How `App.openWindow` opens a window at run time, and its handlers (app build only).
pub const WindowSpecification = if (config.with_sdl) sdl.window.WindowSpecification else void;
/// What the popover window shows and how big it is (app build only).
pub const PopoverWindowSpecification = if (config.with_sdl) sdl.window.PopoverWindowSpecification else void;
/// Shows a local file in the system's file manager (app build only).
pub const FileManager = if (config.with_sdl) sdl.backends.FileManager else void;
/// A system-tray icon with an OS-drawn menu (app build only).
pub const MenuBarExtra = if (config.with_sdl) sdl.window.MenuBarExtra else void;
/// A `MenuBarExtra` menu or submenu (app build only).
pub const MenuBarExtraMenu = if (config.with_sdl) sdl.window.MenuBarExtraMenu else void;
/// One `MenuBarExtra` menu entry (app build only).
pub const MenuBarExtraEntry = if (config.with_sdl) sdl.window.MenuBarExtraEntry else void;
/// A plain status icon whose click runs a callback, no menu (app build only).
pub const StatusItem = if (config.with_sdl) sdl.window.StatusItem else void;
/// The Linux freedesktop entry for the running executable (app build only).
pub const DesktopInstall = if (config.with_sdl) sdl.linux.DesktopInstall else void;
/// This OS's keychain for `Keychain`: the loop installs it, and `install()` before `App.run` lets an app read a key sooner (app build only).
pub const SystemKeychainBackend = if (config.with_sdl) sdl.backends.SystemKeychainBackend else void;
/// The SDL_GPU backend (app build only).
pub const Gpu = if (config.with_sdl) sdl.gpu.Gpu else void;

// -----------------------------------------------------------------------------
// Chat

/// Where the thing a `StatusMark` stands for is.
pub const StatusMarkState = views.StatusMarkState;
/// A round mark for a row's state.
pub const StatusMark = views.StatusMark;
/// A header that folds content away, like SwiftUI's `DisclosureGroup`.
pub const DisclosureGroup = views.DisclosureGroup;
/// A `DisclosureGroup` with an accessory at its header row's trailing edge.
pub const DisclosureGroupAccessory = views.DisclosureGroupAccessory;
/// A small capsule: a mode, a model, an attachment.
pub const Chip = views.Chip;
/// Preformatted text on a tinted panel.
pub const CodeBlock = views.CodeBlock;
/// A quoted block behind a bar.
pub const Quote = views.Quote;
/// A message bubble.
pub const Bubble = views.Bubble;
/// Who wrote a `ChatMessage`: the person, the assistant, or the app's own note.
pub const ChatRole = components.chat.ChatRole;
/// One block of a `ChatMessage`: prose, code or a quote.
pub const ChatBlock = components.chat.ChatBlock;
/// One message of a `ChatTranscript`: its role and its blocks.
pub const ChatMessage = components.chat.ChatMessage;
/// What a `ChatTranscript` shows besides its messages (`busy`).
pub const ChatTranscriptOptions = components.chat.ChatTranscriptOptions;
/// One message's measured height, and the content it was measured for.
pub const ChatMeasure = components.chat.ChatMeasure;
/// A `ChatTranscript`'s scroll position and measures; app-owned.
pub const ChatTranscriptState = components.chat.ChatTranscriptState;
/// A chat transcript: bubbles at either side, scrolling itself and keeping the newest message in sight, building only the messages in view.
pub const ChatTranscript = components.chat.ChatTranscript;

// -----------------------------------------------------------------------------
// Virtual lists and diffs

/// A callback that takes a row index (`init` wraps a method, `bind` fixes the index).
pub const IndexCallback = views.IndexCallback;
/// The rows a `VirtualList` builds (`visible` says which are in view).
pub const RowRange = views.RowRange;
/// The height of one diff row, in points.
pub const diff_row_height = components.diff.diff_row_height;
/// What a `DiffLine` is.
pub const DiffLineKind = components.diff.DiffLineKind;
/// One row of a `DiffView` (`hunkCount`, `hunkRow` and `revealHunk` work on a diff; `wrap` and `wrapColumns` wrap one to a width, `anchorAt` and `offsetAt` keep a scroll position across a re-wrap).
pub const DiffLine = components.diff.DiffLine;
/// Where a scroll offset over a diff's rows falls, kept across a re-wrap (`DiffLine.anchorAt`, `DiffLine.offsetAt`).
pub const DiffAnchor = components.diff.DiffAnchor;
/// How a `DiffView` lays out a row (text size, cells, tabs, gutter), shared with `DiffLine.wrap`.
pub const DiffLayout = components.diff.DiffLayout;
/// A diff row's measures in the monospaced face and size the app chose (`current`, `forFace`).
pub const DiffMetrics = components.diff.DiffMetrics;
/// A list that builds only the rows in view.
pub const VirtualList = views.VirtualList;
/// How a `VirtualList` selects: `.selection` (a row's ID), `.id_fn`, `.on_activate` (Return); the list then takes the keyboard.
pub const VirtualListOptions = views.VirtualListOptions;
/// How a `List` selects and draws (SwiftUI's `List(selection:)`): `.selection` (a row's `.id`, else its position), `.selections`, `.on_activate`, `.outline`, `.style`.
pub const ListOptions = views.ListOptions;
/// The outline a `List` folds (SwiftUI's `List(_:children:selection:)`): `.state`, `.nodes`; rows `.id(node index)`.
pub const ListOutline = views.ListOutline;
/// The rows a `List` or `VirtualList` selects several of (`.selections`): `init`, `contains`, `select`, `toggle`, `selectRun`, `clear`, `on_change`.
pub const ListSelection = views.ListSelection;
/// A `VirtualList` that also scrolls sideways, as wide as its widest row.
pub const VirtualListBoth = views.VirtualListBoth;
/// A grid of items along a timeline, a row each, as a television guide lays out channels and programmes; only what is in view is built.
pub const TimeGrid = components.timegrid.TimeGrid;
/// What a `TimeGrid` draws: `.items`, `.label`, `.block`, `.empty`, `.tick`, `.corner`, `.now`, `.on_select`, `.on_activate`.
pub const TimeGridOptions = components.timegrid.TimeGridOptions;
/// A `TimeGrid`'s scroll, timeline, measures and cursor, app-owned: `setTimeline`, `setRows`, `setMetrics`, `select`, `moveItem`, `moveRow`, `movePage`, `jumpTo`, `reveal`, `visibleSpan`, `visibleRows`.
pub const TimeGridState = components.timegrid.TimeGridState;
/// How large a `TimeGrid` draws: row height, column width, ruler height, points a minute, tick and step minutes; `scaled`.
pub const TimeGridMetrics = components.timegrid.TimeGridMetrics;
/// A span of time `[start, stop)`, an item of a `TimeGrid` row: `contains`, `overlaps`.
pub const TimeGridSpan = components.timegrid.TimeGridSpan;
/// A unified diff over a `VirtualList`.
pub const DiffView = components.diff.DiffView;
/// A `DiffView` whose lines can be selected and copied (`DiffSelection`).
pub const SelectableDiffView = components.diff.SelectableDiffView;
/// A `SelectableDiffView` with links on every hunk header, pinned to the pane's right edge (`HunkAction`).
pub const SelectableDiffViewWithActions = components.diff.SelectableDiffViewWithActions;
/// A link on a `SelectableDiffViewWithActions`' hunk headers, called with its hunk's index.
pub const HunkAction = components.diff.HunkAction;
/// A `SelectableDiffViewWithActions` with runs of rows outlined, each with a label chip (`DiffBlock`).
pub const SelectableDiffViewWithBlocks = components.diff.SelectableDiffViewWithBlocks;
/// A run of a diff's rows a `SelectableDiffViewWithBlocks` outlines (`at` finds a row's, `wrap` follows `DiffLine.wrap`).
pub const DiffBlock = components.diff.DiffBlock;
/// The lines selected in a `SelectableDiffView`, kept by the app beside the diff's `ScrollState`.
pub const DiffSelection = components.diff.DiffSelection;
/// A `SelectableDiffViewWithActions` with a find bar and its matches marked (`DiffFindState`).
pub const FindableDiffView = components.diff.FindableDiffView;
/// A diff's find, kept by the app beside the diff's `ScrollState`: the query, the options, the matches and the current one.
pub const DiffFindState = components.diff.DiffFindState;
/// One match of a diff find: a row and a byte range of its text.
pub const DiffMatch = components.diff.DiffMatch;

// -----------------------------------------------------------------------------
// Split views

/// Where a split view's divider sits.
pub const SplitState = views.SplitState;
/// Two panes side by side, like SwiftUI's `HSplitView`.
pub const HSplitView = views.HSplitView;
/// Two panes stacked, like SwiftUI's `VSplitView`.
pub const VSplitView = views.VSplitView;

// -----------------------------------------------------------------------------
// Hover popover

/// Which row of a list the pointer rests on, and since when (a `HoverPopover`'s delay).
pub const HoverState = views.HoverState;
/// A view's details in a popover once the pointer rests on it.
pub const HoverPopover = views.HoverPopover;

// -----------------------------------------------------------------------------
// Menu bar

/// The SDL3 keycodes and modifier bits ziggui's key handlers pass, mirrored so key handling stays headless.
pub const SdlKey = views.SdlKey;
/// One entry of a `MenuBarMenu`.
pub const MenuBarItem = views.MenuBarItem;
/// One menu of a `MenuBar`: a title and its entries (`fold` makes the narrow bar's `☰`).
pub const MenuBarMenu = views.MenuBarMenu;
/// How a `MenuBar` is drawn (the titles' color on a colored title bar).
pub const MenuBarOptions = views.MenuBarOptions;
/// A menu bar's menus, every one and folded into one `☰`, picked by width (`MenuBarState.shown`).
pub const MenuBarMenus = views.MenuBarMenus;
/// A key an open `MenuBar` reads (`fromKeycode` reads an SDL key event, `toKeycode` makes one).
pub const MenuBarKey = views.MenuBarKey;
/// A `MenuBar`'s state: the open menu, the highlighted entry, an Alt tap under way; takes the app's raw key and mouse events.
pub const MenuBarState = views.MenuBarState;
/// A `MenuBar`'s height, in points.
pub const menu_bar_height = views.menu_bar_height;
/// A menu bar drawn in the window, for systems without a global one.
pub const MenuBar = views.MenuBar;

// -----------------------------------------------------------------------------
// Status line

/// One `key action` pair of a `StatusLine`.
pub const KeyHint = window.KeyHint;
/// A `StatusLine`'s height, in points.
pub const status_line_height = window.status_line_height;
/// A window's status line: the keys that work now, as `key action` pairs.
pub const StatusLine = window.StatusLine;

// -----------------------------------------------------------------------------
// Forms

/// One row of a `KeyValueEditor`: its name and value fields, on the heap.
pub const KeyValueRow = components.keyvalue.KeyValueRow;
/// What a `KeyValueEditor` edits: name/value rows (`setPairs`, `pairs`, `add`, `remove`, `count`).
pub const KeyValueState = components.keyvalue.KeyValueState;
/// An editor of name/value rows with an Add button.
pub const KeyValueEditor = components.keyvalue.KeyValueEditor;
/// What a `TokenField` edits: the tokens and their input (`setTokens`, `tokens`, `commit`, `remove`).
pub const TokenFieldState = views.TokenFieldState;
/// A field of short tokens: capsules, then an input that commits on Enter.
pub const TokenField = views.TokenField;
/// What a `FileNode` is: a folder or a file.
pub const FileNodeKind = views.FileNodeKind;
/// One entry of a `FileBrowser`'s folder.
pub const FileNode = views.FileNode;
/// What a `FileBrowser` picks: a path and what it is.
pub const FilePick = views.FilePick;
/// What a `FileBrowser` shows (`open`, `up`, `enter`, `move`, `select`, `pickAlloc`).
pub const FileBrowserState = views.FileBrowserState;
/// A local file and folder picker drawn in the window.
pub const FileBrowser = views.FileBrowser;
/// A search field: a magnifying glass, the text, and a clear button.
pub const SearchField = views.SearchField;
/// Where a find stands: which match is current, of how many.
pub const FindCount = views.FindCount;
/// What a `FindBar`'s field, buttons and keys do (`handleKey`).
pub const FindActions = views.FindActions;
/// A find bar's replace row: its field and its buttons.
pub const FindReplace = views.FindReplace;
/// What a find's matches were found for: the source, its version, the query and the options.
pub const FindMatchesKey = views.FindMatchesKey;
/// A find's matches, kept until what was searched, the query or the options change.
pub const FindMatches = views.FindMatches;
/// How a highlighted line's plain text, marked ranges and current range are drawn.
pub const HighlightStyle = views.HighlightStyle;
/// A line with byte ranges marked, as preformatted spans (`HighlightedText`, a diff find's rows).
pub const HighlightSpans = views.HighlightSpans;
/// A text editor's find and replace, which `View.findNavigator` attaches.
pub const TextFindState = views.TextFindState;
/// A find bar: a search field, the count, and Previous, Next and Done.
pub const FindBar = views.FindBar;
/// A composed field's look: the raised ground, a strong hairline border, a 6pt corner.
pub const FieldChrome = views.FieldChrome;

// -----------------------------------------------------------------------------
// Media playback

/// Whether a player's item can play.
pub const PlayerStatus = views.PlayerStatus;
/// What a player is doing with time: paused, waiting, playing.
pub const PlayerTimeControl = views.PlayerTimeControl;
/// One sample of a player's state (`Player.observe`).
pub const PlayerObservation = views.PlayerObservation;
/// Audio or subtitles, for `Player.tracks` and `selectTrack`.
pub const PlayerTrackKind = views.PlayerTrackKind;
/// How a `Player` plays a live stream, where latency matters (`Player.setLiveOptions`).
pub const PlayerLiveOptions = views.PlayerLiveOptions;
/// One audio or subtitle track of a player's item.
pub const PlayerTrack = views.PlayerTrack;
/// A platform media player's operations, installed by the SDL runtime.
pub const PlayerBackend = views.PlayerBackend;
/// One picture a platform player hands to ziggui to draw, and its generation.
pub const PlayerFrame = views.PlayerFrame;
/// A media player modeled on `AVPlayer` (`replaceCurrentItem`, `play`, `seek`, `observe`, `tracks`).
pub const Player = views.Player;
/// A player's picture in the view tree.
pub const VideoPlayer = views.VideoPlayer;
/// The standard controls over a `VideoPlayer`: full screen, volume, transport, scrubber.
pub const VideoPlayerControls = views.VideoPlayerControls;
/// What a `VideoPlayerControls` keeps across frames; app-owned.
pub const VideoPlayerControlsState = views.VideoPlayerControlsState;
/// The standard controls with the app's own among them.
pub const VideoPlayerControlsWith = views.VideoPlayerControlsWith;
/// The app's views the standard controls place among their own.
pub const VideoPlayerControlsAccessories = views.VideoPlayerControlsAccessories;
/// A button drawn as the standard controls' are.
pub const VideoPlayerControlButton = views.VideoPlayerControlButton;
/// A menu among the controls: a control button showing its items in a popover.
pub const VideoPlayerControlMenu = views.VideoPlayerControlMenu;
/// An audio player's controls in one bar, as a podcast player draws them.
pub const AudioPlayerControls = views.AudioPlayerControls;
/// What an `AudioPlayerControls` keeps across frames; app-owned.
pub const AudioPlayerControlsState = views.AudioPlayerControlsState;
/// What a capture session is doing.
pub const CaptureState = views.CaptureState;
/// One sample of a capture session (`CaptureSession.observe`).
pub const CaptureObservation = views.CaptureObservation;
/// A platform's capture operations, installed by the SDL runtime.
pub const CaptureBackend = views.CaptureBackend;
/// What a capture source captures: a camera or a device's screen.
pub const CaptureSourceKind = views.CaptureSourceKind;
/// What `CaptureSource.list` includes.
pub const CaptureSourceOptions = views.CaptureSourceOptions;
/// One camera or screen to capture (`list`, `named`).
pub const CaptureSource = views.CaptureSource;
/// How `CaptureSession.start` starts.
pub const CaptureStartOptions = views.CaptureStartOptions;
/// A live capture of one source, modeled on `AVCaptureSession` (`start`, `observe`, `setMuted`).
pub const CaptureSession = views.CaptureSession;
/// A capture session's live picture in the view tree.
pub const CapturePreview = views.CapturePreview;
/// What a platform web view reports about its page (`WebPage.update`).
pub const WebPageState = views.WebPageState;
/// A message a page posted to a bridge, borrowed for the call.
pub const WebPageMessage = views.WebPageMessage;
/// What `WebPage.onMessage` calls with each message.
pub const WebPageMessageCallback = views.WebPageMessageCallback;
/// What `WebPage.onOpenRequest` calls with an address the page asked to open in a new window.
pub const WebPageOpenCallback = views.WebPageOpenCallback;
/// Where a page's download stands.
pub const WebPageDownloadState = views.WebPageDownloadState;
/// One report on a page's download.
pub const WebPageDownload = views.WebPageDownload;
/// What `WebPage.onDownload` calls with each report.
pub const WebPageDownloadCallback = views.WebPageDownloadCallback;
/// A script's outcome: its value as JSON, or why it failed.
pub const WebPageScriptResult = views.WebPageScriptResult;
/// What `WebPage.evaluate` calls with the script's result.
pub const WebPageScriptCallback = views.WebPageScriptCallback;
/// A picture of a page as it shows (PNG), or why there is none.
pub const WebPageSnapshot = views.WebPageSnapshot;
/// What `WebPage.snapshot` calls with the picture.
pub const WebPageSnapshotCallback = views.WebPageSnapshotCallback;
/// A web page modeled on SwiftUI's `WebPage` (`load`, navigation, bridges, `onChange`).
pub const WebPage = views.WebPage;
/// A platform web view's operations, installed by the SDL runtime.
pub const WebPageBackend = views.WebPageBackend;
/// A web page's view in the view tree.
pub const WebView = views.WebView;
/// A platform view the app owns, placed where layout puts it.
pub const NativeView = views.NativeView;
/// One device sound can play through (`AudioOutputs.list`, `Player.setAudioOutput`).
pub const AudioOutput = views.AudioOutput;
/// A platform's audio device listing, installed by the SDL runtime.
pub const AudioOutputBackend = views.AudioOutputBackend;
/// The system's audio outputs, through the installed backend.
pub const AudioOutputs = views.AudioOutputs;
/// Builds the list an audio output backend returns: strings copied, each id once.
pub const AudioOutputCollector = views.AudioOutputCollector;
/// What `AudioClip.decodeWav` refuses, and allocation failure.
pub const AudioClipError = views.AudioClipError;
/// What a WAV file's header says of its sound (`AudioClip.inspectWav`).
pub const AudioClipInfo = views.AudioClipInfo;
/// A mono 16-bit sound in memory, read from and written to WAV bytes (`AudioRecorder`, `AudioClipPlayer`).
pub const AudioClip = views.AudioClip;
/// Which way sound goes through an audio device: recording or playback.
pub const AudioDirection = views.AudioDirection;
/// One device the recorder or the clip player can open (`AudioDevices.list`).
pub const AudioDevice = views.AudioDevice;
/// The platform's audio streams, installed by the SDL runtime.
pub const AudioDeviceBackend = views.AudioDeviceBackend;
/// The installed audio device backend, and its device lists.
pub const AudioDevices = views.AudioDevices;
/// What an `AudioRecorder` is doing: idle, recording or paused.
pub const AudioRecorderStatus = views.AudioRecorderStatus;
/// A microphone recorder modeled on `AVAudioRecorder`, apart from any `Player`.
pub const AudioRecorder = views.AudioRecorder;
/// A live microphone feed, read as it arrives (talk-back, calls), apart from any `Player`.
pub const AudioInput = views.AudioInput;
/// Where a microphone's samples go as the audio thread hears them (`AudioInput.installTap`).
pub const AudioInputTap = views.AudioInputTap;
/// Plays an `AudioClip`, modeled on `AVAudioPlayer`, apart from any `Player`.
pub const AudioClipPlayer = views.AudioClipPlayer;
/// One fake stream of `TestAudioDevices`.
pub const TestAudioStream = views.TestAudioStream;
/// A fake audio device backend for tests.
pub const TestAudioDevices = views.TestAudioDevices;
/// How the window's frames are drawn: GPU, software, or not yet known.
pub const GraphicsRenderer = views.GraphicsRenderer;
/// One reading of the system (`SystemInfo.report`).
pub const SystemReport = views.SystemReport;
/// The system facts the runtime notes, and the report over them.
pub const SystemInfo = views.SystemInfo;
/// A `SystemReport` as a columned form, an app's "System Info" sheet.
pub const SystemInfoView = components.systeminfo.SystemInfoView;
/// How the window draws and the media player, as a columned form.
pub const VideoInfoView = components.systeminfo.VideoInfoView;
/// The audio output in use and the devices, as a columned form.
pub const AudioInfoView = components.systeminfo.AudioInfoView;
/// What the owner must prove: biometrics, or biometrics else the login password (`LAPolicy`).
pub const AuthenticationPolicy = views.AuthenticationPolicy;
/// The biometry a device has: none, Touch ID, Face ID, Optic ID (`LABiometryType`).
pub const BiometryType = views.BiometryType;
/// Whether a policy can be evaluated now, or why not.
pub const AuthenticationAvailability = views.AuthenticationAvailability;
/// Why an evaluation did not succeed (`LAError`).
pub const AuthenticationFailure = views.AuthenticationFailure;
/// How an evaluation ended: succeeded, or failed and why.
pub const AuthenticationResult = views.AuthenticationResult;
/// The platform's device-owner authentication, installed by the runtime.
pub const AuthenticationBackend = views.AuthenticationBackend;
/// Where an `AuthenticationContext`'s evaluation stands.
pub const AuthenticationStatus = views.AuthenticationStatus;
/// Device-owner authentication (Touch ID) modeled on `LAContext`, app-owned and polled.
pub const AuthenticationContext = views.AuthenticationContext;
/// A fake authentication backend for tests.
pub const TestAuthentication = views.TestAuthentication;
/// A file dialog's filter: a label and its extensions (`.{ .name = "Images", .pattern = "png;gif" }`).
pub const FileFilter = views.FileFilter;
/// Which panel a `FileDialogRequest` asks for: open a file, choose a folder, save a file.
pub const FileDialogKind = views.FileDialogKind;
/// One panel as `FileDialog` hands it to the backend.
pub const FileDialogRequest = views.FileDialogRequest;
/// The platform's open and save panels, installed by the SDL runtime.
pub const FileDialogBackend = views.FileDialogBackend;
/// What an open panel offers (filters, macOS content types) and the folder it opens in (`FileDialog.open`).
pub const FileDialogOptions = views.FileDialogOptions;
/// What a save panel offers, the folder it opens in and the name it starts with (`FileDialog.save`).
pub const FileSaveOptions = views.FileSaveOptions;
/// What a finished `FileDialog` returned.
pub const FileDialogResult = views.FileDialogResult;
/// The system's open and save panels, one at a time, each outcome sent on the UI thread by `resultsPublisher()` (none shown headless).
pub const FileDialog = views.FileDialog;
/// A fake file dialog backend for tests.
pub const TestFileDialog = views.TestFileDialog;
/// The platform's clipboard and URL handler, installed by the SDL runtime.
pub const ClipboardBackend = views.ClipboardBackend;
/// The system clipboard and the OS URL handler (empty and closed headless).
pub const Clipboard = views.Clipboard;
/// A fake clipboard backend for tests.
pub const TestClipboard = views.TestClipboard;
/// The platform's time zone and clock style, installed by the SDL runtime.
pub const TimeZoneBackend = views.TimeZoneBackend;
/// The device's time zone, after Foundation's `TimeZone.current` (UTC on a 24-hour clock headless): `secondsFromGmt`, `components`, `startOfDay`, `uses24HourClock`, `shortTime` ("9:30pm" or "21:30").
pub const TimeZone = views.TimeZone;
/// A moment as a calendar and a clock show it, after Foundation's `DateComponents`: year, month, day, weekday, hour, minute, `day_number`.
pub const DateComponents = views.DateComponents;
/// The platform's keychain (generic-password items by service and account), installed by the SDL runtime.
pub const KeychainBackend = views.KeychainBackend;
/// One service's secrets in the system keychain: read one only after `AuthenticationContext` succeeds (none kept headless).
pub const Keychain = views.Keychain;
/// A fake keychain backend for tests, held in memory, never the system's.
pub const TestKeychain = views.TestKeychain;
/// Whether the app may show notifications.
pub const UserNotificationAuthorization = views.UserNotificationAuthorization;
/// One button on a notification.
pub const UserNotificationAction = views.UserNotificationAction;
/// A notification to show.
pub const UserNotification = views.UserNotification;
/// The platform's notification banners, installed by the SDL runtime.
pub const UserNotificationBackend = views.UserNotificationBackend;
/// A click on a notification or one of its buttons.
pub const UserNotificationResponse = views.UserNotificationResponse;
/// The system's notification banners (UserNotifications, freedesktop, the notification area), and the clicks on them (none shown headless).
pub const UserNotifications = views.UserNotifications;
/// A fake notifications backend for tests, never the system's.
pub const TestUserNotifications = views.TestUserNotifications;
/// Whether an app lets the screensaver and sleep come while it is open (both, by default): the value it saves.
pub const PowerSettings = views.PowerSettings;
/// The platform's power assertions, installed by the SDL runtime.
pub const PowerAssertionBackend = views.PowerAssertionBackend;
/// The screensaver and sleep the app keeps away (IOKit's assertions, Windows' execution state, the freedesktop screensaver and inhibit portal; nothing held headless).
pub const PowerAssertions = views.PowerAssertions;

// -----------------------------------------------------------------------------
// Markdown (`void` unless the build asks for it: `has_markdown`)

/// The zigmarkgfm library `MarkdownDocument` parses with: an app reaches it
/// here so the build holds one copy (empty without Markdown).
pub const zigmarkgfm = if (config.with_markdown) markdown.zigmarkgfm else struct {};
/// A Markdown text parsed once (GitHub Flavored Markdown) into the blocks a `MarkdownView` draws.
pub const MarkdownDocument = if (config.with_markdown) markdown.MarkdownDocument else void;
/// One block of a `MarkdownDocument`: paragraph, heading, code, quote, list, rule or table.
pub const MarkdownBlock = if (config.with_markdown) markdown.MarkdownBlock else void;
/// A run of Markdown inline text in one style (bold, italic, code, struck, a link).
pub const MarkdownInline = if (config.with_markdown) markdown.MarkdownInline else void;
/// Reads inline-only Markdown into `MarkdownInline` runs, as Apple's `AttributedString(markdown:)` with `.inlineOnlyPreservingWhitespace`.
pub const MarkdownInlineParser = if (config.with_markdown) markdown.MarkdownInlineParser else void;
/// `MarkdownInline` runs as the `RichText` spans `MarkdownView` draws prose with.
pub const MarkdownInlineSpans = if (config.with_markdown) markdown.MarkdownInlineSpans else void;
/// `MarkdownInline` runs drawn as one wrapping paragraph, as SwiftUI's `Text` draws Markdown: unlike `MarkdownView`'s prose, inline code at the text's own size on no fill and links not underlined.
pub const MarkdownInlineText = if (config.with_markdown) markdown.MarkdownInlineText else void;
/// One item of a Markdown list: its marker and its blocks.
pub const MarkdownItem = if (config.with_markdown) markdown.MarkdownItem else void;
/// A Markdown heading: its level and its runs.
pub const MarkdownHeading = if (config.with_markdown) markdown.MarkdownHeading else void;
/// A Markdown table: its rows of cells as inline runs, how many are headers, and how each column aligns.
pub const MarkdownTable = if (config.with_markdown) markdown.MarkdownTable else void;
/// A parsed `MarkdownDocument` drawn as views: headings, wrapped selectable prose, code, quotes, lists, tables on a `Grid`.
pub const MarkdownView = if (config.with_markdown) markdown.MarkdownView else void;
/// `MarkdownView` with options (`MarkdownViewOptions`): a paragraph of images drawn from the app's `MarkdownImageSource`.
pub const MarkdownViewWith = if (config.with_markdown) markdown.MarkdownViewWith else void;
/// How a `MarkdownViewWith` draws a document's images: their source and the widest they draw.
pub const MarkdownViewOptions = if (config.with_markdown) markdown.MarkdownViewOptions else void;
/// Where a `MarkdownViewWith` gets an image's pixels: the app's function, answering at once (pixels and their scale, or null while it loads).
pub const MarkdownImageSource = if (config.with_markdown) markdown.MarkdownImageSource else void;
/// An image's pixels as a `MarkdownImageSource` answers them, with their scale (pixels per point: 2 for a @2x image).
pub const MarkdownImagePixels = if (config.with_markdown) markdown.MarkdownImagePixels else void;
/// An image in a Markdown paragraph of images alone: its address, its description and the link it sits in.
pub const MarkdownImage = if (config.with_markdown) markdown.MarkdownImage else void;

// -----------------------------------------------------------------------------
// Terminal (`void` unless the build asks for it: `has_terminal`)

/// The zigtty library `TerminalView` draws (`Pty`, `PtySession`, `VtScreen`):
/// an app reaches it here so its types are the view's (empty without the terminal).
pub const zigtty = if (config.with_terminal) terminal.zigtty else struct {};
/// A character grid painted by a terminal byte stream: what `TerminalView` draws.
pub const VtScreen = if (config.with_terminal) terminal.zigtty.VtScreen else void;
/// A terminal pane drawing a `zigtty.VtScreen`, taking keys, typing, pastes and the mouse for its program.
pub const TerminalView = if (config.with_terminal) terminal.TerminalView else void;
/// What a `TerminalView` keeps between frames: its program's callbacks, font size, colours, scroll, selection.
pub const TerminalState = if (config.with_terminal) terminal.TerminalState else void;
/// The colours a terminal draws in: defaults, cursor, selection and the 16 ANSI colours.
pub const TerminalColors = if (config.with_terminal) terminal.TerminalColors else void;
/// Encodes key-downs and pastes as a VT program reads them.
pub const TerminalKeys = if (config.with_terminal) terminal.TerminalKeys else void;
/// The program's modes that change what a key sends.
pub const TerminalKeyModes = if (config.with_terminal) terminal.TerminalKeyModes else void;
/// Receives the bytes a terminal sends its program (the app writes them to its pseudo-terminal).
pub const TerminalInputCallback = if (config.with_terminal) terminal.TerminalInputCallback else void;
/// Told the columns and rows a terminal fits (the app resizes its pseudo-terminal and screen).
pub const TerminalResizeCallback = if (config.with_terminal) terminal.TerminalResizeCallback else void;
/// Where a terminal's cells fall, and how many fit.
pub const TerminalGrid = if (config.with_terminal) terminal.TerminalGrid else void;
/// The text selected in a terminal.
pub const TerminalSelection = if (config.with_terminal) terminal.TerminalSelection else void;
/// A cell of a terminal's history or rows.
pub const TerminalPosition = if (config.with_terminal) terminal.TerminalPosition else void;

// -----------------------------------------------------------------------------
// Testing

/// A headless frame for the view engine's unit tests.
pub const TestEnvironment = views.TestEnvironment;
/// Polls an app as its frame hook would, until its work is done or a condition holds (`settle`, `until`): its tests' and `--screenshot`'s wait.
pub const AppPoller = views.AppPoller;
/// How `AppPoller` polls: the budget, the wait, a final poll.
pub const AppPollerOptions = views.AppPollerOptions;
/// A headless window for the unit tests.
pub const TestWindow = views.TestWindow;
/// Two menus for the menu bar's unit tests, counting their choices.
pub const TestMenus = views.TestMenus;

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    // Nothing here does I/O to trace.
    _ = log;
}

test "version is parsed from the package manifest" {
    try std.testing.expect(version.major != 0 or version.minor != 0 or version.patch != 0);
}
