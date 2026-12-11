//! Markdown: `MarkdownView` draws a `MarkdownDocument`, GitHub Flavored
//! Markdown parsed once by `zigmarkgfm`; `MarkdownInlineParser` reads
//! inline-only Markdown as Apple's `AttributedString(markdown:)` does with
//! `.inlineOnlyPreservingWhitespace`, and `MarkdownInlineText` draws its runs.
//! Built only when the build asks for it (`-Dmarkdown`, `.markdown = true`),
//! over the lazy `zigmarkgfm` dependency; the root `ziggui` barrel re-exports
//! these names then.

const std = @import("std");
const log = std.log.scoped(.ziggui_markdown_module);

/// The zigmarkgfm library the documents are parsed with: an app's own use of
/// it should go through this, so the build resolves one copy.
pub const zigmarkgfm = @import("zigmarkgfm");

/// A Markdown text parsed once into the blocks a `MarkdownView` draws.
pub const MarkdownDocument = @import("markdown_document.zig").MarkdownDocument;
/// One block of a document: paragraph, heading, code, quote, list, rule or table.
pub const MarkdownBlock = @import("markdown_document.zig").MarkdownBlock;
/// A run of inline text in one style (bold, italic, code, struck, a link).
pub const MarkdownInline = @import("markdown_inline.zig").MarkdownInline;
/// Reads inline-only Markdown into runs, as Apple's `.inlineOnlyPreservingWhitespace`.
pub const MarkdownInlineParser = @import("markdown_inline_parser.zig").MarkdownInlineParser;
/// The one walk over a parsed node's inlines both readers make their runs with.
pub const MarkdownInlineWalker = @import("markdown_inline_walker.zig").MarkdownInlineWalker;
/// What the two readers draw differently: soft breaks and images.
pub const MarkdownInlineWalkerOptions = @import("markdown_inline_walker.zig").MarkdownInlineWalkerOptions;
/// A zigmarkgfm parser with GitHub's extensions attached, set up one way for both readers.
pub const MarkdownGfmParser = @import("markdown_gfm_parser.zig").MarkdownGfmParser;
/// Runs as the spans a `RichText` draws, styled as `MarkdownView`'s prose.
pub const MarkdownInlineSpans = @import("markdown_inline_spans.zig").MarkdownInlineSpans;
/// Runs drawn as one paragraph, as SwiftUI's `Text` draws Markdown.
pub const MarkdownInlineText = @import("markdown_inline_text.zig").MarkdownInlineText;
/// One item of a list: its marker and its blocks.
pub const MarkdownItem = @import("markdown_document.zig").MarkdownItem;
/// A heading: its level and its runs.
pub const MarkdownHeading = @import("markdown_document.zig").MarkdownHeading;
/// A table: its rows of cells as runs, how many are headers, and how its columns align.
pub const MarkdownTable = @import("markdown_document.zig").MarkdownTable;
/// A parsed document drawn as views.
pub const MarkdownView = @import("markdown_view.zig").MarkdownView;
/// `MarkdownView` with options: a paragraph of images drawn from the app's source.
pub const MarkdownViewWith = @import("markdown_view.zig").MarkdownViewWith;
/// How a `MarkdownViewWith` draws a document's images.
pub const MarkdownViewOptions = @import("markdown_view_options.zig").MarkdownViewOptions;
/// Where a `MarkdownViewWith` gets an image's pixels: the app's function.
pub const MarkdownImageSource = @import("markdown_image_source.zig").MarkdownImageSource;
/// An image's pixels as a `MarkdownImageSource` answers them, with their scale (pixels per point).
pub const MarkdownImagePixels = @import("markdown_image_pixels.zig").MarkdownImagePixels;
/// An image in a paragraph of images alone: its address, description and link.
pub const MarkdownImage = @import("markdown_document.zig").MarkdownImage;

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    _ = @import("markdown_document.zig");
    _ = @import("markdown_view.zig");
    _ = @import("markdown_view_options.zig");
    _ = @import("markdown_inline.zig");
    _ = @import("markdown_inline_parser.zig");
    _ = @import("markdown_inline_spans.zig");
    _ = @import("markdown_inline_text.zig");
    _ = @import("markdown_inline_walker.zig");
    _ = @import("markdown_gfm_parser.zig");
    _ = @import("markdown_image_source.zig");
    _ = @import("markdown_image_pixels.zig");
    // Nothing here does I/O to trace.
    _ = log;
}
