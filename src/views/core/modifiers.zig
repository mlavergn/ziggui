//! The modifiers a `View` carries around its content: padding, frame,
//! background, foreground, font, input handlers, overlays.

const std = @import("std");
const log = std.log.scoped(.ziggui_modifiers);
const mod = @import("module.zig");
const views = @import("../module.zig");
const renderer = @import("renderer");

/// A `.sheet`/`.alert`/`.popover` modifier: present `content` over everything
/// while `presented` is true. `content` is heap-stored in the build arena.
pub const OverlayModifier = struct {
    const Self = @This();

    /// Whether the overlay shows; a tap outside it sets this false.
    presented: renderer.Binding(bool),

    /// What the overlay shows.
    content: *const mod.View,

    /// How it is drawn.
    style: views.OverlayStyle,
};

/// The modifiers applied around a view's content.
pub const Modifiers = struct {
    const Self = @This();

    /// Space around the content.
    padding: ?renderer.EdgeInsets = null,
    /// Fixed, minimum or maximum sizes.
    frame: ?views.FrameSpecification = null,
    /// Takes its ideal width whatever it is offered (see `View.fixedSize`).
    fixed_width: bool = false,
    /// What is painted behind the content.
    background: ?views.Fill = null,
    /// The corner radius of the background, border and clip.
    corner_radius: f32 = 0,
    /// The text and glyph color the subtree inherits.
    foreground: ?renderer.Color = null,
    /// The text style the subtree inherits.
    font: ?views.FontToken = null,
    /// The font family the subtree draws in (`.font(.custom(name, size))`),
    /// or null to inherit; borrowed, it must outlive the frame.
    font_family: ?[]const u8 = null,
    /// The app's fonts the subtree draws in (`.appFonts()`, as
    /// `BuildScope.setFonts` published them): every text style scaled, the
    /// interface and monospaced families; in the build arena, or null to inherit.
    app_fonts: ?*const views.FontSettings = null,
    /// Overrides the weight a `.font()` token (or the inherited style) implies.
    weight: ?renderer.FontWeight = null,
    /// A point size, overriding the font token's.
    size: ?f32 = null,
    /// Italic text.
    italic: bool = false,
    /// Monospaced text.
    mono: bool = false,
    /// A border drawn in front of the content.
    border_color: ?renderer.Color = null,
    /// The border's width.
    border_width: f32 = 1,
    /// The border's dash and gap lengths, in points, for a dashed border (SwiftUI's `StrokeStyle(dash:)`); null for solid.
    border_dash: ?[2]f32 = null,
    /// The subtree's opacity.
    opacity: f32 = 1,
    /// How far the subtree paints, and takes input, from where it is laid
    /// out (see `View.offset`).
    offset: renderer.Point = .{},
    /// A color laid over the content, in its frame and corner radius, under
    /// the border (see `View.overlayFill`).
    overlay_fill: ?renderer.Color = null,
    /// A view painted over the rest of the window, after every other view and
    /// before the overlays, at its own size, centred on this view's frame and
    /// moved by its own `.offset`: a drag's preview (`View.draggable`), which the
    /// views painted after this one would otherwise cover. It takes no room.
    drag_preview: ?*const mod.View = null,
    /// Called on a primary tap.
    on_tap: ?mod.Callback = null,
    /// Called as the pointer drags after a press here.
    on_drag: ?mod.DragCallback = null,
    /// Content is clipped to the view's frame (see `View.clipped`).
    clipped: bool = false,
    /// Right-click (see `View.onSecondaryTap`).
    on_secondary: ?mod.Callback = null,
    /// A background painted only while the cursor is within this view's frame
    /// (see `Context.hover_point`). Gives menu rows / list rows a live hover
    /// highlight without per-widget state.
    hover_fill: ?renderer.Color = null,
    /// Told when the pointer enters or leaves this view's frame (see `View.onHover`).
    on_hover: ?mod.HoverCallback = null,
    /// The keyboard-focus modifiers (`.focusable`, `.focused`,
    /// `.focusInteractions`, `.focusEffectDisabled`, `.onKeyPress`,
    /// `.onMoveCommand`, `.onExitCommand`), in the build arena; null for none.
    focus: ?*const mod.FocusModifiers = null,
    /// The hover hint shown once the pointer rests on this view (see `View.help`).
    help: []const u8 = "",
    /// A drawer's widths, in the build arena, as a `NavigationSplitView`'s
    /// sidebar or an inspector's view asks for them
    /// (`.navigationSplitViewColumnWidth()`, `.inspectorColumnWidth()`);
    /// null for the drawer's defaults.
    column_width: ?*const views.ColumnWidth = null,
    /// Whether an inspector's view draws a hairline toward the view it is
    /// on (see `View.inspectorDivider`); null for the default, one.
    inspector_divider: ?bool = null,
    /// This view's frame stays live while a popover is open: the popover's
    /// tap-to-dismiss region leaves it out (see `View.popoverPassthrough`).
    popover_passthrough: bool = false,
    /// This view's frame stays live while a sheet or alert is open: the
    /// modal's tap-to-dismiss region leaves it out (see `View.modalPassthrough`).
    modal_passthrough: bool = false,
    /// Where this view, presented as a sheet or alert, stands in the window
    /// (see `View.presentationPlacement`).
    presentation_placement: views.PresentationPlacement = .center,
    /// Fired when a focused `TextField` is submitted (Enter). Stashed on the
    /// field's `TextFieldState` during paint; see `Focus.submit`.
    on_submit: ?mod.Callback = null,
    /// The subtree is drawn dimmed and takes no input.
    disabled: bool = false,
    /// Marks this view as a hover scope: descendants with `reveal_on_hover`
    /// paint (and take taps) only while the cursor is inside this view.
    hover_scope: bool = false,
    /// A rich-text view whose text can be drag-selected and copied (see `TextSelection`).
    selectable: bool = false,
    /// Which of the frame's selectable views with the same text this one is,
    /// in build order (see `BuildScope.selectionOrdinal`), so identical
    /// paragraphs select apart.
    selection_ordinal: u32 = 0,
    /// An explicit selection identity (`.selectionId`), in place of the text.
    selection_id: ?u64 = null,
    /// What this view is (`.id`), carried by its tap region, so a double
    /// click counts only two presses on the same thing.
    id: ?u64 = null,
    /// The pointer's look over this view (`.pointerStyle()`), carried by its
    /// tap, secondary-tap and drag regions; null leaves it to what is under it.
    pointer_style: ?views.PointerStyle = null,
    /// Painted only while the cursor is inside the nearest `hover_scope`.
    reveal_on_hover: bool = false,
    /// Painted only while the cursor is outside the nearest `hover_scope`.
    conceal_on_hover: bool = false,
    /// How the `TextField`s in this subtree draw their chrome, or null to
    /// inherit. See `.textFieldStyle()`.
    text_field_style: ?views.TextFieldStyle = null,
    /// How the buttons in this subtree draw their chrome, or null to
    /// inherit. See `.buttonStyle()`.
    button_style: ?views.ButtonStyle = null,
    /// How the `WrappedText`s in this subtree line up their lines, or null to
    /// inherit. See `.multilineTextAlignment()`.
    text_alignment: ?views.TextAlignment = null,
    /// The most lines a `WrappedText` shows, the last ending in an ellipsis
    /// when the text runs on, or null for all of them. See `.lineLimit()`.
    line_limit: ?u16 = null,
    /// How the cells of this cell's `Grid` column line up across, or null to
    /// leave it to the grid. See `.gridColumnAlignment()`.
    grid_column_alignment: ?renderer.HorizontalAlignment = null,
    /// How the `TextEditor`s in this subtree draw their chrome, or null to
    /// inherit. See `.textEditorStyle()`.
    text_editor_style: ?views.TextEditorStyle = null,
    /// A `TextEditor`'s inner margin around its text, or null for 8pt. See
    /// `.contentMargins()`.
    content_margins: ?f32 = null,
    /// A `TextEditor`'s hint while it is empty, drawn where its text starts.
    editor_placeholder: []const u8 = "",
    /// A `TextField` that shows bullets instead of its text (API keys).
    secure: bool = false,
    /// Overlays presented from this view (sheets/alerts/popovers). A slice so a
    /// view can stack more than one — chaining `.sheet(...).alert(...)` appends
    /// rather than overwriting.
    overlay: []const OverlayModifier = &.{},
    /// As an overlay's content: the overlay opened because the pointer rested
    /// on its anchor (`HoverPopover`), not because it was asked for, so a
    /// press that brings its window forward is not meant for it.
    opened_by_hover: bool = false,
    /// Overrides the auto-derived accessibility label for this view.
    a11y_label: ?[]const u8 = null,
    /// Hides this view (and its subtree) from the accessibility tree.
    a11y_hidden: bool = false,
    /// A stable name for this view's accessibility node, for tests and UI
    /// automation to find it by (`accessibilityIdentifier`); empty for none.
    a11y_identifier: []const u8 = "",
    /// Accessibility traits added to this view (`accessibilityAddTraits`).
    a11y_traits: views.AccessibilityTraits = .{},
    /// Draw the theme's freestanding Liquid Glass surface behind this view
    /// (SwiftUI's `.glassEffect()`): a capsule by default, or the view's
    /// `corner_radius` when one is set. See `Painter.glass_surface`.
    glass_effect: bool = false,
    /// Single-line text that shrinks to its proposed width and is tail-truncated
    /// with an ellipsis when it doesn't fit (SwiftUI `.lineLimit(1).truncationMode(.tail)`).
    /// Every `Text` now truncates, so this only records that the caller expects
    /// it. Only meaningful on a `Text`. See `.truncated()`.
    truncate: bool = false,
    /// Where a `Text` too long for its width is cut: its tail (the default)
    /// or its middle. See `.truncationMode()`.
    truncation_mode: views.TruncationMode = .tail,
    /// An `Image` that scales to fit its frame, preserving aspect ratio and
    /// centering (letterboxed) — instead of rendering at fixed native pixels.
    /// See `.scaledToFit()`.
    scaled_to_fit: bool = false,
    /// A `TextEditor` that word-wraps long lines to its width (no horizontal
    /// scroll); with line numbers, each line's number marks its first row.
    /// See `.softWrap()`.
    soft_wrap: bool = false,
    /// How the `Toggle`s in this subtree draw, or null to inherit. See `.toggleStyle()`.
    toggle_style: ?views.ToggleStyle = null,
    /// How the checkbox `Toggle`s in this subtree draw their box, or null to
    /// inherit. See `.checkboxStyle()`.
    checkbox_style: ?views.CheckboxStyle = null,
    /// How the `Picker`s in this subtree draw, or null to inherit. See `.pickerStyle()`.
    picker_style: ?views.PickerStyle = null,
    /// The colors the `TextEditor`s in this subtree draw in, or null to
    /// inherit (in the build arena). See `.textEditorColors()`.
    text_editor_colors: ?*const views.TextEditorColors = null,
    /// Whether the scroll views in this subtree draw their scrollbars, or
    /// null to inherit. See `.scrollIndicators()`.
    scroll_indicators: ?views.ScrollIndicatorVisibility = null,
    /// The scroll view holding this view scrolls it into sight (a list's row
    /// its keys moved to, `ScrollTarget`); it paints even when out of sight.
    scroll_target: bool = false,
    /// A `Form`: its subtree's form labels share a column as wide as the
    /// widest of them, and its toggles default to checkboxes.
    form_columns: bool = false,
    /// A `LabeledContent`'s label: framed to its `Form`'s label column, its
    /// text at the trailing edge.
    form_label: bool = false,
    /// A `ListSection`'s header: its `List` draws it as the section's
    /// heading, never selected, the keys passing over it.
    list_section_header: bool = false,
    /// A `List` row its selection passes over (SwiftUI's
    /// `.selectionDisabled()`): drawn as a row, never selected, no tap or
    /// hover of the list's, the keys moving past it.
    selection_disabled: bool = false,
};

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    // Nothing here does I/O to trace.
    _ = log;
}
