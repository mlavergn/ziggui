//! Input: the pointer, the keyboard's keys and focus, what presses hit,
//! scrolling and zoom, and the text selection a frame runs with.

const std = @import("std");
const log = std.log.scoped(.ziggui_input_module);

/// Routes pointer events to a frame's regions (`PointerInput.shared()`).
pub const PointerInput = @import("pointer_input.zig").PointerInput;
/// The keyboard focus and the caret's blink (`Focus.shared()`).
pub const Focus = @import("focus.zig").Focus;
/// A view that takes the keys itself while it holds the focus (a terminal).
pub const KeyResponder = @import("key_responder.zig").KeyResponder;
/// The view holding the keyboard focus in place of a field, and how focus came to it.
pub const FocusedView = @import("focus.zig").FocusedView;
/// A view that takes part in keyboard focus, as one frame drew it.
pub const FocusRegion = @import("focus_region.zig").FocusRegion;
/// Which arrow a move command is (SwiftUI's `MoveCommandDirection`).
pub const MoveCommandDirection = @import("move_command_direction.zig").MoveCommandDirection;
/// What a key press handler did with the key (SwiftUI's `KeyPress.Result`).
pub const KeyPressResult = @import("key_press_result.zig").KeyPressResult;
/// Where a list's selection goes for a motion key.
pub const RowMotion = @import("row_motion.zig").RowMotion;
/// A tap region registered while painting.
pub const HitRegion = @import("hit_region.zig").HitRegion;
/// What a tap region does.
pub const HitAction = @import("hit_action.zig").HitAction;
/// A slider track's tap action.
pub const SliderTrack = @import("hit_action.zig").SliderTrack;
/// A stepper half's tap action.
pub const StepAction = @import("hit_action.zig").StepAction;
/// A picker segment's tap action.
pub const SelectValue = @import("hit_action.zig").SelectValue;
/// An `onHover` region registered while painting.
pub const HoverRegion = @import("hover_region.zig").HoverRegion;
/// A selectable paragraph's geometry for one frame.
pub const SelectHit = @import("select_hit.zig").SelectHit;
/// A text field's or editor's clickable text geometry.
pub const TextClick = @import("text_click.zig").TextClick;
/// A scroll view's frame and state, collected while painting.
pub const ScrollRegion = @import("scroll_region.zig").ScrollRegion;
/// A span of rows `ScrollState.revealAfterLayout` brings into view once the viewport is measured.
pub const ScrollReveal = @import("scroll_state.zig").ScrollReveal;
/// A scroll view's app-owned offsets and extents.
pub const ScrollState = @import("scroll_state.zig").ScrollState;
/// Where stateless scroll views keep their positions between frames.
pub const ScrollMemory = @import("scroll_memory.zig").ScrollMemory;
/// The row a list's keys moved to, for the list to scroll into sight as it builds next.
pub const ScrollTarget = @import("scroll_target.zig").ScrollTarget;
/// A `ZoomableImage`'s app-owned zoom, pan and last layout.
pub const ZoomState = @import("zoom_state.zig").ZoomState;
/// Where a zoomed picture was laid out, and how its content maps into it.
pub const ZoomGeometry = @import("zoom_state.zig").ZoomGeometry;
/// The wheel and pinch that zoom a `SceneView`'s camera.
pub const SceneCameraInput = @import("scene_camera_input.zig").SceneCameraInput;
/// The live selection in selectable rich text (`TextSelection.shared()`).
pub const TextSelection = @import("text_selection.zig").TextSelection;
/// A selection's byte range in a selectable view.
pub const SelectionSpan = @import("text_selection.zig").SelectionSpan;
/// One key press as an app's screens read it.
pub const Key = @import("key.zig").Key;
/// A key that is not a character.
pub const KeyName = @import("key.zig").KeyName;
/// An SDL key-down as ziggui's key handler passes it.
pub const SdlKeyEvent = @import("key.zig").SdlKeyEvent;
/// The SDL3 keycodes and modifier bits ziggui's key handlers pass, mirrored so key handling stays headless.
pub const SdlKey = @import("sdl_key.zig").SdlKey;

// -----------------------------------------------------------------------------
// From the views module

/// A read/write handle on a `State` (from the views module).
pub const Binding = @import("../module.zig").Binding;
/// How a focusable view takes the keyboard focus (from the views module).
pub const FocusInteractions = @import("../module.zig").FocusInteractions;
/// What `View.onKeyPress` calls (from the views module).
pub const KeyPressCallback = @import("../module.zig").KeyPressCallback;
/// What `View.onMoveCommand` calls (from the views module).
pub const MoveCommandCallback = @import("../module.zig").MoveCommandCallback;
/// The build arena, published theme and tokens, viewport, wrap cache and link handler (`BuildScope.shared()`) (from the views module).
pub const BuildScope = @import("../module.zig").BuildScope;
/// A tap handler (`init` wraps a method, `action` a function, `select` a selection) (from the views module).
pub const Callback = @import("../module.zig").Callback;
/// What a frame is painted with (from the views module).
pub const Context = @import("../module.zig").Context;
/// What `View.onDrag` calls (from the views module).
pub const DragCallback = @import("../module.zig").DragCallback;
/// Tab-aware widths of edited text (caret, selection, click) (from the views module).
pub const EditorMetrics = @import("../module.zig").EditorMetrics;
/// The app's millisecond clock and scrollbar fade timing (`FrameClock.shared()`) (from the views module).
pub const FrameClock = @import("../module.zig").FrameClock;
/// Which window's frame drew a view (`BuildScope.stamp`, `isLatest`) (from the views module).
pub const FrameStamp = @import("../module.zig").FrameStamp;
/// What `View.onHover` calls: true on entering a view, false on leaving it (from the views module).
pub const HoverCallback = @import("../module.zig").HoverCallback;
/// The modifiers applied around a view's content (from the views module).
pub const Modifiers = @import("../module.zig").Modifiers;
/// What the pointer looks like over a view (`.pointerStyle()`) (from the views module).
pub const PointerStyle = @import("../module.zig").PointerStyle;
/// The faces a rich paragraph's spans are measured and drawn in (from the views module).
pub const RichFaces = @import("../module.zig").RichFaces;
/// A laid-out rich paragraph (`RichLayout.layOut` makes one) (from the views module).
pub const RichLayout = @import("../module.zig").RichLayout;
/// A laid-out piece of one span on one line of a rich paragraph (from the views module).
pub const RichRun = @import("../module.zig").RichRun;
/// One styled run of a `RichText` (from the views module).
pub const Span = @import("../module.zig").Span;
/// A headless frame for the view engine's unit tests (from the views module).
pub const TestEnvironment = @import("../module.zig").TestEnvironment;
/// A text field's buffer, caret and selection (from the views module).
pub const TextFieldState = @import("../module.zig").TextFieldState;
/// Line and column geometry over a UTF-8 buffer (from the views module).
pub const TextLines = @import("../module.zig").TextLines;

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    // Nothing here does I/O to trace.
    _ = log;
    _ = @import("pointer_input.zig");
    _ = @import("focus.zig");
    _ = @import("key_responder.zig");
    _ = @import("focus_region.zig");
    _ = @import("move_command_direction.zig");
    _ = @import("key_press_result.zig");
    _ = @import("row_motion.zig");
    _ = @import("hit_region.zig");
    _ = @import("hit_action.zig");
    _ = @import("hover_region.zig");
    _ = @import("select_hit.zig");
    _ = @import("text_click.zig");
    _ = @import("scroll_region.zig");
    _ = @import("scroll_state.zig");
    _ = @import("scroll_memory.zig");
    _ = @import("scroll_target.zig");
    _ = @import("zoom_state.zig");
    _ = @import("scene_camera_input.zig");
    _ = @import("text_selection.zig");
    _ = @import("key.zig");
    _ = @import("sdl_key.zig");
}
