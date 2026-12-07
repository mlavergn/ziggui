//! A Markdown text parsed once into blocks a `MarkdownView` draws: GitHub
//! Flavored Markdown, read by `zigmarkgfm`, kept in the document's own arena.

const std = @import("std");
const log = std.log.scoped(.ziggui_markdown_document);
const views = @import("views");
const zigmarkgfm = @import("zigmarkgfm");

/// A run of inline text in one style.
pub const MarkdownInline = struct {
    const Self = @This();

    /// The text.
    text: []const u8,
    /// Strong emphasis (`**…**`).
    bold: bool = false,
    /// Emphasis (`*…*`).
    italic: bool = false,
    /// Inline code (`` `…` ``).
    code: bool = false,
    /// Struck through (`~~…~~`).
    strike: bool = false,
    /// Where a link goes; null for text that is not one.
    link: ?[]const u8 = null,
};

/// One item of a list: its marker and its blocks.
pub const MarkdownItem = struct {
    const Self = @This();

    /// The marker drawn before it: "•", or the number and its delimiter ("2.", "3)").
    marker: []const u8,
    /// What the item holds.
    blocks: []const MarkdownBlock,
};

/// A table: its rows of cells as plain text, the first `header_rows` its headers.
pub const MarkdownTable = struct {
    const Self = @This();

    /// How many of the rows, from the top, are headers.
    header_rows: usize,
    /// Each row's cells, every row as wide as the table.
    rows: []const []const []const u8,
};

/// A heading: its level and its runs.
pub const MarkdownHeading = struct {
    const Self = @This();

    /// 1 for `#` to 6 for `######`.
    level: u8,
    /// Its text.
    runs: []const MarkdownInline,
};

/// One block of a document.
pub const MarkdownBlock = union(enum) {
    const Self = @This();

    /// A paragraph: styled runs.
    paragraph: []const MarkdownInline,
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
        var registry = try zigmarkgfm.Registry.init(scratch);
        defer registry.deinit();
        try zigmarkgfm.CoreExtensions.ensureRegistered(&registry);
        var parser = try zigmarkgfm.Parser.init(scratch, zigmarkgfm.Options.default);
        defer parser.deinit();
        for (extensions) |name| {
            if (registry.findSyntaxExtension(name)) |extension| _ = try parser.attachSyntaxExtension(extension);
        }
        try parser.feed(text);
        const document = (try parser.finish()) orelse return error.NotParsed;
        // Freed before the parser and the registry its extensions live in.
        defer document.free();
        return Self.blocksOf(arena, scratch, document);
    }

    /// A text as one plain paragraph, its line breaks kept.
    ///
    /// - `arena`: owns the copy.
    /// - `text`: the text.
    /// - Returns: the blocks; propagates allocation failure.
    fn plain(arena: std.mem.Allocator, text: []const u8) ![]const MarkdownBlock {
        const runs = try arena.alloc(MarkdownInline, 1);
        runs[0] = .{ .text = try arena.dupe(u8, std.mem.trim(u8, text, "\n")) };
        const blocks = try arena.alloc(MarkdownBlock, 1);
        blocks[0] = .{ .paragraph = runs };
        return blocks;
    }

    /// A container's children as blocks.
    ///
    /// - `arena`: owns the blocks.
    /// - `scratch`: holds the list as it grows; only its items are copied to `arena`.
    /// - `container`: the parent node.
    /// - Returns: the blocks; propagates failures.
    fn blocksOf(arena: std.mem.Allocator, scratch: std.mem.Allocator, container: *zigmarkgfm.Node) anyerror![]const MarkdownBlock {
        var blocks: std.ArrayList(MarkdownBlock) = .empty;
        var child = container.first_child;
        while (child) |node| : (child = node.next) {
            if (try Self.blockOf(arena, scratch, node)) |block| try blocks.append(scratch, block);
        }
        return arena.dupe(MarkdownBlock, blocks.items);
    }

    /// One block node as a block.
    ///
    /// - `arena`: owns it.
    /// - `scratch`: holds lists as they grow.
    /// - `node`: the node.
    /// - Returns: the block, or null for one with nothing to show; propagates failures.
    fn blockOf(arena: std.mem.Allocator, scratch: std.mem.Allocator, node: *zigmarkgfm.Node) anyerror!?MarkdownBlock {
        switch (node.node_type) {
            .paragraph => return .{ .paragraph = try Self.inlinesOf(arena, scratch, node) },
            .heading => return .{ .heading = .{ .level = @intCast(std.math.clamp(node.getHeadingLevel(), 1, 6)), .runs = try Self.inlinesOf(arena, scratch, node) } },
            .codeBlock, .htmlBlock => return .{ .code = std.mem.trimEnd(u8, try Self.literalOf(arena, node), "\n") },
            .thematicBreak => return .rule,
            .blockQuote => return .{ .quote = try Self.blocksOf(arena, scratch, node) },
            .list => return .{ .list = try Self.listOf(arena, scratch, node) },
            else => {
                if (std.mem.eql(u8, node.getTypeString(), "table")) return try Self.tableOf(arena, scratch, node);
                // A block this layout does not know: its children, else its text.
                if (node.first_child != null) return .{ .quote = try Self.blocksOf(arena, scratch, node) };
                const literal = try Self.literalOf(arena, node);
                if (literal.len == 0) return null;
                const runs = try arena.alloc(MarkdownInline, 1);
                runs[0] = .{ .text = literal };
                return .{ .paragraph = runs };
            },
        }
    }

    /// A list's items with their markers.
    ///
    /// - `arena`: owns them.
    /// - `scratch`: holds lists as they grow.
    /// - `node`: the list.
    /// - Returns: the items; propagates failures.
    fn listOf(arena: std.mem.Allocator, scratch: std.mem.Allocator, node: *zigmarkgfm.Node) anyerror![]const MarkdownItem {
        const ordered = node.getListType() == .orderedList;
        const paren = node.getListDelim() == .parenDelim;
        var number = node.getListStart();
        var items: std.ArrayList(MarkdownItem) = .empty;
        var item = node.first_child;
        while (item) |entry| : ({
            item = entry.next;
            number += 1;
        }) {
            const marker = if (ordered) try arena.print("{d}{s}", .{ number, if (paren) ")" else "." }) else "•";
            try items.append(scratch, .{ .marker = marker, .blocks = try Self.blocksOf(arena, scratch, entry) });
        }
        return arena.dupe(MarkdownItem, items.items);
    }

    /// A table's cells as plain text, its header rows counted.
    ///
    /// - `arena`: owns them.
    /// - `scratch`: holds lists as they grow.
    /// - `node`: the table.
    /// - Returns: the block, or null for a table with no columns; propagates failures.
    fn tableOf(arena: std.mem.Allocator, scratch: std.mem.Allocator, node: *zigmarkgfm.Node) anyerror!?MarkdownBlock {
        const columns: usize = zigmarkgfm.Table.getTableColumns(node);
        if (columns == 0) return null;
        var rows: std.ArrayList([]const []const u8) = .empty;
        var header_rows: usize = 0;
        var row = node.first_child;
        while (row) |entry| : (row = entry.next) {
            const cells = try arena.alloc([]const u8, columns);
            @memset(cells, "");
            var cell = entry.first_child;
            var column: usize = 0;
            while (cell) |value| : ({
                cell = value.next;
                column += 1;
            }) {
                if (column >= columns) break;
                var text: std.ArrayList(u8) = .empty;
                for (try Self.inlinesOf(arena, scratch, value)) |run| try text.appendSlice(scratch, run.text);
                cells[column] = try arena.dupe(u8, text.items);
            }
            if (zigmarkgfm.Table.getTableRowIsHeader(entry)) header_rows += 1;
            try rows.append(scratch, cells);
        }
        return .{ .table = .{ .header_rows = header_rows, .rows = try arena.dupe([]const []const u8, rows.items) } };
    }

    /// A node's inline children as styled runs.
    ///
    /// - `arena`: owns them.
    /// - `scratch`: holds the list as it grows.
    /// - `node`: the paragraph, heading or cell.
    /// - Returns: the runs; propagates failures.
    fn inlinesOf(arena: std.mem.Allocator, scratch: std.mem.Allocator, node: *zigmarkgfm.Node) anyerror![]const MarkdownInline {
        var runs: std.ArrayList(MarkdownInline) = .empty;
        try Self.collect(arena, scratch, &runs, node, .{ .text = "" });
        return arena.dupe(MarkdownInline, runs.items);
    }

    /// Appends a node's inline children as runs, each styled as `style` plus its own.
    ///
    /// - `arena`: owns the runs' text.
    /// - `scratch`: holds `runs` as it grows.
    /// - `runs`: gets each run.
    /// - `node`: the parent.
    /// - `style`: the style inherited.
    /// - Returns: nothing; propagates failures.
    fn collect(arena: std.mem.Allocator, scratch: std.mem.Allocator, runs: *std.ArrayList(MarkdownInline), node: *zigmarkgfm.Node, style: MarkdownInline) anyerror!void {
        var child = node.first_child;
        while (child) |inline_node| : (child = inline_node.next) {
            var inner = style;
            switch (inline_node.node_type) {
                .text, .htmlInline, .footnoteReference => {
                    inner.text = try Self.literalOf(arena, inline_node);
                    try runs.append(scratch, inner);
                },
                .code => {
                    inner.text = try Self.literalOf(arena, inline_node);
                    inner.code = true;
                    try runs.append(scratch, inner);
                },
                .softbreak => {
                    inner.text = " ";
                    try runs.append(scratch, inner);
                },
                .linebreak => {
                    inner.text = "\n";
                    try runs.append(scratch, inner);
                },
                .emph => {
                    inner.italic = true;
                    try Self.collect(arena, scratch, runs, inline_node, inner);
                },
                .strong => {
                    inner.bold = true;
                    try Self.collect(arena, scratch, runs, inline_node, inner);
                },
                .link => {
                    if (try inline_node.getUrl()) |url| inner.link = try arena.dupe(u8, url);
                    try Self.collect(arena, scratch, runs, inline_node, inner);
                },
                .image => {
                    inner.text = "[image: ";
                    try runs.append(scratch, inner);
                    try Self.collect(arena, scratch, runs, inline_node, style);
                    inner.text = "]";
                    try runs.append(scratch, inner);
                },
                else => {
                    if (std.mem.eql(u8, inline_node.getTypeString(), "strikethrough")) inner.strike = true;
                    if (inline_node.first_child != null) {
                        try Self.collect(arena, scratch, runs, inline_node, inner);
                    } else {
                        inner.text = try Self.literalOf(arena, inline_node);
                        if (inner.text.len > 0) try runs.append(scratch, inner);
                    }
                },
            }
        }
    }

    /// A node's literal text, copied and made valid UTF-8 (`DisplayText.clean`:
    /// an invalid byte as U+FFFD), once, so the view draws it as it is each
    /// frame.
    ///
    /// - `arena`: owns the copy.
    /// - `node`: the node.
    /// - Returns: the text, empty for none; propagates failures.
    fn literalOf(arena: std.mem.Allocator, node: *zigmarkgfm.Node) anyerror![]const u8 {
        const literal = (try node.getLiteral()) orelse return "";
        const cleaned = try views.DisplayText.cleanAlloc(arena, literal);
        // Valid as it was: still the parser's, so copied out of its scratch.
        return if (cleaned.ptr == literal.ptr) arena.dupe(u8, literal) else cleaned;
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
        \\| a | b |
        \\|---|---|
        \\| 1 | 2 |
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
    try std.testing.expectEqual(@as(usize, 1), document.blocks[5].table.header_rows);
    try std.testing.expectEqualStrings("2", document.blocks[5].table.rows[1][1]);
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
    // About ten times the text: each styled run is a slice and five flags.
    try std.testing.expect(document.arena.queryCapacity() < text.items.len * 12);
}

test "markdown document: invalid UTF-8 is made valid as it is parsed" {
    var document = try MarkdownDocument.init(std.testing.allocator, "caf\xff");
    defer document.deinit();
    const text = document.blocks[0].paragraph[0].text;
    try std.testing.expect(std.unicode.utf8ValidateSlice(text));
    try std.testing.expectEqualStrings("caf\u{FFFD}", text);
}
