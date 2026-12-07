//! The Markdown section: a live editor. The source is typed into a
//! `TextEditor`; the document is parsed again whenever the text changes and
//! drawn with `MarkdownView`. Edit and View switch between the two, and every
//! state shows them side by side. Below it, inline-only Markdown read as
//! Apple's `.inlineOnlyPreservingWhitespace` reads it, drawn with
//! `MarkdownInlineText`.

const std = @import("std");
const log = std.log.scoped(.ziggui_gallery_markdown_demo);
const gallery = @import("module.zig");
const ziggui = @import("ziggui");

/// What the editor starts with: a heading, styled prose with a link, a list,
/// code, a quote and a table, every kind of block the view draws.
const sample =
    \\### Release notes
    \\
    \\The view draws **bold**, *italic*, `inline code`, ~~struck~~ text and [links](https://ziglang.org).
    \\
    \\1. Parsed once, by zigmarkgfm
    \\2. Parsed again as you type, in Edit
    \\
    \\```zig
    \\var document = try ziggui.MarkdownDocument.init(allocator, text);
    \\```
    \\
    \\> Quotes sit in a bar of their own.
    \\
    \\| Block | Drawn as |
    \\|-------|----------|
    \\| code  | CodeBlock |
    \\| quote | Quote |
;

/// The inline card's text: styles, block syntax kept as written, whitespace
/// kept, and bare links.
const inline_sample =
    \\**Bold**, *italic*, `code`, ~~struck~~ and [a link](https://ziglang.org).
    \\# Not a heading - nor a list, kept as written
    \\    indentation and  double  spaces kept, as Apple reads it
    \\Bare links: https://ziglang.org and www.ziglang.org
;

/// The Markdown section: the source in a `TextEditor`, the document parsed
/// again whenever the text changes (`refresh`), drawn with `MarkdownView`;
/// Edit and View switch between them. Built without `-Dmarkdown`, it says so.
pub const MarkdownDemo = struct {
    const Self = @This();

    /// The card's names: what it can show, searched and recorded.
    pub const names = "ziggui.MarkdownView · ziggui.MarkdownDocument · MarkdownDocument.init · ziggui.TextEditor";
    /// The inline card's names.
    pub const inline_names = "ziggui.MarkdownInlineText · ziggui.MarkdownInlineParser · MarkdownInlineParser.runs · ziggui.MarkdownInline · ziggui.MarkdownInlineSpans";
    /// The options' titles: the source being edited, or the document it makes.
    const shown_titles = [_][]const u8{ "Edit", "View" };
    /// How tall the editor and the view stand.
    const pane_height: f32 = 460;

    /// Backs the document each parse makes.
    allocator: std.mem.Allocator,
    /// The Markdown being edited.
    source: ziggui.TextFieldState,
    /// The editor's scroll.
    source_scroll: ziggui.ScrollState = .{},
    /// The view's scroll.
    view_scroll: ziggui.ScrollState = .{},
    /// The source parsed (void without Markdown).
    document: if (ziggui.has_markdown) ziggui.MarkdownDocument else void,
    /// The source's revision the document was parsed at (`TextFieldState.revision`).
    parsed_revision: u64,
    /// Which the card shows: 0 the source, to edit; 1 the document, to view.
    shown: ziggui.State(i64),
    /// Owns the inline card's runs.
    inline_arena: std.heap.ArenaAllocator,
    /// The inline card's text read once (empty without Markdown).
    inline_runs: if (ziggui.has_markdown) []const ziggui.MarkdownInline else void,

    /// The editor holding the sample, and the sample parsed.
    ///
    /// - `allocator`: backs the source, the document and the card's option.
    /// - Returns: the demo; propagates allocation failure.
    pub fn init(allocator: std.mem.Allocator) !Self {
        log.debug("{s}:{d} :: {s}", .{ @src().file, @src().line, @src().fn_name });
        var source = ziggui.TextFieldState.init(allocator);
        errdefer source.deinit();
        try source.setText(sample);
        var inline_arena = std.heap.ArenaAllocator.init(allocator);
        errdefer inline_arena.deinit();
        const inline_runs = if (comptime ziggui.has_markdown) try ziggui.MarkdownInlineParser.runs(inline_arena.allocator(), inline_sample) else {};
        // Parsed last: nothing after it can fail, so it needs no errdefer.
        const document = if (comptime ziggui.has_markdown) try ziggui.MarkdownDocument.init(allocator, sample) else {};
        const self = Self{
            .allocator = allocator,
            .source = source,
            .document = document,
            .parsed_revision = source.revision,
            .shown = ziggui.State(i64).init(allocator, 0),
            .inline_arena = inline_arena,
            .inline_runs = inline_runs,
        };
        return self;
    }

    /// Frees the source, the document and the card's option.
    ///
    /// - `self`: the demo.
    pub fn deinit(self: *Self) void {
        log.debug("{s}:{d} :: {s}", .{ @src().file, @src().line, @src().fn_name });
        self.inline_arena.deinit();
        self.shown.deinit();
        if (comptime ziggui.has_markdown) self.document.deinit();
        self.source.deinit();
    }

    /// The section's card: the editor or the view, as Edit and View choose;
    /// both side by side while every state shows.
    ///
    /// - `self`: the demo, at a stable address while drawn.
    /// - `theme`: the theme drawn in.
    /// - Returns: the card.
    pub fn card(self: *Self, theme: ziggui.Theme) ziggui.View {
        if (comptime !ziggui.has_markdown) {
            return gallery.Card.view(theme, "Markdown (built without -Dmarkdown)", names, ziggui.Text("This gallery was built without Markdown.").foregroundStyle(theme.colors.secondary_label));
        }
        self.refresh();
        const title = "Markdown: edit the source, view it rendered as you type";
        const options = gallery.Card.options(.{ziggui.Picker(self.shown.binding(), &shown_titles).pickerStyle(.segmented)});
        if (!gallery.CardDisplay.shared().showsEvery(names)) {
            const shown = if (self.shown.get() == 1) self.viewPane(theme) else self.editPane(theme);
            return gallery.Card.viewWith(theme, title, names, options, shown);
        }
        const every = ziggui.HStack(.{
            gallery.Card.state(theme, shown_titles[0], self.editPane(theme)),
            gallery.Card.state(theme, shown_titles[1], self.viewPane(theme)),
        }).spacing(16).alignment(.top).frameMaxWidth();
        return gallery.Card.viewWith(theme, title, names, options, every);
    }

    /// The inline card: a text read as inline-only Markdown, every space and
    /// newline kept and block syntax left as written, drawn with
    /// `MarkdownInlineText`, selectable. Built without `-Dmarkdown`, it says so.
    ///
    /// - `self`: the demo.
    /// - `theme`: the theme drawn in.
    /// - Returns: the card.
    pub fn inlineCard(self: *Self, theme: ziggui.Theme) ziggui.View {
        if (comptime !ziggui.has_markdown) {
            return gallery.Card.view(theme, "Inline Markdown (built without -Dmarkdown)", inline_names, ziggui.Text("This gallery was built without Markdown.").foregroundStyle(theme.colors.secondary_label));
        }
        const text = ziggui.MarkdownInlineText(self.inline_runs).textSelection(.enabled).frameMaxWidth().frameAlign(.leading);
        return gallery.Card.view(theme, "Inline Markdown: whitespace kept, block syntax as written", inline_names, gallery.Card.sample(theme, "ziggui.MarkdownInlineText", text));
    }

    /// Parses the source again when it changed since the last parse; a parse
    /// that fails (out of memory) keeps the last document, logged.
    ///
    /// - `self`: the demo.
    fn refresh(self: *Self) void {
        if (comptime !ziggui.has_markdown) return;
        if (self.source.revision == self.parsed_revision) return;
        const parsed = ziggui.MarkdownDocument.init(self.allocator, self.source.text()) catch |err| {
            log.warn("the Markdown was not parsed again, the last parse kept: {s}", .{@errorName(err)});
            return;
        };
        self.document.deinit();
        self.document = parsed;
        self.parsed_revision = self.source.revision;
    }

    /// The source in a monospaced editor that wraps long lines, typed into live.
    ///
    /// - `self`: the demo.
    /// - `theme`: the theme drawn in.
    /// - Returns: the editor, named.
    fn editPane(self: *Self, theme: ziggui.Theme) ziggui.View {
        const editor = ziggui.TextEditor(&self.source, &self.source_scroll, false).monospaced().softWrap().frameMaxWidth().frameHeight(pane_height);
        return gallery.Card.sample(theme, "ziggui.TextEditor", editor);
    }

    /// The document as `MarkdownView` draws it, scrolled in its pane.
    ///
    /// - `self`: the demo.
    /// - `theme`: the theme drawn in.
    /// - Returns: the view, named.
    fn viewPane(self: *Self, theme: ziggui.Theme) ziggui.View {
        const view = ziggui.ScrollViewState(&self.view_scroll, ziggui.MarkdownView(&self.document).padding(4)).frameMaxWidth().frameHeight(pane_height);
        return gallery.Card.sample(theme, "ziggui.MarkdownView", view);
    }
};

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
}

test "markdown demo: an edit is parsed again before the next frame draws it" {
    var demo = try MarkdownDemo.init(std.testing.allocator);
    defer demo.deinit();
    if (comptime !ziggui.has_markdown) return;
    // Heading, prose, list, code, quote, table.
    try std.testing.expectEqual(@as(usize, 6), demo.document.blocks.len);
    try demo.source.setText("# One heading\n\nand a paragraph");
    // Not yet: the document is parsed as the card builds.
    try std.testing.expectEqual(@as(usize, 6), demo.document.blocks.len);
    demo.refresh();
    try std.testing.expectEqual(@as(usize, 2), demo.document.blocks.len);
    try std.testing.expectEqual(@as(u8, 1), demo.document.blocks[0].heading.level);
    // Unchanged text: nothing parsed again.
    const blocks = demo.document.blocks.ptr;
    demo.refresh();
    try std.testing.expectEqual(blocks, demo.document.blocks.ptr);
}

test "markdown demo: the inline sample keeps its four lines and its indentation" {
    var demo = try MarkdownDemo.init(std.testing.allocator);
    defer demo.deinit();
    if (comptime !ziggui.has_markdown) return;
    var newlines: usize = 0;
    var indented = false;
    for (demo.inline_runs) |run| {
        newlines += std.mem.count(u8, run.text, "\n");
        indented = indented or std.mem.find(u8, run.text, "\n    indentation") != null;
    }
    try std.testing.expectEqual(@as(usize, 3), newlines);
    try std.testing.expect(indented);
}
