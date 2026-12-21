//! The view engine: the `View` value, its kinds and modifiers, callbacks,
//! the build scope, lowering to the layout tree, painting and rendering with
//! overlays, and the frame clock. Input is in `input/`, modifier values in
//! `style/`; what a frame draws over itself is with its kind (the picker and
//! text menus in `menus/`, the hover hint in `presentations/`, the scrollbars
//! in `layout/`), and headless frames and the test fixtures in `headless/`.

const std = @import("std");
const log = std.log.scoped(.ziggui_core_module);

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
/// The subscriptions `.onReceive` keeps, per window, swept as each frame begins (`ReceiveTable.shared()`).
pub const ReceiveTable = @import("receive_table.zig").ReceiveTable;
/// Values a platform signal is fanned out to on the UI thread, a walk surviving removals.
pub const FollowedList = @import("followed_list.zig").FollowedList;
/// The link a value on a `FollowedList` carries.
pub const FollowedLink = @import("followed_list.zig").FollowedLink;
/// What an `.onReceive` subscription calls with each value: the view's callback.
pub const ReceiveCall = @import("receive_call.zig").ReceiveCall;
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
/// A drag's preview, waiting to be painted over the rest of the window.
pub const DragPreview = @import("view_painter.zig").DragPreview;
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
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    // Nothing here does I/O to trace.
    _ = log;
}
