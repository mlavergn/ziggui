//! The declarative view: a `Kind` (its content) plus a `Modifiers` bundle
//! (padding, frame, background, foreground, on-tap, …) applied around it via
//! a fluent, chainable API, as in SwiftUI:
//!
//!     VStack(.{
//!         Text("Hello").font(.title).foregroundStyle(theme.accent),
//!         Button("Tap", on_tap).padding(8),
//!     })
//!
//! A view tree is lowered to a layout tree (`ViewLowering`), arranged by the
//! renderer's layout engine, then painted by co-walking the views with the
//! layout's frames (`ViewPainter`).

const std = @import("std");
const log = std.log.scoped(.ziggui_view);
const mod = @import("module.zig");
const views = @import("../module.zig");
const renderer = @import("renderer");
/// The width or height a filling frame asks for.
const infinity = std.math.inf(f32);

/// The width, in points, of the outline round the `.dropDestination` a drag
/// would drop on.
const drop_target_border_width: f32 = 2;

/// A node of the view tree.
pub const View = struct {
    const Self = @This();

    /// In Debug builds, how many `.background`s replaced one already set on the same view. A modifier is a slot,
    /// not a layer as in SwiftUI: the second background wins and the first is lost. Wrap the view in a stack to
    /// layer two, or say `replacingBackground` when replacing is meant. Tests read it to find such views.
    pub var replaced_backgrounds = std.atomic.Value(u32).init(0);
    /// In Debug builds, also print where each replaced background was set (for finding them).
    pub var trace_replaced_backgrounds: bool = false;
    /// Whether the warning about a replaced background was logged: once a
    /// process, since a view tree is built every frame.
    var warned_replaced_background = std.atomic.Value(bool).init(false);

    /// What the view is.
    kind: mod.Kind,

    /// The modifiers applied around it.
    modifiers: mod.Modifiers = .{},

    /// Pads every side by `amount`.
    ///
    /// - `self`: the view.
    /// - `amount`: the padding, in points.
    /// - Returns: the padded view.
    pub fn padding(self: *const Self, amount: f32) Self {
        var view = self.*;
        view.modifiers.padding = renderer.EdgeInsets.all(amount);
        return view;
    }

    /// Pads each side by its own amount.
    ///
    /// - `self`: the view.
    /// - `insets`: the padding per side.
    /// - Returns: the padded view.
    pub fn paddingInsets(self: *const Self, insets: renderer.EdgeInsets) Self {
        var view = self.*;
        view.modifiers.padding = insets;
        return view;
    }

    /// Fixes the width and height.
    ///
    /// - `self`: the view.
    /// - `width`: the width.
    /// - `height`: the height.
    /// - Returns: the framed view.
    pub fn frame(self: *const Self, width: f32, height: f32) Self {
        var view = self.*;
        var frame_specification = view.modifiers.frame orelse views.FrameSpecification{};
        frame_specification.width = width;
        frame_specification.height = height;
        view.modifiers.frame = frame_specification;
        return view;
    }

    /// Fixes the width.
    ///
    /// - `self`: the view.
    /// - `width`: the width.
    /// - Returns: the framed view.
    pub fn frameWidth(self: *const Self, width: f32) Self {
        var view = self.*;
        var frame_specification = view.modifiers.frame orelse views.FrameSpecification{};
        frame_specification.width = width;
        view.modifiers.frame = frame_specification;
        return view;
    }

    /// Fixes the height.
    ///
    /// - `self`: the view.
    /// - `height`: the height.
    /// - Returns: the framed view.
    pub fn frameHeight(self: *const Self, height: f32) Self {
        var view = self.*;
        var frame_specification = view.modifiers.frame orelse views.FrameSpecification{};
        frame_specification.height = height;
        view.modifiers.frame = frame_specification;
        return view;
    }

    /// Caps the width at `width` (SwiftUI `.frame(maxWidth: width)`): hugs its
    /// content up to `width`, then wraps.
    ///
    /// - `self`: the view.
    /// - `width`: the greatest width.
    /// - Returns: the framed view.
    pub fn frameCap(self: *const Self, width: f32) Self {
        var view = self.*;
        var frame_specification = view.modifiers.frame orelse views.FrameSpecification{};
        frame_specification.max_width = width;
        view.modifiers.frame = frame_specification;
        return view;
    }

    /// Floors the width at `width` (SwiftUI `.frame(minWidth: width)`): never
    /// narrower than `width`, wider when its content or the proposal asks. A
    /// sheet or alert counts it in the least width it widens to.
    ///
    /// - `self`: the view.
    /// - `width`: the least width.
    /// - Returns: the framed view.
    pub fn frameMinWidth(self: *const Self, width: f32) Self {
        var view = self.*;
        var frame_specification = view.modifiers.frame orelse views.FrameSpecification{};
        frame_specification.min_width = width;
        view.modifiers.frame = frame_specification;
        return view;
    }

    /// Keeps the view at least `height` tall (SwiftUI
    /// `.frame(minHeight:)`): never shorter than `height`, taller when its
    /// content asks.
    ///
    /// - `self`: the view.
    /// - `height`: the least height.
    /// - Returns: the framed view.
    pub fn frameMinHeight(self: *const Self, height: f32) Self {
        var view = self.*;
        var frame_specification = view.modifiers.frame orelse views.FrameSpecification{};
        frame_specification.min_height = height;
        view.modifiers.frame = frame_specification;
        return view;
    }

    /// Keeps the view at its ideal width whatever it is offered (SwiftUI
    /// `.fixedSize(horizontal: true, vertical: false)`): a `Toggle` beside a
    /// `Spacer` keeps its switch by its label instead of sharing the slack.
    ///
    /// - `self`: the view.
    /// - Returns: the view, fixed at its ideal width.
    pub fn fixedSize(self: *const Self) Self {
        var view = self.*;
        view.modifiers.fixed_width = true;
        return view;
    }

    /// Expands to fill the available width (SwiftUI `.frame(maxWidth: .infinity)`).
    /// It undoes a `.fixedSize()` the view came with, so a control that keeps
    /// its ideal width by default (`SegmentedControl`) stretches when asked.
    ///
    /// - `self`: the view.
    /// - Returns: the filling view.
    pub fn frameMaxWidth(self: *const Self) Self {
        var view = self.*;
        view.modifiers.fixed_width = false;
        var frame_specification = view.modifiers.frame orelse views.FrameSpecification{};
        frame_specification.max_width = infinity;
        view.modifiers.frame = frame_specification;
        return view;
    }

    /// Expands to fill the available height.
    ///
    /// - `self`: the view.
    /// - Returns: the filling view.
    pub fn frameMaxHeight(self: *const Self) Self {
        var view = self.*;
        var frame_specification = view.modifiers.frame orelse views.FrameSpecification{};
        frame_specification.max_height = infinity;
        view.modifiers.frame = frame_specification;
        return view;
    }

    /// Places the child within its frame box at the given alignment (the frame
    /// otherwise centers it). Pair with `frameWidth`/`frameMaxWidth` to leading-
    /// or trailing-align a cell's content.
    ///
    /// - `self`: the view.
    /// - `alignment_in_frame`: where the child sits.
    /// - Returns: the aligned view.
    pub fn frameAlign(self: *const Self, alignment_in_frame: renderer.Alignment) Self {
        var view = self.*;
        var frame_specification = view.modifiers.frame orelse views.FrameSpecification{};
        frame_specification.alignment = alignment_in_frame;
        view.modifiers.frame = frame_specification;
        return view;
    }

    /// Keeps a `Text` on one line, shrinking it to the width it's offered and
    /// adding a trailing ellipsis when it overflows (SwiftUI `.lineLimit(1)`).
    /// Every `Text` now does this; the modifier says so where a cut is
    /// expected, and becomes `.lineLimit(1)` when `Text` wraps by default.
    ///
    /// - `self`: the view.
    /// - Returns: the truncating view.
    pub fn truncated(self: *const Self) Self {
        var view = self.*;
        view.modifiers.truncate = true;
        return view;
    }

    /// Where a `Text` too long for its width loses characters for the
    /// ellipsis (SwiftUI `.truncationMode()`): `.middle` keeps both ends, as
    /// a path shows ("/Users/…/settings.json"); `.head` keeps the end ("…/settings.json:12").
    ///
    /// - `self`: the view.
    /// - `mode`: where to cut.
    /// - Returns: the view.
    pub fn truncationMode(self: *const Self, mode: views.TruncationMode) Self {
        var view = self.*;
        view.modifiers.truncate = true;
        view.modifiers.truncation_mode = mode;
        return view;
    }

    /// Lets an `Image` scale to the room it's given, preserving its aspect
    /// ratio and centered (SwiftUI's `.resizable().aspectRatio(contentMode: .fit)`),
    /// instead of rendering at fixed native pixels and overflowing: offered a
    /// width, it is as tall as that width makes it; offered both, it fits
    /// inside them; offered nothing, it is its pixels' size. Pair it with a
    /// frame: `.frame(w, h)` to fit a box, `.frameCap(w)` to draw at most `w`
    /// wide and narrower when that is all there is.
    ///
    /// - `self`: the view.
    /// - Returns: the scaling view.
    pub fn scaledToFit(self: *const Self) Self {
        var view = self.*;
        view.modifiers.scaled_to_fit = true;
        return view;
    }

    /// Word-wraps a `TextEditor` to its width; with line numbers, each line's
    /// number marks its first row. No effect on other views.
    ///
    /// - `self`: the view.
    /// - Returns: the wrapping view.
    pub fn softWrap(self: *const Self) Self {
        var view = self.*;
        view.modifiers.soft_wrap = true;
        return view;
    }

    /// Sets the colors the `TextEditor`s in this subtree draw their caret,
    /// selection, gutter, current line and find matches in (each null keeps
    /// the theme's). Its chrome is `.textEditorStyle()`.
    ///
    /// - `self`: the view.
    /// - `colors`: the colors; copied into the build arena.
    /// - Returns: the view with its editor colors.
    pub fn textEditorColors(self: *const Self, colors: views.TextEditorColors) Self {
        var view = self.*;
        const kept = mod.BuildScope.shared().allocator().create(views.TextEditorColors) catch @panic("oom");
        kept.* = colors;
        view.modifiers.text_editor_colors = kept;
        return view;
    }

    /// Gives a `TextEditor` a find navigator, as SwiftUI's
    /// `.findNavigator(isPresented:)`: while `is_presented` is true a
    /// `FindBar` (and its replace row once asked for) shows above the text
    /// and the editor marks the matches; ⌘F and ⌥⌘F (Ctrl+F and Ctrl+H off
    /// macOS) open it from the editor. Any other view is returned as it is.
    ///
    /// - `self`: the editor.
    /// - `is_presented`: whether the bar shows; the find sets it as it opens and closes.
    /// - `find`: the find's state; app-owned.
    /// - Returns: the editor, with the bar above it while it shows.
    pub fn findNavigator(self: *const Self, is_presented: renderer.Binding(bool), find: *views.TextFindState) Self {
        return find.navigate(self.*, is_presented);
    }

    /// Paints a color behind the view.
    ///
    /// - `self`: the view.
    /// - `color`: the background color.
    /// - Returns: the view with a background.
    pub fn background(self: *const Self, color: renderer.Color) Self {
        return self.settingBackground(.{ .color = color });
    }

    /// Paints a color behind the view in place of the background it has, on purpose: no Debug-build warning.
    ///
    /// - `self`: the view.
    /// - `color`: the background color.
    /// - Returns: the view with that background alone.
    pub fn replacingBackground(self: *const Self, color: renderer.Color) Self {
        var view = self.*;
        view.modifiers.background = .{ .color = color };
        return view;
    }

    /// Paints a fill (color, gradient, material) behind the view.
    ///
    /// - `self`: the view.
    /// - `fill`: the background fill.
    /// - Returns: the view with a background.
    pub fn backgroundFill(self: *const Self, fill: views.Fill) Self {
        return self.settingBackground(fill);
    }

    /// Uses a frosted `Material` (vibrancy) as the background — it blurs and tints
    /// whatever is drawn beneath this view.
    ///
    /// - `self`: the view.
    /// - `material`: the frost level.
    /// - Returns: the view with a material background.
    pub fn backgroundMaterial(self: *const Self, material: views.Material) Self {
        return self.settingBackground(.{ .material = material });
    }

    /// Sets the text and glyph color the subtree inherits (SwiftUI's
    /// `.foregroundStyle`, given a color).
    ///
    /// - `self`: the view.
    /// - `color`: the foreground color.
    /// - Returns: the tinted view.
    pub fn foregroundStyle(self: *const Self, color: renderer.Color) Self {
        var view = self.*;
        view.modifiers.foreground = color;
        return view;
    }

    /// Sets the text style the subtree inherits: a semantic size of the
    /// theme's type scale (`.font(.body)`), a size (`.font(.system(13))`,
    /// SwiftUI's `Font.system(size:)`), or a registered family at a size
    /// (`.font(Font.custom("Noto Serif", 15))`, SwiftUI's `Font.custom`). A size
    /// or family keeps the weight, italic and monospace set around it.
    ///
    /// - `self`: the view.
    /// - `font_choice`: the font.
    /// - Returns: the styled view.
    pub fn font(self: *const Self, font_choice: views.Font) Self {
        var view = self.*;
        switch (font_choice) {
            .named => |custom| {
                view.modifiers.font = null;
                view.modifiers.font_family = custom.name;
                view.modifiers.size = custom.size;
            },
            .sized => |size| {
                view.modifiers.font = null;
                view.modifiers.size = size;
            },
            else => view.modifiers.font = font_choice.token(),
        }
        return view;
    }

    /// Draws the subtree in the app's fonts, as `BuildScope.setFonts`
    /// published them this frame: every text style of the theme's type
    /// scale, and the inherited size, scaled by `FontSettings.uiScale`,
    /// unstyled text in the interface family, `.monospaced()` text in the
    /// monospaced family. A size given in points (`.font(.system(…))`) and a
    /// family named (`.font(.custom(…))`) on a view inside it are kept as
    /// given; set around it, they are not: an inherited size is scaled, and
    /// the families become the app's. Inside another `.appFonts()` the sizes
    /// are not scaled again. Put it on an app's content, not on its window
    /// chrome, which keeps the platform's sizes.
    ///
    /// - `self`: the view.
    /// - Returns: the styled view.
    pub fn appFonts(self: *const Self) Self {
        var view = self.*;
        const kept = mod.BuildScope.shared().allocator().create(views.FontSettings) catch @panic("oom");
        kept.* = mod.BuildScope.shared().fonts();
        view.modifiers.app_fonts = kept;
        return view;
    }

    /// Overrides the text weight (SwiftUI's `.fontWeight`).
    ///
    /// - `self`: the view.
    /// - `font_weight`: the weight.
    /// - Returns: the styled view.
    pub fn fontWeight(self: *const Self, font_weight: renderer.FontWeight) Self {
        var view = self.*;
        view.modifiers.weight = font_weight;
        return view;
    }

    /// Italic text.
    ///
    /// - `self`: the view.
    /// - Returns: the styled view.
    pub fn italic(self: *const Self) Self {
        var view = self.*;
        view.modifiers.italic = true;
        return view;
    }

    /// Draws the text in the monospaced face (JetBrains Mono; SwiftUI's `.monospaced()`).
    ///
    /// - `self`: the view.
    /// - Returns: the styled view.
    pub fn monospaced(self: *const Self) Self {
        var view = self.*;
        view.modifiers.mono = true;
        return view;
    }

    /// Rounds the background, border and clip.
    ///
    /// - `self`: the view.
    /// - `radius`: the corner radius.
    /// - Returns: the rounded view.
    pub fn cornerRadius(self: *const Self, radius: f32) Self {
        var view = self.*;
        view.modifiers.corner_radius = radius;
        return view;
    }

    /// Draws the theme's freestanding Liquid Glass surface behind this view
    /// (SwiftUI's `.glassEffect()`): frost + sheen + rim, as a capsule by
    /// default or rounded to `.cornerRadius(r)` when one is set. Use it for
    /// toolbar pill clusters, floating bars, and inset sidebar panels.
    ///
    /// - `self`: the view.
    /// - Returns: the glass-backed view.
    pub fn glassEffect(self: *const Self) Self {
        var view = self.*;
        view.modifiers.glass_effect = true;
        return view;
    }

    /// Draws a solid border in front of the view, replacing a dashed one
    /// (`borderDashed`) as a modifier replaces its slot.
    ///
    /// - `self`: the view.
    /// - `color`: the border color.
    /// - `width`: the border width.
    /// - Returns: the bordered view.
    pub fn border(self: *const Self, color: renderer.Color, width: f32) Self {
        var view = self.*;
        view.modifiers.border_color = color;
        view.modifiers.border_width = width;
        view.modifiers.border_dash = null;
        return view;
    }

    /// Draws a dashed border in front of the content, following its corner
    /// radius (SwiftUI's `strokeBorder(_:style: StrokeStyle(lineWidth:dash:))`).
    ///
    /// - `self`: the view.
    /// - `color`: the border's color.
    /// - `width`: its width.
    /// - `dash`: each dash's length, in points.
    /// - `gap`: each gap's length, in points.
    /// - Returns: the bordered view.
    pub fn borderDashed(self: *const Self, color: renderer.Color, width: f32, dash: f32, gap: f32) Self {
        var view = self.*;
        view.modifiers.border_color = color;
        view.modifiers.border_width = width;
        view.modifiers.border_dash = .{ @max(dash, 0.5), @max(gap, 0.5) };
        return view;
    }

    /// The hint a `TextEditor` shows while empty, wrapped and placed exactly
    /// where typed text (and the caret) will start.
    ///
    /// - `self`: the view.
    /// - `hint`: the placeholder text.
    /// - Returns: the editor with a placeholder.
    pub fn placeholder(self: *const Self, hint: []const u8) Self {
        var view = self.*;
        view.modifiers.editor_placeholder = hint;
        return view;
    }

    /// Sets how the `TextField`s in this subtree draw their chrome (SwiftUI's
    /// `.textFieldStyle()`): `.plain` draws the text alone, for a field
    /// whose container draws the ground (`FieldChrome`, a search field).
    ///
    /// - `self`: the view.
    /// - `style`: `.automatic` (the theme's field) or `.plain`.
    /// - Returns: the styled view.
    pub fn textFieldStyle(self: *const Self, style: views.TextFieldStyle) Self {
        var view = self.*;
        view.modifiers.text_field_style = style;
        return view;
    }

    /// Sets how the buttons in this subtree draw their chrome (SwiftUI's
    /// `.buttonStyle()`): `.borderless` draws an `IconButton`'s glyph alone,
    /// lit under the pointer, or a `Button`'s title alone in the accent.
    ///
    /// - `self`: the view.
    /// - `style`: `.automatic` (the theme's button), `.borderless`,
    ///   `.accessoryBar` (no chrome until the pointer is over it), or `.link`
    ///   (the title alone, unpadded, in the font around it).
    /// - Returns: the styled view.
    pub fn buttonStyle(self: *const Self, style: views.ButtonStyle) Self {
        var view = self.*;
        view.modifiers.button_style = style;
        return view;
    }

    /// Sets how the `WrappedText`s in this subtree line up their lines
    /// (SwiftUI's `.multilineTextAlignment()`): each line from the leading
    /// edge, centered, or to the trailing edge.
    ///
    /// - `self`: the view.
    /// - `lines`: `.leading`, `.center` or `.trailing`.
    /// - Returns: the aligned view.
    pub fn multilineTextAlignment(self: *const Self, lines: views.TextAlignment) Self {
        var view = self.*;
        view.modifiers.text_alignment = lines;
        return view;
    }

    /// Lines up every cell of this cell's `Grid` column across its cell by
    /// `guide`, in place of the grid's alignment (SwiftUI's
    /// `.gridColumnAlignment(_:)`): set on any one cell of the column, the
    /// first so set down the grid when several are. Outside a grid's row it
    /// does nothing.
    ///
    /// - `self`: the cell.
    /// - `guide`: `.leading`, `.center` or `.trailing`.
    /// - Returns: the cell.
    pub fn gridColumnAlignment(self: *const Self, guide: renderer.HorizontalAlignment) Self {
        var view = self.*;
        view.modifiers.grid_column_alignment = guide;
        return view;
    }

    /// Shows at most `lines` lines of a `WrappedText` (SwiftUI's
    /// `.lineLimit()`): text that runs on ends the last of them in an ellipsis,
    /// and the view is no taller than they are.
    ///
    /// - `self`: the view.
    /// - `lines`: the most lines, at least one.
    /// - Returns: the limited view.
    pub fn lineLimit(self: *const Self, lines: u16) Self {
        var view = self.*;
        view.modifiers.line_limit = @max(lines, 1);
        return view;
    }

    /// Sets how the `TextEditor`s in this subtree draw their chrome
    /// (SwiftUI's `.textEditorStyle()`): `.plain` draws the text alone,
    /// for an editor whose container draws the ground.
    ///
    /// - `self`: the view.
    /// - `style`: `.automatic` (the theme's field) or `.plain`.
    /// - Returns: the styled view.
    pub fn textEditorStyle(self: *const Self, style: views.TextEditorStyle) Self {
        var view = self.*;
        view.modifiers.text_editor_style = style;
        return view;
    }

    /// Sets a `TextEditor`'s margin between its edges and its text (SwiftUI's
    /// `.contentMargins()`); 8pt without it.
    ///
    /// - `self`: the view.
    /// - `length`: the margin on every side, in points.
    /// - Returns: the view with its margins.
    pub fn contentMargins(self: *const Self, length: f32) Self {
        var view = self.*;
        view.modifiers.content_margins = length;
        return view;
    }

    /// Lets the text of this view be selected with the mouse and copied (⌘C)
    /// when `.enabled`, as SwiftUI's `.textSelection(_:)`. Selection stays
    /// within the one view. The view is told apart from others by its text
    /// and, among views with the same text, by the order the frame builds
    /// them in; see `selectionId` where that order shifts.
    ///
    /// - `self`: the view.
    /// - `selectability`: `.enabled` or `.disabled`.
    /// - Returns: the view.
    pub fn textSelection(self: *const Self, selectability: views.TextSelectability) Self {
        var view = self.*;
        view.modifiers.selectable = selectability == .enabled;
        if (view.modifiers.selectable and view.kind == .richText) {
            view.modifiers.selection_ordinal = mod.BuildScope.shared().selectionOrdinal(views.TextSelection.contentHash(view.kind.richText.spans));
        }
        return view;
    }

    /// Gives this view an identity (SwiftUI's `.id`), stable for the same
    /// thing across frames: its tap region carries it, so two presses make a
    /// double click (`PointerInput.isDoubleClick`) only on the same thing, never
    /// on a row that moved under the pointer between them (a list that changed
    /// after the first press). A list whose rows can move under a resting
    /// pointer gives each row one (a hash of what it shows).
    ///
    /// - `self`: the view.
    /// - `identity`: the identity.
    /// - Returns: the view.
    pub fn id(self: *const Self, identity: u64) Self {
        var view = self.*;
        view.modifiers.id = identity;
        return view;
    }

    /// Gives this selectable view an explicit selection identity, in place of
    /// its text and build order: for a row of a list that builds only the rows
    /// it shows (a `VirtualList`), where identical rows scrolling in and out
    /// would shift that order. Keep `id` the same for the same row across frames.
    ///
    /// - `self`: the view.
    /// - `identity`: the identity, distinct among the frame's selectable views.
    /// - Returns: the view.
    pub fn selectionId(self: *const Self, identity: u64) Self {
        var view = self.*;
        view.modifiers.selection_id = identity;
        return view;
    }

    /// Makes this view a hover scope (see `revealOnHover`).
    ///
    /// - `self`: the view.
    /// - Returns: the hover scope.
    pub fn hoverScope(self: *const Self) Self {
        var view = self.*;
        view.modifiers.hover_scope = true;
        return view;
    }

    /// Draws (and hit-tests) this view only while the cursor is inside the
    /// nearest enclosing `hoverScope` — a row's delete button. Layout space is
    /// always reserved, so revealing never reflows the row.
    ///
    /// - `self`: the view.
    /// - Returns: the revealed-on-hover view.
    pub fn revealOnHover(self: *const Self) Self {
        var view = self.*;
        view.modifiers.reveal_on_hover = true;
        return view;
    }

    /// Draws (and hit-tests) this view only while the cursor is outside the
    /// nearest enclosing `hoverScope`, the opposite of `revealOnHover`: a
    /// row's count that gives way to its delete button. Layout space is
    /// always reserved, so hiding never reflows the row.
    ///
    /// - `self`: the view.
    /// - Returns: the concealed-on-hover view.
    pub fn concealOnHover(self: *const Self) Self {
        var view = self.*;
        view.modifiers.conceal_on_hover = true;
        return view;
    }

    /// Lays `color` over the content, in the view's frame and corner radius
    /// (SwiftUI's `.overlay(Color)`): a veil that fades what is under it,
    /// pictures too, which `.opacity()` leaves at full alpha. Its size is
    /// the view's; the border draws over it.
    ///
    /// - `self`: the view.
    /// - `color`: the veil, usually translucent.
    /// - Returns: the veiled view.
    pub fn overlayFill(self: *const Self, color: renderer.Color) Self {
        var view = self.*;
        view.modifiers.overlay_fill = color;
        return view;
    }

    /// Moves the subtree by `x` across and `y` down from where it is laid
    /// out (SwiftUI's `.offset(x:y:)`): it paints there, and its taps, drags
    /// and hovers follow it, but its size and its siblings' places are as
    /// before. Views painted after it still paint over it.
    ///
    /// - `self`: the view.
    /// - `x`: the move across, in points.
    /// - `y`: the move down, in points.
    /// - Returns: the moved view.
    pub fn offset(self: *const Self, x: f32, y: f32) Self {
        var view = self.*;
        view.modifiers.offset = .{ .x = x, .y = y };
        return view;
    }

    /// Sets the subtree's opacity.
    ///
    /// - `self`: the view.
    /// - `amount`: the opacity, 0 to 1.
    /// - Returns: the faded view.
    pub fn opacity(self: *const Self, amount: f32) Self {
        var view = self.*;
        view.modifiers.opacity = amount;
        return view;
    }

    /// Runs `callback` on a primary tap inside this view (SwiftUI's `.onTapGesture`).
    ///
    /// - `self`: the view.
    /// - `callback`: the tap handler.
    /// - Returns: the tappable view.
    pub fn onTapGesture(self: *const Self, callback: mod.Callback) Self {
        var view = self.*;
        view.modifiers.on_tap = callback;
        return view;
    }

    /// Runs `callback` on a right-click inside this view (a row's context menu).
    ///
    /// - `self`: the view.
    /// - `callback`: the right-click handler.
    /// - Returns: the view.
    pub fn onSecondaryTap(self: *const Self, callback: mod.Callback) Self {
        var view = self.*;
        view.modifiers.on_secondary = callback;
        return view;
    }

    /// Reports pointer movement while the button is held after a press here.
    ///
    /// - `self`: the view.
    /// - `callback`: the drag handler.
    /// - Returns: the draggable view.
    pub fn onDrag(self: *const Self, callback: mod.DragCallback) Self {
        var view = self.*;
        view.modifiers.on_drag = callback;
        return view;
    }

    /// Clips the content to this view's frame (rounded by its `cornerRadius`),
    /// like SwiftUI's `.clipped()`: nothing inside paints past the frame.
    ///
    /// - `self`: the view.
    /// - Returns: the clipped view.
    pub fn clipped(self: *const Self) Self {
        var view = self.*;
        view.modifiers.clipped = true;
        return view;
    }

    /// Keeps this `List` row out of the list's selection, as SwiftUI's
    /// `.selectionDisabled()`: the row draws as the others do, but a tap on
    /// it selects nothing (its own controls still take theirs) and the keys
    /// pass over it. A row holding a control (a `Picker`, a `Toggle`) in a
    /// selecting list wants it. A `VirtualList`, which builds only the rows
    /// in view, hears it from `VirtualListOptions.selectable_fn` instead.
    ///
    /// - `self`: the view.
    /// - Returns: the view.
    pub fn selectionDisabled(self: *const Self) Self {
        var view = self.*;
        view.modifiers.selection_disabled = true;
        return view;
    }

    /// Paints `color` behind this view only while the cursor hovers it (honoring
    /// the view's `corner_radius`). Pair with `onTapGesture` for menu/list rows.
    ///
    /// - `self`: the view.
    /// - `color`: the hover color.
    /// - Returns: the view.
    pub fn hoverFill(self: *const Self, color: renderer.Color) Self {
        var view = self.*;
        view.modifiers.hover_fill = color;
        return view;
    }

    /// Calls `callback(true)` when the pointer enters this view's frame and
    /// `callback(false)` when it leaves, like SwiftUI's `.onHover`. It fires on
    /// pointer movement only (a view appearing under a still pointer is not
    /// entered), skips a disabled view, and does not see overlays: a popover
    /// over this view does not count as leaving it.
    ///
    /// - `self`: the view.
    /// - `callback`: the hover handler.
    /// - Returns: the view.
    pub fn onHover(self: *const Self, callback: mod.HoverCallback) Self {
        var view = self.*;
        view.modifiers.on_hover = callback;
        return view;
    }

    /// Runs `callback` with each value `publisher` sends, on the UI thread,
    /// while this view is drawn: SwiftUI's `.onReceive(_:perform:)`.
    ///
    /// The subscription is made the first frame the view asks for it and kept
    /// while each frame of its window asks again (`ReceiveTable`, keyed by the
    /// publisher, the callback's context and function), so a view drawn every
    /// frame subscribes once; the first frame that no longer asks ends it,
    /// as it is painted. An owner the callback's context points at ends its
    /// own from its `deinit` (`ReceiveTable.shared().forget(self)`).
    /// A value sent on the UI thread reaches the callback at once, inside the
    /// send (so data it borrows is still there); one sent on another thread
    /// arrives at the next pass (`ReceiveCall`), which draws a frame. Give a
    /// publisher kept in state (a service's `…Publisher()`, a subject's
    /// `publisher()`), never a chain built in the body: each build would make
    /// a new definition, and so a new key. `callback`'s context points at app
    /// state, never the build arena, as it outlives the frame. With no
    /// runtime (`Rx`, headless without one) or a publisher that failed, it
    /// does nothing.
    ///
    /// - `self`: the view.
    /// - `publisher`: a `ziggui.rx.Observable(T, E)`, or an error union of one
    ///   (`subject.publisher()`, unwrapped here: an error does nothing).
    /// - `callback`: any value with `context: ?*anyopaque` and
    ///   `function: *const fn (?*anyopaque, T) void`.
    /// - Returns: the view, unchanged.
    pub fn onReceive(self: *const Self, publisher: anytype, callback: anytype) Self {
        const stream = switch (@typeInfo(@TypeOf(publisher))) {
            .error_union => publisher catch return self.*,
            else => publisher,
        };
        const Stream = @TypeOf(stream);
        if (!@hasDecl(Stream, "is_observable")) @compileError("onReceive: " ++ @typeName(Stream) ++ " is no publisher (a `ziggui.rx.Observable`)");
        const delegate = stream.delegate orelse return self.*;
        // A function or a pointer to one, as the callback holds it.
        const function: *const fn (?*anyopaque, Stream.Value) void = callback.function;
        const scope = mod.BuildScope.shared();
        const stamp = scope.stamp();
        const table = mod.ReceiveTable.shared();
        const entry_key = mod.ReceiveTable.key(stamp.window, stamp.popover_window, @intFromPtr(delegate), @intFromPtr(callback.context), @intFromPtr(function));
        if (table.keep(entry_key, stamp)) return self.*;
        const receiver = mod.ReceiveCall(Stream.Value){ .context = callback.context, .function = function, .key = entry_key };
        const subscription = stream.forEach(receiver) catch |err| {
            log.warn("onReceive could not subscribe: {s}", .{@errorName(err)});
            return self.*;
        };
        table.insert(entry_key, stamp, @intFromPtr(callback.context), subscription);
        return self.*;
    }

    /// Lets a press and a drag carry this view onto a `.dropDestination` that
    /// takes `transferable`, as SwiftUI's `.draggable(_:preview:)`. While
    /// dragged it stays under the drag veil (`BuildTokens.drag_veil`, by
    /// `.overlayFill`: a veil, not `.opacity`, so a picture fades too) and
    /// `preview` (or the view) follows the pointer, painted over the rest of
    /// the window as its drag preview (`Modifiers.drag_preview`) so nothing
    /// covers it, for show only: it takes no taps, hover, focus or
    /// accessibility; neither changes its size. The app takes the finished drop
    /// from `SwapState.takeMove`.
    ///
    /// It sets the view's `onDrag`, so give it a view without one, and a
    /// preview with no taps: a press on a button inside it arms its drag too
    /// (`PointerInput`), so put it round a handle, not its controls.
    ///
    /// - `self`: the view.
    /// - `transferable`: what it carries.
    /// - `state`: its set's drag state, owned by the app.
    /// - `preview`: what follows the pointer while it is dragged; null for the view.
    /// - Returns: the draggable view.
    pub fn draggable(self: *const Self, transferable: views.Transferable, state: *views.SwapState, preview: ?Self) Self {
        var view = self.*;
        if (state.isDragging(transferable)) {
            const moved = state.offset();
            const copy = mod.BuildScope.shared().allocator().create(Self) catch @panic("oom");
            const shown = preview orelse self.*;
            // Moved from wherever the preview's own `.offset` puts it.
            copy.* = shown.offset(shown.modifiers.offset.x + moved.x, shown.modifiers.offset.y + moved.y);
            // The preview stays under the pointer: it must never report the
            // pointer as over its own view, nor start a drag of its own.
            copy.modifiers.on_hover = null;
            copy.modifiers.on_drag = null;
            view.modifiers.overlay_fill = mod.BuildScope.shared().tokens().drag_veil;
            view.modifiers.drag_preview = copy;
        }
        view.modifiers.on_drag = state.dragCallback(transferable);
        return view;
    }

    /// Lets a `.draggable` view of `transferable`'s kind drop on this one, as
    /// SwiftUI's `.dropDestination(for:action:isTargeted:)`; a `Transferable`
    /// that `takes_any` takes every kind. Unlike SwiftUI, it draws its own
    /// targeted look: outlined in `accent_mark` while a drag would drop here
    /// (`SwapState.isTarget`). The app takes the finished drop from
    /// `SwapState.takeMove`.
    ///
    /// It sets the view's `onHover`, as hover fires with the button held, so
    /// give it a view without one.
    ///
    /// - `self`: the view.
    /// - `transferable`: what it is, and so what it takes.
    /// - `state`: its set's drag state, owned by the app.
    /// - Returns: the drop destination.
    pub fn dropDestination(self: *const Self, transferable: views.Transferable, state: *views.SwapState) Self {
        var view = self.*;
        if (state.isTarget(transferable)) view = view.border(mod.BuildScope.shared().tokens().accent_mark, drop_target_border_width);
        view.modifiers.on_hover = state.hoverCallback(transferable);
        return view;
    }

    /// Lets this view take the keyboard focus, or not (SwiftUI's
    /// `.focusable`): a press on it (unless `.focusInteractions(.activate)`)
    /// or Tab gives it the focus, and its key handlers (`.onKeyPress`,
    /// `.onMoveCommand`, `.onExitCommand`) then hear the keys first. ziggui's
    /// lists, tables and controls are focusable by themselves;
    /// `.focusable(false)` takes one out. Its identity is its `.id`, else
    /// its place among the focusable views around it. A focused view draws
    /// a focus ring unless `.focusEffectDisabled(true)`.
    ///
    /// - `self`: the view.
    /// - `is_focusable`: whether it can take the focus.
    /// - Returns: the view.
    pub fn focusable(self: *const Self, is_focusable: bool) Self {
        var view = self.*;
        view.focusModifiers().focusable = is_focusable;
        return view;
    }

    /// Sets how this focusable view takes the focus (SwiftUI's
    /// `.focusable(interactions:)`): `.activate` for a control Tab reaches
    /// but a press leaves the focus where it was, as on macOS.
    ///
    /// - `self`: the view.
    /// - `interactions`: how it takes the focus.
    /// - Returns: the view.
    pub fn focusInteractions(self: *const Self, interactions: views.FocusInteractions) Self {
        var view = self.*;
        view.focusModifiers().interactions = interactions;
        return view;
    }

    /// Keeps a binding level with whether this view has the focus (SwiftUI's
    /// `@FocusState` with `.focused`): it reads true while the view has the
    /// focus, and setting it true gives the view the focus (false takes it
    /// away) as the next frame draws it. Makes the view focusable.
    ///
    /// - `self`: the view.
    /// - `is_focused`: the app-owned flag.
    /// - Returns: the view.
    pub fn focused(self: *const Self, is_focused: renderer.Binding(bool)) Self {
        var view = self.*;
        const focus = view.focusModifiers();
        focus.focusable = true;
        focus.binding = is_focused;
        return view;
    }

    /// Draws no focus ring on this view or any inside it (SwiftUI's
    /// `.focusEffectDisabled`); `false` gives the rings back to a subtree.
    ///
    /// - `self`: the view.
    /// - `is_disabled`: whether the subtree draws none.
    /// - Returns: the view.
    pub fn focusEffectDisabled(self: *const Self, is_disabled: bool) Self {
        var view = self.*;
        view.focusModifiers().effect_disabled = is_disabled;
        return view;
    }

    /// Calls `callback` with each key while this view, or a view inside it,
    /// has the focus (SwiftUI's `.onKeyPress`): a key without ⌘ (Ctrl
    /// elsewhere) before the app's key handler, one with ⌘ after the app's
    /// handler left it (its menu shortcuts win). `.handled` takes the key,
    /// `.ignored` passes it to `.onMoveCommand`, `.onExitCommand`, then the
    /// views around it.
    ///
    /// - `self`: the view.
    /// - `callback`: the handler.
    /// - Returns: the view.
    pub fn onKeyPress(self: *const Self, callback: mod.KeyPressCallback) Self {
        var view = self.*;
        view.focusModifiers().on_key_press = callback;
        return view;
    }

    /// Calls `callback` with each arrow pressed alone while this view, or a
    /// view inside it, has the focus and no `.onKeyPress` took it (SwiftUI's
    /// `.onMoveCommand`).
    ///
    /// - `self`: the view.
    /// - `callback`: the handler.
    /// - Returns: the view.
    pub fn onMoveCommand(self: *const Self, callback: mod.MoveCommandCallback) Self {
        var view = self.*;
        view.focusModifiers().on_move_command = callback;
        return view;
    }

    /// Calls `callback` on Esc while this view, or a view inside it, has
    /// the focus and no `.onKeyPress` took it (SwiftUI's `.onExitCommand`).
    ///
    /// - `self`: the view.
    /// - `callback`: the handler.
    /// - Returns: the view.
    pub fn onExitCommand(self: *const Self, callback: mod.Callback) Self {
        var view = self.*;
        view.focusModifiers().on_exit_command = callback;
        return view;
    }

    /// Sets what the pointer looks like over this view, as SwiftUI's
    /// `.pointerStyle()` does: a split view's divider shows `.columnResize`.
    /// It applies where the view takes presses (a tap, a secondary tap, a
    /// drag), whose regions carry it, and holds for a drag a press on it arms.
    ///
    /// - `self`: the view.
    /// - `style`: the pointer's look.
    /// - Returns: the view.
    pub fn pointerStyle(self: *const Self, style: views.PointerStyle) Self {
        var view = self.*;
        view.modifiers.pointer_style = style;
        return view;
    }

    /// Shows `text` in a small label once the pointer rests on this view, like
    /// SwiftUI's `.help` and a native tooltip (`HelpTip`). An icon-only button
    /// says what it does this way; a disabled view still shows its hint, so it
    /// can say why it is off. The innermost hinted view under the pointer wins.
    ///
    /// - `self`: the view.
    /// - `text`: the hint; empty for none.
    /// - Returns: the view.
    pub fn help(self: *const Self, text: []const u8) Self {
        var view = self.*;
        view.modifiers.help = text;
        return view;
    }

    /// The widths of a `NavigationSplitView`'s sidebar, set on the sidebar's
    /// view (SwiftUI's `.navigationSplitViewColumnWidth(min:ideal:max:)`):
    /// it opens at `ideal` and drags between `min` and `max`, a width left
    /// out taken from `ColumnWidth.sidebar`.
    ///
    /// - `self`: the sidebar's view.
    /// - `width`: the widths, in points.
    /// - Returns: the view.
    pub fn navigationSplitViewColumnWidth(self: *const Self, width: views.ColumnWidth) Self {
        return self.columnWidth(width);
    }

    /// The widths of an inspector, set on the inspector's view (SwiftUI's
    /// `.inspectorColumnWidth(min:ideal:max:)`): it opens at `ideal` and
    /// drags between `min` and `max`, a width left out taken from
    /// `ColumnWidth.inspector`.
    ///
    /// - `self`: the inspector's view.
    /// - `width`: the widths, in points.
    /// - Returns: the view.
    pub fn inspectorColumnWidth(self: *const Self, width: views.ColumnWidth) Self {
        return self.columnWidth(width);
    }

    /// Whether an inspector draws a hairline toward the view it is on, set on
    /// the inspector's view (true by default; false for none, as Xcode's).
    ///
    /// - `self`: the inspector's view.
    /// - `shown`: whether the hairline draws.
    /// - Returns: the view.
    pub fn inspectorDivider(self: *const Self, shown: bool) Self {
        var view = self.*;
        view.modifiers.inspector_divider = shown;
        return view;
    }

    /// Puts an inspector beside this view (SwiftUI's
    /// `.inspector(isPresented:content:)`): `content` as a drawer at the
    /// trailing edge, shown while `shown` reads true, a hairline between
    /// them. A `DrawerState`'s `binding()` slides it and lets its edge be
    /// dragged; any other binding shows and hides it at once. Its widths are
    /// `content`'s `.inspectorColumnWidth()` (`ColumnWidth.inspector`
    /// without one); this view's `.frameMinWidth()` (320pt without one) is
    /// the narrowest it should be, asked of the window, never enforced in
    /// layout. Show its `DrawerToggle` in the top bar (`WindowChrome.topBarWith`).
    ///
    /// - `self`: the view beside the inspector.
    /// - `shown`: whether the inspector shows.
    /// - `content`: the inspector's view.
    /// - Returns: the view and its inspector.
    pub fn inspector(self: *const Self, shown: renderer.Binding(bool), content: Self) Self {
        const asked = if (content.modifiers.column_width) |width| width.* else views.ColumnWidth.inspector;
        const least = if (self.modifiers.frame) |specification| specification.min_width orelse 320 else 320;
        return views.DrawerLayout.view(.{
            .content = self.*,
            .drawer = content,
            .edge = .trailing,
            .shown = shown,
            .widths = asked.filled(views.ColumnWidth.inspector),
            .content_min_width = least,
            .divider = content.modifiers.inspector_divider orelse true,
            .name = "Inspector",
        });
    }

    /// Keeps this view's frame live while a popover is open: the popover's
    /// tap-to-dismiss region leaves it out, so a tap there reaches the view
    /// (and the popover stays up unless the view closes it). A menu bar's
    /// titles use it, so a tap on another title switches menus. Sheets and
    /// alerts are modal and ignore it.
    ///
    /// - `self`: the view.
    /// - Returns: the view.
    pub fn popoverPassthrough(self: *const Self) Self {
        var view = self.*;
        view.modifiers.popover_passthrough = true;
        return view;
    }

    /// Keeps this view's frame live while a sheet or alert is open: the
    /// modal's tap-to-dismiss region leaves it out, so a tap there reaches
    /// the view (the scrim is still drawn over it). Window buttons in a
    /// custom title bar use it, so minimize and close work under a dialog.
    ///
    /// - `self`: the view.
    /// - Returns: the view.
    pub fn modalPassthrough(self: *const Self) Self {
        var view = self.*;
        view.modifiers.modal_passthrough = true;
        return view;
    }

    /// Sets where this view, presented as a sheet or alert, stands in the
    /// window, as SwiftUI's `presentation` modifiers go on the presented
    /// content: `.top` holds the panel's top still, so one whose height
    /// changes as it is shown (a progress card's rows) grows and shrinks at
    /// its bottom alone; `.center` (the default) centres it.
    ///
    /// - `self`: the presented content.
    /// - `placement`: where it stands.
    /// - Returns: the view.
    pub fn presentationPlacement(self: *const Self, placement: views.PresentationPlacement) Self {
        var view = self.*;
        view.modifiers.presentation_placement = placement;
        return view;
    }

    /// Fires `callback` when this (focused) `TextField` is submitted with Enter.
    ///
    /// - `self`: the view.
    /// - `callback`: the submit handler.
    /// - Returns: the view.
    pub fn onSubmit(self: *const Self, callback: mod.Callback) Self {
        var view = self.*;
        view.modifiers.on_submit = callback;
        return view;
    }

    /// Dims the subtree and stops its input.
    ///
    /// - `self`: the view.
    /// - `is_disabled`: whether it is disabled.
    /// - Returns: the view.
    pub fn disabled(self: *const Self, is_disabled: bool) Self {
        var view = self.*;
        view.modifiers.disabled = is_disabled;
        return view;
    }

    /// Sets how the `Picker`s in this subtree draw, as SwiftUI's
    /// `.pickerStyle()`: `.menu` is a pop-up button whose tap shows the
    /// options in a menu, `.segmented` every option side by side;
    /// `.automatic` (the default) is a menu in a `Form`.
    ///
    /// - `self`: the view.
    /// - `style`: the style.
    /// - Returns: the view.
    pub fn pickerStyle(self: *const Self, style: views.PickerStyle) Self {
        var view = self.*;
        view.modifiers.picker_style = style;
        return view;
    }

    /// Sets the text a pop-up `Picker` shows, dimmed, while its selection
    /// names none of its options ("Choose a model"), as SwiftUI's `prompt`
    /// hints at an empty control; a segmented picker and other views ignore it.
    ///
    /// - `self`: the view.
    /// - `text`: the prompt; it must last until the frame is drawn.
    /// - Returns: the view.
    pub fn prompt(self: *const Self, text: []const u8) Self {
        var view = self.*;
        if (view.kind == .picker) view.kind.picker.prompt = text;
        return view;
    }

    /// Sets whether the scroll views and text editors in this subtree draw
    /// their scrollbars, as SwiftUI's `.scrollIndicators()`: `.visible` keeps
    /// a bar up while the content overflows, `.hidden` draws none and leaves
    /// its edge to the content's taps; `.automatic` (the default) shows it
    /// briefly after a scroll.
    ///
    /// - `self`: the view.
    /// - `visibility`: the visibility.
    /// - Returns: the view.
    pub fn scrollIndicators(self: *const Self, visibility: views.ScrollIndicatorVisibility) Self {
        var view = self.*;
        view.modifiers.scroll_indicators = visibility;
        return view;
    }

    /// Makes a `Slider` land on steps, as SwiftUI's `Slider(value:in:step:)`:
    /// its values are its least value plus whole multiples of `step`. Other
    /// views ignore it.
    ///
    /// - `self`: the view.
    /// - `step`: the step, above 0; 0 for any value.
    /// - Returns: the view.
    pub fn sliderStep(self: *const Self, step: f32) Self {
        var view = self.*;
        switch (view.kind) {
            .slider => |*slider| slider.step = step,
            else => {},
        }
        return view;
    }

    /// Tells a `Slider`'s app when a press starts and stops changing it, as
    /// SwiftUI's `onEditingChanged`: `editing` is set true as the press lands
    /// (before its value) and false as it lets go, so a costly change can
    /// wait for the release. Other views ignore it.
    ///
    /// - `self`: the view.
    /// - `editing`: what is told.
    /// - Returns: the view.
    pub fn onEditingChanged(self: *const Self, editing: renderer.Binding(bool)) Self {
        var view = self.*;
        switch (view.kind) {
            .slider => |*slider| slider.editing = editing,
            else => {},
        }
        return view;
    }

    /// Sets how the `Toggle`s in this subtree draw, as SwiftUI's
    /// `.toggleStyle()`: `.checkbox` puts a box before the label, `.switch` a
    /// switch after it; `.automatic` (the default) is a checkbox in a `Form`.
    ///
    /// - `self`: the view.
    /// - `style`: the style.
    /// - Returns: the view.
    pub fn toggleStyle(self: *const Self, style: views.ToggleStyle) Self {
        var view = self.*;
        view.modifiers.toggle_style = style;
        return view;
    }

    /// Sets how the checkbox `Toggle`s in this subtree draw their box:
    /// `.rounded` (outlined in the label color), `.square` or `.circular`
    /// (outlined in the accent, filled while on); `.automatic` (the default)
    /// is the theme family's own. A toggle's own `.foregroundStyle()` colors its box.
    /// It does not make a toggle a checkbox: pair it with `.toggleStyle(.checkbox)`.
    ///
    /// - `self`: the view.
    /// - `style`: the style.
    /// - Returns: the view.
    pub fn checkboxStyle(self: *const Self, style: views.CheckboxStyle) Self {
        var view = self.*;
        view.modifiers.checkbox_style = style;
        return view;
    }

    /// Presents `content` as a window-modal sheet while `presented` is true,
    /// centered unless its `.presentationPlacement` says otherwise.
    ///
    /// - `self`: the presenting view.
    /// - `presented`: whether the sheet shows.
    /// - `content`: what it shows.
    /// - Returns: the presenting view.
    pub fn sheet(self: *const Self, presented: renderer.Binding(bool), content: Self) Self {
        return self.withOverlay(presented, content, .sheet);
    }

    /// Presents `content` as an alert dialog while `presented` is true,
    /// centered unless its `.presentationPlacement` says otherwise.
    ///
    /// - `self`: the presenting view.
    /// - `presented`: whether the alert shows.
    /// - `content`: what it shows.
    /// - Returns: the presenting view.
    pub fn alert(self: *const Self, presented: renderer.Binding(bool), content: Self) Self {
        return self.withOverlay(presented, content, .alert);
    }

    /// Presents `content` as a popover anchored to this view while `presented`.
    ///
    /// - `self`: the anchor.
    /// - `presented`: whether the popover shows.
    /// - `content`: what it shows.
    /// - Returns: the anchor.
    pub fn popover(self: *const Self, presented: renderer.Binding(bool), content: Self) Self {
        return self.withOverlay(presented, content, .popover);
    }

    /// Overrides the accessibility label exposed for this view.
    ///
    /// - `self`: the view.
    /// - `label`: the label.
    /// - Returns: the view.
    pub fn accessibilityLabel(self: *const Self, label: []const u8) Self {
        var view = self.*;
        view.modifiers.a11y_label = label;
        return view;
    }

    /// Adds accessibility traits to this view (SwiftUI's
    /// `accessibilityAddTraits`): a button trait gives its node the button
    /// role; a selected one marks it the chosen one of its group.
    ///
    /// - `self`: the view.
    /// - `traits`: the traits to add.
    /// - Returns: the view.
    pub fn accessibilityAddTraits(self: *const Self, traits: views.AccessibilityTraits) Self {
        var view = self.*;
        view.modifiers.a11y_traits = view.modifiers.a11y_traits.with(traits);
        return view;
    }

    /// Names this view's accessibility node with a stable identifier that
    /// tests and UI automation find it by (SwiftUI's
    /// `accessibilityIdentifier`), whatever its label says or the language it
    /// says it in. It never reaches a screen reader. It applies to the node
    /// the view emits (a control, a text); a view that emits none, a stack,
    /// passes it to none.
    ///
    /// - `self`: the view.
    /// - `identifier`: the identifier; empty for none.
    /// - Returns: the view.
    pub fn accessibilityIdentifier(self: *const Self, identifier: []const u8) Self {
        var view = self.*;
        view.modifiers.a11y_identifier = identifier;
        return view;
    }

    /// Hides this view and its subtree from the accessibility tree.
    ///
    /// - `self`: the view.
    /// - `hidden`: whether it is hidden.
    /// - Returns: the view.
    pub fn accessibilityHidden(self: *const Self, hidden: bool) Self {
        var view = self.*;
        view.modifiers.a11y_hidden = hidden;
        return view;
    }

    /// Sets a stack's spacing (no-op on non-stacks); a `Grid`'s is the gap
    /// between its rows (`GridOptions` sets both of its gaps).
    ///
    /// - `self`: the view.
    /// - `amount`: the space between children.
    /// - Returns: the view.
    pub fn spacing(self: *const Self, amount: f32) Self {
        var view = self.*;
        if (view.kind == .stack) view.kind.stack.spacing = amount;
        return view;
    }

    /// Overrides a stack's cross-axis alignment (default `.center`). For a
    /// `VStack` this controls horizontal alignment of its children, e.g.
    /// `.leading` to left-align them.
    ///
    /// - `self`: the view.
    /// - `cross_alignment`: the alignment.
    /// - Returns: the view.
    pub fn alignment(self: *const Self, cross_alignment: renderer.Alignment) Self {
        var view = self.*;
        if (view.kind == .stack) view.kind.stack.alignment = cross_alignment;
        return view;
    }

    /// Sets the view's drawer widths, for the two drawer modifiers.
    ///
    /// - `self`: the view.
    /// - `width`: the widths.
    /// - Returns: the view.
    fn columnWidth(self: *const Self, width: views.ColumnWidth) Self {
        var view = self.*;
        const stored = mod.BuildScope.shared().allocator().create(views.ColumnWidth) catch @panic("oom");
        stored.* = width;
        view.modifiers.column_width = stored;
        return view;
    }

    /// Appends an overlay, so `.sheet(...).alert(...)` keeps both.
    ///
    /// - `self`: the presenting view.
    /// - `presented`: whether the overlay shows.
    /// - `content`: what it shows.
    /// - `style`: how it is drawn.
    /// - Returns: the presenting view.
    fn withOverlay(self: *const Self, presented: renderer.Binding(bool), content: Self, style: views.OverlayStyle) Self {
        const scope = mod.BuildScope.shared();
        const boxed = scope.allocator().create(Self) catch @panic("oom");
        boxed.* = content;
        // Append to any overlays already attached so `.sheet(...).alert(...)` keeps
        // both rather than the second clobbering the first.
        const old = self.modifiers.overlay;
        const list = scope.allocator().alloc(mod.OverlayModifier, old.len + 1) catch @panic("oom");
        @memcpy(list[0..old.len], old);
        list[old.len] = .{ .presented = presented, .content = boxed, .style = style };
        var view = self.*;
        view.modifiers.overlay = list;
        return view;
    }

    /// This view's own focus modifiers, to change: a copy in the build arena
    /// of those it had (shared views are never changed in place).
    ///
    /// - `self`: the view, changed to carry the copy.
    /// - Returns: the copy.
    fn focusModifiers(self: *Self) *mod.FocusModifiers {
        const copy = mod.BuildScope.shared().allocator().create(mod.FocusModifiers) catch @panic("oom");
        copy.* = if (self.modifiers.focus) |focus| focus.* else .{};
        self.modifiers.focus = copy;
        return copy;
    }

    /// Sets the background slot; in Debug builds, notes a background it replaces.
    ///
    /// - `self`: the view.
    /// - `fill`: the background fill.
    /// - Returns: the view with a background.
    fn settingBackground(self: *const Self, fill: views.Fill) Self {
        var view = self.*;
        if (views.is_debug and view.modifiers.background != null) {
            _ = replaced_backgrounds.fetchAdd(1, .monotonic);
            // Once, not every frame: `trace_replaced_backgrounds` shows where each one is.
            if (!warned_replaced_background.swap(true, .monotonic))
                log.warn("a second .background replaced the first; wrap the view in a stack to layer them, or say replacingBackground (View.trace_replaced_backgrounds shows where)", .{});
            if (trace_replaced_backgrounds) std.debug.dumpCurrentStackTrace(.{ .first_address = @returnAddress() });
        }
        view.modifiers.background = fill;
        return view;
    }
};

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    // Nothing here does I/O to trace.
    _ = log;
}
