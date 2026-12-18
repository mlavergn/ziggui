//! What a frame is laid out and painted with: the theme, glyph caches, the
//! frame arena, the inherited environment, and the sinks input regions,
//! overlays and the accessibility tree are collected into.

const std = @import("std");
const log = std.log.scoped(.ziggui_context);
const mod = @import("module.zig");
const views = @import("../module.zig");
const renderer = @import("renderer");

/// Where the input-region sinks stood before some clipped content painted
/// (see `Context.clipInput`).
pub const InputMarks = struct {
    const Self = @This();

    /// Tap regions.
    hits: usize,

    /// Hover regions.
    hovers: usize,

    /// Scroll regions.
    scrolls: usize,

    /// Popover passthrough frames.
    passthrough: usize,

    /// Modal passthrough frames.
    modal_passthrough: usize,

    /// Focus regions.
    focuses: usize,

    /// Cuts the items of `list` from `from` on to `clip` (a `Rect`, or a region
    /// with a `rect`), dropping those wholly outside it.
    ///
    /// - `T`: the item type.
    /// - `list`: the sink.
    /// - `from`: the first item to cut.
    /// - `clip`: the clip.
    fn clipRegions(comptime T: type, list: *std.ArrayList(T), from: usize, clip: renderer.Rect) void {
        var kept = from;
        for (list.items[from..]) |region| {
            var cut = region;
            if (T == renderer.Rect) {
                cut = region.intersection(clip) orelse continue;
            } else {
                cut.rect = region.rect.intersection(clip) orelse continue;
            }
            list.items[kept] = cut;
            kept += 1;
        }
        list.shrinkRetainingCapacity(kept);
    }
};

/// The render context: the theme and caches a frame paints with, the
/// environment a subtree inherits, and the sinks painting fills.
pub const Context = struct {
    const Self = @This();

    /// How far a focus ring sits outside the focused view's frame, in points.
    pub const focus_ring_offset: f32 = 2;

    /// How wide a focus ring's stroke is, in points.
    pub const focus_ring_width: f32 = 3;

    /// How opaque a focus ring's accent is.
    pub const focus_ring_alpha: f32 = 0.5;

    /// The theme.
    theme: renderer.Theme,
    /// The text face's glyphs (the styled face once font modifiers apply).
    cache: *renderer.GlyphCache,
    /// The frame arena.
    arena: std.mem.Allocator,
    /// Where tap regions are collected.
    hit_regions: *std.ArrayList(views.HitRegion),
    /// The inherited text and glyph color.
    foreground: renderer.Color,
    /// The color the view being painted asked for with its own `.foregroundStyle()`,
    /// or null (never inherited): a `.plain` button draws its label in it (a
    /// red "Delete…" with no fill).
    tint: ?renderer.Color = null,
    /// The inherited text size.
    font_size: f32,
    /// The inherited opacity.
    opacity: f32 = 1,
    /// The subtree is disabled.
    disabled: bool = false,
    /// How the subtree's `Toggle`s draw (`.toggleStyle()`).
    toggle_style: views.ToggleStyle = .automatic,

    /// How a `TextField` here draws its chrome (`.textFieldStyle()`).
    text_field_style: views.TextFieldStyle = .automatic,

    /// How a `Button` or `IconButton` here draws its chrome (`.buttonStyle()`).
    button_style: views.ButtonStyle = .automatic,

    /// How a `WrappedText` here lines up its lines (`.multilineTextAlignment()`).
    text_alignment: views.TextAlignment = .leading,

    /// How a `TextEditor` here draws its chrome (`.textEditorStyle()`).
    text_editor_style: views.TextEditorStyle = .automatic,
    /// How the subtree's checkbox `Toggle`s draw their box (`.checkboxStyle()`).
    checkbox_style: views.CheckboxStyle = .automatic,
    /// How the subtree's `Picker`s draw (`.pickerStyle()`).
    picker_style: views.PickerStyle = .automatic,

    /// The colors a `TextEditor` here draws in (`.textEditorColors()`), null for the theme's.
    text_editor_colors: ?*const views.TextEditorColors = null,
    /// Whether the subtree's scroll views draw their scrollbars (`.scrollIndicators()`).
    scroll_indicators: views.ScrollIndicatorVisibility = .automatic,
    /// The subtree is inside a `Form`: its automatic toggles are checkboxes,
    /// its automatic pickers menus.
    in_form: bool = false,
    /// The width of the enclosing `Form`'s label column (its widest label),
    /// set as layout reaches the form; null outside one.
    form_label_width: ?f32 = null,
    /// The height of the first row of the content beside a form label (a
    /// pop-up's or a field's), set as layout reaches a `LabeledContent`; the
    /// label is centered in it, level with the control's text. 0 elsewhere.
    form_row_height: f32 = 0,
    /// Optional sink for overlay requests (sheets/alerts/popovers). When null,
    /// overlay modifiers are silently ignored — the 0-overlay fast path.
    overlays: ?*std.ArrayList(mod.OverlayRequest) = null,
    /// Optional sink for the accessibility tree.
    a11y: ?*std.ArrayList(views.A11yNode) = null,
    /// Optional sink for scrollable regions. When set, `ScrollViewState`
    /// registers its viewport so the app can route wheel events with
    /// `PointerInput.scroll`.
    scroll_regions: ?*std.ArrayList(views.ScrollRegion) = null,
    /// Optional sink for `onHover` regions. When set, each view with an
    /// `onHover` callback registers its frame so the app can route pointer
    /// motion with `PointerInput.hover`; when null, `onHover` is ignored.
    hover_regions: ?*std.ArrayList(views.HoverRegion) = null,
    /// Optional sink for focus regions (`View.focusable`, `.onKeyPress`, …).
    /// When set, each view taking part in keyboard focus registers its
    /// frame, a parent before what it holds, so the app can give the keys
    /// to the focused view (`Focus.dispatchKey`) and focus it on a press
    /// (`Focus.press`) or Tab (`Focus.advance`); when null they are ignored.
    focus_regions: ?*std.ArrayList(views.FocusRegion) = null,
    /// The focus region around this subtree, by `id`, or null at the top.
    focus_parent: ?u64 = null,
    /// Whether this subtree is the focused view's (`Focus.isFocusedView`):
    /// a list draws its selection in the active color, a control its ring.
    is_focused: bool = false,
    /// Whether the focused view here took the focus from the keyboard
    /// (`FocusedView.by_keyboard`): an activating control shows its ring only then.
    focus_by_keyboard: bool = false,
    /// Whether this subtree draws no focus ring (`.focusEffectDisabled`).
    focus_effect_disabled: bool = false,
    /// Optional sink for `VideoPlayer` frames. The SDL runtime sets it where
    /// it can show a platform player behind the window's surface: a
    /// `VideoPlayer` then erases its frame and registers it here. When null
    /// (headless, or a platform with no player yet) it draws a placeholder.
    video_regions: ?*std.ArrayList(mod.VideoRegion) = null,
    /// Optional sink for `NativeView` frames. The SDL runtime sets it where
    /// it can place a platform view over the window's surface: a `NativeView`
    /// then registers its frame here and paints nothing. When null (headless,
    /// or a platform with no host yet) it draws a placeholder.
    native_regions: ?*std.ArrayList(mod.NativeRegion) = null,
    /// Drag previews (`Modifiers.drag_preview`), painted over the rest of the
    /// window after it. `ViewRenderer.render` supplies a list when this is null.
    drag_previews: ?*std.ArrayList(mod.DragPreview) = null,
    /// Frames of `popoverPassthrough` views, which popover dismiss regions
    /// leave out. `ViewRenderer.render` supplies a list when this is null.
    passthrough: ?*std.ArrayList(renderer.Rect) = null,
    /// Frames of `modalPassthrough` views, which sheet and alert dismiss
    /// regions leave out. `ViewRenderer.render` supplies a list when this is null.
    modal_passthrough: ?*std.ArrayList(renderer.Rect) = null,
    /// The on-screen part of the current scroll viewport (null = everything is
    /// visible). Views wholly outside it skip painting; see `ViewPainter.paint`.
    visible: ?renderer.Rect = null,
    /// Where the innermost scroll view learns the frame of the view to bring
    /// into sight (`Modifiers.scroll_target`) as it paints; null outside one.
    scroll_target: ?*?renderer.Rect = null,
    /// Device-pixel scale used by `ViewRenderer.renderScaled` (1 = logical points == pixels).
    scale: f32 = 1,
    /// The cursor's current location in layout points, or null when the pointer
    /// is outside the window. Drives `Modifiers.hover_fill`. The app updates it
    /// on mouse-motion (and the main loop already redraws per event, so hover
    /// highlights track the cursor for free).
    hover_point: ?renderer.Point = null,
    /// Where the primary button went down, in layout points, while it is held;
    /// null otherwise. A button under both this and `hover_point` draws pressed,
    /// so a click shows on the control itself (the tap already ran on the press).
    press_point: ?renderer.Point = null,
    /// Glyph cache for the bundled icon font (`Font.icons()`). When null, `Icon`
    /// and `IconButton` paint nothing — wire it (app + tests) to draw icons.
    icon_cache: ?*renderer.GlyphCache = null,
    /// Bundled faces; when set, weight/italic/mono pick the glyph cache (`cache`
    /// is then the primary-weight fallback used before any style applies).
    fonts: ?*renderer.FontSet = null,
    /// The inherited text weight.
    font_weight: renderer.FontWeight = .regular,
    /// The inherited italic.
    font_italic: bool = false,
    /// The inherited monospace.
    font_mono: bool = false,

    /// The font family text here draws in (`.font(.custom(...))`), or null for the bundled faces.
    font_family: ?[]const u8 = null,

    /// The family `.monospaced()` text here draws in (`.appFonts()`), or
    /// null for `font_family`'s monospaced style (the bundled mono without
    /// one). A family a view names replaces it: with itself when the family
    /// is monospaced (`FontRegistry.isMonospaced`), else with null.
    mono_family: ?[]const u8 = null,

    /// What `.appFonts()` has scaled the theme's type scale and the
    /// inherited size by here: 1 outside it, so one inside another scales
    /// nothing again.
    font_scale: f32 = 1,

    /// The cursor is inside the nearest enclosing `hoverScope`.
    in_hover_scope: bool = false,

    /// A context over a theme, a text cache, the frame arena and a tap sink.
    ///
    /// - `theme`: the theme.
    /// - `cache`: the text face's glyphs.
    /// - `arena`: the frame arena.
    /// - `hit_regions`: where tap regions are collected.
    /// - Returns: the context, with the theme's label color and body size.
    pub fn init(theme: renderer.Theme, cache: *renderer.GlyphCache, arena: std.mem.Allocator, hit_regions: *std.ArrayList(views.HitRegion)) Self {
        const self = Self{
            .theme = theme,
            .cache = cache,
            .arena = arena,
            .hit_regions = hit_regions,
            .foreground = theme.colors.label,
            .font_size = theme.typography.body.size,
        };
        return self;
    }

    /// Like `init`, but also wires the overlay and accessibility sinks. Used by
    /// the app runtime; tests typically set the fields directly.
    ///
    /// - `theme`: the theme.
    /// - `cache`: the text face's glyphs.
    /// - `arena`: the frame arena.
    /// - `hit_regions`: where tap regions are collected.
    /// - `overlays`: where overlay requests are collected.
    /// - `a11y`: where accessibility nodes are collected.
    /// - Returns: the context.
    pub fn initFull(
        theme: renderer.Theme,
        cache: *renderer.GlyphCache,
        arena: std.mem.Allocator,
        hit_regions: *std.ArrayList(views.HitRegion),
        overlays: ?*std.ArrayList(mod.OverlayRequest),
        a11y: ?*std.ArrayList(views.A11yNode),
    ) Self {
        var self = Self.init(theme, cache, arena, hit_regions);
        self.overlays = overlays;
        self.a11y = a11y;
        return self;
    }

    /// The opacity what the view layer draws of a control fades to:
    /// `ControlMetrics.disabled_opacity` while disabled, else fully opaque.
    ///
    /// - `self`: the context.
    /// - Returns: the opacity.
    pub fn disabledOpacity(self: *const Self) f32 {
        return if (self.disabled) mod.ControlMetrics.disabled_opacity else 1;
    }

    /// A `Surface` for the theme's painter to draw chrome into — bundling the
    /// display list with the active palette/metrics/scheme and the inherited
    /// opacity. The palette/metrics are borrowed from `self.theme`, valid for
    /// the duration of the painter call.
    ///
    /// - `self`: the context.
    /// - `display_list`: where the painter draws.
    /// - Returns: the surface.
    pub fn surface(self: *const Self, display_list: *renderer.DisplayList) renderer.Surface {
        return .{
            .display_list = display_list,
            .palette = &self.theme.colors,
            .metrics = &self.theme.metrics,
            .scheme = self.theme.scheme,
            .opacity = self.opacity,
        };
    }

    /// The text size `view` is drawn at: its own size, its font token's, or
    /// the inherited one.
    ///
    /// - `self`: the context.
    /// - `view`: the view.
    /// - Returns: the size.
    pub fn resolvedFontSize(self: *const Self, view: mod.View) f32 {
        if (view.modifiers.size) |size| return size;
        if (view.modifiers.font) |token| return token.style(self.theme).size;
        return self.font_size;
    }

    /// Folds a view's font modifiers into the inherited context: size, weight,
    /// italic, mono — and picks the matching glyph cache so every measure/paint
    /// below uses the right face.
    ///
    /// - `self`: the context, changed in place.
    /// - `view`: the view.
    pub fn applyFontModifiers(self: *Self, view: mod.View) void {
        const modifiers = view.modifiers;
        if (modifiers.app_fonts) |fonts| {
            const scale = fonts.uiScale();
            if (scale != self.font_scale) {
                const factor = scale / self.font_scale;
                self.theme.typography = self.theme.typography.scaled(factor);
                self.font_size *= factor;
                self.font_scale = scale;
            }
            self.font_family = fonts.ui_family;
            self.mono_family = fonts.mono_family;
        }
        if (modifiers.font) |token| {
            const style = token.style(self.theme);
            self.font_size = style.size;
            self.font_weight = style.weight;
        }
        if (modifiers.size) |size| self.font_size = size;
        if (modifiers.weight) |weight| self.font_weight = weight;
        if (modifiers.italic) self.font_italic = true;
        if (modifiers.mono) self.font_mono = true;
        if (modifiers.font_family) |family| {
            // A family the view names is its monospaced text's too; a
            // proportional one leaves a rich paragraph's code to the bundled mono.
            self.font_family = family;
            self.mono_family = if (renderer.FontRegistry.shared().isMonospaced(family)) family else null;
        }
        if (self.fonts) |font_set| {
            if (modifiers.font != null or modifiers.size != null or modifiers.weight != null or modifiers.italic or modifiers.mono or modifiers.font_family != null or modifiers.app_fonts != null) {
                const style: renderer.FontStyle = .{ .weight = self.font_weight, .italic = self.font_italic, .mono = self.font_mono };
                const family = if (self.font_mono) self.mono_family orelse self.font_family else self.font_family;
                self.cache = if (family) |name| font_set.familyCache(name, style) else font_set.cache(style);
            }
        }
    }

    /// Folds a view's environment modifiers into the inherited context: its
    /// toggle and picker styles, its scroll indicators, and whether the subtree is inside a `Form`.
    ///
    /// - `self`: the context, changed in place.
    /// - `view`: the view.
    pub fn applyEnvironment(self: *Self, view: mod.View) void {
        if (view.modifiers.toggle_style) |style| self.toggle_style = style;
        if (view.modifiers.text_field_style) |style| self.text_field_style = style;
        if (view.modifiers.button_style) |style| self.button_style = style;
        if (view.modifiers.text_alignment) |alignment| self.text_alignment = alignment;
        if (view.modifiers.text_editor_style) |style| self.text_editor_style = style;
        if (view.modifiers.checkbox_style) |style| self.checkbox_style = style;
        if (view.modifiers.picker_style) |style| self.picker_style = style;
        if (view.modifiers.text_editor_colors) |style| self.text_editor_colors = style;
        if (view.modifiers.scroll_indicators) |visibility| self.scroll_indicators = visibility;
        if (view.modifiers.form_columns) self.in_form = true;
    }

    /// The style a `Toggle` here draws in: the inherited one, an automatic
    /// one a checkbox inside a `Form` and a switch elsewhere.
    ///
    /// - `self`: the context.
    /// - Returns: `.switch` or `.checkbox`.
    pub fn resolvedToggleStyle(self: *const Self) views.ToggleStyle {
        return self.toggle_style.resolved(self.in_form);
    }

    /// The style a `Picker` here draws in: the inherited one, an automatic
    /// one a menu inside a `Form` and segmented elsewhere.
    ///
    /// - `self`: the context.
    /// - Returns: `.segmented` or `.menu`.
    pub fn resolvedPickerStyle(self: *const Self) views.PickerStyle {
        return self.picker_style.resolved(self.in_form);
    }

    /// The faces rich text is drawn in.
    ///
    /// - `self`: the context.
    /// - Returns: the font set and the families text here draws in, the current face as the fallback.
    pub fn richFaces(self: *const Self) views.RichFaces {
        return .{ .fonts = self.fonts, .fallback = self.cache.face, .base_weight = self.font_weight, .family = self.font_family, .mono_family = self.mono_family };
    }

    /// Draws text honoring the context scale: at scale 1 the normal path;
    /// otherwise the HiDPI path that rasterizes glyphs at device resolution (the
    /// command list is uniformly scaled afterward by `ViewRenderer.renderScaled`).
    ///
    /// - `self`: the context.
    /// - `display_list`: where it draws.
    /// - `text`: the line.
    /// - `pixel_size`: its size.
    /// - `color`: its color.
    /// - `origin`: its top-left.
    /// - Returns: nothing; propagates the text painter's failure.
    pub fn drawText(self: *const Self, display_list: *renderer.DisplayList, text: []const u8, pixel_size: f32, color: renderer.Color, origin: renderer.Point) !void {
        if (self.scale == 1) {
            try renderer.TextPainter.shared().drawText(display_list, self.cache, text, pixel_size, color, origin);
        } else {
            try renderer.TextPainter.shared().drawTextScaled(display_list, self.cache, text, pixel_size, self.scale, color, origin);
        }
    }

    /// Appends an accessibility node for `view` (no-op when the a11y sink is
    /// off). The label defaults to `default_label` unless the view carries an
    /// explicit `.accessibilityLabel(...)` override; its traits
    /// (`.accessibilityAddTraits`) make it a button and mark it selected, and
    /// its `.accessibilityIdentifier` names it.
    ///
    /// - `self`: the context.
    /// - `view`: the view.
    /// - `rect`: its frame.
    /// - `role`: what it is.
    /// - `default_label`: its label without an override.
    /// - `value`: its value.
    /// - Returns: nothing; propagates allocation failure.
    pub fn emitAccessibility(self: *const Self, view: mod.View, rect: renderer.Rect, role: views.A11yRole, default_label: []const u8, value: []const u8) std.mem.Allocator.Error!void {
        const list = self.a11y orelse return;
        const traits = view.modifiers.a11y_traits;
        try list.append(self.arena, .{
            .rect = rect,
            .role = if (traits.is_button) .button else role,
            .label = view.modifiers.a11y_label orelse default_label,
            .value = value,
            .selected = traits.is_selected,
            .identifier = view.modifiers.a11y_identifier,
        });
    }

    /// Appends the accessibility node of a part of a view (a segmented
    /// picker's segment), which takes none of the view's accessibility
    /// modifiers: they name the view's own node, emitted before its parts.
    ///
    /// - `self`: the context.
    /// - `rect`: the part's frame.
    /// - `role`: what the part is.
    /// - `label`: what it says.
    /// - `selected`: whether it is the chosen one of its group.
    /// - Returns: nothing; propagates allocation failure.
    pub fn emitAccessibilityPart(self: *const Self, rect: renderer.Rect, role: views.A11yRole, label: []const u8, selected: bool) std.mem.Allocator.Error!void {
        const list = self.a11y orelse return;
        try list.append(self.arena, .{ .rect = rect, .role = role, .label = label, .selected = selected });
    }

    /// Tail-truncates `string` to fit `max_width` at `pixel_size`, appending an
    /// ellipsis (returns `string` unchanged when it already fits, and nothing
    /// when not even the ellipsis fits). The clipped string is built in the
    /// frame arena. Used for a `Text` laid out narrower than its line.
    ///
    /// - `self`: the context.
    /// - `string`: the text.
    /// - `pixel_size`: its size.
    /// - `max_width`: the width it must fit.
    /// - Returns: the text, shortened when needed; propagates allocation failure.
    pub fn truncateToWidth(self: *const Self, string: []const u8, pixel_size: f32, max_width: f32) std.mem.Allocator.Error![]const u8 {
        // Layout hands a text exactly its measured width back, give or take float
        // rounding, so a tolerance keeps a string that fits from losing its tail.
        if (renderer.TextShaper.init(self.cache.face).measureLineWidth(string, pixel_size) <= max_width + 0.01) return string;
        const ellipsis = "…";
        const ellipsis_width = renderer.TextShaper.init(self.cache.face).measureLineWidth(ellipsis, pixel_size);
        // No room even for the ellipsis (a frame squeezed to nothing, or less):
        // nothing, rather than an ellipsis drawn past the frame over whatever
        // is beside it.
        if (max_width + 0.01 < ellipsis_width) return "";
        if (max_width <= ellipsis_width) return ellipsis; // no room for the body — just the ellipsis
        const budget = max_width - ellipsis_width;
        // Longest UTF-8 prefix (whole codepoints) whose width fits the budget.
        // Each step is one codepoint, so over valid UTF-8 adding its width to
        // the running sum repeats measureLineWidth's own additions, in order:
        // the same width a prefix measures to, in one pass instead of one per
        // prefix. A bad byte steps alone, as the caret does over it.
        var fit: usize = 0;
        var index: usize = 0;
        var width: f32 = 0;
        while (index < string.len) {
            const next = views.TextLines.init(string).nextCodepointEnd(index);
            width += renderer.TextShaper.init(self.cache.face).measureLineWidth(string[index..next], pixel_size);
            if (width > budget) break;
            fit = next;
            index = next;
        }
        return self.arena.print("{s}{s}", .{ string[0..fit], ellipsis });
    }

    /// Cuts `string` to fit `max_width` at `pixel_size` by its middle,
    /// keeping as much of its start and end as fit around an ellipsis
    /// (`.truncationMode(.middle)`); returned as is when it fits.
    ///
    /// - `self`: the context (its face and frame arena).
    /// - `string`: the text.
    /// - `pixel_size`: its size.
    /// - `max_width`: the room.
    /// - Returns: the text, cut when needed; propagates allocation failure.
    pub fn truncateMiddleToWidth(self: *const Self, string: []const u8, pixel_size: f32, max_width: f32) std.mem.Allocator.Error![]const u8 {
        const shaper = renderer.TextShaper.init(self.cache.face);
        if (shaper.measureLineWidth(string, pixel_size) <= max_width + 0.01) return string;
        const ellipsis = "…";
        const ellipsis_width = shaper.measureLineWidth(ellipsis, pixel_size);
        if (max_width + 0.01 < ellipsis_width) return "";
        if (max_width <= ellipsis_width) return ellipsis;
        // Half the room each side, the end taking what the start leaves.
        const budget = max_width - ellipsis_width;
        const lines = views.TextLines.init(string);
        var head: usize = 0;
        var head_width: f32 = 0;
        while (head < string.len) {
            const next = lines.nextCodepointEnd(head);
            const step = shaper.measureLineWidth(string[head..next], pixel_size);
            if (head_width + step > budget / 2) break;
            head_width += step;
            head = next;
        }
        // The tail, walking back a codepoint (its lead byte) at a time.
        var tail = string.len;
        var tail_width: f32 = 0;
        while (tail > head) {
            var start = tail - 1;
            while (start > head and (string[start] & 0xC0) == 0x80) start -= 1;
            const step = shaper.measureLineWidth(string[start..tail], pixel_size);
            if (head_width + tail_width + step > budget) break;
            tail_width += step;
            tail = start;
        }
        return self.arena.print("{s}{s}{s}", .{ string[0..head], ellipsis, string[tail..] });
    }

    /// Cuts `string` to fit `max_width` at `pixel_size` by its start, keeping
    /// as much of its end as fits after an ellipsis (`.truncationMode(.head)`);
    /// returned as is when it fits.
    ///
    /// - `self`: the context (its face and frame arena).
    /// - `string`: the text.
    /// - `pixel_size`: its size.
    /// - `max_width`: the room.
    /// - Returns: the text, cut when needed; propagates allocation failure.
    pub fn truncateHeadToWidth(self: *const Self, string: []const u8, pixel_size: f32, max_width: f32) std.mem.Allocator.Error![]const u8 {
        const shaper = renderer.TextShaper.init(self.cache.face);
        if (shaper.measureLineWidth(string, pixel_size) <= max_width + 0.01) return string;
        const ellipsis = "…";
        const ellipsis_width = shaper.measureLineWidth(ellipsis, pixel_size);
        if (max_width + 0.01 < ellipsis_width) return "";
        const budget = max_width - ellipsis_width;
        // The end, walking back a codepoint (its lead byte) at a time.
        var tail = string.len;
        var tail_width: f32 = 0;
        while (tail > 0) {
            var start = tail - 1;
            while (start > 0 and (string[start] & 0xC0) == 0x80) start -= 1;
            const step = shaper.measureLineWidth(string[start..tail], pixel_size);
            if (tail_width + step > budget) break;
            tail_width += step;
            tail = start;
        }
        return self.arena.print("{s}{s}", .{ ellipsis, string[tail..] });
    }

    /// Where the input sinks stand now, before some clipped content paints.
    ///
    /// - `self`: the context.
    /// - Returns: the marks for `clipInput`.
    pub fn markInput(self: *const Self) InputMarks {
        return .{
            .hits = self.hit_regions.items.len,
            .hovers = if (self.hover_regions) |list| list.items.len else 0,
            .scrolls = if (self.scroll_regions) |list| list.items.len else 0,
            .passthrough = if (self.passthrough) |list| list.items.len else 0,
            .modal_passthrough = if (self.modal_passthrough) |list| list.items.len else 0,
            .focuses = if (self.focus_regions) |list| list.items.len else 0,
        };
    }

    /// Cuts the tap, hover and scroll regions and passthrough frames content
    /// added since `marks` to `clip`, dropping those wholly outside it: what a
    /// clip hides takes no input either, so a row scrolled up under a toolbar
    /// cannot steal the toolbar's taps, nor keep a popover open through them.
    ///
    /// - `self`: the context.
    /// - `marks`: where the sinks stood before the content painted.
    /// - `clip`: the clip.
    pub fn clipInput(self: *const Self, marks: InputMarks, clip: renderer.Rect) void {
        // Each focus region's mark counts the hit regions before it, which
        // clipping drops some of: count again what stays, first.
        if (self.focus_regions) |list| {
            const hits = self.hit_regions.items;
            var survivors: usize = 0;
            var at = marks.hits;
            for (list.items[marks.focuses..]) |*region| {
                if (region.hit_mark < marks.hits) continue;
                while (at < region.hit_mark and at < hits.len) : (at += 1) {
                    if (hits[at].rect.intersection(clip) != null) survivors += 1;
                }
                region.hit_mark = marks.hits + survivors;
            }
        }
        InputMarks.clipRegions(views.HitRegion, self.hit_regions, marks.hits, clip);
        if (self.hover_regions) |list| InputMarks.clipRegions(views.HoverRegion, list, marks.hovers, clip);
        if (self.scroll_regions) |list| InputMarks.clipRegions(views.ScrollRegion, list, marks.scrolls, clip);
        if (self.passthrough) |list| InputMarks.clipRegions(renderer.Rect, list, marks.passthrough, clip);
        if (self.modal_passthrough) |list| InputMarks.clipRegions(renderer.Rect, list, marks.modal_passthrough, clip);
        // A focus region clipped away is kept, empty: its view still holds
        // the focus and hears keys for what it holds; only presses and Tab miss it.
        if (self.focus_regions) |list| for (list.items[marks.focuses..]) |*region| {
            region.rect = region.rect.intersection(clip) orelse .{ .x = clip.x, .y = clip.y, .width = 0, .height = 0 };
        };
    }

    /// Draws the ring a focused view shows (macOS's): the accent, half
    /// transparent, just outside the view's frame and following its corners.
    ///
    /// - `self`: the context.
    /// - `display_list`: where it is drawn.
    /// - `rect`: the view's frame.
    /// - `corner_radius`: the frame's corner radius.
    /// - Returns: nothing; propagates allocation failure.
    pub fn drawFocusRing(self: *const Self, display_list: *renderer.DisplayList, rect: renderer.Rect, corner_radius: f32) std.mem.Allocator.Error!void {
        const ring = rect.insetBy(-focus_ring_offset, -focus_ring_offset);
        try display_list.strokeRoundedRect(ring, corner_radius + focus_ring_offset, focus_ring_width, self.theme.colors.accent.withAlpha(focus_ring_alpha).multiplyAlpha(self.opacity));
    }
};

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    // Nothing here does I/O to trace.
    _ = log;
}

test "truncateMiddleToWidth keeps both ends around the ellipsis, and fits" {
    var environment = views.TestEnvironment.init();
    environment.setup();
    defer environment.deinit();
    const context = environment.context();
    const shaper = renderer.TextShaper.init(context.cache.face);
    const path = "/Users/someone/Library/Application Support/ClaudeCode/settings.json";
    try std.testing.expectEqualStrings(path, try context.truncateMiddleToWidth(path, 13, 2000));
    var max_width: f32 = 30;
    while (max_width < shaper.measureLineWidth(path, 13)) : (max_width += 7.3) {
        const out = try context.truncateMiddleToWidth(path, 13, max_width);
        try std.testing.expect(shaper.measureLineWidth(out, 13) <= max_width + 0.01);
        try std.testing.expect(std.mem.find(u8, out, "…") != null);
        // Wide enough for a few characters each side: both ends survive.
        if (max_width > 120) {
            try std.testing.expect(std.mem.startsWith(u8, out, "/Us"));
            try std.testing.expect(std.mem.endsWith(u8, out, "json"));
        }
    }
    // Multi-byte code points are never split.
    const cut = try context.truncateMiddleToWidth("naïve café — señor Øresund ✓ 漢字", 13, 80);
    try std.testing.expect(std.unicode.utf8ValidateSlice(cut));
}

test "truncateHeadToWidth keeps the end after the ellipsis, and fits" {
    var environment = views.TestEnvironment.init();
    environment.setup();
    defer environment.deinit();
    const context = environment.context();
    const shaper = renderer.TextShaper.init(context.cache.face);
    const place = "/Users/someone/Library/Application Support/ClaudeCode/settings.json:12";
    try std.testing.expectEqualStrings(place, try context.truncateHeadToWidth(place, 13, 2000));
    var max_width: f32 = 30;
    while (max_width < shaper.measureLineWidth(place, 13)) : (max_width += 7.3) {
        const out = try context.truncateHeadToWidth(place, 13, max_width);
        try std.testing.expect(shaper.measureLineWidth(out, 13) <= max_width + 0.01);
        try std.testing.expect(std.mem.startsWith(u8, out, "…"));
        try std.testing.expect(std.mem.endsWith(u8, out, ":12"));
    }
    const cut = try context.truncateHeadToWidth("naïve café — señor Øresund ✓ 漢字", 13, 80);
    try std.testing.expect(std.unicode.utf8ValidateSlice(cut));
}

test "truncateToWidth cuts where measuring every prefix would" {
    var environment = views.TestEnvironment.init();
    environment.setup();
    defer environment.deinit();
    const context = environment.context();
    const shaper = renderer.TextShaper.init(context.cache.face);
    // Mixed widths, multi-byte code points and a fallback glyph.
    const strings = [_][]const u8{ "The quick brown fox jumps over the lazy dog", "naïve café — señor Øresund ✓ 漢字", "WWWWiiiiWWWWiiii", "emoji 😀 and more 😀😀" };
    for (strings) |string| {
        const full = shaper.measureLineWidth(string, 13);
        var max_width: f32 = 0;
        while (max_width < full + 4) : (max_width += 0.37) {
            // The cut as it was found before: every prefix measured afresh.
            const ellipsis_width = shaper.measureLineWidth("…", 13);
            var fit: usize = 0;
            var index: usize = 0;
            while (index < string.len) {
                const next = @min(index + (std.unicode.utf8ByteSequenceLength(string[index]) catch 1), string.len);
                if (shaper.measureLineWidth(string[0..next], 13) > max_width - ellipsis_width) break;
                fit = next;
                index = next;
            }
            const out = try context.truncateToWidth(string, 13, max_width);
            if (full <= max_width + 0.01) {
                try std.testing.expectEqualStrings(string, out);
            } else if (max_width + 0.01 < ellipsis_width) {
                // Not even the ellipsis fits: nothing drawn past the frame.
                try std.testing.expectEqualStrings("", out);
            } else if (max_width <= ellipsis_width) {
                try std.testing.expectEqualStrings("…", out);
            } else {
                try std.testing.expectEqualStrings(string[0..fit], out[0 .. out.len - "…".len]);
            }
        }
    }
}

test "truncateToWidth steps over bad UTF-8 a byte at a time" {
    var environment = views.TestEnvironment.init();
    environment.setup();
    defer environment.deinit();
    const context = environment.context();
    const shaper = renderer.TextShaper.init(context.cache.face);
    // A stray continuation byte, a lead byte cut short at the end, and a lead
    // byte before plain letters (which must not be swallowed with it).
    const strings = [_][]const u8{ "x\x80y\xc3", "\xe2\x80", "\xe2abcdefgh" };
    for (strings) |string| {
        const full = shaper.measureLineWidth(string, 13);
        var max_width: f32 = 0;
        while (max_width < full + 4) : (max_width += 0.37) {
            const out = try context.truncateToWidth(string, 13, max_width);
            if (out.len == 0 or std.mem.eql(u8, out, string) or std.mem.eql(u8, out, "…")) continue;
            // The body is a prefix cut at a step boundary.
            const body = out[0 .. out.len - "…".len];
            try std.testing.expect(std.mem.startsWith(u8, string, body));
            var boundary: usize = 0;
            while (boundary < body.len) boundary = views.TextLines.init(string).nextCodepointEnd(boundary);
            try std.testing.expectEqual(body.len, boundary);
        }
    }
    // The lead byte steps alone, so the letters after it are kept as they fit.
    const ellipsis_width = shaper.measureLineWidth("…", 13);
    const cut = try context.truncateToWidth("\xe2abcdefgh", 13, ellipsis_width + shaper.measureLineWidth("\xe2", 13) + shaper.measureLineWidth("a", 13) + 0.01);
    try std.testing.expectEqualStrings("\xe2a…", cut);
}

test "an app's fonts scale every text style and the inherited size, set both families, and keep a size in points" {
    var environment = views.TestEnvironment.init();
    environment.setup();
    defer environment.deinit();
    var context = environment.context();
    const body = context.theme.typography.body.size;
    const footnote = context.theme.typography.footnote.size;
    const scope = mod.BuildScope.shared();
    defer scope.setFonts(.{});
    scope.setFonts(.{ .ui_size = 19.5, .mono_family = renderer.FontRegistry.bundled_mono });
    context.applyFontModifiers(views.Text("x").appFonts());
    try std.testing.expectEqual(body * 1.5, context.font_size);
    try std.testing.expectEqual(body * 1.5, context.theme.typography.body.size);
    try std.testing.expectEqualStrings(renderer.FontRegistry.bundled_sans, context.font_family.?);
    try std.testing.expectEqualStrings(renderer.FontRegistry.bundled_mono, context.mono_family.?);

    var styled = context;
    const caption = views.Text("y").font(.footnote);
    styled.applyFontModifiers(caption);
    try std.testing.expectEqual(footnote * 1.5, styled.resolvedFontSize(caption));
    var sized = context;
    const fixed = views.Text("z").font(views.Font.system(12));
    sized.applyFontModifiers(fixed);
    try std.testing.expectEqual(@as(f32, 12), sized.resolvedFontSize(fixed));

    // Inside another, the app's fonts scale nothing again.
    var nested = context;
    nested.applyFontModifiers(views.Text("n").appFonts());
    try std.testing.expectEqual(body * 1.5, nested.font_size);
    try std.testing.expectEqual(body * 1.5, nested.theme.typography.body.size);
    // A family a view names is its monospaced text's too, when it is a monospaced one.
    defer renderer.FontRegistry.shared().reset();
    try renderer.FontRegistry.shared().register(std.testing.allocator, .{ .name = "Code", .regular = renderer.TtfFont.inter_ttf, .monospaced = true });
    var named = context;
    named.applyFontModifiers(views.Text("c").font(views.Font.custom("Code", 12)).monospaced());
    try std.testing.expectEqualStrings("Code", named.font_family.?);
    try std.testing.expectEqualStrings("Code", named.mono_family.?);
    try std.testing.expectEqualStrings("Code", named.richFaces().mono_family.?);
    var serif = context;
    serif.applyFontModifiers(views.Text("s").font(views.Font.custom("Serif", 12)));
    try std.testing.expect(serif.mono_family == null);
}
