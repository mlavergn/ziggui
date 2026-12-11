//! The one walk over a parsed node's inlines that `MarkdownDocument` and
//! `MarkdownInlineParser` both read their runs with.

const std = @import("std");
const log = std.log.scoped(.ziggui_markdown_inline_walker);
const mod = @import("module.zig");
const views = @import("views");
const zigmarkgfm = @import("zigmarkgfm");

/// What the two readers draw differently.
pub const MarkdownInlineWalkerOptions = struct {
    const Self = @This();

    /// What a soft line break reads as: " " in a document's paragraph, which
    /// reflows; "\n" in inline-only text, which keeps every newline.
    soft_break: []const u8,
    /// Whether an image reads as `[image: description]` (a document) or as
    /// its description alone (inline-only text, as Apple's `Text` shows it).
    image_marks: bool,
};

/// One container the walk is inside.
const WalkFrame = struct {
    const Self = @This();

    /// The style outside the container, taken up again as the walk leaves it.
    outer: mod.MarkdownInline,
    /// Whether the container is an image, whose description `]` closes.
    image: bool,
};

/// Walks a node's inline children into styled runs without recursing (a
/// heap stack holds the containers it is inside, so a line nesting
/// thousands of images or emphases cannot overflow the thread's stack):
/// bold, italics, inline code, strikethrough, links (a dangerous one,
/// `javascript:`, `vbscript:`, `file:` or `data:` other than a picture, kept
/// as its text only, as cmark-gfm's HTML renderer drops it), soft and hard
/// breaks, an image's description; text, inline HTML and footnote marks
/// as written. Every literal is copied and made valid UTF-8.
pub const MarkdownInlineWalker = struct {
    const Self = @This();

    /// Owns the runs' text and links.
    arena: std.mem.Allocator,
    /// Holds the run list and the walk's stack as they grow.
    scratch: std.mem.Allocator,
    /// How breaks and images read.
    options: MarkdownInlineWalkerOptions,

    /// A walker.
    ///
    /// - `arena`: owns the runs' text and links.
    /// - `scratch`: holds the run list and the walk's stack as they grow.
    /// - `options`: how breaks and images read.
    /// - Returns: the walker.
    pub fn init(arena: std.mem.Allocator, scratch: std.mem.Allocator, options: MarkdownInlineWalkerOptions) Self {
        const self = Self{ .arena = arena, .scratch = scratch, .options = options };
        return self;
    }

    /// Appends `node`'s inline children as runs, each styled as `style` plus
    /// what the containers around it add.
    ///
    /// - `self`: the walker.
    /// - `runs`: gets each run, grown in `scratch`.
    /// - `node`: the paragraph, heading, cell or line.
    /// - `style`: the style the runs start from.
    /// - Returns: nothing; propagates allocation failure.
    pub fn append(self: *const Self, runs: *std.ArrayList(mod.MarkdownInline), node: *zigmarkgfm.Node, style: mod.MarkdownInline) std.mem.Allocator.Error!void {
        var frames: std.ArrayList(WalkFrame) = .empty;
        defer frames.deinit(self.scratch);
        var outer = style;
        var current = node.first_child;
        while (current) |inline_node| {
            var inner = outer;
            var descends = false;
            switch (inline_node.node_type) {
                .code => {
                    inner.text = try self.literalOf(inline_node);
                    inner.code = true;
                    try runs.append(self.scratch, inner);
                },
                .softbreak => {
                    inner.text = self.options.soft_break;
                    try runs.append(self.scratch, inner);
                },
                .linebreak => {
                    inner.text = "\n";
                    try runs.append(self.scratch, inner);
                },
                .emph => {
                    inner.italic = true;
                    descends = true;
                },
                .strong => {
                    inner.bold = true;
                    descends = true;
                },
                .link => {
                    const url = inline_node.getUrl() catch |err| return Self.outOfMemory(err);
                    if (url) |target| {
                        if (Self.isSafeLink(target)) inner.link = try self.arena.dupe(u8, target);
                    }
                    descends = true;
                },
                // The description, in the style around the image.
                .image => {
                    if (self.options.image_marks) {
                        inner.text = "[image: ";
                        try runs.append(self.scratch, inner);
                    }
                    descends = true;
                },
                else => {
                    if (std.mem.eql(u8, inline_node.getTypeString(), "strikethrough")) inner.strike = true;
                    if (inline_node.first_child != null) {
                        descends = true;
                    } else {
                        // Text, inline HTML (kept as written), a footnote's mark.
                        inner.text = try self.literalOf(inline_node);
                        if (inner.text.len > 0) try runs.append(self.scratch, inner);
                    }
                },
            }
            const image = inline_node.node_type == .image;
            if (descends and inline_node.first_child != null) {
                try frames.append(self.scratch, .{ .outer = outer, .image = image });
                outer = if (image) outer else inner;
                current = inline_node.first_child;
                continue;
            }
            if (image) try self.closeImage(runs, outer);
            // On to the next sibling, leaving every container this was the last child of.
            var at = inline_node;
            current = null;
            while (true) {
                if (at.next) |sibling| {
                    current = sibling;
                    break;
                }
                const frame = frames.pop() orelse break;
                outer = frame.outer;
                if (frame.image) try self.closeImage(runs, outer);
                at = at.parent orelse break;
            }
        }
    }

    /// Whether a link may be opened: not one cmark-gfm calls dangerous
    /// (`javascript:`, `vbscript:`, `file:`, or `data:` other than a PNG,
    /// GIF, JPEG or WebP picture, in any case).
    ///
    /// - `url`: the link's target.
    /// - Returns: true when a click may open it.
    pub fn isSafeLink(url: []const u8) bool {
        const chunk = zigmarkgfm.Chunk{ .data = url };
        return zigmarkgfm.Scanners.scanDangerousUrl(&chunk, 0) == 0;
    }

    /// A node's literal text, copied and made valid UTF-8 (`DisplayText.clean`:
    /// an invalid byte as U+FFFD), once, so a view draws it as it is each
    /// frame.
    ///
    /// - `self`: the walker.
    /// - `node`: the node.
    /// - Returns: the text in `arena`, empty for none; propagates allocation failure.
    pub fn literalOf(self: *const Self, node: *zigmarkgfm.Node) std.mem.Allocator.Error![]const u8 {
        const literal = (node.getLiteral() catch |err| return Self.outOfMemory(err)) orelse return "";
        const cleaned = try views.DisplayText.cleanAlloc(self.arena, literal);
        // Valid as it was: still the parser's, so copied out of its tree.
        return if (cleaned.ptr == literal.ptr) self.arena.dupe(u8, literal) else cleaned;
    }

    /// A zigmarkgfm accessor's failure as an allocation failure, the only one
    /// it reports.
    ///
    /// - `err`: the failure.
    /// - Returns: `error.OutOfMemory`.
    pub fn outOfMemory(err: anyerror) std.mem.Allocator.Error {
        log.debug("zigmarkgfm failed [{t}]", .{err});
        return error.OutOfMemory;
    }

    /// Closes an image's description with `]` when images are marked.
    ///
    /// - `self`: the walker.
    /// - `runs`: gets the mark.
    /// - `style`: the style around the image.
    /// - Returns: nothing; propagates allocation failure.
    fn closeImage(self: *const Self, runs: *std.ArrayList(mod.MarkdownInline), style: mod.MarkdownInline) std.mem.Allocator.Error!void {
        if (!self.options.image_marks) return;
        var mark = style;
        mark.text = "]";
        try runs.append(self.scratch, mark);
    }
};

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
}

test "dangerous links are refused in any case; web, mail, relative and picture links pass" {
    try std.testing.expect(!MarkdownInlineWalker.isSafeLink("javascript:alert(1)"));
    try std.testing.expect(!MarkdownInlineWalker.isSafeLink("JavaScript:alert(1)"));
    try std.testing.expect(!MarkdownInlineWalker.isSafeLink("vbscript:x"));
    try std.testing.expect(!MarkdownInlineWalker.isSafeLink("file:///etc/passwd"));
    try std.testing.expect(!MarkdownInlineWalker.isSafeLink("data:text/html,x"));
    try std.testing.expect(MarkdownInlineWalker.isSafeLink("data:image/png;base64,AAAA"));
    try std.testing.expect(MarkdownInlineWalker.isSafeLink("https://example.com"));
    try std.testing.expect(MarkdownInlineWalker.isSafeLink("http://example.com"));
    try std.testing.expect(MarkdownInlineWalker.isSafeLink("mailto:me@example.com"));
    try std.testing.expect(MarkdownInlineWalker.isSafeLink("docs/readme.md"));
    try std.testing.expect(MarkdownInlineWalker.isSafeLink(""));
}
