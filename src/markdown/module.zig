//! Markdown: `MarkdownView` draws a `MarkdownDocument`, GitHub Flavored
//! Markdown parsed once by `zigmarkgfm`. Built only when the build asks for
//! it (`-Dmarkdown`, `.markdown = true`), over the lazy `zigmarkgfm`
//! dependency; the root `ziggui` barrel re-exports these names then.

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
pub const MarkdownInline = @import("markdown_document.zig").MarkdownInline;
/// One item of a list: its marker and its blocks.
pub const MarkdownItem = @import("markdown_document.zig").MarkdownItem;
/// A heading: its level and its runs.
pub const MarkdownHeading = @import("markdown_document.zig").MarkdownHeading;
/// A table: its rows of plain-text cells and how many are headers.
pub const MarkdownTable = @import("markdown_document.zig").MarkdownTable;
/// A parsed document drawn as views.
pub const MarkdownView = @import("markdown_view.zig").MarkdownView;

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    _ = @import("markdown_document.zig");
    _ = @import("markdown_view.zig");
    // Nothing here does I/O to trace.
    _ = log;
}
