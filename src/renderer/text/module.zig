//! Text: the TrueType parser, glyph caches, shaping, the bundled fonts, the
//! text painter, and the icon catalog.

const std = @import("std");
const log = std.log.scoped(.ziggui_text_module);

/// A parsed TrueType face.
pub const TtfFont = @import("ttf_font.zig").TtfFont;
/// Why a blob failed to parse as a TrueType font.
pub const TtfParseError = @import("ttf_font.zig").TtfParseError;
/// A codepoint resolved to the face that carries its glyph.
pub const ResolvedGlyph = @import("ttf_font.zig").ResolvedGlyph;
/// A glyph's coverage bitmap and its placement.
pub const RasterGlyph = @import("raster_glyph.zig").RasterGlyph;
/// The callbacks of a face another engine reads.
pub const ExternalFace = @import("external_face.zig").ExternalFace;
/// Rasterized glyphs of a face, by glyph and pixel size.
pub const GlyphCache = @import("glyph_cache.zig").GlyphCache;
/// A glyph and its pen position on a line.
pub const PositionedGlyph = @import("positioned_glyph.zig").PositionedGlyph;
/// One line of word-wrapped text.
pub const WrappedLine = @import("wrapped_line.zig").WrappedLine;
/// Measures, lays out and wraps text in one face.
pub const TextShaper = @import("text_shaper.zig").TextShaper;
/// A font file's face and its metrics.
pub const FontFile = @import("font_file.zig").FontFile;
/// Paints text and icon glyphs into a display list.
pub const TextPainter = @import("text_painter.zig").TextPainter;
/// A text style's face selection (weight, italic, monospace).
pub const FontStyle = @import("font_style.zig").FontStyle;
/// The bundled faces and a glyph cache for each.
pub const FontSet = @import("font_set.zig").FontSet;
/// A font family an app registers: a TrueType face per style.
pub const FontFamily = @import("font_family.zig").FontFamily;
/// The process's registered font families, by name.
pub const FontRegistry = @import("font_registry.zig").FontRegistry;
/// A Lucide icon, valued by its codepoint in the icon font.
pub const IconName = @import("icon_name.zig").IconName;

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    // Nothing here does I/O to trace.
    _ = log;
}
