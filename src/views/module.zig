//! The views: the view engine (`core/`) with its input (`input/`), modifier
//! values (`style/`) and accessibility tree (`accessibility/`); rich text and
//! editing state (`text/`); headless frames and the test fixtures
//! (`headless/`); the controls, images and drawing, layout, lists,
//! presentations, pane chrome, chat pieces, forms, find, files, navigation,
//! the table and the diff built on it; an app's look (`appearance/`); window
//! plumbing and menus; media, web content, audio and system services;
//! all behind one import. Everything is a view, as in SwiftUI, and the
//! widgets follow SwiftUI's names where SwiftUI has one.
//!
//! The root `ziggui` barrel re-exports every name here, flat; this barrel
//! re-exports each subdirectory's names flat too, so its files reach one
//! another as `mod.X` through their own directory's barrel.

const std = @import("std");
const log = std.log.scoped(.ziggui_views_module);
const builtin = @import("builtin");

/// Whether this is a debug build.
pub const is_debug = builtin.mode == .debug;

// -----------------------------------------------------------------------------
// The view engine (core/)

/// A node of the view tree.
pub const View = @import("core/module.zig").View;
/// What a view is: one variant per kind of view.
pub const Kind = @import("core/module.zig").Kind;
/// A `Text`'s payload.
pub const TextData = @import("core/module.zig").TextData;
/// A `WrappedText`'s payload.
pub const WrappedTextData = @import("core/module.zig").WrappedTextData;
/// A `RichText`'s payload.
pub const RichTextData = @import("core/module.zig").RichTextData;
/// A `Spacer`'s payload.
pub const SpacerData = @import("core/module.zig").SpacerData;
/// A shape's payload.
pub const ShapeData = @import("core/module.zig").ShapeData;
/// A stack's payload.
pub const StackData = @import("core/module.zig").StackData;
/// A button's payload.
pub const ButtonData = @import("core/module.zig").ButtonData;
/// A switch's payload.
pub const ToggleData = @import("core/module.zig").ToggleData;
/// A slider's payload.
pub const SliderData = @import("core/module.zig").SliderData;
/// A stepper's payload.
pub const StepperData = @import("core/module.zig").StepperData;
/// A progress bar's payload.
pub const ProgressData = @import("core/module.zig").ProgressData;
/// An image's payload.
pub const ImageData = @import("core/module.zig").ImageData;
/// A label's payload.
pub const LabelData = @import("core/module.zig").LabelData;
/// An icon's payload.
pub const IconData = @import("core/module.zig").IconData;
/// An icon button's payload.
pub const IconButtonData = @import("core/module.zig").IconButtonData;
/// A fixed-offset scroll view's payload.
pub const ScrollData = @import("core/module.zig").ScrollData;
/// A text field's payload.
pub const TextFieldData = @import("core/module.zig").TextFieldData;
/// A text editor's payload.
pub const TextEditorData = @import("core/module.zig").TextEditorData;
/// A state-driven scroll view's payload.
pub const ScrollStateData = @import("core/module.zig").ScrollStateData;
/// A `GeometryReader`'s payload.
pub const GeometryData = @import("core/module.zig").GeometryData;
/// A picker's payload.
pub const PickerData = @import("core/module.zig").PickerData;
/// A `Canvas`'s payload.
pub const CanvasData = @import("core/module.zig").CanvasData;
/// A `VideoPlayer`'s payload.
pub const VideoPlayerData = @import("core/module.zig").VideoPlayerData;
/// A `NativeView`'s payload.
pub const NativeViewData = @import("core/module.zig").NativeViewData;
/// A `SceneView`'s payload.
pub const SceneViewData = @import("core/module.zig").SceneViewData;
/// The modifiers applied around a view's content.
pub const Modifiers = @import("core/module.zig").Modifiers;
/// A `.sheet`/`.alert`/`.popover` modifier.
pub const OverlayModifier = @import("core/module.zig").OverlayModifier;
/// A tap handler (`init` wraps a method, `action` a function, `select` a selection).
pub const Callback = @import("core/module.zig").Callback;
/// What `View.onHover` calls: true on entering a view, false on leaving it.
pub const HoverCallback = @import("core/module.zig").HoverCallback;
/// What `View.onDrag` calls.
pub const DragCallback = @import("core/module.zig").DragCallback;
/// What a frame is painted with.
pub const Context = @import("core/module.zig").Context;
/// Where the input sinks stood before clipped content painted.
pub const InputMarks = @import("core/module.zig").InputMarks;
/// A `VideoPlayer`'s frame registered while painting.
pub const VideoRegion = @import("core/module.zig").VideoRegion;
/// A `NativeView`'s frame registered while painting.
pub const NativeRegion = @import("core/module.zig").NativeRegion;
/// A popover or sheet waiting to be drawn.
pub const OverlayRequest = @import("core/module.zig").OverlayRequest;
/// Which window's frame drew a view (`BuildScope.stamp`, `isLatest`).
pub const FrameStamp = @import("core/module.zig").FrameStamp;
/// The subscriptions `.onReceive` keeps, per window, swept as each frame begins (`ReceiveTable.shared()`).
pub const ReceiveTable = @import("core/module.zig").ReceiveTable;
/// Values a platform signal is fanned out to on the UI thread, a walk surviving removals.
pub const FollowedList = @import("core/module.zig").FollowedList;
/// The link a value on a `FollowedList` carries.
pub const FollowedLink = @import("core/module.zig").FollowedLink;
/// What an `.onReceive` subscription calls with each value: the view's callback.
pub const ReceiveCall = @import("core/module.zig").ReceiveCall;
/// What a frame's views ask of their window's width (`BuildScope.requestWindowWidth`).
pub const WindowWidthRequest = @import("core/module.zig").WindowWidthRequest;
/// The build arena, published theme and tokens, viewport, wrap cache and link handler (`BuildScope.shared()`).
pub const BuildScope = @import("core/module.zig").BuildScope;
/// The build-time theme colors, `label`, `separator`, `added` and `removed` included.
pub const BuildTokens = @import("core/module.zig").BuildTokens;
/// SwiftUI's standard colors in one scheme.
pub const SystemColors = @import("core/module.zig").SystemColors;
/// A cache of wrapped-text and rich-text layouts.
pub const WrapCache = @import("core/module.zig").WrapCache;
/// Builds stack views from tuples or slices (`fromSlice` keeps its slice).
pub const StackBuilder = @import("core/module.zig").StackBuilder;
/// Builds `Grid` views from tuples or slices of rows (`fromSlice` keeps its slice).
pub const GridBuilder = @import("core/module.zig").GridBuilder;
/// A grid's alignment and gaps (`GridBuilder`).
pub const GridOptions = @import("core/module.zig").GridOptions;
/// Builds `GridRow` views from slices of cells (`fromSlice` keeps its slice).
pub const GridRowBuilder = @import("core/module.zig").GridRowBuilder;
/// The built-in controls' geometry.
pub const ControlMetrics = @import("core/module.zig").ControlMetrics;
/// What a checkbox measures in one style (`ControlMetrics.checkbox`).
pub const CheckboxMeasures = @import("core/module.zig").CheckboxMeasures;
/// Lowers views to layout nodes.
pub const ViewLowering = @import("core/module.zig").ViewLowering;
/// Paints laid-out views.
pub const ViewPainter = @import("core/module.zig").ViewPainter;
/// Paints the built-in controls.
pub const ControlPainter = @import("core/module.zig").ControlPainter;
/// Paints the text views.
pub const TextViewPainter = @import("core/module.zig").TextViewPainter;
/// Measures and renders view trees, drawing their overlays (`render`, `renderScaled`, `measure`).
pub const ViewRenderer = @import("core/module.zig").ViewRenderer;
/// The app's millisecond clock and scrollbar fade timing (`FrameClock.shared()`).
pub const FrameClock = @import("core/module.zig").FrameClock;
/// A callback that takes a row index (`init` wraps a method, `bind` fixes the index).
pub const IndexCallback = @import("core/module.zig").IndexCallback;
/// What `View.onKeyPress` calls with a key the focus chain hears.
pub const KeyPressCallback = @import("core/module.zig").KeyPressCallback;
/// What `View.onMoveCommand` calls with an arrow the focus chain hears.
pub const MoveCommandCallback = @import("core/module.zig").MoveCommandCallback;
/// A view's keyboard-focus modifiers, behind `Modifiers.focus`.
pub const FocusModifiers = @import("core/module.zig").FocusModifiers;

// -----------------------------------------------------------------------------
// Headless frames and test fixtures (headless/)

/// A body drawn to pixels with no window (`render`), and the pixels encoded as a BMP (`bmp`).
pub const Screenshot = @import("headless/module.zig").Screenshot;
/// What `Screenshot.render` draws: the size, the theme, the frames built first.
pub const ScreenshotOptions = @import("headless/module.zig").ScreenshotOptions;
/// A headless frame: fonts and caches, `build` (a view tree to draw commands, settled as a window would), `rasterize` (software); under `Screenshot.render`, and the gallery's `--gpu`.
pub const ScreenshotFrame = @import("headless/module.zig").ScreenshotFrame;
/// A headless frame for the view engine's unit tests.
pub const TestEnvironment = @import("headless/module.zig").TestEnvironment;
/// Polls an app as its frame hook would, until its work is done or a condition holds.
pub const AppPoller = @import("headless/module.zig").AppPoller;
/// How `AppPoller` polls: the budget, the wait, a final poll.
pub const AppPollerOptions = @import("headless/module.zig").AppPollerOptions;
/// A headless window for the unit tests.
pub const TestWindow = @import("headless/module.zig").TestWindow;

// -----------------------------------------------------------------------------
// Input (input/)

/// The wheel and pinch that zoom a `SceneView`'s camera.
pub const SceneCameraInput = @import("input/module.zig").SceneCameraInput;
/// Where stateless scroll views keep their positions between frames.
pub const ScrollMemory = @import("input/module.zig").ScrollMemory;
/// The row a list's keys moved to, for the list to scroll into sight as it builds next.
pub const ScrollTarget = @import("input/module.zig").ScrollTarget;
/// A span of rows `ScrollState.revealAfterLayout` brings into view once the viewport is measured.
pub const ScrollReveal = @import("input/module.zig").ScrollReveal;
/// A scroll view's app-owned offset and extents.
pub const ScrollState = @import("input/module.zig").ScrollState;
/// A scroll view's frame and state, collected while painting.
pub const ScrollRegion = @import("input/module.zig").ScrollRegion;
/// What a tap region does.
pub const HitAction = @import("input/module.zig").HitAction;
/// A slider track's tap action.
pub const SliderTrack = @import("input/module.zig").SliderTrack;
/// A stepper half's tap action.
pub const StepAction = @import("input/module.zig").StepAction;
/// A picker segment's tap action.
pub const SelectValue = @import("input/module.zig").SelectValue;
/// A text field's or editor's clickable text geometry.
pub const TextClick = @import("input/module.zig").TextClick;
/// A tap region registered while painting.
pub const HitRegion = @import("input/module.zig").HitRegion;
/// An `onHover` region registered while painting.
pub const HoverRegion = @import("input/module.zig").HoverRegion;
/// A selectable paragraph's geometry for one frame.
pub const SelectHit = @import("input/module.zig").SelectHit;
/// A `ZoomableImage`'s app-owned zoom, pan and last layout.
pub const ZoomState = @import("input/module.zig").ZoomState;
/// Where a zoomed picture was laid out, and how its content maps into it.
pub const ZoomGeometry = @import("input/module.zig").ZoomGeometry;
/// Routes pointer events to a frame's regions (`PointerInput.shared()`).
pub const PointerInput = @import("input/module.zig").PointerInput;
/// The keyboard focus and the caret's blink (`Focus.shared()`).
pub const Focus = @import("input/module.zig").Focus;
/// A view that takes the keys itself while it holds the focus (a terminal).
pub const KeyResponder = @import("input/module.zig").KeyResponder;
/// The view holding the keyboard focus in place of a field, and how focus came to it.
pub const FocusedView = @import("input/module.zig").FocusedView;
/// A view that takes part in keyboard focus, as one frame drew it.
pub const FocusRegion = @import("input/module.zig").FocusRegion;
/// Which arrow a move command is (SwiftUI's `MoveCommandDirection`).
pub const MoveCommandDirection = @import("input/module.zig").MoveCommandDirection;
/// What a key press handler did with the key (SwiftUI's `KeyPress.Result`).
pub const KeyPressResult = @import("input/module.zig").KeyPressResult;
/// Where a list's selection goes for a motion key.
pub const RowMotion = @import("input/module.zig").RowMotion;
/// The live selection in selectable rich text (`TextSelection.shared()`).
pub const TextSelection = @import("input/module.zig").TextSelection;
/// A selection's byte range in a selectable view.
pub const SelectionSpan = @import("input/module.zig").SelectionSpan;
/// One key press as an app's screens read it.
pub const Key = @import("input/module.zig").Key;
/// A key that is not a character.
pub const KeyName = @import("input/module.zig").KeyName;
/// An SDL key-down as ziggui's key handler passes it.
pub const SdlKeyEvent = @import("input/module.zig").SdlKeyEvent;
/// The SDL3 keycodes and modifier bits ziggui's key handlers pass, mirrored so key handling stays headless.
pub const SdlKey = @import("input/module.zig").SdlKey;

// -----------------------------------------------------------------------------
// Modifier values (style/)

/// How a `SceneView` draws its scene and takes gestures.
pub const SceneViewOptions = @import("style/module.zig").SceneViewOptions;
/// How a `Toggle` draws: a switch or a checkbox (`.toggleStyle()`).
pub const ToggleStyle = @import("style/module.zig").ToggleStyle;
/// How a checkbox `Toggle` draws its box (`.checkboxStyle()`).
pub const CheckboxStyle = @import("style/module.zig").CheckboxStyle;
/// The colors a `TextEditor` draws its caret, selection, gutter and matches in.
pub const TextEditorColors = @import("style/module.zig").TextEditorColors;
/// How a `Picker` draws: segmented or a pop-up menu (`.pickerStyle()`).
pub const PickerStyle = @import("style/module.zig").PickerStyle;
/// Whether scroll views draw their scrollbars (`.scrollIndicators()`).
pub const ScrollIndicatorVisibility = @import("style/module.zig").ScrollIndicatorVisibility;
/// A `.frame(...)` modifier's sizes and alignment.
pub const FrameSpecification = @import("style/module.zig").FrameSpecification;
/// How a focusable view takes the keyboard focus (SwiftUI's `FocusInteractions`).
pub const FocusInteractions = @import("style/module.zig").FocusInteractions;
/// What a background or shape is filled with.
pub const Fill = @import("style/module.zig").Fill;
/// A two-color linear gradient fill.
pub const GradientFill = @import("style/module.zig").GradientFill;
/// A translucent, blurred background.
pub const Material = @import("style/module.zig").Material;
/// A material's tint scale and blur.
pub const MaterialSpecification = @import("style/module.zig").MaterialSpecification;
/// How a presented overlay is drawn.
pub const OverlayStyle = @import("style/module.zig").OverlayStyle;
/// Where a sheet or alert stands in its window: centred, or its top held still.
pub const PresentationPlacement = @import("style/module.zig").PresentationPlacement;
/// Named typographic styles.
pub const FontToken = @import("style/module.zig").FontToken;
/// The font a view draws in (SwiftUI's `Font`): a semantic size or `.custom(name, size)`.
pub const Font = @import("style/module.zig").Font;
/// A family by name at a size.
pub const CustomFont = @import("style/module.zig").CustomFont;
/// Whether a view's text can be selected (`.textSelection()`).
pub const TextSelectability = @import("style/module.zig").TextSelectability;
/// How a `TextField` draws its chrome (`.textFieldStyle()`).
pub const TextFieldStyle = @import("style/module.zig").TextFieldStyle;
/// How a `Button` or `IconButton` draws its chrome (`.buttonStyle()`).
pub const ButtonStyle = @import("style/module.zig").ButtonStyle;
/// How a `WrappedText` lines up its lines (`.multilineTextAlignment()`).
pub const TextAlignment = @import("style/module.zig").TextAlignment;
/// Where a `Text` too long for its width is cut (`.truncationMode()`).
pub const TruncationMode = @import("style/module.zig").TruncationMode;
/// How a `TextEditor` draws its chrome (`.textEditorStyle()`).
pub const TextEditorStyle = @import("style/module.zig").TextEditorStyle;
/// The outline a shape view fills.
pub const ShapeKind = @import("style/module.zig").ShapeKind;
/// What the pointer looks like over a view (`.pointerStyle()`).
pub const PointerStyle = @import("style/module.zig").PointerStyle;
/// Whether a part of a view shows (`.automatic`, `.visible`, `.hidden`), as SwiftUI's `Visibility`.
pub const Visibility = @import("style/module.zig").Visibility;
/// The leading or trailing side of a view, as SwiftUI's `HorizontalEdge`.
pub const HorizontalEdge = @import("style/module.zig").HorizontalEdge;
/// A drawer column's min, ideal and max widths.
pub const ColumnWidth = @import("style/module.zig").ColumnWidth;

// -----------------------------------------------------------------------------
// Accessibility (accessibility/)

/// An accessibility role.
pub const A11yRole = @import("accessibility/module.zig").A11yRole;
/// One node of the accessibility tree.
pub const A11yNode = @import("accessibility/module.zig").A11yNode;
/// A view's accessibility traits (`.isButton`, `.isSelected`), after SwiftUI's.
pub const AccessibilityTraits = @import("accessibility/module.zig").AccessibilityTraits;

// -----------------------------------------------------------------------------
// Rich text and editing state (text/)

/// One styled run of a `RichText`.
pub const Span = @import("text/module.zig").Span;
/// A run of a text's bytes, as `HighlightedText` marks them.
pub const TextRange = @import("text/module.zig").TextRange;
/// A laid-out piece of one span on one line of a rich paragraph.
pub const RichRun = @import("text/module.zig").RichRun;
/// One laid-out line of a rich paragraph.
pub const RichLine = @import("text/module.zig").RichLine;
/// A laid-out rich paragraph (`RichLayout.layOut` makes one).
pub const RichLayout = @import("text/module.zig").RichLayout;
/// The faces a rich paragraph's spans are measured and drawn in.
pub const RichFaces = @import("text/module.zig").RichFaces;
/// A text field's buffer, caret and selection.
pub const TextFieldState = @import("text/module.zig").TextFieldState;
/// Text made safe to draw: each invalid UTF-8 byte becomes U+FFFD.
pub const DisplayText = @import("text/module.zig").DisplayText;
/// Line and column geometry over a UTF-8 buffer.
pub const TextLines = @import("text/module.zig").TextLines;
/// Tab-aware widths of edited text (caret, selection, click).
pub const EditorMetrics = @import("text/module.zig").EditorMetrics;
/// A text field's undo and redo steps.
pub const TextHistory = @import("text/module.zig").TextHistory;
/// What a recorded edit was, which decides whether it joins the undo step before it.
pub const TextEditKind = @import("text/module.zig").TextEditKind;
/// One recorded edit's removed and inserted bytes.
pub const TextEdit = @import("text/module.zig").TextEdit;
/// One undo step's edits.
pub const TextEditGroup = @import("text/module.zig").TextEditGroup;
/// An edit as a field reports it to its history.
pub const TextEditRecord = @import("text/module.zig").TextEditRecord;
/// How an editor indents: tabs or spaces, and a level's width.
pub const TextIndentation = @import("text/module.zig").TextIndentation;
/// What Tab inserts: spaces or a tab character.
pub const IndentationStyle = @import("text/module.zig").IndentationStyle;
/// How a document's lines end on disk: LF or CRLF.
pub const LineEnding = @import("text/module.zig").LineEnding;
/// Plain-text search over a buffer.
pub const TextSearch = @import("text/module.zig").TextSearch;
/// How a text search matches: case, and where against the words around it.
pub const TextSearchOptions = @import("text/module.zig").TextSearchOptions;
/// Where a search's match must stand against the words around it.
pub const TextMatch = @import("text/module.zig").TextMatch;
/// The last thing an action said, kept for the notice strip.
pub const NoticeText = @import("text/module.zig").NoticeText;
/// How a highlighted line's plain text, marked ranges and current range are drawn.
pub const HighlightStyle = @import("text/module.zig").HighlightStyle;
/// A line with byte ranges marked, as preformatted spans (`HighlightedText`, a diff find's rows).
pub const HighlightSpans = @import("text/module.zig").HighlightSpans;

// -----------------------------------------------------------------------------
// Controls (controls/)

/// One line of text.
pub const Text = @import("controls/module.zig").Text;
/// Text that wraps to the width it is given.
pub const WrappedText = @import("controls/module.zig").WrappedText;
/// A wrapped paragraph of styled spans.
pub const RichText = @import("controls/module.zig").RichText;
/// Preformatted spans: leading spaces survive and lines do not wrap.
pub const RichTextPreformatted = @import("controls/module.zig").RichTextPreformatted;
/// A wrapped paragraph of styled spans at a given line height.
pub const RichTextSpaced = @import("controls/module.zig").RichTextSpaced;
/// One line of text with runs of it marked, as search results mark a match.
pub const HighlightedText = @import("controls/module.zig").HighlightedText;
/// Three bouncing dots.
pub const LoadingDots = @import("controls/module.zig").LoadingDots;
/// A ring of dots turning: a small indeterminate busy mark.
pub const Spinner = @import("controls/module.zig").Spinner;
/// A push button.
pub const Button = @import("controls/module.zig").Button;
/// A push button with a role (default, cancel, destructive).
pub const ButtonRoled = @import("controls/module.zig").ButtonRoled;
/// A push button with an icon.
pub const ButtonIcon = @import("controls/module.zig").ButtonIcon;
/// A push button with an icon and a role.
pub const ButtonIconRoled = @import("controls/module.zig").ButtonIconRoled;
/// A switch over a `Binding(bool)`.
pub const Toggle = @import("controls/module.zig").Toggle;
/// A slider over a range.
pub const Slider = @import("controls/module.zig").Slider;
/// A stepper over a range.
pub const Stepper = @import("controls/module.zig").Stepper;
/// A progress bar.
pub const ProgressView = @import("controls/module.zig").ProgressView;
/// A picker over a selection binding: segmented or a pop-up menu (`.pickerStyle()`).
pub const Picker = @import("controls/module.zig").Picker;
/// A one-line text field.
pub const TextField = @import("controls/module.zig").TextField;
/// A one-line field that shows dots instead of its text.
pub const SecureField = @import("controls/module.zig").SecureField;
/// A multi-line text editor.
pub const TextEditor = @import("controls/module.zig").TextEditor;
/// A title behind a color swatch.
pub const Label = @import("controls/module.zig").Label;
/// A push button with its keyboard shortcut in a key cap after the label.
pub const ButtonKeyed = @import("controls/module.zig").ButtonKeyed;
/// What a `Badge` says: its soft ground and strong text (`ground`, `text`).
pub const BadgeTone = @import("controls/module.zig").BadgeTone;
/// A short label on a soft ground in its tone's strong color.
pub const Badge = @import("controls/module.zig").Badge;
/// A keyboard key's glyph in a small cap.
pub const KeyCap = @import("controls/module.zig").KeyCap;
/// A segmented control of equal segments, a neutral thumb on a track.
pub const SegmentedControl = @import("controls/module.zig").SegmentedControl;
/// A segmented control of icons, each segment a Lucide icon with a title.
pub const IconSegmentedControl = @import("controls/module.zig").IconSegmentedControl;
/// One segment of an `IconSegmentedControl`: its icon and title.
pub const IconSegment = @import("controls/module.zig").IconSegment;
/// A color picker: a title and a row of swatches.
pub const ColorPicker = @import("controls/module.zig").ColorPicker;
/// A vertical group of radio buttons.
pub const RadioGroup = @import("controls/module.zig").RadioGroup;
/// A pill around related controls (SwiftUI's `ControlGroup`).
pub const ControlGroup = @import("controls/module.zig").ControlGroup;
/// How a `ControlGroup` lays its items out.
pub const ControlGroupOptions = @import("controls/module.zig").ControlGroupOptions;
/// An icon button in a `ControlGroup`.
pub const ControlButton = @import("controls/module.zig").ControlButton;
/// An on/off icon in a `ControlGroup`.
pub const ControlToggle = @import("controls/module.zig").ControlToggle;
/// One of several icons in a `ControlGroup`.
pub const ControlChoice = @import("controls/module.zig").ControlChoice;

// -----------------------------------------------------------------------------
// Images and drawing (drawing/)

/// What a `Canvas` draws with (SwiftUI's `GraphicsContext`).
pub const GraphicsContext = @import("drawing/module.zig").GraphicsContext;
/// Markers a `Canvas` draws over a picture, and the hit test that finds one.
pub const CanvasMarkers = @import("drawing/module.zig").CanvasMarkers;
/// The marks an app places on a picture: a segment's two clicks, a marker held under a drag.
pub const AnnotationState = @import("drawing/module.zig").AnnotationState;
/// A segment an `AnnotationState`'s two clicks made.
pub const AnnotationSegment = @import("drawing/module.zig").AnnotationSegment;
/// A filled rectangle.
pub const Rectangle = @import("drawing/module.zig").Rectangle;
/// A filled rounded rectangle.
pub const RoundedRectangle = @import("drawing/module.zig").RoundedRectangle;
/// A filled circle.
pub const Circle = @import("drawing/module.zig").Circle;
/// A filled capsule.
pub const Capsule = @import("drawing/module.zig").Capsule;
/// A filled ellipse.
pub const Ellipse = @import("drawing/module.zig").Ellipse;
/// A gradient that fills its frame.
pub const LinearGradient = @import("drawing/module.zig").LinearGradient;
/// An image of RGBA pixels (`.scaledToFit()` to draw it at a frame's size).
pub const Image = @import("drawing/module.zig").Image;
/// Encoded images (PNG, JPEG) into RGBA pixels, scaled to a largest side.
pub const ImageDecoder = @import("drawing/module.zig").ImageDecoder;
/// An encoded image's size, as its header gives it (`ImageDecoder.headerSize`).
pub const ImageDecoderSize = @import("drawing/module.zig").ImageDecoderSize;
/// The platform's image decoder, installed by the runtime.
pub const ImageDecoderBackend = @import("drawing/module.zig").ImageDecoderBackend;
/// Images by key, fetched by the app and decoded off the UI thread (`AsyncImage`).
pub const ImageLoader = @import("drawing/module.zig").ImageLoader;
/// How an `ImageLoader` gets an image's bytes.
pub const ImageLoaderFetch = @import("drawing/module.zig").ImageLoaderFetch;
/// An icon from the icon font.
pub const Icon = @import("drawing/module.zig").Icon;
/// A borderless icon button.
pub const IconButton = @import("drawing/module.zig").IconButton;
/// A view that paints itself through a callback.
pub const Canvas = @import("drawing/module.zig").Canvas;
/// A view that redraws on a schedule (SwiftUI's `TimelineView`).
pub const TimelineView = @import("drawing/module.zig").TimelineView;
/// When a `TimelineView` redraws.
pub const TimelineSchedule = @import("drawing/module.zig").TimelineSchedule;
/// A periodic `TimelineSchedule`'s start and period.
pub const TimelinePeriod = @import("drawing/module.zig").TimelinePeriod;
/// An animation `TimelineSchedule`'s least interval and pause.
pub const TimelineAnimation = @import("drawing/module.zig").TimelineAnimation;
/// What a `TimelineView` hands its content.
pub const TimelineContext = @import("drawing/module.zig").TimelineContext;
/// A picture that zooms and pans, with an overlay drawn through its geometry.
pub const ZoomableImage = @import("drawing/module.zig").ZoomableImage;
/// The picture a `ZoomableImage` shows.
pub const ZoomPicture = @import("drawing/module.zig").ZoomPicture;
/// An app-owned 3D scene, drawn on the GPU.
pub const SceneView = @import("drawing/module.zig").SceneView;

// -----------------------------------------------------------------------------
// Appearance (appearance/)

/// An app's accent, a setting: the brand's orange or one of macOS's (`theme` applies it, the macOS Liquid Glass dark on black; `themeForLook` for a chosen `MacosLook`).
pub const Accent = @import("appearance/module.zig").Accent;
/// An app's appearance setting: follow the system, light or dark.
pub const Appearance = @import("appearance/module.zig").Appearance;
/// A settings page's appearance choice: Auto, Light and Dark as little windows.
pub const AppearancePicker = @import("appearance/module.zig").AppearancePicker;
/// An editor's settings as one plain value an app keeps and saves.
pub const TextEditorSettings = @import("appearance/module.zig").TextEditorSettings;
/// An app's look as one plain value it keeps and saves: appearance, high contrast, theme family, accent and macOS look.
pub const AppearanceSettings = @import("appearance/module.zig").AppearanceSettings;
/// The theme families alone, as mini renderings with their names as hover hints.
pub const ThemeFamilyPicker = @import("appearance/module.zig").ThemeFamilyPicker;
/// A settings page's theme family choice: the settings component's `ThemePicker`'s titled little windows without the accent swatches.
pub const ThemeFamilyChoices = @import("appearance/module.zig").ThemeFamilyChoices;
/// `ThemeFamilyChoices` drawn in high contrast while the app draws in it.
pub const ThemeFamilyChoicesWithContrast = @import("appearance/module.zig").ThemeFamilyChoicesWithContrast;
/// A settings page's accent choice: a swatch for the theme family's own accent, then one per `Accent`, and the chosen one's name.
pub const AccentPicker = @import("appearance/module.zig").AccentPicker;
/// An app's fonts as one plain value it keeps and saves: the interface's family and size, the monospaced family and size.
pub const FontSettings = @import("appearance/module.zig").FontSettings;
/// Which of `FontSettings`' two faces a size belongs to.
pub const FontKind = @import("appearance/module.zig").FontKind;

// -----------------------------------------------------------------------------
// Layout (layout/)

/// Children stacked vertically.
pub const VStack = @import("layout/module.zig").VStack;
/// Children side by side.
pub const HStack = @import("layout/module.zig").HStack;
/// Children layered front to back.
pub const ZStack = @import("layout/module.zig").ZStack;
/// Children side by side, wrapping into rows as wide as offered.
pub const FlowStack = @import("layout/module.zig").FlowStack;
/// A slice mapped to views, spliced into the enclosing stack.
pub const ForEach = @import("layout/module.zig").ForEach;
/// Flexible space in a stack.
pub const Spacer = @import("layout/module.zig").Spacer;
/// Flexible space with a least length.
pub const MinSpacer = @import("layout/module.zig").MinSpacer;
/// A hairline across a stack.
pub const Divider = @import("layout/module.zig").Divider;
/// A vertical hairline.
pub const VDivider = @import("layout/module.zig").VDivider;
/// A view that draws nothing.
pub const Empty = @import("layout/module.zig").Empty;
/// A scrolling viewport at the top.
pub const ScrollView = @import("layout/module.zig").ScrollView;
/// A scrolling viewport at a fixed offset.
pub const ScrollViewOffset = @import("layout/module.zig").ScrollViewOffset;
/// A scrolling viewport whose offset lives in a `ScrollState`.
pub const ScrollViewState = @import("layout/module.zig").ScrollViewState;
/// A viewport that scrolls both ways, its offsets in a `ScrollState`.
pub const ScrollViewStateBoth = @import("layout/module.zig").ScrollViewStateBoth;
/// Content built from the size it is laid out at.
pub const GeometryReader = @import("layout/module.zig").GeometryReader;
/// Rows whose cells share columns, as SwiftUI's `Grid`.
pub const Grid = @import("layout/module.zig").Grid;
/// A `Grid`'s row of cells, as SwiftUI's `GridRow`.
pub const GridRow = @import("layout/module.zig").GridRow;
/// A grid that fills rows of a fixed column count.
pub const LazyVGrid = @import("layout/module.zig").LazyVGrid;
/// A grid that fills columns of a fixed row count.
pub const LazyHGrid = @import("layout/module.zig").LazyHGrid;
/// Where a split view's divider sits.
pub const SplitState = @import("layout/module.zig").SplitState;
/// Two panes side by side, like SwiftUI's `HSplitView`.
pub const HSplitView = @import("layout/module.zig").HSplitView;
/// Two panes stacked, like SwiftUI's `VSplitView`.
pub const VSplitView = @import("layout/module.zig").VSplitView;
/// The overlay scrollbars a scroll view draws and drags.
pub const Scrollbar = @import("layout/module.zig").Scrollbar;
/// A scrollbar thumb along one axis.
pub const Thumb = @import("layout/module.zig").Thumb;

// -----------------------------------------------------------------------------
// Lists (lists/)

/// A scrolling list of rows, divider-separated or a sidebar's source list.
pub const List = @import("lists/module.zig").List;
/// A `List`'s section: a header over its rows, as SwiftUI's `Section(header:)`.
pub const ListSection = @import("lists/module.zig").ListSection;
/// How a `List` draws its rows: plain, or a sidebar's source list.
pub const ListStyle = @import("lists/module.zig").ListStyle;
/// One option of a check list: a checkmark column before its content.
pub const CheckRow = @import("lists/module.zig").CheckRow;
/// A choice's rows in a rounded group, hairlines between them.
pub const CheckList = @import("lists/module.zig").CheckList;
/// The colors a `SelectableRow`'s content is drawn in (`selectionText`).
pub const SelectableRowStyle = @import("lists/module.zig").SelectableRowStyle;
/// A list row showing its selection and whether its list has the focus.
pub const SelectableRow = @import("lists/module.zig").SelectableRow;
/// A `SelectableRow` for a dense list: 22pt (a file tree, a sidebar).
pub const SelectableCompactRow = @import("lists/module.zig").SelectableCompactRow;
/// A `SelectableRow` of an icon, a title and a trailing value (`LabeledContent`).
pub const SelectableLabeledRow = @import("lists/module.zig").SelectableLabeledRow;
/// The press-then-drag `ReorderState` and `SwapState` share: an item pressed, dragged past a threshold, let go.
pub const DragTracker = @import("lists/module.zig").DragTracker;
/// A finished reorder: `from`, `to` (`apply` makes it on a slice).
pub const ReorderMove = @import("lists/module.zig").ReorderMove;
/// What a list of `ReorderableRow`s drags (`dropIndex`, `isDragging`, `takeMove`, `cancel`).
pub const ReorderState = @import("lists/module.zig").ReorderState;
/// A list row dragged up or down to reorder its list.
pub const ReorderableRow = @import("lists/module.zig").ReorderableRow;
/// What a `.draggable` view carries and a `.dropDestination` takes, after SwiftUI's `Transferable`: its `index`, its `kind`, and whether it `takes_any` kind.
pub const Transferable = @import("lists/module.zig").Transferable;
/// A finished swap: the cell dragged (`from`) and the cell it was dropped on (`to`).
pub const SwapMove = @import("lists/module.zig").SwapMove;
/// What a set of `.draggable` views drags (`isActive`, `isDragging`, `isTarget`, `offset`, `takeMove`, `cancel`).
pub const SwapState = @import("lists/module.zig").SwapState;
/// One node of an outline: its key, depth and whether it can expand.
pub const OutlineNode = @import("lists/module.zig").OutlineNode;
/// What a list of `OutlineRow`s folds (`isExpanded`, `toggle`, `expandAll`, `collapseAll`, `visible`, `shownNode`).
pub const OutlineState = @import("lists/module.zig").OutlineState;
/// One row of an outline: indented, a chevron, then the app's content.
pub const OutlineRow = @import("lists/module.zig").OutlineRow;
/// The rows a `VirtualList` builds (`visible` says which are in view).
pub const RowRange = @import("lists/module.zig").RowRange;
/// A list that builds only the rows in view.
pub const VirtualList = @import("lists/module.zig").VirtualList;
/// How a `VirtualList` selects: the selection, how rows are named, what Return calls.
pub const VirtualListOptions = @import("lists/module.zig").VirtualListOptions;
/// How a `List` selects and draws (SwiftUI's `List(selection:)`, `.listStyle`).
pub const ListOptions = @import("lists/module.zig").ListOptions;
/// The outline a `List` folds (SwiftUI's `List(_:children:selection:)`).
pub const ListOutline = @import("lists/module.zig").ListOutline;
/// The rows a `List` or `VirtualList` selects several of (`.selections`).
pub const ListSelection = @import("lists/module.zig").ListSelection;
/// A `VirtualList` that also scrolls sideways, as wide as its widest row.
pub const VirtualListBoth = @import("lists/module.zig").VirtualListBoth;
/// A header that folds content away, like SwiftUI's `DisclosureGroup`.
pub const DisclosureGroup = @import("lists/module.zig").DisclosureGroup;
/// A `DisclosureGroup` with an accessory at its header row's trailing edge.
pub const DisclosureGroupAccessory = @import("lists/module.zig").DisclosureGroupAccessory;
/// A label renamed in place: a click while it is selected makes it a field.
pub const EditableText = @import("lists/module.zig").EditableText;
/// An `EditableText`'s text, edit and armed click; app-owned.
pub const EditableTextState = @import("lists/module.zig").EditableTextState;

// -----------------------------------------------------------------------------
// Presentations (presentations/)

/// A question an app asks before something it cannot undo.
pub const Confirm = @import("presentations/module.zig").Confirm;
/// A yes-or-no question's panel, the refusal first.
pub const ConfirmAlert = @import("presentations/module.zig").ConfirmAlert;
/// Which row of a list the pointer rests on, and since when (a `HoverPopover`'s delay).
pub const HoverState = @import("presentations/module.zig").HoverState;
/// A view's details in a popover once the pointer rests on it.
pub const HoverPopover = @import("presentations/module.zig").HoverPopover;
/// The hover hint a view's `.help(text)` shows (`HelpTip.shared()`).
pub const HelpTip = @import("presentations/module.zig").HelpTip;

// -----------------------------------------------------------------------------
// Pane chrome (panes/)

/// An empty pane's message: a quiet title over a wrapped detail, centered.
pub const EmptyState = @import("panes/module.zig").EmptyState;
/// SwiftUI's `ContentUnavailableView`: a glyph, a bold title, a description and actions, centered.
pub const ContentUnavailableView = @import("panes/module.zig").ContentUnavailableView;
/// A pane's title row over a divider, in the accent while the pane has the keys.
pub const PaneTitle = @import("panes/module.zig").PaneTitle;
/// A pane's title block: a title, a one-line description, an accessory.
pub const PaneHeader = @import("panes/module.zig").PaneHeader;

// -----------------------------------------------------------------------------
// Text blocks (controls/)

/// Preformatted text on a tinted panel.
pub const CodeBlock = @import("controls/module.zig").CodeBlock;
/// A quoted block behind a bar.
pub const Quote = @import("controls/module.zig").Quote;
/// A round mark for a row's state.
pub const StatusMark = @import("controls/module.zig").StatusMark;
/// Where the thing a `StatusMark` stands for is.
pub const StatusMarkState = @import("controls/module.zig").StatusMarkState;
/// A small capsule: a mode, a model, an attachment.
pub const Chip = @import("controls/module.zig").Chip;
/// A message bubble.
pub const Bubble = @import("controls/module.zig").Bubble;

// -----------------------------------------------------------------------------
// Forms (forms/)

/// A grouped settings form (`.formStyle(.grouped)`): sections one above the other.
pub const GroupedForm = @import("forms/module.zig").GroupedForm;
/// A grouped form's section: a bold header over a rounded card of rows.
pub const GroupedSection = @import("forms/module.zig").GroupedSection;
/// A grouped form's section with a note wrapped below its card.
pub const GroupedSectionFooter = @import("forms/module.zig").GroupedSectionFooter;
/// A form field: its label over the control, and a line of help under it.
pub const LabeledField = @import("forms/module.zig").LabeledField;
/// A settings form in columns: labels right-aligned in one column, sections divided.
pub const Form = @import("forms/module.zig").Form;
/// A group of a `Form`'s rows.
pub const Section = @import("forms/module.zig").Section;
/// A `Form` row: a label in the form's label column, its controls beside it.
pub const LabeledContent = @import("forms/module.zig").LabeledContent;
/// An app's settings: a toolbar of tabs over the selected page.
pub const Settings = @import("forms/module.zig").Settings;
/// A settings row: a label and its description, a control at the far edge.
pub const SettingRow = @import("forms/module.zig").SettingRow;
/// What a `TokenField` edits: the tokens and their input (`setTokens`, `tokens`, `commit`, `remove`).
pub const TokenFieldState = @import("forms/module.zig").TokenFieldState;
/// A field of short tokens: capsules, then an input that commits on Enter.
pub const TokenField = @import("forms/module.zig").TokenField;
/// A composed field's look: the raised ground, a strong hairline border, a 6pt corner.
pub const FieldChrome = @import("forms/module.zig").FieldChrome;

// -----------------------------------------------------------------------------
// Find (find/)

/// A search field: a magnifying glass, the text, and a clear button.
pub const SearchField = @import("find/module.zig").SearchField;
/// Where a find stands: which match is current, of how many.
pub const FindCount = @import("find/module.zig").FindCount;
/// What a `FindBar`'s field, buttons and keys do (`handleKey`).
pub const FindActions = @import("find/module.zig").FindActions;
/// A find bar's replace row: its field and its buttons.
pub const FindReplace = @import("find/module.zig").FindReplace;
/// What a find's matches were found for: the source, its version, the query and the options.
pub const FindMatchesKey = @import("find/module.zig").FindMatchesKey;
/// A find's matches, kept until what was searched, the query or the options change.
pub const FindMatches = @import("find/module.zig").FindMatches;
/// A text editor's find and replace, which `View.findNavigator` attaches.
pub const TextFindState = @import("find/module.zig").TextFindState;
/// A find bar: a search field, the count, and Previous, Next and Done.
pub const FindBar = @import("find/module.zig").FindBar;

// -----------------------------------------------------------------------------
// Files (files/)

/// What a `FileNode` is: a folder or a file.
pub const FileNodeKind = @import("files/module.zig").FileNodeKind;
/// One entry of a `FileBrowser`'s folder.
pub const FileNode = @import("files/module.zig").FileNode;
/// What a `FileBrowser` picks: a path and what it is.
pub const FilePick = @import("files/module.zig").FilePick;
/// What a `FileBrowser` shows (`open`, `up`, `enter`, `move`, `select`, `pickAlloc`).
pub const FileBrowserState = @import("files/module.zig").FileBrowserState;
/// A local file and folder picker drawn in the window.
pub const FileBrowser = @import("files/module.zig").FileBrowser;

// -----------------------------------------------------------------------------
// Navigation (navigation/)

/// One tab of a `TabView`.
pub const Tab = @import("navigation/module.zig").Tab;
/// Tabs over one shown page.
pub const TabView = @import("navigation/module.zig").TabView;
/// A navigation stack of routes.
pub const NavigationPath = @import("navigation/module.zig").NavigationPath;
/// A sidebar | detail split, the sidebar a drawer that shows and hides.
pub const NavigationSplitView = @import("navigation/module.zig").NavigationSplitView;
/// A `NavigationSplitView`'s visibility, style, fill and detail minimum.
pub const NavigationSplitViewOptions = @import("navigation/module.zig").NavigationSplitViewOptions;
/// Which of a `NavigationSplitView`'s columns show, as SwiftUI's `NavigationSplitViewVisibility`.
pub const NavigationSplitViewVisibility = @import("navigation/module.zig").NavigationSplitViewVisibility;
/// How a `NavigationSplitView` draws its sidebar: a column or an inset glass panel.
pub const NavigationSplitViewStyle = @import("navigation/module.zig").NavigationSplitViewStyle;
/// What a drawer keeps across frames: shown, its dragged width, its slide.
pub const DrawerState = @import("navigation/module.zig").DrawerState;
/// A drawer beside its content, as `NavigationSplitView` and `.inspector` lay them out.
pub const DrawerLayout = @import("navigation/module.zig").DrawerLayout;
/// The round button that shows and hides a drawer.
pub const DrawerToggle = @import("navigation/module.zig").DrawerToggle;
/// A list row that pushes a route: its title and a trailing chevron.
pub const NavigationLink = @import("navigation/module.zig").NavigationLink;
/// A `NavigationLink` row led by an icon.
pub const NavigationLinkIcon = @import("navigation/module.zig").NavigationLinkIcon;
/// A button that pops a route.
pub const NavigationBackButton = @import("navigation/module.zig").NavigationBackButton;

// -----------------------------------------------------------------------------
// Table (table/)

/// The order a column is sorted in (`.forward`, `.reverse`), as SwiftUI's `SortOrder`.
pub const SortOrder = @import("table/module.zig").SortOrder;
/// A `Table`'s sort column and order.
pub const SortColumn = @import("table/module.zig").SortColumn;
/// One column of a `Table`.
pub const TableColumn = @import("table/module.zig").TableColumn;
/// What a `Table` selects: nothing, rows or a cell.
pub const TableSelectionMode = @import("table/module.zig").TableSelectionMode;
/// A `Table` cell, by position.
pub const TableCell = @import("table/module.zig").TableCell;
/// A ⇧-range of a `Table`'s rows, by position.
pub const TableSpan = @import("table/module.zig").TableSpan;
/// A `Table`'s row IDs, type-erased.
pub const TableIdSource = @import("table/module.zig").TableIdSource;
/// What a `Table` keeps between frames (`handleKey`, `invalidate`, the selection).
pub const TableState = @import("table/module.zig").TableState;
/// How a `Table` lays out, selects, sorts and draws its header.
pub const TableOptions = @import("table/module.zig").TableOptions;
/// How a `Table` lays its rows out: `.scrolling` or `.fitted`.
pub const TableLayout = @import("table/module.zig").TableLayout;
/// A `Table`'s context over rows of text, and the cell function that reads them.
pub const TableRows = @import("table/module.zig").TableRows;
/// A table: a header over rows built while in view (or laid inline), with sortable, resizable columns and selection.
pub const Table = @import("table/module.zig").Table;

// -----------------------------------------------------------------------------
// Platform plumbing (platform/)

/// Where the running executable's freedesktop entry stands.
pub const DesktopEntryState = @import("platform/module.zig").DesktopEntryState;
/// What an app's platform layer answers with no window: tests and headless runs.
pub const HeadlessPlatform = @import("platform/module.zig").HeadlessPlatform;
/// Where a window was and how big: what an app saves to reopen it there.
pub const WindowPlace = @import("platform/module.zig").WindowPlace;
/// Which of an app's windows: the main one, or one opened at run time.
pub const WindowId = @import("platform/module.zig").WindowId;
/// Holds a window's place and its dragged dividers for the app to save once they rest.
pub const WindowMemory = @import("platform/module.zig").WindowMemory;
/// What a press in a window does for the window manager (pure; the SDL runtime's `WindowHitTest` maps it to SDL).
pub const WindowHit = @import("platform/module.zig").WindowHit;
/// The window state a `WindowHit` is found from.
pub const WindowHitArea = @import("platform/module.zig").WindowHitArea;
/// Escaped values for a freedesktop desktop entry (`.desktop`).
pub const DesktopEntry = @import("platform/module.zig").DesktopEntry;
/// What `WindowButtons` do: minimize, maximize or restore, close.
pub const WindowActions = @import("platform/module.zig").WindowActions;
/// A platform view the app owns, placed where layout puts it.
pub const NativeView = @import("platform/module.zig").NativeView;

// -----------------------------------------------------------------------------
// Menus (menus/)

/// A button that opens a popover of items.
pub const Menu = @import("menus/module.zig").Menu;
/// A trigger view that opens a popover of items.
pub const ContextMenu = @import("menus/module.zig").ContextMenu;
/// One entry of a pop-up menu, filled under the pointer.
pub const MenuItem = @import("menus/module.zig").MenuItem;
/// A pop-up menu's panel: its entries stacked at a fixed width.
pub const MenuList = @import("menus/module.zig").MenuList;
/// One native (macOS) menu-bar entry.
pub const CommandItem = @import("menus/module.zig").CommandItem;
/// One native (macOS) menu-bar menu.
pub const CommandMenu = @import("menus/module.zig").CommandMenu;
/// Whether a menu entry can be chosen now, asked as its menu opens.
pub const EnabledCallback = @import("menus/module.zig").EnabledCallback;
/// Which systems a menu entry shows on.
pub const MenuOnly = @import("menus/module.zig").MenuOnly;
/// One entry a listing menu entry lists (File → Open Recent's repositories).
pub const ListedMenuItem = @import("menus/module.zig").ListedMenuItem;
/// An app's menus as one table, built into either menu bar.
pub const MenuTable = @import("menus/module.zig").MenuTable;
/// One entry of a `MenuBarMenu`.
pub const MenuBarItem = @import("menus/module.zig").MenuBarItem;
/// One menu of a `MenuBar`: a title and its entries (`fold` makes the narrow bar's `☰`).
pub const MenuBarMenu = @import("menus/module.zig").MenuBarMenu;
/// How a `MenuBar` is drawn (the titles' color on a colored title bar).
pub const MenuBarOptions = @import("menus/module.zig").MenuBarOptions;
/// A menu bar's menus, every one and folded into one `☰`, picked by width (`MenuBarState.shown`).
pub const MenuBarMenus = @import("menus/module.zig").MenuBarMenus;
/// A key an open `MenuBar` reads (`fromKeycode` reads an SDL key event, `toKeycode` makes one).
pub const MenuBarKey = @import("menus/module.zig").MenuBarKey;
/// A `MenuBar`'s state: the open menu, the highlighted entry, an Alt tap under way; takes the app's raw key and mouse events.
pub const MenuBarState = @import("menus/module.zig").MenuBarState;
/// A `MenuBar`'s height, in points.
pub const menu_bar_height = @import("menus/module.zig").menu_bar_height;
/// A menu bar drawn in the window, for systems without a global one.
pub const MenuBar = @import("menus/module.zig").MenuBar;
/// Two menus for the menu bar's unit tests, counting their choices.
pub const TestMenus = @import("menus/module.zig").TestMenus;
/// The text-field context menu (`TextContextMenu.shared()`).
pub const TextContextMenu = @import("menus/module.zig").TextContextMenu;
/// The open menu of a menu-style `Picker`: one at a time, drawn over everything.
pub const PickerMenu = @import("menus/module.zig").PickerMenu;
/// The clipboard the context menu copies to and pastes from.
pub const ClipboardOperations = @import("menus/module.zig").ClipboardOperations;

// -----------------------------------------------------------------------------
// Media playback (media/)

/// Whether a player's item can play.
pub const PlayerStatus = @import("media/module.zig").PlayerStatus;
/// What a player is doing with time: paused, waiting, playing.
pub const PlayerTimeControl = @import("media/module.zig").PlayerTimeControl;
/// One sample of a player's state (`Player.observe`).
pub const PlayerObservation = @import("media/module.zig").PlayerObservation;
/// Audio or subtitles, for `Player.tracks` and `selectTrack`.
pub const PlayerTrackKind = @import("media/module.zig").PlayerTrackKind;
/// How a `Player` plays a live stream (`Player.setLiveOptions`).
pub const PlayerLiveOptions = @import("media/module.zig").PlayerLiveOptions;
/// One audio or subtitle track of a player's item.
pub const PlayerTrack = @import("media/module.zig").PlayerTrack;
/// A platform media player's operations, installed by the SDL runtime.
pub const PlayerBackend = @import("media/module.zig").PlayerBackend;
/// One picture a platform player hands to ziggui to draw, and its generation.
pub const PlayerFrame = @import("media/module.zig").PlayerFrame;
/// A media player modeled on `AVPlayer` (`replaceCurrentItem`, `play`, `seek`, `observe`, `tracks`).
pub const Player = @import("media/module.zig").Player;
/// A player's picture in the view tree.
pub const VideoPlayer = @import("media/module.zig").VideoPlayer;
/// The standard controls over a `VideoPlayer`: full screen, volume, transport, scrubber.
pub const VideoPlayerControls = @import("media/module.zig").VideoPlayerControls;
/// What a `VideoPlayerControls` keeps across frames; app-owned.
pub const VideoPlayerControlsState = @import("media/module.zig").VideoPlayerControlsState;
/// The standard controls with the app's own among them.
pub const VideoPlayerControlsWith = @import("media/module.zig").VideoPlayerControlsWith;
/// The app's views the standard controls place among their own.
pub const VideoPlayerControlsAccessories = @import("media/module.zig").VideoPlayerControlsAccessories;
/// A button drawn as the standard controls' are.
pub const VideoPlayerControlButton = @import("media/module.zig").VideoPlayerControlButton;
/// A menu among the controls: a control button showing its items in a popover.
pub const VideoPlayerControlMenu = @import("media/module.zig").VideoPlayerControlMenu;
/// An audio player's controls in one bar, as a podcast player draws them.
pub const AudioPlayerControls = @import("media/module.zig").AudioPlayerControls;
/// What an `AudioPlayerControls` keeps across frames; app-owned.
pub const AudioPlayerControlsState = @import("media/module.zig").AudioPlayerControlsState;
/// What a capture session is doing.
pub const CaptureState = @import("media/module.zig").CaptureState;
/// One sample of a capture session (`CaptureSession.observe`).
pub const CaptureObservation = @import("media/module.zig").CaptureObservation;
/// A platform's capture operations, installed by the SDL runtime.
pub const CaptureBackend = @import("media/module.zig").CaptureBackend;
/// What a capture source captures: a camera or a device's screen.
pub const CaptureSourceKind = @import("media/module.zig").CaptureSourceKind;
/// What `CaptureSource.list` includes.
pub const CaptureSourceOptions = @import("media/module.zig").CaptureSourceOptions;
/// One camera or screen to capture (`list`, `named`).
pub const CaptureSource = @import("media/module.zig").CaptureSource;
/// How `CaptureSession.start` starts.
pub const CaptureStartOptions = @import("media/module.zig").CaptureStartOptions;
/// A live capture of one source, modeled on `AVCaptureSession` (`start`, `observe`, `setMuted`).
pub const CaptureSession = @import("media/module.zig").CaptureSession;
/// A capture session's live picture in the view tree.
pub const CapturePreview = @import("media/module.zig").CapturePreview;

// -----------------------------------------------------------------------------
// Web content (web/)

/// What a platform web view reports about its page (`WebPage.update`).
pub const WebPageState = @import("web/module.zig").WebPageState;
/// A message a page posted to a bridge, borrowed for the call.
pub const WebPageMessage = @import("web/module.zig").WebPageMessage;
/// What `WebPage.onMessage` calls with each message.
pub const WebPageMessageCallback = @import("web/module.zig").WebPageMessageCallback;
/// What `WebPage.onOpenRequest` calls with an address the page asked to open in a new window.
pub const WebPageOpenCallback = @import("web/module.zig").WebPageOpenCallback;
/// Where a page's download stands.
pub const WebPageDownloadState = @import("web/module.zig").WebPageDownloadState;
/// One report on a page's download.
pub const WebPageDownload = @import("web/module.zig").WebPageDownload;
/// What `WebPage.onDownload` calls with each report.
pub const WebPageDownloadCallback = @import("web/module.zig").WebPageDownloadCallback;
/// A script's outcome: its value as JSON, or why it failed.
pub const WebPageScriptResult = @import("web/module.zig").WebPageScriptResult;
/// What `WebPage.evaluate` calls with the script's result.
pub const WebPageScriptCallback = @import("web/module.zig").WebPageScriptCallback;
/// A picture of a page as it shows (PNG), or why there is none.
pub const WebPageSnapshot = @import("web/module.zig").WebPageSnapshot;
/// What `WebPage.snapshot` calls with the picture.
pub const WebPageSnapshotCallback = @import("web/module.zig").WebPageSnapshotCallback;
/// A web page modeled on SwiftUI's `WebPage` (`load`, navigation, bridges, `onChange`).
pub const WebPage = @import("web/module.zig").WebPage;
/// A platform web view's operations, installed by the SDL runtime.
pub const WebPageBackend = @import("web/module.zig").WebPageBackend;
/// A web page's view in the view tree.
pub const WebView = @import("web/module.zig").WebView;

// -----------------------------------------------------------------------------
// Audio (audio/)

/// One device sound can play through (`AudioOutputs.list`, `Player.setAudioOutput`).
pub const AudioOutput = @import("audio/module.zig").AudioOutput;
/// A platform's audio device listing, installed by the SDL runtime.
pub const AudioOutputBackend = @import("audio/module.zig").AudioOutputBackend;
/// The system's audio outputs, through the installed backend.
pub const AudioOutputs = @import("audio/module.zig").AudioOutputs;
/// Builds the list an audio output backend returns: strings copied, each id once.
pub const AudioOutputCollector = @import("audio/module.zig").AudioOutputCollector;
/// What `AudioClip.decodeWav` refuses, and allocation failure.
pub const AudioClipError = @import("audio/module.zig").AudioClipError;
/// What a WAV file's header says of its sound (`AudioClip.inspectWav`).
pub const AudioClipInfo = @import("audio/module.zig").AudioClipInfo;
/// A mono 16-bit sound in memory, read from and written to WAV bytes (`AudioRecorder`, `AudioClipPlayer`).
pub const AudioClip = @import("audio/module.zig").AudioClip;
/// Which way sound goes through an audio device: recording or playback.
pub const AudioDirection = @import("audio/module.zig").AudioDirection;
/// One device the recorder or the clip player can open (`AudioDevices.list`).
pub const AudioDevice = @import("audio/module.zig").AudioDevice;
/// The platform's audio streams, installed by the SDL runtime.
pub const AudioDeviceBackend = @import("audio/module.zig").AudioDeviceBackend;
/// The installed audio device backend, and its device lists.
pub const AudioDevices = @import("audio/module.zig").AudioDevices;
/// What an `AudioRecorder` is doing: idle, recording or paused.
pub const AudioRecorderStatus = @import("audio/module.zig").AudioRecorderStatus;
/// A microphone recorder modeled on `AVAudioRecorder`, apart from any `Player`.
pub const AudioRecorder = @import("audio/module.zig").AudioRecorder;
/// A live microphone feed, read as it arrives (talk-back, calls), apart from any `Player`.
pub const AudioInput = @import("audio/module.zig").AudioInput;
/// Where a microphone's samples go as the audio thread hears them (`AudioInput.installTap`).
pub const AudioInputTap = @import("audio/module.zig").AudioInputTap;
/// Plays an `AudioClip`, modeled on `AVAudioPlayer`, apart from any `Player`.
pub const AudioClipPlayer = @import("audio/module.zig").AudioClipPlayer;
/// One fake stream of `TestAudioDevices`.
pub const TestAudioStream = @import("audio/module.zig").TestAudioStream;
/// A fake audio device backend for tests.
pub const TestAudioDevices = @import("audio/module.zig").TestAudioDevices;

// -----------------------------------------------------------------------------
// System services (system/)

/// How the window's frames are drawn: GPU, software, or not yet known.
pub const GraphicsRenderer = @import("system/module.zig").GraphicsRenderer;
/// One reading of the system (`SystemInfo.report`).
pub const SystemReport = @import("system/module.zig").SystemReport;
/// The system facts the runtime notes, and the report over them.
pub const SystemInfo = @import("system/module.zig").SystemInfo;
/// What the owner must prove: biometrics, or biometrics else the login password (`LAPolicy`).
pub const AuthenticationPolicy = @import("system/module.zig").AuthenticationPolicy;
/// The biometry a device has: none, Touch ID, Face ID, Optic ID (`LABiometryType`).
pub const BiometryType = @import("system/module.zig").BiometryType;
/// Whether a policy can be evaluated now, or why not.
pub const AuthenticationAvailability = @import("system/module.zig").AuthenticationAvailability;
/// Why an evaluation did not succeed (`LAError`).
pub const AuthenticationFailure = @import("system/module.zig").AuthenticationFailure;
/// How an evaluation ended: succeeded, or failed and why.
pub const AuthenticationResult = @import("system/module.zig").AuthenticationResult;
/// The platform's device-owner authentication, installed by the runtime.
pub const AuthenticationBackend = @import("system/module.zig").AuthenticationBackend;
/// Where an `AuthenticationContext`'s evaluation stands.
pub const AuthenticationStatus = @import("system/module.zig").AuthenticationStatus;
/// Device-owner authentication (Touch ID) modeled on `LAContext`, app-owned and polled.
pub const AuthenticationContext = @import("system/module.zig").AuthenticationContext;
/// A fake authentication backend for tests.
pub const TestAuthentication = @import("system/module.zig").TestAuthentication;
/// A file dialog's filter: a label and its extensions (`.{ .name = "Images", .pattern = "png;gif" }`).
pub const FileFilter = @import("system/module.zig").FileFilter;
/// Which panel a `FileDialogRequest` asks for: open a file, choose a folder, save a file.
pub const FileDialogKind = @import("system/module.zig").FileDialogKind;
/// One panel as `FileDialog` hands it to the backend.
pub const FileDialogRequest = @import("system/module.zig").FileDialogRequest;
/// The platform's open and save panels, installed by the runtime.
pub const FileDialogBackend = @import("system/module.zig").FileDialogBackend;
/// What an open panel offers (filters, macOS content types) and the folder it opens in.
pub const FileDialogOptions = @import("system/module.zig").FileDialogOptions;
/// What a save panel offers, the folder it opens in and the name it starts with.
pub const FileSaveOptions = @import("system/module.zig").FileSaveOptions;
/// What a finished `FileDialog` returned.
pub const FileDialogResult = @import("system/module.zig").FileDialogResult;
/// The system's open and save panels, one at a time, each outcome sent on the UI thread by `resultsPublisher()`.
pub const FileDialog = @import("system/module.zig").FileDialog;
/// A fake file dialog backend for tests.
pub const TestFileDialog = @import("system/module.zig").TestFileDialog;
/// The platform's clipboard and URL handler, installed by the runtime.
pub const ClipboardBackend = @import("system/module.zig").ClipboardBackend;
/// The system clipboard and the OS URL handler.
pub const Clipboard = @import("system/module.zig").Clipboard;
/// A fake clipboard backend for tests.
pub const TestClipboard = @import("system/module.zig").TestClipboard;
/// The platform's time zone and clock style, installed by the runtime.
pub const TimeZoneBackend = @import("system/module.zig").TimeZoneBackend;
/// The device's time zone (UTC headless): offsets, local parts, the clock style.
pub const TimeZone = @import("system/module.zig").TimeZone;
/// A moment broken into its calendar's and clock's parts.
pub const DateComponents = @import("system/module.zig").DateComponents;
/// The platform's keychain (generic-password items by service and account), installed by the runtime.
pub const KeychainBackend = @import("system/module.zig").KeychainBackend;
/// One service's secrets in the system keychain (none kept headless).
pub const Keychain = @import("system/module.zig").Keychain;
/// A fake keychain backend for tests, held in memory.
pub const TestKeychain = @import("system/module.zig").TestKeychain;
/// Whether the app may show notifications.
pub const UserNotificationAuthorization = @import("system/module.zig").UserNotificationAuthorization;
/// One button on a notification.
pub const UserNotificationAction = @import("system/module.zig").UserNotificationAction;
/// A notification to show.
pub const UserNotification = @import("system/module.zig").UserNotification;
/// The platform's notification banners, installed by the runtime.
pub const UserNotificationBackend = @import("system/module.zig").UserNotificationBackend;
/// A click on a notification or one of its buttons.
pub const UserNotificationResponse = @import("system/module.zig").UserNotificationResponse;
/// The system's notification banners, and the clicks on them.
pub const UserNotifications = @import("system/module.zig").UserNotifications;
/// A fake notifications backend for tests.
pub const TestUserNotifications = @import("system/module.zig").TestUserNotifications;
/// Whether an app lets the screensaver and sleep come while it is open (both, by default).
pub const PowerSettings = @import("system/module.zig").PowerSettings;
/// The platform's power assertions, installed by the runtime.
pub const PowerAssertionBackend = @import("system/module.zig").PowerAssertionBackend;
/// The screensaver and sleep the app keeps away.
pub const PowerAssertions = @import("system/module.zig").PowerAssertions;

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    // Nothing here does I/O to trace.
    _ = log;
    _ = @import("view_engine_test.zig");
    _ = @import("integration_test.zig");
    _ = @import("focus_test.zig");
}
