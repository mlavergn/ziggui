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

/// A tap on an image in a link: opens the link, as a tapped link in prose does.
const MarkdownImageTap = struct {
    const Self = @This();

    /// Where the link goes, in the build arena.
    url: []const u8,

    /// Opens the link through the app's link handler (`BuildScope.openLink`).
    ///
    /// - `self`: the tap.
    fn open(self: *Self) void {
        views.BuildScope.shared().openLink(self.url);
    }
};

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
    return MarkdownViewWith(document, .{});
}

/// `MarkdownView` with options: a paragraph of images alone (`.images`, a
/// logo or a row of badges) drawn as the images `options.images` gives, side
/// by side and wrapping into rows (`FlowStack`), each at its size in points
/// (its pixels over the scale the source gives, `MarkdownImagePixels`),
/// scaled down with its aspect kept to `options.image_max_width` and to the
/// width the view is given, its description its accessibility label; an image in a link opens
/// it on a tap, as a link in prose does (`BuildScope.openLink`). An image the source has no pixels for (still
/// loading, or none), and every image without a source, shows its
/// description, `[image: description]`, in the secondary label color.
///
/// - `document`: the parsed document, alive while the view is drawn.
/// - `options`: where the images come from, and how wide they may draw.
/// - Returns: the view.
pub fn MarkdownViewWith(document: *const mod.MarkdownDocument, options: mod.MarkdownViewOptions) views.View {
    return MarkdownViewParts.blockStack(document.blocks, 10, options);
}

/// The views a document's blocks become.
const MarkdownViewParts = struct {
    const Self = @This();

    /// Blocks stacked, each as its view.
    ///
    /// - `markdown_blocks`: the blocks.
    /// - `spacing`: the gap between them.
    /// - `options`: how images draw.
    /// - Returns: the stack.
    fn blockStack(markdown_blocks: []const mod.MarkdownBlock, spacing: f32, options: mod.MarkdownViewOptions) views.View {
        const shown = views.BuildScope.shared().allocator().alloc(views.View, markdown_blocks.len) catch @panic("oom");
        for (markdown_blocks, shown) |block, *view| view.* = Self.blockView(block, options);
        return views.StackBuilder.fromSlice(.vertical, spacing, .leading, shown).frameMaxWidth().frameAlign(.leading);
    }

    /// One block as its view.
    ///
    /// - `markdown_block`: the block.
    /// - `options`: how images draw.
    /// - Returns: the view.
    fn blockView(markdown_block: mod.MarkdownBlock, options: mod.MarkdownViewOptions) views.View {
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
            .quote => |quoted| views.Quote(Self.blockStack(quoted, 8, options)),
            .rule => views.Divider(),
            .list => |items| list: {
                const shown = allocator.alloc(views.View, items.len) catch @panic("oom");
                for (items, shown) |item, *view| view.* = views.HStack(.{
                    views.Text(item.marker).foregroundStyle(tokens.secondary_label).frameWidth(22).frameAlign(.trailing),
                    Self.blockStack(item.blocks, 6, options),
                }).spacing(6).alignment(.top).frameMaxWidth();
                break :list views.StackBuilder.fromSlice(.vertical, 4, .leading, shown).frameMaxWidth();
            },
            .table => |table| Self.grid(table),
            .images => |images| Self.imageRow(images, options),
        };
    }

    /// A paragraph of images: each as the source gives it, else its
    /// description, side by side and wrapping into rows.
    ///
    /// - `images`: the images.
    /// - `options`: where their pixels come from, and how wide they may draw.
    /// - Returns: the row.
    fn imageRow(images: []const mod.MarkdownImage, options: mod.MarkdownViewOptions) views.View {
        const allocator = views.BuildScope.shared().allocator();
        const shown = allocator.alloc(views.View, images.len) catch @panic("oom");
        for (images, shown) |image, *view| {
            const pixels = if (options.images) |source| source.image(image.url) else null;
            const drawn = if (pixels) |found| Self.picture(found, image.alt, options.image_max_width) else Self.description(image);
            view.* = if (image.link) |url| link: {
                const tap = allocator.create(MarkdownImageTap) catch @panic("oom");
                tap.* = .{ .url = url };
                break :link drawn.onTapGesture(views.Callback.init(MarkdownImageTap, tap, MarkdownImageTap.open)).help(url);
            } else drawn;
        }
        return views.FlowStack(shown).frameMaxWidth().frameAlign(.leading);
    }

    /// An image at its size in points, scaled down with its aspect kept to
    /// `max_width` and to the width it is given (`scaledToFit` under a
    /// `frameCap`), its description its accessibility label.
    ///
    /// - `pixels`: the image and its scale.
    /// - `alt`: its description; empty for none.
    /// - `max_width`: the widest it draws, in points.
    /// - Returns: the view.
    fn picture(pixels: mod.MarkdownImagePixels, alt: []const u8, max_width: f32) views.View {
        const shown = views.Image(pixels.image).scaledToFit().frameCap(@min(pixels.size().width, max_width));
        return if (alt.len > 0) shown.accessibilityLabel(alt) else shown;
    }

    /// An image's description where its pixels are not shown: `[image: …]`,
    /// or `[image]` with none, in the secondary label color.
    ///
    /// - `image`: the image.
    /// - Returns: the view.
    fn description(image: mod.MarkdownImage) views.View {
        const tokens = views.BuildScope.shared().tokens();
        const allocator = views.BuildScope.shared().allocator();
        const text = if (image.alt.len == 0) "[image]" else allocator.print("[image: {s}]", .{image.alt}) catch @panic("oom");
        return views.Text(text).foregroundStyle(tokens.secondary_label);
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

test "markdown view: a paragraph of images draws them from the source, scaled to fit, a linked one opening its link" {
    var document = try mod.MarkdownDocument.init(std.testing.allocator,
        \\![Wide logo](wide.png) [![build](badge.png)](https://example.com/ci)
        \\![missing](none.png)
    );
    defer document.deinit();
    const Pictures = struct {
        const Self = @This();

        /// The images' pixels, all one grey.
        pixels: [8 * 4]u8 = @splat(200),

        /// An 8 by 1 logo drawn pixel for point, a @2x badge 4 by 2 pixels,
        /// nothing for any other address.
        ///
        /// - `self`: the pictures.
        /// - `url`: the address asked for.
        /// - Returns: the pixels and their scale, or null.
        fn image(self: *Self, url: []const u8) ?mod.MarkdownImagePixels {
            if (std.mem.eql(u8, url, "wide.png")) return .{ .image = .{ .width = 8, .height = 1, .pixels = &self.pixels } };
            if (std.mem.eql(u8, url, "badge.png")) return .{ .image = .{ .width = 4, .height = 2, .pixels = &self.pixels }, .scale = 2 };
            return null;
        }
    };
    var pictures: Pictures = .{};
    const Opened = struct {
        const Self = @This();

        /// The link opened last.
        var last: ?[]const u8 = null;

        /// The link handler: notes the link.
        ///
        /// - `url`: the link opened.
        fn open(url: []const u8) void {
            last = url;
        }
    };
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    const scope = views.BuildScope.shared();
    scope.begin(arena.allocator());
    defer scope.end();
    scope.setLinkHandler(Opened.open);
    defer scope.setLinkHandler(null);
    const view = MarkdownViewWith(&document, .{ .images = mod.MarkdownImageSource.init(Pictures, &pictures, Pictures.image), .image_max_width = 4 });
    const row = view.kind.stack.children[0].kind.stack.children;
    try std.testing.expectEqual(@as(usize, 3), row.len);
    // The wide one capped at 4 points, its height left to its aspect; the
    // @2x badge at half its pixels; the missing one as its description.
    try std.testing.expect(row[0].kind == .image and row[0].modifiers.scaled_to_fit);
    try std.testing.expectEqual(@as(?f32, 4), row[0].modifiers.frame.?.max_width);
    try std.testing.expectEqual(@as(?f32, null), row[0].modifiers.frame.?.height);
    try std.testing.expectEqualStrings("Wide logo", row[0].modifiers.a11y_label.?);
    try std.testing.expectEqual(@as(?f32, 2), row[1].modifiers.frame.?.max_width);
    try std.testing.expect(row[2].kind == .text);
    try std.testing.expectEqualStrings("[image: missing]", row[2].kind.text.string);
    // The badge's tap opens its link.
    row[1].modifiers.on_tap.?.call();
    try std.testing.expectEqualStrings("https://example.com/ci", Opened.last.?);
    // Without a source every image is its description.
    const plain = MarkdownView(&document).kind.stack.children[0].kind.stack.children;
    try std.testing.expect(plain[0].kind == .text);
}

test "markdown view: an image wider than the view is scaled down to it, its aspect kept" {
    var document = try mod.MarkdownDocument.init(std.testing.allocator, "[![logo](logo.png)](https://example.com)");
    defer document.deinit();
    const Pictures = struct {
        const Self = @This();

        /// The logo's pixels: 800 by 100, one grey.
        pixels: [800 * 100 * 4]u8 = @splat(200),

        /// The logo, for any address.
        ///
        /// - `self`: the pictures.
        /// - `url`: the address asked for; unused.
        /// - Returns: the pixels, drawn pixel for point.
        fn image(self: *Self, url: []const u8) ?mod.MarkdownImagePixels {
            _ = url;
            return .{ .image = .{ .width = 800, .height = 100, .pixels = &self.pixels } };
        }
    };
    const pictures = try std.testing.allocator.create(Pictures);
    defer std.testing.allocator.destroy(pictures);
    pictures.* = .{};
    const window = try views.TestWindow.create(std.testing.allocator);
    defer window.destroy();
    window.begin(renderer.MacosTheme.light);
    const view = MarkdownViewWith(&document, .{ .images = mod.MarkdownImageSource.init(Pictures, pictures, Pictures.image) });
    window.end();
    var frame = try window.render(view, 300, 200);
    defer frame.deinit();
    // The linked logo's tap region is its laid-out frame: the window's
    // width, not its 640-point cap, and an eighth of that tall.
    try std.testing.expectEqual(@as(usize, 1), window.hits.items.len);
    const drawn = window.hits.items[0].rect;
    try std.testing.expect(drawn.width <= 300 and drawn.width > 250);
    try std.testing.expectApproxEqAbs(drawn.width / 8, drawn.height, 0.01);
}
