//! The faces a rich paragraph's spans are measured and drawn in.

const std = @import("std");
const log = std.log.scoped(.ziggui_rich_faces);
const mod = @import("module.zig");
const renderer = @import("renderer");

/// Resolves a span to the face used to measure and draw it.
pub const RichFaces = struct {
    const Self = @This();

    /// The font set the spans' styles come from, or null (tests).
    fonts: ?*renderer.FontSet = null,

    /// Used when `fonts` is null (tests) and as the base weight source.
    fallback: *const renderer.TtfFont,

    /// The weight of a span that names none.
    base_weight: renderer.FontWeight = .regular,

    /// The family the spans draw in (`Context.font_family`), or null for the bundled faces.
    family: ?[]const u8 = null,

    /// The family monospaced spans draw in (`Context.mono_family`), or null
    /// for the bundled mono: a code span stays monospaced in any `family`.
    mono_family: ?[]const u8 = null,

    /// The face a span is measured and drawn in.
    ///
    /// - `self`: the faces.
    /// - `span`: the span.
    /// - Returns: its face (`fallback` without a font set).
    pub fn forSpan(self: *const Self, span: mod.Span) *const renderer.TtfFont {
        const cache = self.cacheFor(span) orelse return self.fallback;
        return cache.face;
    }

    /// The glyph cache a span is drawn from.
    ///
    /// - `self`: the faces.
    /// - `span`: the span.
    /// - Returns: its cache, in `mono_family` for a monospaced span and
    ///   `family` for another when set, else the bundled faces; null without
    ///   a font set.
    pub fn cacheFor(self: *const Self, span: mod.Span) ?*renderer.GlyphCache {
        const fonts = self.fonts orelse return null;
        const style = self.styleOf(span);
        const family = if (span.mono) self.mono_family else self.family;
        return if (family) |name| fonts.familyCache(name, style) else fonts.cache(style);
    }

    /// The face selection a span asks for.
    ///
    /// - `self`: the faces.
    /// - `span`: the span.
    /// - Returns: its weight, italic and mono.
    fn styleOf(self: *const Self, span: mod.Span) renderer.FontStyle {
        return .{ .weight = span.weight orelse self.base_weight, .italic = span.italic, .mono = span.mono };
    }
};

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    // Nothing here does I/O to trace.
    _ = log;
}

test "rich spans draw in the families text there draws in, a code span in the monospaced one" {
    const font_set = try renderer.FontSet.create(std.testing.allocator);
    defer font_set.destroy();
    defer renderer.FontRegistry.shared().reset();
    try renderer.FontRegistry.shared().register(std.testing.allocator, .{ .name = "Copy", .regular = renderer.TtfFont.inter_ttf });
    try renderer.FontRegistry.shared().register(std.testing.allocator, .{ .name = "Code", .regular = renderer.TtfFont.inter_ttf, .monospaced = true });
    const prose: mod.Span = .{ .text = "a" };
    const code: mod.Span = .{ .text = "b", .mono = true };
    const plain: RichFaces = .{ .fonts = font_set, .fallback = font_set.cache(.{}).face };
    try std.testing.expect(plain.cacheFor(prose).? == font_set.cache(.{}));
    try std.testing.expect(plain.cacheFor(code).? == font_set.cache(.{ .mono = true }));
    const chosen: RichFaces = .{ .fonts = font_set, .fallback = font_set.cache(.{}).face, .family = "Copy", .mono_family = "Code" };
    try std.testing.expect(chosen.cacheFor(prose).? == font_set.familyCache("Copy", .{}));
    try std.testing.expect(chosen.cacheFor(code).? == font_set.familyCache("Code", .{ .mono = true }));
    try std.testing.expect(chosen.forSpan(code) == font_set.familyCache("Code", .{ .mono = true }).face);
    // A family alone keeps a code span in the bundled mono.
    const serif: RichFaces = .{ .fonts = font_set, .fallback = font_set.cache(.{}).face, .family = "Copy" };
    try std.testing.expect(serif.cacheFor(code).? == font_set.cache(.{ .mono = true }));
}
