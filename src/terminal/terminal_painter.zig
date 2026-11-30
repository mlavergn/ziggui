//! Paints a `zigtty.VtScreen` into a display list: the cells' backgrounds,
//! each character in its cell, underlines and strikes, the selection and the
//! cursor. What `TerminalView` draws with.

const std = @import("std");
const log = std.log.scoped(.ziggui_terminal_painter);
const mod = @import("module.zig");
const renderer = @import("renderer");
const views = @import("views");
const zigtty = @import("zigtty");

/// The faces a terminal draws its cells in: the monospaced regular and bold,
/// an italic, and a proportional face for characters the others lack.
pub const TerminalFaces = struct {
    const Self = @This();

    /// The monospaced face's glyphs.
    regular: *renderer.GlyphCache,
    /// The bold monospaced face's glyphs.
    bold: *renderer.GlyphCache,
    /// The italic face's glyphs (the bundled faces have no monospaced italic).
    italic: *renderer.GlyphCache,
    /// The glyphs of the face tried for a character the monospaced one lacks.
    fallback: *renderer.GlyphCache,

    /// The faces a paint context offers: its font set's monospaced faces, or
    /// its one face for all four without a font set (a bare test context).
    ///
    /// - `context`: the paint context.
    /// - Returns: the faces.
    pub fn of(context: *const views.Context) Self {
        const fonts = context.fonts orelse return .{ .regular = context.cache, .bold = context.cache, .italic = context.cache, .fallback = context.cache };
        return .{
            .regular = fonts.cache(.{ .mono = true }),
            .bold = fonts.cache(.{ .mono = true, .weight = .bold }),
            .italic = fonts.cache(.{ .italic = true }),
            .fallback = fonts.cache(.{}),
        };
    }
};

/// One paint of a screen: what it draws, where, and in what.
pub const TerminalPainter = struct {
    const Self = @This();

    /// What the paint goes into.
    display_list: *renderer.DisplayList,
    /// Device pixels per point (`Context.scale`), so glyphs rasterize sharp.
    scale: f32 = 1,
    /// The faces.
    faces: TerminalFaces,
    /// The text size, in points.
    font_size: f32,
    /// Where the cells fall.
    grid: mod.TerminalGrid,
    /// The palette.
    colors: mod.TerminalColors,
    /// The selection.
    selection: *const mod.TerminalSelection,
    /// Whether the view holds the keyboard: a solid cursor, else a hollow one.
    focused: bool = false,
    /// The `VtScreen.line` index drawn on the top row.
    first_line: usize = 0,
    /// How far the lines are drawn above their rows, in points (a part-line scroll).
    line_offset: f32 = 0,
    /// The coverage gamma glyphs draw with (`TextPainter.gamma`).
    gamma: f32 = 1,

    /// Paints the screen into `rect`: the background, then each visible
    /// line's cells, then the cursor, all clipped to `rect`.
    ///
    /// - `self`: the paint.
    /// - `screen`: the screen.
    /// - `rect`: the view's frame.
    /// - Returns: nothing; propagates allocation failure.
    pub fn paint(self: *const Self, screen: *const zigtty.VtScreen, rect: renderer.Rect) std.mem.Allocator.Error!void {
        try self.display_list.fillRect(rect, self.colors.background);
        try self.display_list.pushClip(rect, 0);
        // One line more than the rows when scrolled part of a line.
        const shown: usize = @as(usize, self.grid.rows) + @intFromBool(self.line_offset > 0);
        for (0..shown) |row| {
            const index = self.first_line + row;
            if (index >= screen.lineCount()) break;
            try self.paintLine(screen, index, row);
        }
        try self.paintCursor(screen);
        try self.display_list.popClip();
    }

    /// A cell's text colour: its foreground, or with inverse its background;
    /// faint text drawn part way to the background.
    ///
    /// - `self`: the paint.
    /// - `style`: the cell's rendition.
    /// - Returns: the colour.
    pub fn foregroundOf(self: *const Self, style: zigtty.VtStyle) renderer.Color {
        const color = if (style.inverse) self.colors.resolve(style.background, false) else self.colors.resolve(style.foreground, true);
        if (!style.faint) return color;
        return color.lerp(self.colors.background, 0.4);
    }

    /// A cell's background colour: the selection's when selected, else its
    /// background, or with inverse its foreground.
    ///
    /// - `self`: the paint.
    /// - `style`: the cell's rendition.
    /// - `selected`: whether the cell is selected.
    /// - Returns: the colour.
    pub fn backgroundOf(self: *const Self, style: zigtty.VtStyle, selected: bool) renderer.Color {
        if (selected) return self.colors.selection;
        return if (style.inverse) self.colors.resolve(style.foreground, true) else self.colors.resolve(style.background, false);
    }

    /// Paints one line on a row: background runs, the selection, then the glyphs.
    ///
    /// - `self`: the paint.
    /// - `screen`: the screen.
    /// - `index`: the line's `VtScreen.line` index.
    /// - `row`: the row it is drawn on, from the top.
    /// - Returns: nothing; propagates allocation failure.
    fn paintLine(self: *const Self, screen: *const zigtty.VtScreen, index: usize, row: usize) std.mem.Allocator.Error!void {
        const line = screen.line(index);
        const number = screen.history_dropped + index;
        const top = self.grid.origin.y + @as(f32, @floatFromInt(row)) * self.grid.cell_height - self.line_offset;
        const columns = screen.columns;

        // Backgrounds, a run of cells the same colour at a time.
        var column: u16 = 0;
        while (column < columns) {
            const color = self.backgroundOf(line.style(column), self.selection.contains(number, column));
            var end = column + 1;
            while (end < columns and Self.sameColor(self.backgroundOf(line.style(end), self.selection.contains(number, end)), color)) end += 1;
            if (!Self.sameColor(color, self.colors.background)) {
                try self.display_list.fillRect(self.cellsRect(column, end - column, top), color);
            }
            column = end;
        }

        // The characters, each in its cell.
        column = 0;
        while (column < columns) : (column += 1) {
            const character = line.character(column);
            if (character == zigtty.VtScreen.wide_continuation) continue;
            const style = line.style(column);
            const span: u16 = if (column + 1 < columns and line.character(column + 1) == zigtty.VtScreen.wide_continuation) 2 else 1;
            const color = self.foregroundOf(style);
            const cells = self.cellsRect(column, span, top);
            if (!style.invisible and character != ' ') try self.drawGlyph(self.cacheFor(style), character, cells, top, color);
            if (style.underline) try self.display_list.fillRect(.{ .x = cells.x, .y = top + self.grid.ascent + 1.5, .width = cells.width, .height = 1 }, color);
            if (style.strikethrough) try self.display_list.fillRect(.{ .x = cells.x, .y = top + self.grid.ascent * 0.62, .width = cells.width, .height = 1 }, color);
        }
    }

    /// Paints the cursor where the screen has it, when it is shown and its
    /// row is in view: a block (with its character drawn over it), an
    /// underline or a bar; hollow while the view does not hold the keyboard.
    ///
    /// - `self`: the paint.
    /// - `screen`: the screen.
    /// - Returns: nothing; propagates allocation failure.
    fn paintCursor(self: *const Self, screen: *const zigtty.VtScreen) std.mem.Allocator.Error!void {
        if (!screen.cursor_visible) return;
        const index = screen.historyCount() + screen.cursor_row;
        if (index < self.first_line or index >= self.first_line + self.grid.rows + 1) return;
        const row = index - self.first_line;
        const top = self.grid.origin.y + @as(f32, @floatFromInt(row)) * self.grid.cell_height - self.line_offset;
        const column = @min(screen.cursor_column, screen.columns - 1);
        const line = screen.line(index);
        const span: u16 = if (column + 1 < screen.columns and line.character(column + 1) == zigtty.VtScreen.wide_continuation) 2 else 1;
        const cells = self.cellsRect(column, span, top);
        if (!self.focused) {
            try self.display_list.strokeRoundedRect(cells, 0, 1, self.colors.cursor);
            return;
        }
        switch (screen.cursor_shape) {
            .block => {
                try self.display_list.fillRect(cells, self.colors.cursor);
                const character = line.character(column);
                if (character != ' ' and character != zigtty.VtScreen.wide_continuation) {
                    try self.drawGlyph(self.cacheFor(line.style(column)), character, cells, top, self.colors.cursor_text);
                }
            },
            .underline => try self.display_list.fillRect(.{ .x = cells.x, .y = cells.maxY() - 2, .width = cells.width, .height = 2 }, self.colors.cursor),
            .bar => try self.display_list.fillRect(.{ .x = cells.x, .y = cells.y, .width = 2, .height = cells.height }, self.colors.cursor),
        }
    }

    /// Draws one character centered in its cells on the row's baseline, from
    /// its style's face or, when that lacks it, the fallback's.
    ///
    /// - `self`: the paint.
    /// - `cache`: the style's glyph cache.
    /// - `character`: the character.
    /// - `cells`: the cells it takes.
    /// - `top`: the row's top.
    /// - `color`: its colour.
    /// - Returns: nothing; propagates allocation failure.
    fn drawGlyph(self: *const Self, cache: *renderer.GlyphCache, character: u21, cells: renderer.Rect, top: f32, color: renderer.Color) std.mem.Allocator.Error!void {
        var resolved = cache.face.resolve(character);
        if (resolved.glyph == 0) {
            const fallback = self.faces.fallback.face.resolve(character);
            if (fallback.glyph != 0) resolved = fallback;
        }
        const raster = cache.getFace(resolved.face, resolved.glyph, self.font_size * self.scale) catch |err| {
            log.debug("glyph not drawn [{t}]", .{err});
            return;
        };
        if (raster.width == 0 or raster.height == 0) return;
        const advance = @as(f32, @floatFromInt(resolved.face.advanceWidth(resolved.glyph))) * resolved.face.scaleForPixelSize(self.font_size);
        const left = cells.x + (cells.width - advance) / 2;
        const baseline = top + self.grid.ascent;
        const rect: renderer.Rect = .{
            .x = left + @as(f32, @floatFromInt(raster.left)) / self.scale,
            .y = baseline - @as(f32, @floatFromInt(raster.top)) / self.scale,
            .width = @as(f32, @floatFromInt(raster.width)) / self.scale,
            .height = @as(f32, @floatFromInt(raster.height)) / self.scale,
        };
        try self.display_list.drawGlyphGamma(rect, color, .{ .width = raster.width, .height = raster.height, .data = raster.data }, self.gamma);
    }

    /// The glyph cache a style's characters draw from.
    ///
    /// - `self`: the paint.
    /// - `style`: the cell's rendition.
    /// - Returns: the cache.
    fn cacheFor(self: *const Self, style: zigtty.VtStyle) *renderer.GlyphCache {
        if (style.italic) return self.faces.italic;
        return if (style.bold) self.faces.bold else self.faces.regular;
    }

    /// The frame of cells on a row.
    ///
    /// - `self`: the paint.
    /// - `column`: the first cell's column.
    /// - `span`: how many cells.
    /// - `top`: the row's top.
    /// - Returns: the frame.
    fn cellsRect(self: *const Self, column: u16, span: u16, top: f32) renderer.Rect {
        return .{
            .x = self.grid.origin.x + @as(f32, @floatFromInt(column)) * self.grid.cell_width,
            .y = top,
            .width = @as(f32, @floatFromInt(span)) * self.grid.cell_width,
            .height = self.grid.cell_height,
        };
    }

    /// Whether two colours are the same, to the bit.
    ///
    /// - `first`: one colour.
    /// - `second`: the other.
    /// - Returns: true when equal.
    fn sameColor(first: renderer.Color, second: renderer.Color) bool {
        return first.r == second.r and first.g == second.g and first.b == second.b and first.a == second.a;
    }
};

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    // Nothing here does I/O to trace.
    _ = log;
}

test "inverse swaps a cell's colours, faint fades its text, a selection shows" {
    var font = renderer.FontFile.default();
    var cache = renderer.GlyphCache.init(std.testing.allocator, &font.face);
    defer cache.deinit();
    var display_list = renderer.DisplayList.init(std.testing.allocator);
    defer display_list.deinit();
    const selection: mod.TerminalSelection = .{};
    const painter: TerminalPainter = .{
        .display_list = &display_list,
        .faces = .{ .regular = &cache, .bold = &cache, .italic = &cache, .fallback = &cache },
        .font_size = 13,
        .grid = .{},
        .colors = mod.TerminalColors.dark,
        .selection = &selection,
    };
    const red: zigtty.VtStyle = .{ .foreground = .{ .indexed = 1 } };
    try std.testing.expectEqual(mod.TerminalColors.dark.ansi[1], painter.foregroundOf(red));
    try std.testing.expectEqual(mod.TerminalColors.dark.background, painter.backgroundOf(red, false));
    const inverse: zigtty.VtStyle = .{ .foreground = .{ .indexed = 1 }, .inverse = true };
    try std.testing.expectEqual(mod.TerminalColors.dark.ansi[1], painter.backgroundOf(inverse, false));
    try std.testing.expectEqual(mod.TerminalColors.dark.background, painter.foregroundOf(inverse));
    try std.testing.expectEqual(mod.TerminalColors.dark.selection, painter.backgroundOf(red, true));
    const faint: zigtty.VtStyle = .{ .faint = true };
    try std.testing.expect(!TerminalPainter.sameColor(painter.foregroundOf(faint), mod.TerminalColors.dark.foreground));
}
