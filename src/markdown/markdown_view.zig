//! `MarkdownView`: a parsed `MarkdownDocument` drawn as views, in the theme's
//! colors at the time it is drawn: rich text for prose (bold, italics, inline
//! code, strikethrough, links a click opens), `CodeBlock` for code, `Quote`
//! for quotes, a marker column for lists and a grid for tables.

// View constructors are PascalCase functions, as in SwiftUI (see CLAUDE.md).
// zlint-disable case-convention

const std = @import("std");
const log = std.log.scoped(.ziggui_markdown_view);
const mod = @import("module.zig");
const views = @import("views");
const renderer = @import("renderer");

/// A Markdown document drawn as views, laid out for the width it is given:
/// headings larger and bold, prose wrapped and selectable, code and quotes in
/// their blocks, lists with their markers, tables as a grid with bold header
/// rows. The document stays the app's, parsed once (`MarkdownDocument.init`);
/// each frame builds its views anew in the build arena.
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
        const tokens = views.BuildScope.shared().tokens();
        const allocator = views.BuildScope.shared().allocator();
        const spans = allocator.alloc(views.Span, runs.len) catch @panic("oom");
        for (runs, spans) |run, *span| span.* = .{
            .text = run.text,
            .weight = if (run.bold) .semibold else null,
            .italic = run.italic,
            .mono = run.code,
            .strike = run.strike,
            .background = if (run.code) tokens.quaternary_fill else null,
            .link = run.link,
            .size_scale = if (run.code) scale * 0.92 else scale,
        };
        return views.RichText(spans).textSelection(.enabled).frameMaxWidth().frameAlign(.leading);
    }

    /// A table as a grid of equal columns, its header rows bold on a stripe.
    ///
    /// - `table`: the table.
    /// - Returns: the view.
    fn grid(table: mod.MarkdownTable) views.View {
        const tokens = views.BuildScope.shared().tokens();
        const allocator = views.BuildScope.shared().allocator();
        const rows = allocator.alloc(views.View, table.rows.len) catch @panic("oom");
        for (table.rows, rows, 0..) |cells, *row_view, index| {
            const cell_views = allocator.alloc(views.View, cells.len) catch @panic("oom");
            for (cells, cell_views) |cell, *cell_view| {
                const text = views.WrappedText(cell).font(.callout);
                cell_view.* = (if (index < table.header_rows) text.fontWeight(.semibold) else text).frameMaxWidth().frameAlign(.leading);
            }
            const row = views.StackBuilder.fromSlice(.horizontal, 12, .top, cell_views).paddingInsets(.{ .top = 4, .leading = 8, .bottom = 4, .trailing = 8 }).frameMaxWidth();
            row_view.* = if (index < table.header_rows) row.background(tokens.row_stripe) else row;
        }
        return views.StackBuilder.fromSlice(.vertical, 0, .leading, rows).border(tokens.separator, 1).cornerRadius(6).frameMaxWidth();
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
