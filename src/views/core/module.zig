//! The view engine: the `View` value, its kinds and modifiers, callbacks,
//! the build scope, lowering to the layout tree, painting and rendering with
//! overlays, the frame clock, the menus and hints drawn over a frame, and the
//! test fixtures. Input is in `input/`, modifier values in `style/`.

const std = @import("std");
const log = std.log.scoped(.ziggui_core_module);
const renderer = @import("renderer");

// -----------------------------------------------------------------------------
// The view and what it carries

/// A node of the view tree (`kind` plus `modifiers`, with a fluent modifier API).
pub const View = @import("view.zig").View;
/// What a view is: one variant per kind of view.
pub const Kind = @import("kind.zig").Kind;
/// A `Text`'s payload.
pub const TextData = @import("kind.zig").TextData;
/// A `WrappedText`'s payload.
pub const WrappedTextData = @import("kind.zig").WrappedTextData;
/// A `RichText`'s payload.
pub const RichTextData = @import("kind.zig").RichTextData;
/// A `Spacer`'s payload.
pub const SpacerData = @import("kind.zig").SpacerData;
/// A shape's payload.
pub const ShapeData = @import("kind.zig").ShapeData;
/// A stack's payload.
pub const StackData = @import("kind.zig").StackData;
/// A button's payload.
pub const ButtonData = @import("kind.zig").ButtonData;
/// A switch's payload.
pub const ToggleData = @import("kind.zig").ToggleData;
/// A slider's payload.
pub const SliderData = @import("kind.zig").SliderData;
/// A stepper's payload.
pub const StepperData = @import("kind.zig").StepperData;
/// A progress bar's payload.
pub const ProgressData = @import("kind.zig").ProgressData;
/// An image's payload.
pub const ImageData = @import("kind.zig").ImageData;
/// A label's payload.
pub const LabelData = @import("kind.zig").LabelData;
/// An icon's payload.
pub const IconData = @import("kind.zig").IconData;
/// An icon button's payload.
pub const IconButtonData = @import("kind.zig").IconButtonData;
/// A fixed-offset scroll view's payload.
pub const ScrollData = @import("kind.zig").ScrollData;
/// A text field's payload.
pub const TextFieldData = @import("kind.zig").TextFieldData;
/// A text editor's payload.
pub const TextEditorData = @import("kind.zig").TextEditorData;
/// A state-driven scroll view's payload.
pub const ScrollStateData = @import("kind.zig").ScrollStateData;
/// A `GeometryReader`'s payload.
pub const GeometryData = @import("kind.zig").GeometryData;
/// A picker's payload.
pub const PickerData = @import("kind.zig").PickerData;
/// A `Canvas`'s payload.
pub const CanvasData = @import("kind.zig").CanvasData;
/// A `VideoPlayer`'s payload.
pub const VideoPlayerData = @import("kind.zig").VideoPlayerData;
/// A `NativeView`'s payload.
pub const NativeViewData = @import("kind.zig").NativeViewData;
/// A `SceneView`'s payload.
pub const SceneViewData = @import("kind.zig").SceneViewData;
/// The modifiers applied around a view's content.
pub const Modifiers = @import("modifiers.zig").Modifiers;
/// A `.sheet`/`.alert`/`.popover` modifier.
pub const OverlayModifier = @import("modifiers.zig").OverlayModifier;
/// The semantic appearance of a button (the theme layer's role).
pub const ButtonRole = renderer.Role;
/// The icon font's glyph names.
pub const IconName = renderer.Icon;
/// A read/write handle on a `State`.
pub const Binding = renderer.Binding;

// -----------------------------------------------------------------------------
// Callbacks

/// A tap handler (`init` wraps a method, `action` a function, `select` a selection).
pub const Callback = @import("callback.zig").Callback;
/// What `View.onHover` calls.
pub const HoverCallback = @import("hover_callback.zig").HoverCallback;
/// What `View.onDrag` calls.
pub const DragCallback = @import("drag_callback.zig").DragCallback;
/// A callback that takes a row index (`init` wraps a method, `bind` fixes the index).
pub const IndexCallback = @import("index_callback.zig").IndexCallback;
/// What `View.onKeyPress` calls with a key the focus chain hears.
pub const KeyPressCallback = @import("key_press_callback.zig").KeyPressCallback;
/// What `View.onMoveCommand` calls with an arrow the focus chain hears.
pub const MoveCommandCallback = @import("move_command_callback.zig").MoveCommandCallback;
/// A view's keyboard-focus modifiers, behind `Modifiers.focus`.
pub const FocusModifiers = @import("focus_modifiers.zig").FocusModifiers;

// -----------------------------------------------------------------------------
// Scroll bars

/// The overlay scrollbars a scroll view draws and drags.
pub const Scrollbar = @import("scrollbar.zig").Scrollbar;
/// A scrollbar thumb along one axis.
pub const Thumb = @import("scrollbar.zig").Thumb;

// -----------------------------------------------------------------------------
// The render context and what painting collects

/// What a frame is laid out and painted with.
pub const Context = @import("context.zig").Context;
/// Where the input sinks stood before clipped content painted.
pub const InputMarks = @import("context.zig").InputMarks;
/// A `VideoPlayer`'s frame registered while painting.
pub const VideoRegion = @import("video_region.zig").VideoRegion;
/// A `NativeView`'s frame registered while painting.
pub const NativeRegion = @import("native_region.zig").NativeRegion;
/// A popover, sheet or alert waiting to be drawn.
pub const OverlayRequest = @import("overlay_request.zig").OverlayRequest;
/// What a `Canvas` draws with (SwiftUI's `GraphicsContext`).
pub const GraphicsContext = @import("graphics_context.zig").GraphicsContext;
/// Markers a `Canvas` draws over a picture, and the hit test that finds one.
pub const CanvasMarkers = @import("canvas_markers.zig").CanvasMarkers;
/// The marks an app places on a picture: a segment's two clicks, a marker held under a drag.
pub const AnnotationState = @import("annotation_state.zig").AnnotationState;
/// A segment an `AnnotationState`'s two clicks made.
pub const AnnotationSegment = @import("annotation_state.zig").AnnotationSegment;
/// Which window's frame drew a view (`BuildScope.stamp`, `isLatest`).
pub const FrameStamp = @import("frame_stamp.zig").FrameStamp;
/// What a frame's views ask of their window's width (`BuildScope.requestWindowWidth`).
pub const WindowWidthRequest = @import("window_width_request.zig").WindowWidthRequest;

// -----------------------------------------------------------------------------
// Building, lowering, painting, rendering

/// The build arena, published theme, tokens, viewport, wrap cache and link handler (`BuildScope.shared()`).
pub const BuildScope = @import("build_scope.zig").BuildScope;
/// The theme colors composed constructors read at build time.
pub const BuildTokens = @import("build_tokens.zig").BuildTokens;
/// A cache of wrapped-text and rich-text layouts.
pub const WrapCache = @import("wrap_cache.zig").WrapCache;
/// Builds stack views from tuples or slices of children.
pub const StackBuilder = @import("stack_builder.zig").StackBuilder;
/// The built-in controls' geometry.
pub const ControlMetrics = @import("control_metrics.zig").ControlMetrics;
/// What a checkbox measures in one style (`ControlMetrics.checkbox`).
pub const CheckboxMeasures = @import("control_metrics.zig").CheckboxMeasures;
/// Lowers views to layout nodes.
pub const ViewLowering = @import("view_lowering.zig").ViewLowering;
/// Paints laid-out views.
pub const ViewPainter = @import("view_painter.zig").ViewPainter;
/// Paints the built-in controls.
pub const ControlPainter = @import("control_painter.zig").ControlPainter;
/// Paints the text views.
pub const TextViewPainter = @import("text_view_painter.zig").TextViewPainter;
/// Measures and renders view trees, drawing their overlays.
pub const ViewRenderer = @import("view_renderer.zig").ViewRenderer;
/// A body drawn to pixels with no window, and the pixels encoded as a BMP.
pub const Screenshot = @import("screenshot.zig").Screenshot;
/// What `Screenshot.render` draws: the size, the theme, the frames built first.
pub const ScreenshotOptions = @import("screenshot_options.zig").ScreenshotOptions;
/// A headless frame: fonts and caches, `build` (a view tree to draw commands, settled as a window would), `rasterize` (software); under `Screenshot.render`, and the gallery's `--gpu`.
pub const ScreenshotFrame = @import("screenshot_frame.zig").ScreenshotFrame;

// -----------------------------------------------------------------------------
// Time, and the menus and hints drawn over a frame

/// The app's millisecond clock and scrollbar fade timing (`FrameClock.shared()`).
pub const FrameClock = @import("frame_clock.zig").FrameClock;
/// The text-field context menu (`TextContextMenu.shared()`).
pub const TextContextMenu = @import("text_context_menu.zig").TextContextMenu;
/// The open menu of a menu-style `Picker`: one at a time, drawn over everything.
pub const PickerMenu = @import("picker_menu.zig").PickerMenu;
/// The hover hint a view's `.help(text)` shows (`HelpTip.shared()`).
pub const HelpTip = @import("help_tip.zig").HelpTip;
/// The clipboard the context menu copies to and pastes from.
pub const ClipboardOperations = @import("text_context_menu.zig").ClipboardOperations;

// -----------------------------------------------------------------------------
// From the views module

/// A text field's buffer, caret and selection (from the views module).
pub const TextFieldState = @import("../module.zig").TextFieldState;
/// An app's fonts: the interface's family and size, the monospaced family and size (from the views module).
pub const FontSettings = @import("../module.zig").FontSettings;
/// The system clipboard the context menu falls back to (from the views module).
pub const Clipboard = @import("../module.zig").Clipboard;
/// A fake clipboard backend for the context menu's tests (from the views module).
pub const TestClipboard = @import("../module.zig").TestClipboard;
/// Text made safe to draw (from the views module).
pub const DisplayText = @import("../module.zig").DisplayText;
/// One styled run of a `RichText` (from the views module).
pub const Span = @import("../module.zig").Span;
/// A laid-out piece of one span on one line (from the views module).
pub const RichRun = @import("../module.zig").RichRun;
/// One laid-out line of a rich paragraph (from the views module).
pub const RichLine = @import("../module.zig").RichLine;
/// A laid-out rich paragraph (from the views module).
pub const RichLayout = @import("../module.zig").RichLayout;
/// The faces a rich paragraph's spans are measured and drawn in (from the views module).
pub const RichFaces = @import("../module.zig").RichFaces;
/// Line and column geometry over a UTF-8 buffer (from the views module).
pub const TextLines = @import("../module.zig").TextLines;
/// Tab-aware widths of edited text (from the views module).
pub const EditorMetrics = @import("../module.zig").EditorMetrics;
/// A run of a text's bytes (from the views module), as a find marks its matches.
pub const TextRange = @import("../module.zig").TextRange;
/// A text editor's find and replace (from the views module), which `View.findNavigator` attaches.
pub const TextFindState = @import("../module.zig").TextFindState;
/// A media player modeled on `AVPlayer` (from the views module).
pub const Player = @import("../module.zig").Player;
/// One line of text (from the views module).
pub const Text = @import("../module.zig").Text;
/// Multi-line text, word-wrapped to its width (from the views module).
pub const WrappedText = @import("../module.zig").WrappedText;
/// A one-line text field (from the views module).
pub const TextField = @import("../module.zig").TextField;
/// Children side by side (from the views module).
pub const HStack = @import("../module.zig").HStack;
/// Children stacked vertically (from the views module).
pub const VStack = @import("../module.zig").VStack;
/// Flexible space in a stack (from the views module).
pub const Spacer = @import("../module.zig").Spacer;
/// A hairline across a stack (from the views module).
pub const Divider = @import("../module.zig").Divider;
/// A Lucide icon (from the views module).
pub const Icon = @import("../module.zig").Icon;
/// A view of no size (from the views module).
pub const Empty = @import("../module.zig").Empty;
/// A filled rectangle (from the views module).
pub const Rectangle = @import("../module.zig").Rectangle;
/// One node of the accessibility tree (from the views module).
pub const A11yNode = @import("../module.zig").A11yNode;
/// An accessibility role (from the views module).
pub const A11yRole = @import("../module.zig").A11yRole;
/// A view's accessibility traits (`.isButton`, `.isSelected`), after SwiftUI's (from the views module).
pub const AccessibilityTraits = @import("../module.zig").AccessibilityTraits;
/// How a `Button` or `IconButton` draws its chrome (`.buttonStyle()`) (from the views module).
pub const ButtonStyle = @import("../module.zig").ButtonStyle;
/// How a checkbox `Toggle` draws its box (`.checkboxStyle()`) (from the views module).
pub const CheckboxStyle = @import("../module.zig").CheckboxStyle;
/// What a background or shape is filled with (from the views module).
pub const Fill = @import("../module.zig").Fill;
/// The keyboard focus and the caret's blink (`Focus.shared()`) (from the views module).
pub const Focus = @import("../module.zig").Focus;
/// The font a view draws in (SwiftUI's `Font`): a semantic size or `.custom(name, size)` (from the views module).
pub const Font = @import("../module.zig").Font;
/// Named typographic styles (from the views module).
pub const FontToken = @import("../module.zig").FontToken;
/// A `.frame(...)` modifier's sizes and alignment (from the views module).
pub const FrameSpecification = @import("../module.zig").FrameSpecification;
/// A tap region registered while painting (from the views module).
pub const HitRegion = @import("../module.zig").HitRegion;
/// An `onHover` region registered while painting (from the views module).
pub const HoverRegion = @import("../module.zig").HoverRegion;
/// A view that takes part in keyboard focus, as one frame drew it (from the views module).
pub const FocusRegion = @import("../module.zig").FocusRegion;
/// How a focusable view takes the keyboard focus (from the views module).
pub const FocusInteractions = @import("../module.zig").FocusInteractions;
/// Which arrow a move command is (from the views module).
pub const MoveCommandDirection = @import("../module.zig").MoveCommandDirection;
/// What a key press handler did with the key (from the views module).
pub const KeyPressResult = @import("../module.zig").KeyPressResult;
/// One key press as an app's screens read it (from the views module).
pub const Key = @import("../module.zig").Key;
/// A translucent, blurred background (from the views module).
pub const Material = @import("../module.zig").Material;
/// How a presented overlay is drawn (from the views module).
pub const OverlayStyle = @import("../module.zig").OverlayStyle;
/// How a `Picker` draws: segmented or a pop-up menu (`.pickerStyle()`) (from the views module).
pub const PickerStyle = @import("../module.zig").PickerStyle;
/// Routes pointer events to a frame's regions (`PointerInput.shared()`) (from the views module).
pub const PointerInput = @import("../module.zig").PointerInput;
/// What the pointer looks like over a view (`.pointerStyle()`) (from the views module).
pub const PointerStyle = @import("../module.zig").PointerStyle;
/// A drawer column's min, ideal and max widths (from the views module).
pub const ColumnWidth = @import("../module.zig").ColumnWidth;
/// A drawer beside its content, as `.inspector` lays it out (from the views module).
pub const DrawerLayout = @import("../module.zig").DrawerLayout;
/// How a `SceneView` draws its scene and takes gestures (from the views module).
pub const SceneViewOptions = @import("../module.zig").SceneViewOptions;
/// Whether scroll views draw their scrollbars (`.scrollIndicators()`) (from the views module).
pub const ScrollIndicatorVisibility = @import("../module.zig").ScrollIndicatorVisibility;
/// Where stateless scroll views keep their positions between frames (from the views module).
pub const ScrollMemory = @import("../module.zig").ScrollMemory;
/// The row a list's keys moved to, waiting to be scrolled into sight (from the views module).
pub const ScrollTarget = @import("../module.zig").ScrollTarget;
/// A scroll view's frame and state, collected while painting (from the views module).
pub const ScrollRegion = @import("../module.zig").ScrollRegion;
/// A scroll view's app-owned offset and extents (from the views module).
pub const ScrollState = @import("../module.zig").ScrollState;
/// A selectable paragraph's geometry for one frame (from the views module).
pub const SelectHit = @import("../module.zig").SelectHit;
/// The outline a shape view fills (from the views module).
pub const ShapeKind = @import("../module.zig").ShapeKind;
/// How a `WrappedText` lines up its lines (`.multilineTextAlignment()`) (from the views module).
pub const TextAlignment = @import("../module.zig").TextAlignment;
/// Where a `Text` too long for its width is cut (`.truncationMode()`) (from the views module).
pub const TruncationMode = @import("../module.zig").TruncationMode;
/// The colors a `TextEditor` draws its caret, selection, gutter and matches in (from the views module).
pub const TextEditorColors = @import("../module.zig").TextEditorColors;
/// How a `TextEditor` draws its chrome (`.textEditorStyle()`) (from the views module).
pub const TextEditorStyle = @import("../module.zig").TextEditorStyle;
/// How a `TextField` draws its chrome (`.textFieldStyle()`) (from the views module).
pub const TextFieldStyle = @import("../module.zig").TextFieldStyle;
/// Whether a view's text can be selected (`.textSelection()`) (from the views module).
pub const TextSelectability = @import("../module.zig").TextSelectability;
/// The live selection in selectable rich text (`TextSelection.shared()`) (from the views module).
pub const TextSelection = @import("../module.zig").TextSelection;
/// How a `Toggle` draws: a switch or a checkbox (`.toggleStyle()`) (from the views module).
pub const ToggleStyle = @import("../module.zig").ToggleStyle;
/// Where a zoomed picture was laid out, and how its content maps into it (from the views module).
pub const ZoomGeometry = @import("../module.zig").ZoomGeometry;
/// A `ZoomableImage`'s app-owned zoom, pan and last layout (from the views module).
pub const ZoomState = @import("../module.zig").ZoomState;

// -----------------------------------------------------------------------------
// Test Fixtures

/// A headless frame for the view engine's unit tests.
pub const TestEnvironment = @import("test_environment.zig").TestEnvironment;
/// A headless window for the unit tests: draws a view, collects its overlays and `onHover` regions, replays taps and pointer moves.
pub const TestWindow = @import("test_window.zig").TestWindow;

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    // Nothing here does I/O to trace.
    _ = log;
    _ = @import("view.zig");
    _ = @import("kind.zig");
    _ = @import("modifiers.zig");
    _ = @import("picker_menu.zig");
    _ = @import("callback.zig");
    _ = @import("key_press_callback.zig");
    _ = @import("move_command_callback.zig");
    _ = @import("focus_modifiers.zig");
    _ = @import("hover_callback.zig");
    _ = @import("drag_callback.zig");
    _ = @import("scrollbar.zig");
    _ = @import("context.zig");
    _ = @import("video_region.zig");
    _ = @import("native_region.zig");
    _ = @import("overlay_request.zig");
    _ = @import("graphics_context.zig");
    _ = @import("canvas_markers.zig");
    _ = @import("annotation_state.zig");
    _ = @import("frame_stamp.zig");
    _ = @import("window_width_request.zig");
    _ = @import("build_scope.zig");
    _ = @import("build_tokens.zig");
    _ = @import("wrap_cache.zig");
    _ = @import("stack_builder.zig");
    _ = @import("control_metrics.zig");
    _ = @import("view_lowering.zig");
    _ = @import("view_painter.zig");
    _ = @import("control_painter.zig");
    _ = @import("text_view_painter.zig");
    _ = @import("view_renderer.zig");
    _ = @import("screenshot.zig");
    _ = @import("screenshot_options.zig");
    _ = @import("screenshot_frame.zig");
    _ = @import("frame_clock.zig");
    _ = @import("text_context_menu.zig");
    _ = @import("help_tip.zig");
    _ = @import("test_environment.zig");
    _ = @import("test_window.zig");
    _ = @import("index_callback.zig");
}
