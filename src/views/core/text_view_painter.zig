//! Paints the text views: rich and wrapped paragraphs, text fields and editors.

const std = @import("std");
const log = std.log.scoped(.ziggui_text_view_painter);
const mod = @import("module.zig");
const views = @import("../module.zig");
const renderer = @import("renderer");

/// A tapped link span's URL, in the frame arena.
const LinkTarget = struct {
    const Self = @This();

    /// The URL.
    url: []const u8,

    /// The link region's tap: hands the URL to the app's link handler.
    ///
    /// - `context`: the `LinkTarget`.
    fn open(context: ?*anyopaque) void {
        const self: *Self = @ptrCast(@alignCast(context.?));
        mod.BuildScope.shared().openLink(self.url);
    }
};

/// The colors a `TextEditor` draws in this frame: its `TextEditorColors`'s,
/// else the theme's.
const ResolvedEditorColors = struct {
    const Self = @This();

    /// The caret.
    caret: renderer.Color,
    /// The selection's fill.
    selection: renderer.Color,
    /// The gutter's ground, or none.
    gutter_background: ?renderer.Color,
    /// The line numbers.
    gutter_text: renderer.Color,
    /// The caret line's band, or none.
    current_line: ?renderer.Color,
    /// A find's matches.
    find_match: renderer.Color,
    /// The current match's outline.
    find_current: renderer.Color,

    /// The colors for the context's editor.
    ///
    /// - `context`: the paint context.
    /// - Returns: the colors.
    fn resolve(context: *const mod.Context) Self {
        const style: views.TextEditorColors = if (context.text_editor_colors) |kept| kept.* else .{};
        const theme_colors = &context.theme.colors;
        const self = Self{
            .caret = style.caret orelse theme_colors.accent,
            .selection = style.selection orelse theme_colors.selection,
            .gutter_background = style.gutter_background,
            .gutter_text = style.gutter_text orelse theme_colors.tertiary_label,
            .current_line = style.current_line,
            .find_match = style.find_match orelse mod.BuildScope.shared().tokens().accent_soft,
            .find_current = style.find_current orelse theme_colors.accent,
        };
        return self;
    }
};

/// Paints text views into their laid-out rects, and the carets, selections,
/// links and click regions that make them work.
pub const TextViewPainter = struct {
    const Self = @This();

    /// What a secure field draws for each character: a bullet (three UTF-8 bytes).
    const secure_dot = "\u{2022}";

    /// Paints a rich paragraph: each run in its span's face and color, with
    /// backgrounds, underlines, strikes, link regions and (when selectable) the
    /// selection. A line's backgrounds are painted before any of its text, so
    /// one reaching past its run never covers a neighbour's glyph.
    ///
    /// - `context`: the context.
    /// - `view`: the paragraph's view (its modifiers).
    /// - `rich`: the paragraph.
    /// - `rect`: its frame.
    /// - `display_list`: where it is painted.
    /// - Returns: nothing; propagates allocation failure.
    pub fn paintRichText(context: *const mod.Context, view: mod.View, rich: mod.RichTextData, rect: renderer.Rect, display_list: *renderer.DisplayList) !void {
        const opacity = context.opacity;
        const pixel_size = context.resolvedFontSize(view);
        const faces = context.richFaces();
        const laid_out = try mod.BuildScope.shared().layoutRich(context.arena, rich.spans, faces, pixel_size, rich.line_multiple, rect.width, rich.preformatted);
        if (view.modifiers.selectable) {
            // Before the link regions, so a link still takes its own click.
            const hit = try context.arena.create(views.SelectHit);
            hit.* = .{ .key = views.TextSelection.keyFor(rich.spans, pixel_size, &view.modifiers), .origin = rect.origin(), .layout = laid_out, .spans = rich.spans, .faces = faces, .pixel_size = pixel_size, .scale = context.scale };
            try context.hit_regions.append(context.arena, .{ .rect = rect, .action = .{ .textSelect = hit }, .disabled = context.disabled });
            const selection = views.TextSelection.shared();
            if (selection.current) |span| if (span.key == hit.key) try selection.paint(context, hit, span, display_list);
        }
        for (laid_out.lines) |line| {
            const baseline = rect.y + line.y + line.baseline;
            // Every ground first: one reaches 2 points past its run, under its neighbours' glyphs, never over them.
            for (line.runs) |run| {
                const span = rich.spans[run.span];
                const background = span.background orelse continue;
                const face = faces.forSpan(span);
                const span_size = pixel_size * span.size_scale;
                const line_height = renderer.TextShaper.init(face).lineHeight(span_size);
                const ascent = renderer.TextShaper.init(face).ascentPixels(span_size);
                try display_list.fillRoundedRect(.{ .x = rect.x + run.x - 2, .y = baseline - ascent, .width = run.width + 4, .height = line_height }, 4, background.multiplyAlpha(opacity));
            }
            for (line.runs) |run| {
                const span = rich.spans[run.span];
                const face = faces.forSpan(span);
                const span_size = pixel_size * span.size_scale;
                const line_height = renderer.TextShaper.init(face).lineHeight(span_size);
                const ascent = renderer.TextShaper.init(face).ascentPixels(span_size);
                const x = rect.x + run.x;
                const color = (span.color orelse if (span.link != null) context.theme.colors.accent else context.foreground).multiplyAlpha(opacity);
                const cache = faces.cacheFor(span) orelse context.cache;
                const piece = span.text[run.start..run.end];
                if (context.scale == 1) {
                    try renderer.TextPainter.shared().drawText(display_list, cache, piece, span_size, color, .{ .x = x, .y = baseline - ascent });
                } else {
                    try renderer.TextPainter.shared().drawTextScaled(display_list, cache, piece, span_size, context.scale, color, .{ .x = x, .y = baseline - ascent });
                }
                if (span.underline or (span.link != null and span.link_underline)) try display_list.fillRect(.{ .x = x, .y = baseline + 1.5, .width = run.width, .height = 1 }, color);
                if (span.strike) try display_list.fillRect(.{ .x = x, .y = baseline - ascent * 0.35, .width = run.width, .height = 1 }, color);
                if (span.link) |url| {
                    const target = try context.arena.create(LinkTarget);
                    target.* = .{ .url = url };
                    try context.hit_regions.append(context.arena, .{
                        .rect = .{ .x = x, .y = baseline - ascent, .width = run.width, .height = line_height },
                        .action = .{ .callback = .{ .context = target, .function = LinkTarget.open } },
                        .disabled = context.disabled,
                    });
                }
            }
        }
    }

    /// Paints wrapped text: re-wraps to the laid-out rect width and draws each
    /// line, stacked by line height, top-aligned within `rect`.
    ///
    /// - `context`: the context.
    /// - `view`: the text's view (its modifiers).
    /// - `wrapped`: the text.
    /// - `rect`: its frame.
    /// - `display_list`: where it is painted.
    /// - Returns: nothing; propagates allocation failure.
    pub fn paintWrappedText(context: *const mod.Context, view: mod.View, wrapped: mod.WrappedTextData, rect: renderer.Rect, display_list: *renderer.DisplayList) !void {
        const opacity = context.opacity;
        const pixel_size = context.resolvedFontSize(view);
        const line_height = renderer.TextShaper.init(context.cache.face).lineHeight(pixel_size);
        const color = context.foreground.multiplyAlpha(opacity);
        const lines = mod.BuildScope.shared().wrapText(context.arena, context.cache.face, wrapped.string, pixel_size, rect.width);
        const shaper = renderer.TextShaper.init(context.cache.face);
        const limit = view.modifiers.line_limit orelse lines.len;
        for (lines[0..@min(lines.len, limit)], 0..) |line, index| {
            // `.lineLimit()`: the last line shown carries the rest, cut with an ellipsis.
            const runs_on = index + 1 == limit and lines.len > limit;
            const slice = if (runs_on) try Self.runOnLine(context, wrapped.string[line.start..], pixel_size, rect.width) else wrapped.string[line.start..line.end];
            const y = rect.y + @as(f32, @floatFromInt(index)) * line_height;
            // `.multilineTextAlignment()`: each line where its alignment puts it.
            const x = rect.x + if (context.text_alignment == .leading) 0 else context.text_alignment.offset(rect.width, shaper.measureLineWidth(std.mem.trimEnd(u8, slice, " "), pixel_size));
            context.drawText(display_list, slice, pixel_size, color, .{ .x = x, .y = y }) catch |err| log.debug("text not drawn [{t}]", .{err});
        }
    }

    /// Paints a one-line text field: the theme's input surface, the selection,
    /// the text or placeholder, the caret, and a click region; disabled, the
    /// theme's inert surface and everything in it faded.
    ///
    /// - `context`: the context.
    /// - `view`: the field's view (its modifiers).
    /// - `field`: the field.
    /// - `rect`: its frame.
    /// - `display_list`: where it is painted.
    /// - Returns: nothing; propagates allocation failure.
    pub fn paintTextField(context: *const mod.Context, view: mod.View, field: mod.TextFieldData, rect: renderer.Rect, display_list: *renderer.DisplayList) !void {
        const dim = context.disabledOpacity();
        const opacity = context.opacity * dim;
        const metrics = context.theme.metrics;
        // Honor an explicit `.cornerRadius(...)` so fields can be pill-shaped; fall
        // back to the theme's control radius.
        const radius = if (view.modifiers.corner_radius > 0) view.modifiers.corner_radius else metrics.control_corner_radius;
        Self.resignWhenDisabled(context, field.state);
        const focused = field.state.focused;
        // Keep the focused field's submit callback current so `Focus.submit` (fired
        // from the event loop on Enter) can reach it without the view tree.
        if (focused) field.state.on_submit = view.modifiers.on_submit;
        // A secure field's state refuses copy, cut and accessibility (`TextFieldState.secure`).
        field.state.secure = view.modifiers.secure;
        // The theme draws the input surface (background + border).
        if (context.text_field_style != .plain) try context.theme.painter.field(context.surface(display_list), rect, radius, .{ .focused = focused, .disabled = context.disabled });

        // The font around it, as SwiftUI's field takes the environment's `.font(...)`: its own, else the one inherited (the body size when none is set).
        const pixel_size = context.resolvedFontSize(view);
        const line_height = renderer.TextShaper.init(context.cache.face).lineHeight(pixel_size);
        // Inset text past the corner curve (more for pills).
        const inset: f32 = @max(8, @min(radius, 14));
        const text_y = mod.ControlPainter.verticalCenter(rect, line_height);
        const real = field.state.text();
        var content = real;
        if (view.modifiers.secure) {
            const dots = try context.arena.alloc(u8, Self.secureOffset(real, real.len));
            var index: usize = 0;
            while (index < dots.len) : (index += secure_dot.len) @memcpy(dots[index..][0..secure_dot.len], secure_dot);
            content = dots;
        }
        const secure = view.modifiers.secure;
        const shaper = renderer.TextShaper.init(context.cache.face);

        // One line, scrolled sideways only as far as keeps the caret in view:
        // the offset stays on the state across frames, so a caret moving
        // inside the visible part leaves the text still, as a native field
        // does. Unfocused, the start shows. Everything inside is clipped to
        // the field, so neither the text nor the selection runs past it.
        const caret_at = if (secure) Self.secureOffset(real, field.state.caret) else field.state.caret;
        const caret_offset = shaper.measureLineWidth(content[0..caret_at], pixel_size);
        const visible_width = @max(1, rect.width - inset * 2);
        const content_width = shaper.measureLineWidth(content, pixel_size);
        const scroll_x: f32 = if (focused) Self.followCaret(field.state.scroll_x, caret_offset, content_width, visible_width) else 0;
        field.state.scroll_x = scroll_x;
        // `.multilineTextAlignment(.trailing)`: text that fits ends at the
        // trailing edge, as a form's field shows its value (SwiftUI's
        // `TextField` in a grouped `Form`); a plain field has no inset there.
        const trailing = context.text_alignment == .trailing;
        const end_inset: f32 = if (trailing and context.text_field_style == .plain) 0 else inset;
        const shown_width = if (content.len == 0) shaper.measureLineWidth(field.placeholder, pixel_size) else content_width;
        const lead: f32 = if (trailing and shown_width <= rect.width - inset - end_inset) rect.width - end_inset - shown_width else inset;
        const origin_x = rect.x + lead - scroll_x;
        const clip_end: f32 = if (end_inset == 0) 0 else inset / 2;
        try display_list.pushClip(.{ .x = rect.x + inset / 2, .y = rect.y, .width = @max(0, rect.width - inset / 2 - clip_end), .height = rect.height }, 0);

        // Selection highlight, drawn behind the text so the glyphs stay readable.
        // A secure field's selection is over the real text; it highlights the
        // dots standing for those characters (`secureOffset`).
        if (focused) {
            if (field.state.selectionRange()) |selection| {
                const start = if (secure) Self.secureOffset(real, selection.start) else selection.start;
                const end = if (secure) Self.secureOffset(real, selection.end) else selection.end;
                const highlight_start = origin_x + shaper.measureLineWidth(content[0..start], pixel_size);
                const highlight_end = origin_x + shaper.measureLineWidth(content[0..end], pixel_size);
                try display_list.fillRect(.{ .x = highlight_start, .y = text_y, .width = @max(1, highlight_end - highlight_start), .height = line_height }, context.theme.colors.selection.multiplyAlpha(opacity));
            }
        }

        if (content.len == 0 and field.placeholder.len > 0) {
            context.drawText(display_list, field.placeholder, pixel_size, (context.theme.colors.placeholder orelse context.theme.colors.tertiary_label).multiplyAlpha(opacity), .{ .x = origin_x, .y = text_y }) catch |err| log.debug("text not drawn [{t}]", .{err});
        } else {
            context.drawText(display_list, content, pixel_size, context.foreground.multiplyAlpha(opacity), .{ .x = origin_x, .y = text_y }) catch |err| log.debug("text not drawn [{t}]", .{err});
        }
        // caret
        if (focused and views.Focus.shared().caretVisible()) {
            const caret_x = origin_x + caret_offset;
            try display_list.line(.{ .x = caret_x, .y = text_y + 2 }, .{ .x = caret_x, .y = text_y + line_height - 2 }, 1, context.theme.colors.accent.multiplyAlpha(opacity));
        }
        try display_list.popClip();
        // A `textClick` region (not a bare `.focus`) so a single-line field also
        // supports click-to-place-caret, drag-selection, and double-click word
        // selection — its one line starts at the scrolled text origin.
        try context.hit_regions.append(context.arena, .{
            .rect = rect,
            .action = if (secure) .{ .focus = field.state } else .{ .textClick = .{
                .state = field.state,
                .face = context.cache.face,
                .pixel_size = pixel_size,
                .origin = .{ .x = origin_x, .y = text_y },
                .scroll_y = 0,
                .line_height = line_height,
            } },
            .disabled = context.disabled,
        });
    }

    /// Paints a multi-line editor: rounded background + focus border, a line-number
    /// gutter, selection highlight, the visible lines (vertically scrolled by the
    /// `ScrollState`), and the caret. Auto-scrolls to keep the caret visible only
    /// when it moved (so the wheel can scroll freely otherwise), registers a
    /// `ScrollRegion` for the wheel, and a `textClick` hit region for click-to-
    /// position-caret. Disabled, the theme's inert surface and everything in it
    /// faded.
    ///
    /// - `context`: the context.
    /// - `view`: the editor's view (its modifiers).
    /// - `editor`: the editor.
    /// - `rect`: its frame.
    /// - `display_list`: where it is painted.
    /// - Returns: nothing; propagates allocation failure.
    pub fn paintTextEditor(context: *const mod.Context, view: mod.View, editor: mod.TextEditorData, rect: renderer.Rect, display_list: *renderer.DisplayList) std.mem.Allocator.Error!void {
        const state = editor.state;
        state.multiline = true;
        const dim = context.disabledOpacity();
        const opacity = context.opacity * dim;
        const metrics = context.theme.metrics;
        const pixel_size = context.resolvedFontSize(view);
        const face = context.cache.face;
        const line_height = renderer.TextShaper.init(face).lineHeight(pixel_size);
        Self.resignWhenDisabled(context, state);
        const focused = state.focused;
        const caret_on = views.Focus.shared().caretVisible();
        const tab_width = views.EditorMetrics.forField(face, pixel_size, state).tabMetrics().tab;

        const radius = if (view.modifiers.corner_radius > 0) view.modifiers.corner_radius else metrics.control_corner_radius;
        // The theme draws the editor surface (background + border), on the
        // editor's own `.background()` color when it has one.
        if (context.text_editor_style != .plain) {
            var palette = context.theme.colors;
            if (view.modifiers.background) |fill| switch (fill) {
                .color => |color| palette.control_background = color,
                else => {},
            };
            var surface = context.surface(display_list);
            surface.palette = &palette;
            try context.theme.painter.field(surface, rect, radius, .{ .focused = focused, .disabled = context.disabled });
        }
        const colors = ResolvedEditorColors.resolve(context);
        const matches: []const views.TextRange = if (editor.find) |find| find.matchList() else &.{};
        const current_match: ?usize = if (editor.find) |find| find.currentIndex() else null;

        const text = state.text();
        const line_count = views.TextLines.init(text).lineCount();

        const inset: f32 = view.modifiers.content_margins orelse 8;
        const gutter_width: f32 = if (editor.line_numbers) Self.gutterWidth(face, pixel_size, line_count, inset) else inset;
        const text_x = rect.x + gutter_width + inset;
        const top = rect.y + inset;
        const view_height = @max(0, rect.height - 2 * inset);

        // Soft-wrap mode: render visual wrapped rows instead of one row per
        // logical line, so long text wraps to the width and stays visible (no
        // horizontal scroll). With line numbers, a line's number marks its
        // first row; the rows it continues on have none.
        if (view.modifiers.soft_wrap) {
            const wrap_width = @max(1, rect.x + rect.width - inset - text_x);
            const rows = try Self.editorRows(context.arena, mod.BuildScope.shared().wrapText(context.arena, face, text, pixel_size, wrap_width), text);
            const row_count = rows.len;

            editor.scroll.content_height = @as(f32, @floatFromInt(row_count)) * line_height;
            editor.scroll.viewport_height = view_height;

            var caret_row: usize = if (row_count > 0) row_count - 1 else 0;
            for (rows, 0..) |row, index| {
                if (state.caret <= row.end) {
                    caret_row = index;
                    break;
                }
            }
            if (state.caret != state.last_caret) {
                const caret_y = @as(f32, @floatFromInt(caret_row)) * line_height;
                if (caret_y < editor.scroll.offset) {
                    editor.scroll.offset = caret_y;
                } else if (caret_y + line_height > editor.scroll.offset + view_height) {
                    editor.scroll.offset = caret_y + line_height - view_height;
                }
                state.last_caret = state.caret;
            }
            editor.scroll.offset = std.math.clamp(editor.scroll.offset, 0, editor.scroll.maxOffset());
            const offset = editor.scroll.offset;

            const foreground = context.foreground.multiplyAlpha(opacity);
            const number_color = colors.gutter_text.multiplyAlpha(opacity);
            const selection_color = colors.selection.multiplyAlpha(opacity);
            const selection = state.selectionRange();

            try display_list.pushClip(rect.insetBy(2, 2), 0);
            if (editor.line_numbers) if (colors.gutter_background) |ground| try display_list.fillRect(.{ .x = rect.x, .y = rect.y, .width = gutter_width, .height = rect.height }, ground.multiplyAlpha(opacity));
            if (editor.line_numbers) {
                const gutter_x = rect.x + gutter_width;
                try display_list.line(.{ .x = gutter_x, .y = rect.y }, .{ .x = gutter_x, .y = rect.y + rect.height }, metrics.hairline, context.theme.colors.separator.multiplyAlpha(opacity));
            }
            if (text.len == 0 and view.modifiers.editor_placeholder.len > 0) {
                const hint = view.modifiers.editor_placeholder;
                const hint_color = (context.theme.colors.placeholder orelse context.theme.colors.secondary_label).multiplyAlpha(opacity);
                for (mod.BuildScope.shared().wrapText(context.arena, face, hint, pixel_size, wrap_width), 0..) |row, index|
                    Self.drawEditorLine(context, display_list, hint[row.start..row.end], pixel_size, hint_color, .{ .x = text_x, .y = top + @as(f32, @floatFromInt(index)) * line_height }, tab_width);
            }
            // The logical line each row belongs to, counted across every row.
            var line_number: usize = 0;
            for (rows, 0..) |row, index| {
                const starts_line = Self.startsLine(text, row);
                if (starts_line and index > 0) line_number += 1;
                const y = top - offset + @as(f32, @floatFromInt(index)) * line_height;
                if (y + line_height < top or y > top + view_height) continue;
                if (editor.line_numbers and starts_line) Self.drawLineNumber(context, display_list, face, pixel_size, line_number + 1, number_color, rect.x + gutter_width - inset, y);
                if (colors.current_line) |band| if (index == caret_row) try display_list.fillRect(.{ .x = rect.x + gutter_width, .y = y, .width = rect.width - gutter_width, .height = line_height }, band.multiplyAlpha(opacity));
                try Self.paintMatches(display_list, matches, current_match, text, row.start, row.end, .{ .x = text_x, .y = y, .height = line_height }, views.EditorMetrics.forField(face, pixel_size, state), colors, opacity);
                if (selection) |range| {
                    if (range.start <= row.end and range.end >= row.start) {
                        const start = @max(range.start, row.start);
                        const end = @min(range.end, row.end);
                        const highlight_start = text_x + views.EditorMetrics.forField(face, pixel_size, state).prefixWidth(text[row.start..start]);
                        const highlight_end = text_x + views.EditorMetrics.forField(face, pixel_size, state).prefixWidth(text[row.start..end]);
                        try display_list.fillRect(.{ .x = highlight_start, .y = y, .width = @max(1, highlight_end - highlight_start), .height = line_height }, selection_color);
                    }
                }
                if (row.end > row.start) Self.drawEditorLine(context, display_list, text[row.start..row.end], pixel_size, foreground, .{ .x = text_x, .y = y }, tab_width);
                if (focused and caret_on and index == caret_row) {
                    const caret_position = std.math.clamp(state.caret, row.start, row.end);
                    const caret_x = text_x + views.EditorMetrics.forField(face, pixel_size, state).prefixWidth(text[row.start..caret_position]);
                    try display_list.line(.{ .x = caret_x, .y = y + 1 }, .{ .x = caret_x, .y = y + line_height - 1 }, 1, colors.caret.multiplyAlpha(opacity));
                }
            }
            display_list.popClip() catch |err| log.debug("clip not popped [{t}]", .{err});

            try context.hit_regions.append(context.arena, .{
                .rect = rect,
                .action = .{ .textClick = .{
                    .state = state,
                    .face = face,
                    .pixel_size = pixel_size,
                    .origin = .{ .x = text_x, .y = top },
                    .scroll_y = offset,
                    .line_height = line_height,
                    .rows = rows,
                } },
                .disabled = context.disabled,
            });
            try Self.paintEditorScrolling(context, editor.scroll, rect, .{ .x = rect.x, .y = top, .width = rect.width, .height = view_height }, display_list);
            return;
        }

        // Scroll geometry, then auto-follow the caret only when it actually moved.
        editor.scroll.content_height = @as(f32, @floatFromInt(line_count)) * line_height;
        editor.scroll.viewport_height = view_height;
        const caret_line = views.TextLines.init(text).lineIndex(state.caret);
        if (state.caret != state.last_caret) {
            const caret_y = @as(f32, @floatFromInt(caret_line)) * line_height;
            if (caret_y < editor.scroll.offset) {
                editor.scroll.offset = caret_y;
            } else if (caret_y + line_height > editor.scroll.offset + view_height) {
                editor.scroll.offset = caret_y + line_height - view_height;
            }
            state.last_caret = state.caret;
        }
        editor.scroll.offset = std.math.clamp(editor.scroll.offset, 0, editor.scroll.maxOffset());
        const offset = editor.scroll.offset;

        const foreground = context.foreground.multiplyAlpha(opacity);
        const number_color = colors.gutter_text.multiplyAlpha(opacity);
        const selection_color = colors.selection.multiplyAlpha(opacity);
        const selection = state.selectionRange();
        const space_width = renderer.TextShaper.init(face).measureLineWidth(" ", pixel_size);

        // Clip to the interior (inside the border/corners) while drawing content.
        try display_list.pushClip(rect.insetBy(2, 2), 0);
        if (text.len == 0 and view.modifiers.editor_placeholder.len > 0)
            Self.drawEditorLine(context, display_list, view.modifiers.editor_placeholder, pixel_size, (context.theme.colors.placeholder orelse context.theme.colors.secondary_label).multiplyAlpha(opacity), .{ .x = text_x, .y = top }, tab_width);

        if (editor.line_numbers) if (colors.gutter_background) |ground| try display_list.fillRect(.{ .x = rect.x, .y = rect.y, .width = gutter_width, .height = rect.height }, ground.multiplyAlpha(opacity));
        if (editor.line_numbers) {
            const gutter_x = rect.x + gutter_width;
            try display_list.line(.{ .x = gutter_x, .y = rect.y }, .{ .x = gutter_x, .y = rect.y + rect.height }, metrics.hairline, context.theme.colors.separator.multiplyAlpha(opacity));
        }

        var line_number: usize = 0;
        var position: usize = 0;
        while (line_number < line_count) : (line_number += 1) {
            const line_start = position;
            const line_end = views.TextLines.init(text).lineEnd(line_start);
            position = line_end + 1; // advance past the '\n' (or one past the end for the last line)
            const y = top - offset + @as(f32, @floatFromInt(line_number)) * line_height;
            if (y + line_height < top or y > top + view_height) continue; // fully offscreen

            if (colors.current_line) |band| if (line_number == caret_line) try display_list.fillRect(.{ .x = rect.x + gutter_width, .y = y, .width = rect.width - gutter_width, .height = line_height }, band.multiplyAlpha(opacity));
            try Self.paintMatches(display_list, matches, current_match, text, line_start, line_end, .{ .x = text_x, .y = y, .height = line_height }, views.EditorMetrics.forField(face, pixel_size, state), colors, opacity);

            // Selection highlight: the part of [selection.start, selection.end] inside this line.
            if (selection) |range| {
                if (range.start <= line_end and range.end >= line_start) {
                    const start = @max(range.start, line_start);
                    const end = @min(range.end, line_end);
                    const highlight_start = text_x + views.EditorMetrics.forField(face, pixel_size, state).prefixWidth(text[line_start..start]);
                    var highlight_end = text_x + views.EditorMetrics.forField(face, pixel_size, state).prefixWidth(text[line_start..end]);
                    if (range.end > line_end) highlight_end += space_width; // a selected line-break reads as a trailing sliver
                    try display_list.fillRect(.{ .x = highlight_start, .y = y, .width = @max(1, highlight_end - highlight_start), .height = line_height }, selection_color);
                }
            }

            if (editor.line_numbers) Self.drawLineNumber(context, display_list, face, pixel_size, line_number + 1, number_color, rect.x + gutter_width - inset, y);

            if (line_end > line_start) Self.drawEditorLine(context, display_list, text[line_start..line_end], pixel_size, foreground, .{ .x = text_x, .y = y }, tab_width);

            if (focused and caret_on and line_number == caret_line) {
                const caret_x = text_x + views.EditorMetrics.forField(face, pixel_size, state).prefixWidth(text[line_start..state.caret]);
                try display_list.line(.{ .x = caret_x, .y = y + 1 }, .{ .x = caret_x, .y = y + line_height - 1 }, 1, colors.caret.multiplyAlpha(opacity));
            }
        }

        display_list.popClip() catch |err| log.debug("clip not popped [{t}]", .{err});

        try context.hit_regions.append(context.arena, .{
            .rect = rect,
            .action = .{ .textClick = .{
                .state = state,
                .face = face,
                .pixel_size = pixel_size,
                .origin = .{ .x = text_x, .y = top },
                .scroll_y = offset,
                .line_height = line_height,
            } },
            .disabled = context.disabled,
        });
        try Self.paintEditorScrolling(context, editor.scroll, rect, .{ .x = rect.x, .y = top, .width = rect.width, .height = view_height }, display_list);
    }

    /// An editor's scrolling: its wheel region, and its vertical overlay
    /// scrollbar, as a `ScrollViewState`'s, drawn on the text area's right
    /// edge when its lines overflow and the inherited `.scrollIndicators()`
    /// shows it. The bar's edge strip takes presses and drags over the text's
    /// clicks only while the bar shows (`Scrollbar.isShowing`: kept
    /// `.visible`, just scrolled, or the pointer on the edge), since lines run
    /// to the edge and a faded bar would take their clicks; never disabled,
    /// as a disabled scroll view's: the text still scrolls by the wheel.
    ///
    /// - `context`: the context, with the inherited `scroll_indicators`.
    /// - `scroll`: the editor's scroll position, its heights recorded.
    /// - `rect`: the editor's frame, which the wheel scrolls.
    /// - `track`: the text area the lines scroll in.
    /// - `display_list`: where it is painted.
    /// - Returns: nothing; propagates allocation failure.
    fn paintEditorScrolling(context: *const mod.Context, scroll: *views.ScrollState, rect: renderer.Rect, track: renderer.Rect, display_list: *renderer.DisplayList) std.mem.Allocator.Error!void {
        if (context.scroll_regions) |regions| try regions.append(context.arena, .{ .rect = rect, .state = scroll });
        scroll.viewport_x = track.x;
        scroll.viewport_y = track.y;
        if (views.Scrollbar.isShowing(context, scroll, track)) try views.Scrollbar.addStrip(context, scroll, track);
        try views.Scrollbar.paint(context, scroll, track, display_list);
    }

    /// The last line `.lineLimit()` shows, when text runs on past it: the rest
    /// of its paragraph, cut to `width` with an ellipsis. A paragraph that
    /// follows (after a `'\n'`) is hidden, so it ends in an ellipsis even when
    /// its own paragraph fits.
    ///
    /// - `context`: the context.
    /// - `rest`: the text from the line's start to the end.
    /// - `pixel_size`: the font size, in pixels.
    /// - `width`: the line's width.
    /// - Returns: the line; propagates allocation failure.
    fn runOnLine(context: *const mod.Context, rest: []const u8, pixel_size: f32, width: f32) std.mem.Allocator.Error![]const u8 {
        const text = std.mem.trim(u8, rest, " \n");
        const paragraph_end = std.mem.findScalar(u8, text, '\n') orelse return context.truncateToWidth(text, pixel_size, width);
        const paragraph = std.mem.trimEnd(u8, text[0..paragraph_end], " ");
        return context.truncateToWidth(try std.mem.concat(context.arena, u8, &.{ paragraph, "…" }), pixel_size, width);
    }

    /// Marks a find's matches on one row: each fill in `find_match`, the
    /// current one outlined in `find_current`.
    ///
    /// - `display_list`: where it draws.
    /// - `matches`: the find's matches, in order.
    /// - `current`: the current match's index, or null.
    /// - `text`: the editor's text.
    /// - `row_start`: the row's first byte.
    /// - `row_end`: the byte just past it.
    /// - `place`: the row's text origin (`x`, `y`) and height.
    /// - `editor_metrics`: the row's widths.
    /// - `colors`: the editor's colors.
    /// - `opacity`: the view's opacity.
    /// - Returns: nothing; propagates allocation failure.
    fn paintMatches(display_list: *renderer.DisplayList, matches: []const views.TextRange, current: ?usize, text: []const u8, row_start: usize, row_end: usize, place: struct { x: f32, y: f32, height: f32 }, editor_metrics: views.EditorMetrics, colors: ResolvedEditorColors, opacity: f32) std.mem.Allocator.Error!void {
        if (matches.len == 0) return;
        var index = views.TextFindState.firstEndingAfter(matches, row_start);
        while (index < matches.len and matches[index].start < row_end) : (index += 1) {
            const start = @max(matches[index].start, row_start);
            const end = @min(matches[index].end, row_end);
            const left = place.x + editor_metrics.prefixWidth(text[row_start..start]);
            const right = place.x + editor_metrics.prefixWidth(text[row_start..end]);
            const box: renderer.Rect = .{ .x = left, .y = place.y, .width = @max(1, right - left), .height = place.height };
            try display_list.fillRoundedRect(box, 2, colors.find_match.multiplyAlpha(opacity));
            if (current == index) try display_list.strokeRoundedRect(box, 2, 1, colors.find_current.multiplyAlpha(opacity));
        }
    }

    /// Takes the keyboard from a field drawn disabled, as SwiftUI resigns a
    /// field it disables: typed text and editing keys reach the focused field
    /// whatever it looks like, so a disabled one must not hold the focus.
    ///
    /// - `context`: the context, disabled or not.
    /// - `state`: the field's state.
    fn resignWhenDisabled(context: *const mod.Context, state: *views.TextFieldState) void {
        if (!context.disabled or !state.focused) return;
        const focus = views.Focus.shared();
        if (focus.focused() == state) focus.clear();
    }

    /// A one-line field's sideways scroll after the caret moved: unchanged
    /// while the caret is in view, else just far enough to bring it in, and
    /// never past the text's end.
    ///
    /// - `previous`: the scroll the field had, in points.
    /// - `caret`: the caret's offset from the text's start, in points.
    /// - `content_width`: the whole text's width, in points.
    /// - `visible_width`: how much of it the field shows, in points.
    /// - Returns: the scroll, in points.
    fn followCaret(previous: f32, caret: f32, content_width: f32, visible_width: f32) f32 {
        var scroll = previous;
        if (caret < scroll) scroll = caret;
        if (caret > scroll + visible_width) scroll = caret - visible_width;
        return std.math.clamp(scroll, 0, @max(0, content_width - visible_width));
    }

    /// Where byte `offset` of a secure field's real text falls in its dots:
    /// one dot per codepoint, a byte that does not decode counting as one,
    /// as the caret steps.
    ///
    /// - `real`: the field's text.
    /// - `offset`: a byte offset into it.
    /// - Returns: the byte offset into the dots.
    fn secureOffset(real: []const u8, offset: usize) usize {
        const lines = views.TextLines.init(real);
        var count: usize = 0;
        var index: usize = 0;
        while (index < offset) : (count += 1) index = lines.nextCodepointEnd(index);
        return count * secure_dot.len;
    }

    /// Draws a single editor line, rendering tabs as gaps to the next tab stop
    /// (drawing text between tabs run-by-run) so caret/selection x's line up with it.
    ///
    /// - `context`: the context.
    /// - `display_list`: where it draws.
    /// - `line`: the line's text.
    /// - `pixel_size`: its size.
    /// - `color`: its color.
    /// - `origin`: its top-left.
    /// - `tab_width`: a tab stop's width, in points.
    fn drawEditorLine(context: *const mod.Context, display_list: *renderer.DisplayList, line: []const u8, pixel_size: f32, color: renderer.Color, origin: renderer.Point, tab_width: f32) void {
        var x: f32 = 0;
        var segment_start: usize = 0;
        for (line, 0..) |character, index| {
            if (character != '\t') continue;
            const segment = line[segment_start..index];
            if (segment.len > 0) {
                context.drawText(display_list, segment, pixel_size, color, .{ .x = origin.x + x, .y = origin.y }) catch |err| log.debug("text not drawn [{t}]", .{err});
                x += renderer.TextShaper.init(context.cache.face).measureLineWidth(segment, pixel_size);
            }
            x = (@floor(x / tab_width) + 1) * tab_width;
            segment_start = index + 1;
        }
        const tail = line[segment_start..];
        if (tail.len > 0) context.drawText(display_list, tail, pixel_size, color, .{ .x = origin.x + x, .y = origin.y }) catch |err| log.debug("text not drawn [{t}]", .{err});
    }

    /// Width of the line-number gutter: enough for `line_count`'s digits plus padding.
    ///
    /// - `face`: the face the numbers are drawn in.
    /// - `pixel_size`: their size.
    /// - `line_count`: the document's lines.
    /// - `inset`: the padding on each side.
    /// - Returns: the width.
    fn gutterWidth(face: *const renderer.TtfFont, pixel_size: f32, line_count: usize, inset: f32) f32 {
        var digits: usize = 1;
        var remaining = line_count;
        while (remaining >= 10) : (remaining = remaining / 10) digits += 1;
        const zeros = "0000000000000000000"; // up to 19 digits
        const sample = zeros[0..@min(digits, zeros.len)];
        return renderer.TextShaper.init(face).measureLineWidth(sample, pixel_size) + 2 * inset;
    }

    /// Reports whether a wrapped row starts a logical line, rather than
    /// continuing the one before it.
    ///
    /// - `text`: the editor's text.
    /// - `row`: the row.
    /// - Returns: true for the text's first row and each row after a line break.
    fn startsLine(text: []const u8, row: renderer.WrappedLine) bool {
        return row.start == 0 or (row.start <= text.len and text[row.start - 1] == '\n');
    }

    /// Draws a line's number in the gutter, right-aligned to `right`.
    ///
    /// - `context`: the context.
    /// - `display_list`: where it is drawn.
    /// - `face`: the editor's face.
    /// - `pixel_size`: the editor's size.
    /// - `number`: the line's number, from 1.
    /// - `color`: the number's color.
    /// - `right`: the x its right edge sits at.
    /// - `y`: the row's top.
    fn drawLineNumber(context: *const mod.Context, display_list: *renderer.DisplayList, face: *const renderer.TtfFont, pixel_size: f32, number: usize, color: renderer.Color, right: f32, y: f32) void {
        var buffer: [20]u8 = undefined;
        // 20 bytes hold any usize in decimal.
        const digits = buffer[0..std.fmt.printInt(&buffer, number, 10, .lower, .{})];
        const width = renderer.TextShaper.init(face).measureLineWidth(digits, pixel_size);
        context.drawText(display_list, digits, pixel_size, color, .{ .x = right - width, .y = y }) catch |err| log.debug("text not drawn [{t}]", .{err});
    }

    /// A soft-wrap editor's visual rows: `wrapped`, reaching the text's end,
    /// so the caret can sit there and a click reach it; at least one row.
    /// Word-wrapping leaves out what ends a paragraph: the last line's
    /// trailing spaces join its row (the caret moves over them as they are
    /// typed), and the line after a final newline, empty or only spaces, is
    /// a row of its own. A row's `width` stays the wrapped text's.
    ///
    /// - `arena`: the frame arena, for the extended rows.
    /// - `wrapped`: `text` word-wrapped.
    /// - `text`: the editor's text.
    /// - Returns: the rows; propagates allocation failure.
    fn editorRows(arena: std.mem.Allocator, wrapped: []const renderer.WrappedLine, text: []const u8) std.mem.Allocator.Error![]const renderer.WrappedLine {
        const covered = if (wrapped.len > 0) wrapped[wrapped.len - 1].end else 0;
        if (wrapped.len > 0 and covered >= text.len) return wrapped;
        // Past the last row there are only spaces and line breaks.
        const rest = text[covered..];
        const rows = try arena.alloc(renderer.WrappedLine, wrapped.len + 1);
        @memcpy(rows[0..wrapped.len], wrapped);
        if (std.mem.findScalarLast(u8, rest, '\n')) |at| {
            rows[wrapped.len] = .{ .start = covered + at + 1, .end = text.len, .width = 0 };
            return rows;
        }
        if (wrapped.len == 0) {
            rows[0] = .{ .start = 0, .end = text.len, .width = 0 };
            return rows;
        }
        rows[wrapped.len - 1].end = text.len;
        return rows[0..wrapped.len];
    }
};

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
}

test "a limited text's last line ends its paragraph, with an ellipsis when more is hidden" {
    var environment = views.TestEnvironment.init();
    environment.setup();
    defer environment.deinit();
    var context = environment.context();
    const pixel_size = context.theme.typography.body.size;
    // The next paragraph is hidden: an ellipsis, though "Short" fits.
    try std.testing.expectEqualStrings("Short…", try TextViewPainter.runOnLine(&context, "Short\nSecond paragraph", pixel_size, 1000));
    // One paragraph that fits: the line as it is.
    try std.testing.expectEqualStrings("one paragraph", try TextViewPainter.runOnLine(&context, "one paragraph \n", pixel_size, 1000));
    // Too wide: cut, never a newline inside.
    const cut = try TextViewPainter.runOnLine(&context, "a long first paragraph\nand a second", pixel_size, 40);
    try std.testing.expect(std.mem.endsWith(u8, cut, "…"));
    try std.testing.expect(std.mem.findScalar(u8, cut, '\n') == null);
}

test "a wrapped row starts a line at the text's start and after a line break, not mid-line" {
    const text = "first line that wraps\nsecond";
    try std.testing.expect(TextViewPainter.startsLine(text, .{ .start = 0, .end = 11, .width = 1 }));
    try std.testing.expect(!TextViewPainter.startsLine(text, .{ .start = 11, .end = 21, .width = 1 }));
    try std.testing.expect(TextViewPainter.startsLine(text, .{ .start = 22, .end = 28, .width = 1 }));
    try std.testing.expect(!TextViewPainter.startsLine(text, .{ .start = 28, .end = 28, .width = 0 }));
    try std.testing.expect(TextViewPainter.startsLine("abc\n", .{ .start = 4, .end = 4, .width = 0 }));
}

test "a soft-wrap editor's rows: an empty last line after a newline, never none" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    const allocator = arena.allocator();
    const ends = [_]renderer.WrappedLine{.{ .start = 0, .end = 3, .width = 20 }};
    const rows = try TextViewPainter.editorRows(allocator, &ends, "abc\n");
    try std.testing.expectEqual(@as(usize, 2), rows.len);
    try std.testing.expectEqual(@as(usize, 4), rows[1].start);
    try std.testing.expectEqual(@as(usize, 4), rows[1].end);
    // No newline at the end: the wrap is kept as is.
    try std.testing.expectEqual(@as(usize, 1), (try TextViewPainter.editorRows(allocator, &ends, "abc")).len);
    // Already closed (a wrapper that emits the empty row): not doubled.
    const closed = [_]renderer.WrappedLine{ .{ .start = 0, .end = 3, .width = 20 }, .{ .start = 4, .end = 4, .width = 0 } };
    try std.testing.expectEqual(@as(usize, 2), (try TextViewPainter.editorRows(allocator, &closed, "abc\n")).len);
    // Nothing wrapped: one empty row, so the caret has a row.
    try std.testing.expectEqual(@as(usize, 1), (try TextViewPainter.editorRows(allocator, &.{}, "")).len);
}

test "a soft-wrap editor's rows reach the spaces typed at the text's end" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    const allocator = arena.allocator();
    var environment = views.TestEnvironment.init();
    environment.setup();
    defer environment.deinit();
    const shaper = renderer.TextShaper.init(&environment.font.face);
    // Trailing spaces on the last line: its row runs over them.
    const spaced = try TextViewPainter.editorRows(allocator, try shaper.wrapText(allocator, "abc  ", 14, 1000), "abc  ");
    try std.testing.expectEqual(@as(usize, 1), spaced.len);
    try std.testing.expectEqual(@as(usize, 5), spaced[0].end);
    // Spaces after a final newline: a row of their own, not folded back into the line above.
    const after = try TextViewPainter.editorRows(allocator, try shaper.wrapText(allocator, "abc\n  ", 14, 1000), "abc\n  ");
    try std.testing.expectEqual(@as(usize, 2), after.len);
    try std.testing.expectEqual(@as(usize, 3), after[0].end);
    try std.testing.expectEqual(@as(usize, 4), after[1].start);
    try std.testing.expectEqual(@as(usize, 6), after[1].end);
    // Only spaces: one row over them.
    const blank = try TextViewPainter.editorRows(allocator, try shaper.wrapText(allocator, "   ", 14, 1000), "   ");
    try std.testing.expectEqual(@as(usize, 1), blank.len);
    try std.testing.expectEqual(@as(usize, 3), blank[0].end);
}

test "a one-line field keeps a long text and its selection inside itself, the caret in view" {
    const window = try views.TestWindow.create(std.testing.allocator);
    defer window.destroy();
    var state = views.TextFieldState.init(std.testing.allocator);
    defer state.deinit();
    defer views.Focus.shared().clear();
    try state.setText("Marc_LAVERGNE_marc_at_cloneable_dot_ai_2026-10-01_a_name_far_wider_than_its_field");
    views.Focus.shared().set(&state);
    state.selectAll();

    window.begin(renderer.MacosTheme.light);
    const field = views.HStack(.{ views.TextField("", &state).frameWidth(160), views.Spacer() });
    window.end();
    var frame = try window.render(field, 400, 30);
    defer frame.deinit();
    // Past the field's right edge the window shows, not the selection.
    const outside = frame.at(300, 15);
    try std.testing.expect(@abs(outside.b - renderer.MacosTheme.light.colors.selection.b) > 0.05 or @abs(outside.r - renderer.MacosTheme.light.colors.selection.r) > 0.05);
    // Inside, the selection fills the field.
    const inside = frame.at(80, 15);
    try std.testing.expect(@abs(inside.b - outside.b) > 0.05 or @abs(inside.r - outside.r) > 0.05);
}

test "a secure field's dot offsets count codepoints, a bad byte as one" {
    // "é" is two bytes, one dot; 0xff does not decode, one dot.
    const real = "a\u{e9}\xffb";
    try std.testing.expectEqual(@as(usize, 0), TextViewPainter.secureOffset(real, 0));
    try std.testing.expectEqual(@as(usize, 6), TextViewPainter.secureOffset(real, 3));
    try std.testing.expectEqual(@as(usize, 12), TextViewPainter.secureOffset(real, real.len));
}

test "a one-line field's scroll holds while the caret moves in view, and follows it out" {
    // 100pt of 400pt shown, scrolled to the end.
    try std.testing.expectEqual(@as(f32, 300), TextViewPainter.followCaret(0, 400, 400, 100));
    // A caret moved left but still in view: the text stays put.
    try std.testing.expectEqual(@as(f32, 300), TextViewPainter.followCaret(300, 340, 400, 100));
    // Past the left edge: just far enough to show it.
    try std.testing.expectEqual(@as(f32, 250), TextViewPainter.followCaret(300, 250, 400, 100));
    // Text shortened under the scroll: never past its end.
    try std.testing.expectEqual(@as(f32, 20), TextViewPainter.followCaret(300, 120, 120, 100));
    // Short text never scrolls.
    try std.testing.expectEqual(@as(f32, 0), TextViewPainter.followCaret(0, 80, 80, 100));
}
