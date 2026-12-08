//! The view engine: the `View` value, its kinds and modifiers, callbacks,
//! the build scope, lowering to the layout tree, painting and rendering with
//! overlays, and the frame clock. Input is in `input/`, modifier values in
//! `style/`; what a frame draws over itself is with its kind (the picker and
//! text menus in `menus/`, the hover hint in `presentations/`, the scrollbars
//! in `layout/`), and headless frames and the test fixtures in `headless/`.

const std = @import("std");
const log = std.log.scoped(.ziggui_core_module);
const mod = @import("../module.zig");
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
pub const ButtonRole = renderer.ButtonRole;
/// The icon font's glyph names.
pub const IconName = renderer.IconName;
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
/// SwiftUI's standard colors in one scheme.
pub const SystemColors = @import("build_tokens.zig").SystemColors;
/// A cache of wrapped-text and rich-text layouts.
pub const WrapCache = @import("wrap_cache.zig").WrapCache;
/// Builds stack views from tuples or slices of children.
pub const StackBuilder = @import("stack_builder.zig").StackBuilder;
/// Builds `Grid` views from tuples or slices of rows.
pub const GridBuilder = @import("grid_builder.zig").GridBuilder;
/// A grid's alignment and gaps (`GridBuilder`).
pub const GridOptions = @import("grid_builder.zig").GridOptions;
/// Builds `GridRow` views from slices of cells.
pub const GridRowBuilder = @import("grid_row_builder.zig").GridRowBuilder;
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

// -----------------------------------------------------------------------------
// Time

/// The app's millisecond clock and scrollbar fade timing (`FrameClock.shared()`).
pub const FrameClock = @import("frame_clock.zig").FrameClock;

// -----------------------------------------------------------------------------
// From the views module

/// Whether this is a debug build (from the views module).
pub const is_debug = mod.is_debug;
/// A text field's buffer, caret and selection (from the views module).
pub const TextFieldState = mod.TextFieldState;
/// An app's fonts: the interface's family and size, the monospaced family and size (from the views module).
pub const FontSettings = mod.FontSettings;
/// One styled run of a `RichText` (from the views module).
pub const Span = mod.Span;
/// A laid-out piece of one span on one line (from the views module).
pub const RichRun = mod.RichRun;
/// One laid-out line of a rich paragraph (from the views module).
pub const RichLine = mod.RichLine;
/// A laid-out rich paragraph (from the views module).
pub const RichLayout = mod.RichLayout;
/// The faces a rich paragraph's spans are measured and drawn in (from the views module).
pub const RichFaces = mod.RichFaces;
/// Line and column geometry over a UTF-8 buffer (from the views module).
pub const TextLines = mod.TextLines;
/// Tab-aware widths of edited text (from the views module).
pub const EditorMetrics = mod.EditorMetrics;
/// A run of a text's bytes (from the views module), as a find marks its matches.
pub const TextRange = mod.TextRange;
/// A text editor's find and replace (from the views module), which `View.findNavigator` attaches.
pub const TextFindState = mod.TextFindState;
/// A media player modeled on `AVPlayer` (from the views module).
pub const Player = mod.Player;
/// One line of text (from the views module).
pub const Text = mod.Text;
/// A one-line text field (from the views module).
pub const TextField = mod.TextField;
/// Children side by side (from the views module).
pub const HStack = mod.HStack;
/// Flexible space in a stack (from the views module).
pub const Spacer = mod.Spacer;
/// One node of the accessibility tree (from the views module).
pub const A11yNode = mod.A11yNode;
/// An accessibility role (from the views module).
pub const A11yRole = mod.A11yRole;
/// A view's accessibility traits (`.isButton`, `.isSelected`), after SwiftUI's (from the views module).
pub const AccessibilityTraits = mod.AccessibilityTraits;
/// How a `Button` or `IconButton` draws its chrome (`.buttonStyle()`) (from the views module).
pub const ButtonStyle = mod.ButtonStyle;
/// How a checkbox `Toggle` draws its box (`.checkboxStyle()`) (from the views module).
pub const CheckboxStyle = mod.CheckboxStyle;
/// What a background or shape is filled with (from the views module).
pub const Fill = mod.Fill;
/// The keyboard focus and the caret's blink (`Focus.shared()`) (from the views module).
pub const Focus = mod.Focus;
/// The font a view draws in (SwiftUI's `Font`): a semantic size or `.custom(name, size)` (from the views module).
pub const Font = mod.Font;
/// Named typographic styles (from the views module).
pub const FontToken = mod.FontToken;
/// A `.frame(...)` modifier's sizes and alignment (from the views module).
pub const FrameSpecification = mod.FrameSpecification;
/// A tap region registered while painting (from the views module).
pub const HitRegion = mod.HitRegion;
/// An `onHover` region registered while painting (from the views module).
pub const HoverRegion = mod.HoverRegion;
/// A view that takes part in keyboard focus, as one frame drew it (from the views module).
pub const FocusRegion = mod.FocusRegion;
/// How a focusable view takes the keyboard focus (from the views module).
pub const FocusInteractions = mod.FocusInteractions;
/// Which arrow a move command is (from the views module).
pub const MoveCommandDirection = mod.MoveCommandDirection;
/// What a key press handler did with the key (from the views module).
pub const KeyPressResult = mod.KeyPressResult;
/// One key press as an app's screens read it (from the views module).
pub const Key = mod.Key;
/// A translucent, blurred background (from the views module).
pub const Material = mod.Material;
/// How a presented overlay is drawn (from the views module).
pub const OverlayStyle = mod.OverlayStyle;
/// Where a sheet or alert stands in its window (from the views module).
pub const PresentationPlacement = mod.PresentationPlacement;
/// How a `Picker` draws: segmented or a pop-up menu (`.pickerStyle()`) (from the views module).
pub const PickerStyle = mod.PickerStyle;
/// Routes pointer events to a frame's regions (`PointerInput.shared()`) (from the views module).
pub const PointerInput = mod.PointerInput;
/// What the pointer looks like over a view (`.pointerStyle()`) (from the views module).
pub const PointerStyle = mod.PointerStyle;
/// A drawer column's min, ideal and max widths (from the views module).
pub const ColumnWidth = mod.ColumnWidth;
/// A drawer beside its content, as `.inspector` lays it out (from the views module).
pub const DrawerLayout = mod.DrawerLayout;
/// How a `SceneView` draws its scene and takes gestures (from the views module).
pub const SceneViewOptions = mod.SceneViewOptions;
/// Whether scroll views draw their scrollbars (`.scrollIndicators()`) (from the views module).
pub const ScrollIndicatorVisibility = mod.ScrollIndicatorVisibility;
/// Where stateless scroll views keep their positions between frames (from the views module).
pub const ScrollMemory = mod.ScrollMemory;
/// A scroll view's frame and state, collected while painting (from the views module).
pub const ScrollRegion = mod.ScrollRegion;
/// A scroll view's app-owned offset and extents (from the views module).
pub const ScrollState = mod.ScrollState;
/// A selectable paragraph's geometry for one frame (from the views module).
pub const SelectHit = mod.SelectHit;
/// The outline a shape view fills (from the views module).
pub const ShapeKind = mod.ShapeKind;
/// How a `WrappedText` lines up its lines (`.multilineTextAlignment()`) (from the views module).
pub const TextAlignment = mod.TextAlignment;
/// Where a `Text` too long for its width is cut (`.truncationMode()`) (from the views module).
pub const TruncationMode = mod.TruncationMode;
/// The colors a `TextEditor` draws its caret, selection, gutter and matches in (from the views module).
pub const TextEditorColors = mod.TextEditorColors;
/// How a `TextEditor` draws its chrome (`.textEditorStyle()`) (from the views module).
pub const TextEditorStyle = mod.TextEditorStyle;
/// How a `TextField` draws its chrome (`.textFieldStyle()`) (from the views module).
pub const TextFieldStyle = mod.TextFieldStyle;
/// Whether a view's text can be selected (`.textSelection()`) (from the views module).
pub const TextSelectability = mod.TextSelectability;
/// The live selection in selectable rich text (`TextSelection.shared()`) (from the views module).
pub const TextSelection = mod.TextSelection;
/// How a `Toggle` draws: a switch or a checkbox (`.toggleStyle()`) (from the views module).
pub const ToggleStyle = mod.ToggleStyle;
/// What a `Canvas` draws with (SwiftUI's `GraphicsContext`) (from the views module).
pub const GraphicsContext = mod.GraphicsContext;
/// The hover hint a view's `.help(text)` shows (`HelpTip.shared()`) (from the views module).
pub const HelpTip = mod.HelpTip;
/// The open pop-up menu (from the views module).
pub const PickerMenu = mod.PickerMenu;
/// The overlay scrollbars a scroll view draws and drags (from the views module).
pub const Scrollbar = mod.Scrollbar;
/// A headless frame for the view engine's unit tests (from the views module).
pub const TestEnvironment = mod.TestEnvironment;
/// A headless window for the unit tests (from the views module).
pub const TestWindow = mod.TestWindow;
/// The right-click menu of text fields (from the views module).
pub const TextContextMenu = mod.TextContextMenu;

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    // Nothing here does I/O to trace.
    _ = log;
    _ = @import("view.zig");
    _ = @import("kind.zig");
    _ = @import("modifiers.zig");
    _ = @import("callback.zig");
    _ = @import("key_press_callback.zig");
    _ = @import("move_command_callback.zig");
    _ = @import("focus_modifiers.zig");
    _ = @import("hover_callback.zig");
    _ = @import("drag_callback.zig");
    _ = @import("context.zig");
    _ = @import("video_region.zig");
    _ = @import("native_region.zig");
    _ = @import("overlay_request.zig");
    _ = @import("frame_stamp.zig");
    _ = @import("window_width_request.zig");
    _ = @import("build_scope.zig");
    _ = @import("build_tokens.zig");
    _ = @import("wrap_cache.zig");
    _ = @import("stack_builder.zig");
    _ = @import("grid_builder.zig");
    _ = @import("grid_row_builder.zig");
    _ = @import("control_metrics.zig");
    _ = @import("view_lowering.zig");
    _ = @import("view_painter.zig");
    _ = @import("control_painter.zig");
    _ = @import("text_view_painter.zig");
    _ = @import("view_renderer.zig");
    _ = @import("frame_clock.zig");
    _ = @import("index_callback.zig");
}
