//! `MarkdownView`: a parsed `MarkdownDocument` drawn as views, in the theme's
//! colors at the time it is drawn: rich text for prose (bold, italics, inline
//! code, strikethrough, links a click opens), `CodeBlock` for code, `Quote`
//! for quotes, a marker column for lists and a `Grid` for tables.

// View constructors are PascalCase functions, as in SwiftUI (see CLAUDE.md).
// zlint-disable case-convention

const std = @import("std");
const log = std.log.scoped(.ziggui_markdown_view);
const mod = @import("module.zig");
const views = @import("views");
const renderer = @import("renderer");

/// A Markdown document drawn as views, laid out for the width it is given:
/// headings larger and bold, prose wrapped and selectable, code and quotes in
/// their blocks, lists with their markers, tables as a `Grid` (as Inferise
/// Code draws a reply's): columns as wide as their widest cell, semibold
/// headers aligned as the delimiter row says, a divider, then the rows, each
/// cell selectable, on a rounded `systemFill` ground. The document stays the
/// app's, parsed once (`MarkdownDocument.init`); each frame builds its views
/// anew in the build arena.
///
/// - `document`: the parsed document, alive while the view is drawn.
/// - Returns: the view.
pub fn MarkdownView(document: *const mod.MarkdownDocument) views.View {
    return MarkdownViewParts.blockStack(document.blocks, 10);
}

/// The views a document's blocks become.
const MarkdownViewParts = struct {
    const Self = @This();

    /// Blocks stacked, each as its view.
    ///
    /// - `markdown_blocks`: the blocks.
    /// - `spacing`: the gap between them.
    /// - Returns: the stack.
    fn blockStack(markdown_blocks: []const mod.MarkdownBlock, spacing: f32) views.View {
        const shown = views.BuildScope.shared().allocator().alloc(views.View, markdown_blocks.len) catch @panic("oom");
        for (markdown_blocks, shown) |block, *view| view.* = Self.blockView(block);
        return views.StackBuilder.fromSlice(.vertical, spacing, .leading, shown).frameMaxWidth().frameAlign(.leading);
    }

    /// One block as its view.
    ///
    /// - `markdown_block`: the block.
    /// - Returns: the view.
    fn blockView(markdown_block: mod.MarkdownBlock) views.View {
        const tokens = views.BuildScope.shared().tokens();
        const allocator = views.BuildScope.shared().allocator();
        return switch (markdown_block) {
            .paragraph => |runs| Self.prose(runs, 1),
            .heading => |heading| heading: {
                const bold = allocator.alloc(mod.MarkdownInline, heading.runs.len) catch @panic("oom");
                for (heading.runs, bold) |run, *copy| {
                    copy.* = run;
                    copy.bold = true;
                }
                break :heading Self.prose(bold, switch (heading.level) {
                    1 => 1.35,
                    2 => 1.2,
                    else => 1.08,
                });
            },
            .code => |code| views.CodeBlock(code),
            .quote => |quoted| views.Quote(Self.blockStack(quoted, 8)),
            .rule => views.Divider(),
            .list => |items| list: {
                const shown = allocator.alloc(views.View, items.len) catch @panic("oom");
                for (items, shown) |item, *view| view.* = views.HStack(.{
                    views.Text(item.marker).foregroundStyle(tokens.secondary_label).frameWidth(22).frameAlign(.trailing),
                    Self.blockStack(item.blocks, 6),
                }).spacing(6).alignment(.top).frameMaxWidth();
                break :list views.StackBuilder.fromSlice(.vertical, 4, .leading, shown).frameMaxWidth();
            },
            .table => |table| Self.grid(table),
        };
    }

    /// Styled runs as one wrapped, selectable paragraph.
    ///
    /// - `runs`: the runs.
    /// - `scale`: the size against body text.
    /// - Returns: the view.
    fn prose(runs: []const mod.MarkdownInline, scale: f32) views.View {
        return views.RichText(mod.MarkdownInlineSpans.of(runs, scale)).textSelection(.enabled).frameMaxWidth().frameAlign(.leading);
    }

    /// A table as Inferise Code draws one: a `Grid` (leading, 16 points
    /// between columns, 6 between rows) of the header rows' cells semibold,
    /// each column aligned as the table says, a divider, then the other rows,
    /// every cell selectable, inside 8 points on a rounded ground as wide as
    /// the document. The ground is SwiftUI's `.quaternary` as Code draws it,
    /// which measures as `systemFill` (230 over white, 25 over black).
    ///
    /// - `table`: the table.
    /// - Returns: the view.
    fn grid(table: mod.MarkdownTable) views.View {
        const tokens = views.BuildScope.shared().tokens();
        const allocator = views.BuildScope.shared().allocator();
        const divided = table.header_rows > 0 and table.header_rows < table.rows.len;
        const rows = allocator.alloc(views.View, table.rows.len + @intFromBool(divided)) catch @panic("oom");
        var next: usize = 0;
        for (table.rows, 0..) |cells, index| {
            if (divided and index == table.header_rows) {
                rows[next] = views.Divider();
                next += 1;
            }
            const cell_views = allocator.alloc(views.View, cells.len) catch @panic("oom");
            for (cells, cell_views, 0..) |cell, *cell_view, column| {
                const text = mod.MarkdownInlineText(cell).textSelection(.enabled);
                const weighted = if (index < table.header_rows) text.fontWeight(.semibold) else text;
                cell_view.* = if (index == 0 and column < table.alignments.len) weighted.gridColumnAlignment(table.alignments[column]) else weighted;
            }
            rows[next] = views.GridRowBuilder.fromSlice(cell_views);
            next += 1;
        }
        const shown = views.GridBuilder.fromSlice(.{ .alignment = .leading, .horizontal_spacing = 16, .vertical_spacing = 6 }, rows);
        return shown.padding(8).frameMaxWidth().frameAlign(.leading).background(tokens.system.fill).cornerRadius(8);
    }
};

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    // Nothing here does I/O to trace.
    _ = log;
}

test "markdown view: every kind of block builds and draws" {
    var document = try mod.MarkdownDocument.init(std.testing.allocator,
        \\## Title
        \\
        \\Some **bold**, *italic* and `code`, with [a link](https://example.com).
        \\
        \\- one
        \\- two
        \\
        \\```
        \\let x = 1
        \\```
        \\
        \\> a quote
        \\
        \\| h1 | h2 |
        \\|----|----|
        \\| a  | b  |
        \\
        \\***
    );
    defer document.deinit();
    const window = try views.TestWindow.create(std.testing.allocator);
    defer window.destroy();
    window.begin(renderer.MacosTheme.light);
    const view = MarkdownView(&document);
    window.end();
    var frame = try window.render(view, 480, 640);
    defer frame.deinit();
    // Something drew: the frame is not all one color.
    const first = frame.pixels[0];
    var varied = false;
    for (frame.pixels) |pixel| varied = varied or !std.meta.eql(pixel, first);
    try std.testing.expect(varied);
}

test "markdown view: a table is a grid of its header, a divider and its rows, aligned as marked" {
    var document = try mod.MarkdownDocument.init(std.testing.allocator,
        \\| Name | Size | Notes |
        \\|------|-----:|:-----:|
        \\| alpha | 1 | `short` |
        \\| beta, a longer name | 12345 | **centred** |
    );
    defer document.deinit();
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    views.BuildScope.shared().begin(arena.allocator());
    defer views.BuildScope.shared().end();
    const view = MarkdownView(&document);
    // The block stack, framed: its one block is the table's ground around the grid.
    const table = view.kind.stack.children[0];
    try std.testing.expectEqual(@as(?f32, 8), if (table.modifiers.padding) |insets| insets.top else null);
    try std.testing.expectEqual(views.BuildScope.shared().tokens().system.fill, table.modifiers.background.?.color);
    const grid = table.kind.stack;
    try std.testing.expectEqual(renderer.Direction.grid, grid.direction);
    try std.testing.expectEqual(@as(f32, 16), grid.column_spacing);
    try std.testing.expectEqual(@as(f32, 6), grid.spacing);
    try std.testing.expectEqual(@as(usize, 4), grid.children.len);
    try std.testing.expect(grid.children[1].kind == .divider);
    const header = grid.children[0].kind.stack.children;
    try std.testing.expectEqual(renderer.FontWeight.semibold, header[0].modifiers.weight.?);
    try std.testing.expectEqual(@as(?renderer.HorizontalAlignment, .trailing), header[1].modifiers.grid_column_alignment);
    try std.testing.expectEqual(@as(?renderer.HorizontalAlignment, .center), header[2].modifiers.grid_column_alignment);
    const body = grid.children[3].kind.stack.children;
    try std.testing.expect(body[0].modifiers.selectable);
    try std.testing.expect(body[2].kind.richText.spans[0].weight.? == .semibold);
}

test "markdown view: quotes and lists nested past the document's cap draw" {
    var text: std.ArrayList(u8) = .empty;
    defer text.deinit(std.testing.allocator);
    for (0..mod.MarkdownDocument.max_depth * 2) |index| try text.appendSlice(std.testing.allocator, if (index % 2 == 0) "> " else "- ");
    try text.appendSlice(std.testing.allocator, "deep");
    var document = try mod.MarkdownDocument.init(std.testing.allocator, text.items);
    defer document.deinit();
    const window = try views.TestWindow.create(std.testing.allocator);
    defer window.destroy();
    window.begin(renderer.MacosTheme.light);
    const view = MarkdownView(&document);
    window.end();
    var frame = try window.render(view, 480, 640);
    defer frame.deinit();
    const first = frame.pixels[0];
    var varied = false;
    for (frame.pixels) |pixel| varied = varied or !std.meta.eql(pixel, first);
    try std.testing.expect(varied);
}
