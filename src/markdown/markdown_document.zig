//! A Markdown text parsed once into blocks a `MarkdownView` draws: GitHub
//! Flavored Markdown, read by `zigmarkgfm`, kept in the document's own arena.

const std = @import("std");
const log = std.log.scoped(.ziggui_markdown_document);
const mod = @import("module.zig");
const renderer = @import("renderer");
const views = @import("views");
const zigmarkgfm = @import("zigmarkgfm");

/// One item of a list: its marker and its blocks.
pub const MarkdownItem = struct {
    const Self = @This();

    /// The marker drawn before it: "•", or the number and its delimiter ("2.", "3)").
    marker: []const u8,
    /// What the item holds.
    blocks: []const MarkdownBlock,
};

/// A table: its rows of cells as styled runs, the first `header_rows` its
/// headers, and how each column aligns.
pub const MarkdownTable = struct {
    const Self = @This();

    /// How many of the rows, from the top, are headers.
    header_rows: usize,
    /// How each column aligns, from the delimiter row: `---` and `:--`
    /// leading, `:-:` centred, `--:` trailing; one per column.
    alignments: []const renderer.HorizontalAlignment,
    /// Each row's cells, each cell's runs, every row as wide as the table (a
    /// missing cell has no runs).
    rows: []const []const []const mod.MarkdownInline,

    /// A column's alignment as zigmarkgfm marks it.
    ///
    /// - `mark`: 0 or `l` for leading, `c` for centred, `r` for trailing.
    /// - Returns: the alignment.
    pub fn alignmentOf(mark: u8) renderer.HorizontalAlignment {
        return switch (mark) {
            'c' => .center,
            'r' => .trailing,
            else => .leading,
        };
    }
};

/// An image in a paragraph of images alone (a logo, a row of badges):
/// where it is, what it shows, and where a click on it goes.
pub const MarkdownImage = struct {
    const Self = @This();

    /// Where the image is, as the Markdown gives it: a path beside the
    /// document or a URL, for the app to fetch (`MarkdownImageSource`).
    url: []const u8,
    /// Its description, plain (the alt text); empty for none.
    alt: []const u8,
    /// Where a click on it goes, when the image is a link's whole text (a
    /// badge); null for none.
    link: ?[]const u8 = null,
};

/// A heading: its level and its runs.
pub const MarkdownHeading = struct {
    const Self = @This();

    /// 1 for `#` to 6 for `######`.
    level: u8,
    /// Its text.
    runs: []const mod.MarkdownInline,
};

/// One block of a document.
pub const MarkdownBlock = union(enum) {
    const Self = @This();

    /// A paragraph: styled runs.
    paragraph: []const mod.MarkdownInline,
    /// A heading.
    heading: MarkdownHeading,
    /// Fenced or indented code, or raw HTML, drawn as code.
    code: []const u8,
    /// A block quote: the blocks it holds.
    quote: []const MarkdownBlock,
    /// A list: its items.
    list: []const MarkdownItem,
    /// A thematic break (`---`).
    rule,
    /// A table (GFM's extension).
    table: MarkdownTable,
    /// A paragraph of images alone, each perhaps a link's whole text, with
    /// only spaces and line breaks between: drawn as the images where the app
    /// gives them (`MarkdownViewWith`), else as their descriptions. An image
    /// in a paragraph with text reads as `[image: description]` there.
    images: []const MarkdownImage,
};

/// A Markdown text parsed once (GitHub Flavored Markdown with its table,
/// strikethrough and autolink extensions) into blocks, its text made valid
/// UTF-8 as it is parsed: paragraphs and
/// headings as styled runs, code, quotes, lists, rules and tables. Every
/// string lives in the document's arena, freed by `deinit`. Text that does
/// not parse is one plain paragraph. Draw it with `MarkdownView`.
pub const MarkdownDocument = struct {
    const Self = @This();

    /// The GFM extensions a text is parsed with.
    const extensions = [_][]const u8{ "table", "strikethrough", "autolink" };

    /// How deep quotes and lists nest as blocks: a container deeper than
    /// this is one paragraph of its text, so a hostile `>>>>…` neither
    /// recurses here nor builds a view thousands of levels deep.
    pub const max_depth = 32;

    /// How a document's inlines read: a soft break as a space, an image as
    /// `[image: description]`.
    const walker_options = mod.MarkdownInlineWalkerOptions{ .soft_break = " ", .image_marks = true };

    /// Owns the blocks and every string in them.
    arena: std.heap.ArenaAllocator,
    /// The document's blocks, in order.
    blocks: []const MarkdownBlock = &.{},

    /// Parses `text` into a document that owns its blocks.
    ///
    /// - `allocator`: backs the document's arena.
    /// - `text`: the Markdown; copied.
    /// - Returns: the document (a text that does not parse is one plain
    ///   paragraph); propagates allocation failure.
    pub fn init(allocator: std.mem.Allocator, text: []const u8) !Self {
        log.debug("{s}:{d} :: {s}", .{ @src().file, @src().line, @src().fn_name });
        var arena = std.heap.ArenaAllocator.init(allocator);
        errdefer arena.deinit();
        // The parser, its extensions and its whole tree live here, freed as
        // the blocks are made: only the blocks and their text are kept.
        var scratch = std.heap.ArenaAllocator.init(allocator);
        defer scratch.deinit();
        const blocks = Self.parseTree(arena.allocator(), scratch.allocator(), text) catch |err| blocks: {
            if (err == error.OutOfMemory) return error.OutOfMemory;
            log.debug("markdown not parsed, drawn plain [{t}]", .{err});
            break :blocks try Self.plain(arena.allocator(), text);
        };
        const self = Self{ .arena = arena, .blocks = blocks };
        return self;
    }

    /// Frees the blocks and their text.
    ///
    /// - `self`: the document.
    pub fn deinit(self: *Self) void {
        log.debug("{s}:{d} :: {s}", .{ @src().file, @src().line, @src().fn_name });
        self.arena.deinit();
        self.blocks = &.{};
    }

    /// The blocks a text parses to.
    ///
    /// - `arena`: owns the blocks and their text, kept with the document.
    /// - `scratch`: the parser, its extensions and its tree, freed once the blocks are made.
    /// - `text`: the Markdown.
    /// - Returns: the blocks; propagates parser and allocation failures.
    fn parseTree(arena: std.mem.Allocator, scratch: std.mem.Allocator, text: []const u8) ![]const MarkdownBlock {
        const gfm_parser = try mod.MarkdownGfmParser.create(scratch, &extensions);
        defer gfm_parser.destroy();
        try gfm_parser.parser.feed(text);
        const document = (try gfm_parser.parser.finish()) orelse return error.NotParsed;
        // Freed before the parser and the registry its extensions live in.
        defer document.free();
        const walker = mod.MarkdownInlineWalker.init(arena, scratch, walker_options);
        return Self.blocksOf(&walker, document, 0);
    }

    /// A text as one plain paragraph, its line breaks kept, made valid UTF-8.
    ///
    /// - `arena`: owns the copy.
    /// - `text`: the text.
    /// - Returns: the blocks; propagates allocation failure.
    fn plain(arena: std.mem.Allocator, text: []const u8) ![]const MarkdownBlock {
        const trimmed = std.mem.trim(u8, text, "\n");
        const cleaned = try views.DisplayText.cleanAlloc(arena, trimmed);
        const runs = try arena.alloc(mod.MarkdownInline, 1);
        runs[0] = .{ .text = if (cleaned.ptr == trimmed.ptr) try arena.dupe(u8, trimmed) else cleaned };
        const blocks = try arena.alloc(MarkdownBlock, 1);
        blocks[0] = .{ .paragraph = runs };
        return blocks;
    }

    /// A container's children as blocks.
    ///
    /// - `walker`: owns the blocks in its arena, grows lists in its scratch,
    ///   and reads inlines.
    /// - `container`: the parent node.
    /// - `depth`: how many quotes and list items hold the container.
    /// - Returns: the blocks; propagates failures.
    fn blocksOf(walker: *const mod.MarkdownInlineWalker, container: *zigmarkgfm.Node, depth: usize) anyerror![]const MarkdownBlock {
        var blocks: std.ArrayList(MarkdownBlock) = .empty;
        var child = container.first_child;
        while (child) |node| : (child = node.next) {
            if (try Self.blockOf(walker, node, depth)) |block| try blocks.append(walker.scratch, block);
        }
        return walker.arena.dupe(MarkdownBlock, blocks.items);
    }

    /// One block node as a block.
    ///
    /// - `walker`: owns the block and reads inlines.
    /// - `node`: the node.
    /// - `depth`: how many quotes and list items hold the node.
    /// - Returns: the block, or null for one with nothing to show; propagates failures.
    fn blockOf(walker: *const mod.MarkdownInlineWalker, node: *zigmarkgfm.Node, depth: usize) anyerror!?MarkdownBlock {
        switch (node.node_type) {
            .paragraph => {
                if (try Self.imagesOf(walker, node)) |images| return .{ .images = images };
                return .{ .paragraph = try Self.inlinesOf(walker, node) };
            },
            .heading => return .{ .heading = .{ .level = @intCast(std.math.clamp(node.getHeadingLevel(), 1, 6)), .runs = try Self.inlinesOf(walker, node) } },
            .codeBlock, .htmlBlock => return .{ .code = std.mem.trimEnd(u8, try walker.literalOf(node), "\n") },
            .thematicBreak => return .rule,
            .blockQuote => {
                if (depth >= max_depth) return try Self.flattened(walker, node);
                return .{ .quote = try Self.blocksOf(walker, node, depth + 1) };
            },
            .list => {
                if (depth >= max_depth) return try Self.flattened(walker, node);
                return .{ .list = try Self.listOf(walker, node, depth) };
            },
            else => {
                if (std.mem.eql(u8, node.getTypeString(), "table")) return try Self.tableOf(walker, node);
                // A block this layout does not know: its children, else its text.
                if (node.first_child != null) {
                    if (depth >= max_depth) return try Self.flattened(walker, node);
                    return .{ .quote = try Self.blocksOf(walker, node, depth + 1) };
                }
                const literal = try walker.literalOf(node);
                if (literal.len == 0) return null;
                const runs = try walker.arena.alloc(mod.MarkdownInline, 1);
                runs[0] = .{ .text = literal };
                return .{ .paragraph = runs };
            },
        }
    }

    /// A container nested past `max_depth` as one paragraph of its text:
    /// every leaf's literal in order, a newline between blocks, read without
    /// recursing.
    ///
    /// - `walker`: owns the paragraph, made valid UTF-8, and grows the text in its scratch.
    /// - `container`: the quote, list or other block.
    /// - Returns: the paragraph, or null when it holds no text; propagates failures.
    fn flattened(walker: *const mod.MarkdownInlineWalker, container: *zigmarkgfm.Node) anyerror!?MarkdownBlock {
        var text: std.ArrayList(u8) = .empty;
        var iterator = zigmarkgfm.Iterator.init(container);
        while (true) {
            const event = iterator.nextEvent();
            if (event == .done) break;
            const node = iterator.getNode() orelse break;
            if (event != .enter) continue;
            switch (node.node_type) {
                .paragraph, .heading, .codeBlock, .htmlBlock, .item => if (text.items.len > 0 and text.items[text.items.len - 1] != '\n') try text.append(walker.scratch, '\n'),
                .softbreak => try text.append(walker.scratch, ' '),
                .linebreak => try text.append(walker.scratch, '\n'),
                else => {},
            }
            if (try node.getLiteral()) |literal| try text.appendSlice(walker.scratch, literal);
        }
        const trimmed = std.mem.trim(u8, text.items, "\n");
        if (trimmed.len == 0) return null;
        const runs = try walker.arena.alloc(mod.MarkdownInline, 1);
        runs[0] = .{ .text = try walker.arena.dupe(u8, try views.DisplayText.cleanAlloc(walker.scratch, trimmed)) };
        return .{ .paragraph = runs };
    }

    /// A list's items with their markers.
    ///
    /// - `walker`: owns them and reads inlines.
    /// - `node`: the list.
    /// - `depth`: how many quotes and list items hold the list.
    /// - Returns: the items; propagates failures.
    fn listOf(walker: *const mod.MarkdownInlineWalker, node: *zigmarkgfm.Node, depth: usize) anyerror![]const MarkdownItem {
        const ordered = node.getListType() == .orderedList;
        const parenthesized = node.getListDelim() == .parenDelim;
        var number = node.getListStart();
        var items: std.ArrayList(MarkdownItem) = .empty;
        var item = node.first_child;
        while (item) |entry| : ({
            item = entry.next;
            number += 1;
        }) {
            const marker = if (ordered) try walker.arena.print("{d}{s}", .{ number, if (parenthesized) ")" else "." }) else "•";
            try items.append(walker.scratch, .{ .marker = marker, .blocks = try Self.blocksOf(walker, entry, depth + 1) });
        }
        return walker.arena.dupe(MarkdownItem, items.items);
    }

    /// A table's cells as styled runs, its header rows counted and its
    /// columns' alignments read.
    ///
    /// - `walker`: owns them and reads each cell's inlines.
    /// - `node`: the table.
    /// - Returns: the block, or null for a table with no columns; propagates failures.
    fn tableOf(walker: *const mod.MarkdownInlineWalker, node: *zigmarkgfm.Node) anyerror!?MarkdownBlock {
        const columns: usize = zigmarkgfm.Table.getTableColumns(node);
        if (columns == 0) return null;
        const marks = zigmarkgfm.Table.getTableAlignments(node);
        const alignments = try walker.arena.alloc(renderer.HorizontalAlignment, columns);
        for (alignments, 0..) |*alignment, column| alignment.* = MarkdownTable.alignmentOf(if (column < marks.len) marks[column] else 0);
        var rows: std.ArrayList([]const []const mod.MarkdownInline) = .empty;
        var header_rows: usize = 0;
        var row = node.first_child;
        while (row) |entry| : (row = entry.next) {
            const cells = try walker.arena.alloc([]const mod.MarkdownInline, columns);
            @memset(cells, &.{});
            var cell = entry.first_child;
            var column: usize = 0;
            while (cell) |value| : ({
                cell = value.next;
                column += 1;
            }) {
                if (column >= columns) break;
                cells[column] = try Self.inlinesOf(walker, value);
            }
            if (zigmarkgfm.Table.getTableRowIsHeader(entry)) header_rows += 1;
            try rows.append(walker.scratch, cells);
        }
        return .{ .table = .{ .header_rows = header_rows, .alignments = alignments, .rows = try walker.arena.dupe([]const []const mod.MarkdownInline, rows.items) } };
    }

    /// A paragraph's images, when it holds nothing else: each an image, or a
    /// link whose one child is an image, with only spaces and line breaks
    /// between.
    ///
    /// - `walker`: owns the images and reads their descriptions.
    /// - `node`: the paragraph.
    /// - Returns: the images, or null for a paragraph with anything else in
    ///   it (or an image whose address may not be loaded); propagates
    ///   allocation failure.
    fn imagesOf(walker: *const mod.MarkdownInlineWalker, node: *zigmarkgfm.Node) std.mem.Allocator.Error!?[]const MarkdownImage {
        var images: std.ArrayList(MarkdownImage) = .empty;
        var child = node.first_child;
        while (child) |inline_node| : (child = inline_node.next) {
            switch (inline_node.node_type) {
                .softbreak, .linebreak => {},
                .image => try images.append(walker.scratch, (try Self.imageOf(walker, inline_node, null)) orelse return null),
                .link => {
                    const only = inline_node.first_child orelse return null;
                    if (only.node_type != .image or only.next != null) return null;
                    const target = inline_node.getUrl() catch |err| return mod.MarkdownInlineWalker.outOfMemory(err);
                    const link = if (target) |url| (if (mod.MarkdownInlineWalker.isSafeLink(url)) try walker.arena.dupe(u8, url) else null) else null;
                    try images.append(walker.scratch, (try Self.imageOf(walker, only, link)) orelse return null);
                },
                .text => {
                    const literal = (inline_node.getLiteral() catch |err| return mod.MarkdownInlineWalker.outOfMemory(err)) orelse "";
                    if (std.mem.trim(u8, literal, " \t").len > 0) return null;
                },
                else => return null,
            }
        }
        if (images.items.len == 0) return null;
        return try walker.arena.dupe(MarkdownImage, images.items);
    }

    /// One image: its address and its description as plain text.
    ///
    /// - `walker`: owns the image and reads its description.
    /// - `node`: the image.
    /// - `link`: where a click on it goes, in the walker's arena; null for none.
    /// - Returns: the image, or null for one with no address or one that may
    ///   not be loaded (`MarkdownInlineWalker.isSafeLink`: no `javascript:`,
    ///   no `data:` but a picture's); propagates allocation failure.
    fn imageOf(walker: *const mod.MarkdownInlineWalker, node: *zigmarkgfm.Node, link: ?[]const u8) std.mem.Allocator.Error!?MarkdownImage {
        const url = (node.getUrl() catch |err| return mod.MarkdownInlineWalker.outOfMemory(err)) orelse return null;
        if (url.len == 0 or !mod.MarkdownInlineWalker.isSafeLink(url)) return null;
        var runs: std.ArrayList(mod.MarkdownInline) = .empty;
        try walker.append(&runs, node, .{ .text = "" });
        var alt: std.ArrayList(u8) = .empty;
        for (runs.items) |run| try alt.appendSlice(walker.scratch, run.text);
        return .{ .url = try walker.arena.dupe(u8, url), .alt = try walker.arena.dupe(u8, alt.items), .link = link };
    }

    /// A node's inline children as styled runs.
    ///
    /// - `walker`: owns them.
    /// - `node`: the paragraph, heading or cell.
    /// - Returns: the runs; propagates allocation failure.
    fn inlinesOf(walker: *const mod.MarkdownInlineWalker, node: *zigmarkgfm.Node) std.mem.Allocator.Error![]const mod.MarkdownInline {
        var runs: std.ArrayList(mod.MarkdownInline) = .empty;
        try walker.append(&runs, node, .{ .text = "" });
        return walker.arena.dupe(mod.MarkdownInline, runs.items);
    }
};

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
}

test "markdown document: a text parses into its blocks, a heading, styled prose, a list, code, a quote, a table and a rule" {
    const text =
        \\# Status
        \\
        \\The build is **fine** and uses `zig build`, see [docs](https://example.com), ~~old~~.
        \\
        \\1. one
        \\2. two
        \\
        \\```zig
        \\const x = 1;
        \\```
        \\
        \\> quoted
        \\
        \\| a | b | c |
        \\|---|:-:|--:|
        \\| 1 | **2** |
        \\
        \\---
    ;
    var document = try MarkdownDocument.init(std.testing.allocator, text);
    defer document.deinit();
    try std.testing.expectEqual(@as(usize, 7), document.blocks.len);
    try std.testing.expectEqual(@as(u8, 1), document.blocks[0].heading.level);
    var bold = false;
    var code = false;
    var link = false;
    var strike = false;
    for (document.blocks[1].paragraph) |run| {
        bold = bold or (run.bold and std.mem.eql(u8, run.text, "fine"));
        code = code or (run.code and std.mem.eql(u8, run.text, "zig build"));
        link = link or (run.link != null and std.mem.eql(u8, run.link.?, "https://example.com"));
        strike = strike or (run.strike and std.mem.eql(u8, run.text, "old"));
    }
    try std.testing.expect(bold and code and link and strike);
    try std.testing.expectEqualStrings("2.", document.blocks[2].list[1].marker);
    try std.testing.expectEqualStrings("const x = 1;", document.blocks[3].code);
    try std.testing.expect(document.blocks[4] == .quote);
    const table = document.blocks[5].table;
    try std.testing.expectEqual(@as(usize, 1), table.header_rows);
    try std.testing.expectEqualStrings("2", table.rows[1][1][0].text);
    try std.testing.expect(table.rows[1][1][0].bold);
    // A row short of cells has none past its last.
    try std.testing.expectEqual(@as(usize, 0), table.rows[1][2].len);
    try std.testing.expectEqualSlices(renderer.HorizontalAlignment, &.{ .leading, .center, .trailing }, table.alignments);
    try std.testing.expect(document.blocks[6] == .rule);
}

test "markdown document: empty text has no blocks, and plain text is a paragraph" {
    var empty = try MarkdownDocument.init(std.testing.allocator, "");
    defer empty.deinit();
    try std.testing.expectEqual(@as(usize, 0), empty.blocks.len);
    var words = try MarkdownDocument.init(std.testing.allocator, "just words");
    defer words.deinit();
    try std.testing.expectEqualStrings("just words", words.blocks[0].paragraph[0].text);
}

test "markdown document: the parser's scratch is not kept with the document" {
    // A long document: the parser's tree is many times its text; the
    // document keeps only its blocks.
    var text: std.ArrayList(u8) = .empty;
    defer text.deinit(std.testing.allocator);
    for (0..400) |index| try text.print(std.testing.allocator, "Paragraph {d} with **bold** and `code`.\n\n", .{index});
    var document = try MarkdownDocument.init(std.testing.allocator, text.items);
    defer document.deinit();
    try std.testing.expectEqual(@as(usize, 400), document.blocks.len);
    // About thirteen times the text: each styled run is a slice and five
    // flags, each block as large as a table's (its runs and alignments).
    try std.testing.expect(document.arena.queryCapacity() < text.items.len * 15);
}

test "markdown document: invalid UTF-8 is made valid as it is parsed" {
    var document = try MarkdownDocument.init(std.testing.allocator, "caf\xff");
    defer document.deinit();
    const text = document.blocks[0].paragraph[0].text;
    try std.testing.expect(std.unicode.utf8ValidateSlice(text));
    try std.testing.expectEqualStrings("caf\u{FFFD}", text);
}

test "markdown document: dangerous links keep their text and link nowhere" {
    var document = try MarkdownDocument.init(std.testing.allocator, "[a](javascript:alert(1)) [b](JavaScript:x) [c](file:///etc/passwd) <vbscript:x> [d](https://ok.example) [e](mailto:me@ok.example) [f](notes.md)");
    defer document.deinit();
    var linked: std.ArrayList([]const u8) = .empty;
    defer linked.deinit(std.testing.allocator);
    for (document.blocks[0].paragraph) |run| if (run.link) |link| try linked.append(std.testing.allocator, link);
    try std.testing.expectEqual(@as(usize, 3), linked.items.len);
    try std.testing.expectEqualStrings("https://ok.example", linked.items[0]);
    try std.testing.expectEqualStrings("mailto:me@ok.example", linked.items[1]);
    try std.testing.expectEqualStrings("notes.md", linked.items[2]);
}

test "markdown document: inlines nested ten thousand deep read without recursing" {
    const depth = 10_000;
    var text: std.ArrayList(u8) = .empty;
    defer text.deinit(std.testing.allocator);
    for (0..depth) |_| try text.appendSlice(std.testing.allocator, "**![");
    try text.append(std.testing.allocator, 'a');
    for (0..depth) |_| try text.appendSlice(std.testing.allocator, "](u)**");
    var document = try MarkdownDocument.init(std.testing.allocator, text.items);
    defer document.deinit();
    var images: usize = 0;
    for (document.blocks[0].paragraph) |run| {
        if (std.mem.eql(u8, run.text, "[image: ")) images += 1;
    }
    try std.testing.expectEqual(@as(usize, depth), images);
}

test "markdown document: quotes and lists nested ten thousand deep stop nesting at max_depth" {
    const depth = 10_000;
    inline for (.{ "> ", "- " }) |marker| {
        var text: std.ArrayList(u8) = .empty;
        defer text.deinit(std.testing.allocator);
        for (0..depth) |_| try text.appendSlice(std.testing.allocator, marker);
        try text.appendSlice(std.testing.allocator, "deep *text*");
        var document = try MarkdownDocument.init(std.testing.allocator, text.items);
        defer document.deinit();
        var blocks = document.blocks;
        var levels: usize = 0;
        while (true) : (levels += 1) {
            switch (blocks[0]) {
                .quote => |quoted| blocks = quoted,
                .list => |items| blocks = items[0].blocks,
                else => break,
            }
        }
        try std.testing.expectEqual(@as(usize, MarkdownDocument.max_depth), levels);
        // The text past the cap, flat (zigmarkgfm stops opening lists at
        // 100 deep, so the rest of a list's markers are text).
        try std.testing.expect(std.mem.endsWith(u8, blocks[0].paragraph[0].text, "deep text"));
    }
}

test "markdown document: a paragraph of images alone is an images block, linked ones keeping their links" {
    var document = try MarkdownDocument.init(std.testing.allocator,
        \\![The *logo*](docs/logo.png)
        \\
        \\[![build](https://img.example/ci.png)](https://example.com/ci) [![docs](badge.png)](docs/)
        \\
        \\Text and ![an icon](icon.png) together.
        \\
        \\![bad](javascript:alert(1))
    );
    defer document.deinit();
    const blocks = document.blocks;
    try std.testing.expectEqual(@as(usize, 4), blocks.len);
    const logo = blocks[0].images;
    try std.testing.expectEqual(@as(usize, 1), logo.len);
    try std.testing.expectEqualStrings("docs/logo.png", logo[0].url);
    try std.testing.expectEqualStrings("The logo", logo[0].alt);
    try std.testing.expectEqual(null, logo[0].link);
    const badges = blocks[1].images;
    try std.testing.expectEqual(@as(usize, 2), badges.len);
    try std.testing.expectEqualStrings("https://img.example/ci.png", badges[0].url);
    try std.testing.expectEqualStrings("https://example.com/ci", badges[0].link.?);
    try std.testing.expectEqualStrings("docs/", badges[1].link.?);
    // With text around it an image stays its description in the prose; an
    // address that may not be loaded is never an image block.
    try std.testing.expect(blocks[2] == .paragraph);
    try std.testing.expect(blocks[3] == .paragraph);
}
