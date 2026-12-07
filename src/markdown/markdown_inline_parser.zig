//! Inline-only Markdown, as Apple's `AttributedString(markdown:options:)`
//! reads it with `.inlineOnlyPreservingWhitespace`.

const std = @import("std");
const log = std.log.scoped(.ziggui_markdown_inline_parser);
const mod = @import("module.zig");
const views = @import("views");
const zigmarkgfm = @import("zigmarkgfm");

/// One line of the text: its leading whitespace, what is parsed, and its
/// trailing whitespace.
const InlineLine = struct {
    const Self = @This();

    /// Spaces and tabs before the first other character, kept as text.
    leading: []const u8,
    /// What lies between, parsed as inlines.
    content: []const u8,
    /// Spaces and tabs after the last other character, kept as text.
    trailing: []const u8,

    /// Splits a line, a backslash ending it dropped when it breaks the line
    /// (CommonMark's hard line break).
    ///
    /// - `line`: the line, without its newline.
    /// - `broken`: whether another line follows.
    /// - Returns: the parts.
    fn split(line: []const u8, broken: bool) Self {
        const body_start = std.mem.findNone(u8, line, " \t") orelse line.len;
        var body = line[body_start..];
        if (broken) {
            var backslashes: usize = 0;
            while (backslashes < body.len and body[body.len - 1 - backslashes] == '\\') backslashes += 1;
            if (backslashes % 2 == 1) body = body[0 .. body.len - 1];
        }
        const content_end = if (std.mem.findLastNone(u8, body, " \t")) |last| last + 1 else 0;
        const self = Self{ .leading = line[0..body_start], .content = body[0..content_end], .trailing = body[content_end..] };
        return self;
    }
};

/// Parses inline-only Markdown into styled runs, as Apple's
/// `AttributedString(markdown:options:)` does with
/// `.inlineOnlyPreservingWhitespace`: no block syntax (a `# heading`, a
/// `- item`, a `> quote`, a `1.` list or indented code stay as written);
/// every space and newline kept, leading indentation and trailing spaces
/// included (two trailing spaces are no line break; a backslash ending a
/// line is, and goes); bold, italics, inline code, links, strikethrough
/// (`~` and `~~`), GitHub's autolinks (`https://…`, `www.…` as `http://www.…`,
/// e-mail addresses as `mailto:`), backslash escapes and entities resolved;
/// inline HTML kept as text, an image as its description. A dangerous link
/// (`javascript:`, `vbscript:`, `file:`, `data:` other than a picture) is
/// kept as its text, linking nowhere. Each line is parsed alone, so
/// emphasis does not run across lines. Neighbouring runs of one style are
/// joined.
pub const MarkdownInlineParser = struct {
    const Self = @This();

    /// The GitHub extensions each line is parsed with.
    const extensions = [_][]const u8{ "strikethrough", "autolink" };

    /// How inline-only text reads: every newline kept, an image as its
    /// description alone.
    const walker_options = mod.MarkdownInlineWalkerOptions{ .soft_break = "\n", .image_marks = false };

    /// The runs `text` reads as. The parser and its trees live in a scratch
    /// arena of their own on `std.heap.smp_allocator` (not `allocator`, an
    /// arena that would keep them), freed before this returns.
    ///
    /// - `allocator`: owns the runs and their text (two allocations: the
    ///   runs and one buffer their text and links point into), never `text`;
    ///   pass an arena and free it with them.
    /// - `text`: the Markdown; made valid UTF-8 (an invalid byte as U+FFFD),
    ///   a CR before a newline dropped; not kept.
    /// - Returns: the runs, empty for empty text; propagates allocation failure.
    pub fn runs(allocator: std.mem.Allocator, text: []const u8) std.mem.Allocator.Error![]const mod.MarkdownInline {
        var scratch = std.heap.ArenaAllocator.init(std.heap.smp_allocator);
        defer scratch.deinit();
        const cleaned = try views.DisplayText.cleanAlloc(scratch.allocator(), text);
        var plain = [1]mod.MarkdownInline{.{ .text = cleaned }};
        const parsed = Self.parseText(scratch.allocator(), cleaned) catch |err| parsed: {
            if (err == error.OutOfMemory) return error.OutOfMemory;
            log.debug("the parser was not set up, the text kept plain [{t}]", .{err});
            break :parsed plain[0..@intFromBool(cleaned.len > 0)];
        };
        return Self.owned(allocator, parsed);
    }

    /// The runs a valid UTF-8 text reads as, in the scratch arena.
    ///
    /// - `scratch`: holds the parser, its trees and the runs.
    /// - `cleaned`: the Markdown, valid UTF-8.
    /// - Returns: the runs, pointing into `scratch` and `cleaned`; propagates
    ///   allocation failure and the parser's failure to set up its extensions.
    fn parseText(scratch: std.mem.Allocator, cleaned: []const u8) anyerror![]const mod.MarkdownInline {
        const gfm_parser = try mod.MarkdownGfmParser.create(scratch, &extensions);
        defer gfm_parser.destroy();
        gfm_parser.parser.manageExtensionsSpecialCharacters(true);
        defer gfm_parser.parser.manageExtensionsSpecialCharacters(false);
        const references = try zigmarkgfm.Reference.mapNew(scratch);
        defer references.free();
        const walker = mod.MarkdownInlineWalker.init(scratch, scratch, walker_options);
        // Its pass finds e-mail addresses after the inlines are parsed.
        const autolink = gfm_parser.extension("autolink");

        var found: std.ArrayList(mod.MarkdownInline) = .empty;
        var lines = std.mem.splitScalar(u8, cleaned, '\n');
        var first = true;
        while (lines.next()) |raw| {
            if (!first) try found.append(scratch, .{ .text = "\n" });
            first = false;
            const line = if (std.mem.endsWith(u8, raw, "\r") and lines.peek() != null) raw[0 .. raw.len - 1] else raw;
            const inline_line = InlineLine.split(line, lines.peek() != null);
            if (inline_line.leading.len > 0) try found.append(scratch, .{ .text = inline_line.leading });
            if (inline_line.content.len > 0) try Self.parseLine(&walker, &gfm_parser.parser, references, autolink, inline_line.content, &found);
            if (inline_line.trailing.len > 0) try found.append(scratch, .{ .text = inline_line.trailing });
        }
        return Self.joined(scratch, found.items);
    }

    /// Appends one line's runs: parsed as a paragraph's inlines, or the line
    /// as one plain run when it does not parse.
    ///
    /// - `walker`: reads the inlines; its scratch holds the line's tree and the runs.
    /// - `parser`: the parser, its extensions attached.
    /// - `references`: the (empty) link references.
    /// - `autolink`: the autolink extension, whose pass finds e-mail addresses, or null.
    /// - `line`: the line, without its leading and trailing whitespace.
    /// - `found`: gets the runs.
    /// - Returns: nothing; propagates allocation failure.
    fn parseLine(walker: *const mod.MarkdownInlineWalker, parser: *zigmarkgfm.Parser, references: *zigmarkgfm.Map, autolink: ?*zigmarkgfm.SyntaxExtension, line: []const u8, found: *std.ArrayList(mod.MarkdownInline)) std.mem.Allocator.Error!void {
        const paragraph = try zigmarkgfm.Node.newWithMem(.paragraph, walker.scratch);
        defer paragraph.free();
        paragraph.start_line = 1;
        paragraph.start_column = 1;
        const parsed = parsed: {
            paragraph.content.put(line) catch |err| break :parsed err;
            zigmarkgfm.InlineParser.parseInlines(parser, paragraph, references, zigmarkgfm.Options.default) catch |err| break :parsed err;
            if (autolink) |extension| if (extension.postprocess_func) |postprocess| {
                _ = postprocess(extension, parser, paragraph) catch |err| break :parsed err;
            };
            break :parsed {};
        };
        parsed catch |err| {
            if (err == error.OutOfMemory) return error.OutOfMemory;
            log.debug("a line not parsed, kept as text [{t}]", .{err});
            try found.append(walker.scratch, .{ .text = line });
            return;
        };
        try walker.append(found, paragraph, .{ .text = "" });
    }

    /// Runs with each stretch of one style joined into one run.
    ///
    /// - `scratch`: holds the joined runs and their joined text.
    /// - `parts`: the runs as parsed.
    /// - Returns: the joined runs; propagates allocation failure.
    fn joined(scratch: std.mem.Allocator, parts: []const mod.MarkdownInline) std.mem.Allocator.Error![]const mod.MarkdownInline {
        var joined_runs: std.ArrayList(mod.MarkdownInline) = .empty;
        var start: usize = 0;
        while (start < parts.len) {
            var stop = start + 1;
            while (stop < parts.len and parts[stop].sameStyle(&parts[start])) stop += 1;
            var run = parts[start];
            if (stop - start > 1) {
                var text: std.ArrayList(u8) = .empty;
                for (parts[start..stop]) |part| try text.appendSlice(scratch, part.text);
                run.text = text.items;
            }
            try joined_runs.append(scratch, run);
            start = stop;
        }
        return joined_runs.items;
    }

    /// The runs copied into the caller's allocator: the runs in one
    /// allocation, every text and link in one buffer.
    ///
    /// - `allocator`: owns the copy.
    /// - `parsed`: the runs, pointing into the scratch arena or the caller's text.
    /// - Returns: the copy; propagates allocation failure.
    fn owned(allocator: std.mem.Allocator, parsed: []const mod.MarkdownInline) std.mem.Allocator.Error![]const mod.MarkdownInline {
        var bytes: usize = 0;
        for (parsed) |run| bytes += run.text.len + if (run.link) |link| link.len else 0;
        const copies = try allocator.alloc(mod.MarkdownInline, parsed.len);
        errdefer allocator.free(copies);
        const buffer = try allocator.alloc(u8, bytes);
        var used: usize = 0;
        for (parsed, copies) |run, *copy| {
            copy.* = run;
            copy.text = Self.copyInto(buffer, &used, run.text);
            if (run.link) |link| copy.link = Self.copyInto(buffer, &used, link);
        }
        return copies;
    }

    /// Copies `source` into `buffer` at `used`, moving `used` past it.
    ///
    /// - `buffer`: the buffer, room enough left.
    /// - `used`: how much of it is taken.
    /// - `source`: the bytes.
    /// - Returns: the copy, in `buffer`.
    fn copyInto(buffer: []u8, used: *usize, source: []const u8) []const u8 {
        const copy = buffer[used.*..][0..source.len];
        @memcpy(copy, source);
        used.* += source.len;
        return copy;
    }
};

// -----------------------------------------------------------------------------
// Unit Tests

/// Reads runs for the tests.
const TestRuns = struct {
    const Self = @This();

    /// The runs `text` reads as, in `arena`.
    ///
    /// - `arena`: owns them.
    /// - `text`: the Markdown.
    /// - Returns: the runs; propagates allocation failure.
    fn of(arena: *std.heap.ArenaAllocator, text: []const u8) ![]const mod.MarkdownInline {
        return MarkdownInlineParser.runs(arena.allocator(), text);
    }

    /// Expects `found` to be `expected`, run for run.
    ///
    /// - `expected`: the runs wanted.
    /// - `found`: the runs read.
    /// - Returns: nothing; fails the test on a difference.
    fn expect(expected: []const mod.MarkdownInline, found: []const mod.MarkdownInline) !void {
        errdefer for (found) |run| std.debug.print("  {f} b={} i={} c={} s={} link={?s}\n", .{ std.json.fmt(run.text, .{}), run.bold, run.italic, run.code, run.strike, run.link });
        try std.testing.expectEqual(expected.len, found.len);
        for (expected, found) |want, got| {
            try std.testing.expectEqualStrings(want.text, got.text);
            try std.testing.expect(want.sameStyle(&got));
        }
    }
};

test {
    std.testing.refAllDecls(@This());
    // Nothing here does I/O to trace.
    _ = log;
}

test "block syntax stays text, every space and newline kept" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    const text = "# Heading\n- item\n    indented  two  spaces\n> quote\n1. one";
    try TestRuns.expect(&.{.{ .text = text }}, try TestRuns.of(&arena, text));
    try TestRuns.expect(&.{.{ .text = "  lead and trail  " }}, try TestRuns.of(&arena, "  lead and trail  "));
    try TestRuns.expect(&.{.{ .text = "line\n\n\nafter blanks" }}, try TestRuns.of(&arena, "line\n\n\nafter blanks"));
    try TestRuns.expect(&.{.{ .text = "tab\there" }}, try TestRuns.of(&arena, "tab\there"));
    try TestRuns.expect(&.{.{ .text = "~~~not fence~~~" }}, try TestRuns.of(&arena, "~~~not fence~~~"));
    try TestRuns.expect(&.{.{ .text = "crlf\nline" }}, try TestRuns.of(&arena, "crlf\r\nline"));
    try std.testing.expectEqual(@as(usize, 0), (try TestRuns.of(&arena, "")).len);
}

test "two trailing spaces stay text; a backslash ending a line breaks it and goes" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    try TestRuns.expect(&.{.{ .text = "trailing  \nnext" }}, try TestRuns.of(&arena, "trailing  \nnext"));
    try TestRuns.expect(&.{.{ .text = "a\nb" }}, try TestRuns.of(&arena, "a\\\nb"));
    try TestRuns.expect(&.{.{ .text = "x  \ny" }}, try TestRuns.of(&arena, "x  \\\ny"));
    // An escaped backslash does not break the line.
    try TestRuns.expect(&.{.{ .text = "a\\\nb" }}, try TestRuns.of(&arena, "a\\\\\nb"));
}

test "bold, italics, code, links and strikethrough with one tilde or two" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    try TestRuns.expect(&.{
        .{ .text = "struck", .strike = true },
        .{ .text = " and " },
        .{ .text = "single", .strike = true },
        .{ .text = " and " },
        .{ .text = "bold", .bold = true },
        .{ .text = " " },
        .{ .text = "it", .italic = true },
        .{ .text = " " },
        .{ .text = "code", .code = true },
        .{ .text = " " },
        .{ .text = "link", .link = "https://x.y" },
    }, try TestRuns.of(&arena, "~~struck~~ and ~single~ and **bold** *it* `code` [link](https://x.y)"));
    try TestRuns.expect(&.{
        .{ .text = "under", .bold = true },
        .{ .text = " " },
        .{ .text = "it", .italic = true },
        .{ .text = " " },
        .{ .text = "both", .bold = true, .italic = true },
    }, try TestRuns.of(&arena, "__under__ _it_ ***both***"));
    try TestRuns.expect(&.{ .{ .text = "a  b", .code = true }, .{ .text = " and " }, .{ .text = "c`d", .code = true } }, try TestRuns.of(&arena, "`a  b` and ``c`d``"));
}

test "bare addresses link as GitHub's autolinks do, www. as http://" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    try TestRuns.expect(&.{
        .{ .text = "see " },
        .{ .text = "https://example.com", .link = "https://example.com" },
        .{ .text = " and " },
        .{ .text = "www.example.com", .link = "http://www.example.com" },
        .{ .text = " now" },
    }, try TestRuns.of(&arena, "see https://example.com and www.example.com now"));
    try TestRuns.expect(&.{ .{ .text = "https://example.com/path?q=1", .link = "https://example.com/path?q=1" }, .{ .text = ". end" } }, try TestRuns.of(&arena, "https://example.com/path?q=1. end"));
    try TestRuns.expect(&.{ .{ .text = "mail " }, .{ .text = "me@example.com", .link = "mailto:me@example.com" }, .{ .text = " ok" } }, try TestRuns.of(&arena, "mail me@example.com ok"));
    try TestRuns.expect(&.{ .{ .text = "https://auto.link", .link = "https://auto.link" }, .{ .text = " and [ref][x]" } }, try TestRuns.of(&arena, "<https://auto.link> and [ref][x]"));
}

test "escapes and entities resolve; inline HTML stays text; an image reads as its description" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    try TestRuns.expect(&.{.{ .text = "a *escaped* <b>html</b> & © trailing  \nnext" }}, try TestRuns.of(&arena, "a \\*escaped\\* <b>html</b> &amp; &copy; trailing  \nnext"));
    try TestRuns.expect(&.{.{ .text = "see alt text here" }}, try TestRuns.of(&arena, "see ![alt text](https://x/i.png) here"));
}

test "emphasis stays on its line; invalid UTF-8 is made valid" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    // Apple's bolds both lines; each line here is read alone.
    try TestRuns.expect(&.{.{ .text = "**bold\nstill bold**" }}, try TestRuns.of(&arena, "**bold\nstill bold**"));
    try TestRuns.expect(&.{.{ .text = "caf\u{FFFD}" }}, try TestRuns.of(&arena, "caf\xff"));
}

test "dangerous links keep their text and link nowhere; web, mail and relative links stay" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    try TestRuns.expect(&.{.{ .text = "x" }}, try TestRuns.of(&arena, "[x](javascript:alert(1))"));
    try TestRuns.expect(&.{.{ .text = "x" }}, try TestRuns.of(&arena, "[x](JavaScript:alert(1))"));
    try TestRuns.expect(&.{.{ .text = "x" }}, try TestRuns.of(&arena, "[x](file:///etc/passwd)"));
    try TestRuns.expect(&.{.{ .text = "x" }}, try TestRuns.of(&arena, "[x](data:text/html,hi)"));
    try TestRuns.expect(&.{.{ .text = "x", .link = "http://a.b" }}, try TestRuns.of(&arena, "[x](http://a.b)"));
    try TestRuns.expect(&.{.{ .text = "x", .link = "https://a.b" }}, try TestRuns.of(&arena, "[x](https://a.b)"));
    try TestRuns.expect(&.{.{ .text = "x", .link = "mailto:me@a.b" }}, try TestRuns.of(&arena, "[x](mailto:me@a.b)"));
    try TestRuns.expect(&.{.{ .text = "x", .link = "docs/readme.md" }}, try TestRuns.of(&arena, "[x](docs/readme.md)"));
}

test "the runs own their text: the input can go once they are read" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    // Plain, leading and trailing whitespace, a single run kept as is, and
    // the fallback all sliced the input before.
    const input = try std.testing.allocator.dupe(u8, "  plain **bold** [l](https://x.y)  \nnext");
    const found = try TestRuns.of(&arena, input);
    @memset(input, 'Z');
    std.testing.allocator.free(input);
    try TestRuns.expect(&.{
        .{ .text = "  plain " },
        .{ .text = "bold", .bold = true },
        .{ .text = " " },
        .{ .text = "l", .link = "https://x.y" },
        .{ .text = "  \nnext" },
    }, found);
    const lone = try std.testing.allocator.dupe(u8, "just words");
    const lone_runs = try TestRuns.of(&arena, lone);
    std.testing.allocator.free(lone);
    try TestRuns.expect(&.{.{ .text = "just words" }}, lone_runs);
}

test "the parser's scratch is not kept in the caller's allocator" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    const text = "Some **bold**, *italic*, `code`, ~~struck~~ and [a link](https://example.com) with www.example.com and me@example.com, then\n  an indented second line.";
    const found = try TestRuns.of(&arena, text);
    try std.testing.expect(found.len > 10);
    // The runs (a slice and five flags each) and one buffer of their text
    // and links, where the parser's registry, trees and lists took 31 KB.
    var used: usize = text.len * 2;
    for (found) |_| used += @sizeOf(mod.MarkdownInline);
    try std.testing.expect(arena.queryCapacity() < used + 1024);
}

test "inlines nested ten thousand deep read without recursing" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    const depth = 10_000;
    var text: std.ArrayList(u8) = .empty;
    defer text.deinit(std.testing.allocator);
    for (0..depth) |_| try text.appendSlice(std.testing.allocator, "![");
    try text.append(std.testing.allocator, 'a');
    for (0..depth) |_| try text.appendSlice(std.testing.allocator, "](u)");
    try TestRuns.expect(&.{.{ .text = "a" }}, try TestRuns.of(&arena, text.items));
}
