//! An app's fonts as one plain value it keeps and saves: the interface's
//! family and size, and the monospaced family and size its code and diffs
//! draw in.

const std = @import("std");
const log = std.log.scoped(.ziggui_font_settings);
const mod = @import("module.zig");
const renderer = @import("renderer");

/// Which of the two faces a size belongs to.
pub const FontKind = enum {
    const Self = @This();

    /// The interface: every text style, scaled together.
    interface,
    /// The monospaced face: code, diffs and editors.
    monospaced,
};

/// The fonts an app's Settings sheet chooses. ziggui stores nothing: the app
/// embeds this value in its own settings (ZON writes and reads it as it is)
/// and publishes it each frame with `BuildScope.setFonts`, the one value its
/// content draws in under `.appFonts()` (the interface family and scale, the
/// monospaced family) and its constructors measure by (a diff's rows,
/// `DiffMetrics.current`; a table's, `BuildScope.contentTheme`).
/// `FontControls` binds the Settings sheet's controls to it.
pub const FontSettings = struct {
    const Self = @This();

    /// The interface's family (`FontRegistry.namesAlloc`).
    ui_family: []const u8 = renderer.FontRegistry.bundled_sans,

    /// The interface's body text size, in points: every text style is scaled
    /// by `ui_size / default_ui_size`, so each theme family keeps its own scale at the default.
    ui_size: f32 = default_ui_size,

    /// The monospaced family (`FontRegistry.monospacedNamesAlloc`).
    mono_family: []const u8 = renderer.FontRegistry.bundled_mono,

    /// The monospaced text's size, in points (a diff's, an editor's).
    mono_size: f32 = default_mono_size,

    /// The interface's size by default (the macOS family's body text).
    pub const default_ui_size: f32 = 13;

    /// The monospaced size by default (a diff's, `DiffLayout.font_size`).
    pub const default_mono_size: f32 = 12;

    /// The smallest size either takes.
    pub const min_size: f32 = 9;

    /// The largest size either takes.
    pub const max_size: f32 = 24;

    /// What every text style's size is multiplied by.
    ///
    /// - `self`: the settings.
    /// - Returns: `ui_size / default_ui_size`, the size kept in range; 1 at the default.
    pub fn uiScale(self: *const Self) f32 {
        return Self.validSize(self.ui_size, default_ui_size) / default_ui_size;
    }

    /// The size a kind draws at.
    ///
    /// - `self`: the settings.
    /// - `kind`: which face.
    /// - Returns: its size, within `min_size` and `max_size`.
    pub fn size(self: *const Self, kind: FontKind) f32 {
        return switch (kind) {
            .interface => Self.validSize(self.ui_size, default_ui_size),
            .monospaced => Self.validSize(self.mono_size, default_mono_size),
        };
    }

    /// Sets a kind's size, within range.
    ///
    /// - `self`: the settings.
    /// - `kind`: which face.
    /// - `points`: the size.
    /// - Returns: true when it changed.
    pub fn setSize(self: *Self, kind: FontKind, points: f32) bool {
        const kept = Self.validSize(points, self.size(kind));
        const field = switch (kind) {
            .interface => &self.ui_size,
            .monospaced => &self.mono_size,
        };
        if (field.* == kept) return false;
        field.* = kept;
        return true;
    }

    /// Makes all text bigger or smaller (View → Make Text Bigger / Smaller):
    /// both sizes moved by `delta` points, each kept in range.
    ///
    /// - `self`: the settings.
    /// - `delta`: the points to add; negative shrinks.
    /// - Returns: true when either size changed.
    pub fn step(self: *Self, delta: f32) bool {
        const interface = self.setSize(.interface, self.size(.interface) + delta);
        const monospaced = self.setSize(.monospaced, self.size(.monospaced) + delta);
        return interface or monospaced;
    }

    /// Puts both sizes back to their defaults (View → Actual Size), the families kept.
    ///
    /// - `self`: the settings.
    /// - Returns: true when either size changed.
    pub fn resetSizes(self: *Self) bool {
        const interface = self.setSize(.interface, default_ui_size);
        const monospaced = self.setSize(.monospaced, default_mono_size);
        return interface or monospaced;
    }

    /// Whether two settings draw alike.
    ///
    /// - `self`: one.
    /// - `other`: the other.
    /// - Returns: true when the families and sizes match.
    pub fn same(self: *const Self, other: Self) bool {
        return std.mem.eql(u8, self.ui_family, other.ui_family) and std.mem.eql(u8, self.mono_family, other.mono_family) and
            self.ui_size == other.ui_size and self.mono_size == other.mono_size;
    }

    /// A copy safe to draw with whatever a saved file held: a size that is
    /// not finite back to its default and each within range, a family no
    /// view can name back to the bundled one, a monospaced family that is
    /// not monospaced back to the bundled mono.
    ///
    /// - `self`: the settings.
    /// - Returns: the copy, its names the registry's own (a bundled family's
    ///   constant, or a registered family's name until it is replaced), never
    ///   borrowed from `self`, so a value read from a file can be let go.
    pub fn validated(self: *const Self) Self {
        const registry = renderer.FontRegistry.shared();
        const interface = if (registry.familyIndex(self.ui_family)) |index| registry.familyName(index) else null;
        const monospaced = if (registry.monospacedIndex(self.mono_family)) |index| registry.monospacedName(index) else null;
        return .{
            .ui_family = interface orelse renderer.FontRegistry.bundled_sans,
            .ui_size = self.size(.interface),
            .mono_family = monospaced orelse renderer.FontRegistry.bundled_mono,
            .mono_size = self.size(.monospaced),
        };
    }

    /// A size within range, `fallback` for one that is not finite.
    ///
    /// - `points`: the size read.
    /// - `fallback`: the size for one that is not finite.
    /// - Returns: the size to draw at.
    fn validSize(points: f32, fallback: f32) f32 {
        return std.math.clamp(if (std.math.isFinite(points)) points else fallback, min_size, max_size);
    }
};

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    // Nothing here does I/O to trace.
    _ = log;
}

test "font settings default to the bundled faces at 13 and 12 points, scale 1" {
    const settings: FontSettings = .{};
    try std.testing.expectEqualStrings(renderer.FontRegistry.bundled_sans, settings.ui_family);
    try std.testing.expectEqualStrings(renderer.FontRegistry.bundled_mono, settings.mono_family);
    try std.testing.expectEqual(@as(f32, 1), settings.uiScale());
    try std.testing.expectEqual(@as(f32, 12), settings.size(.monospaced));
    try std.testing.expectEqual(mod.DiffLayout.font_size, FontSettings.default_mono_size);
}

test "font settings step both sizes in range and reset them" {
    var settings: FontSettings = .{ .ui_family = "Other" };
    try std.testing.expect(settings.step(2));
    try std.testing.expectEqual(@as(f32, 15), settings.ui_size);
    try std.testing.expectEqual(@as(f32, 14), settings.mono_size);
    try std.testing.expectApproxEqAbs(@as(f32, 15.0 / 13.0), settings.uiScale(), 0.0001);
    // Up to the top, one stops before the other.
    for (0..20) |_| _ = settings.step(1);
    try std.testing.expectEqual(FontSettings.max_size, settings.ui_size);
    try std.testing.expectEqual(FontSettings.max_size, settings.mono_size);
    try std.testing.expect(!settings.step(1));
    for (0..40) |_| _ = settings.step(-1);
    try std.testing.expectEqual(FontSettings.min_size, settings.ui_size);
    try std.testing.expect(settings.resetSizes());
    try std.testing.expect(!settings.resetSizes());
    try std.testing.expect(settings.same(.{ .ui_family = "Other" }));
    try std.testing.expect(!settings.same(.{}));
    try std.testing.expect(settings.setSize(.monospaced, 30));
    try std.testing.expectEqual(FontSettings.max_size, settings.mono_size);
    try std.testing.expect(!settings.setSize(.monospaced, 24));
}

test "font settings read from a file are made safe to draw" {
    const read: FontSettings = .{ .ui_family = "Gone", .ui_size = std.math.nan(f32), .mono_family = renderer.FontRegistry.bundled_sans, .mono_size = 1000 };
    const safe = read.validated();
    try std.testing.expectEqualStrings(renderer.FontRegistry.bundled_sans, safe.ui_family);
    try std.testing.expectEqualStrings(renderer.FontRegistry.bundled_mono, safe.mono_family);
    try std.testing.expectEqual(FontSettings.default_ui_size, safe.ui_size);
    try std.testing.expectEqual(FontSettings.max_size, safe.mono_size);
    // The interface may draw in the monospaced face.
    const mono_everywhere: FontSettings = .{ .ui_family = renderer.FontRegistry.bundled_mono };
    try std.testing.expectEqualStrings(renderer.FontRegistry.bundled_mono, mono_everywhere.validated().ui_family);
    // The names are the registry's, not the value's own.
    var name = "Inter".*;
    const read_name: FontSettings = .{ .ui_family = &name };
    try std.testing.expect(read_name.validated().ui_family.ptr == renderer.FontRegistry.bundled_sans.ptr);
}

test "font settings go through ZON and back" {
    const settings: FontSettings = .{ .ui_size = 15, .mono_family = renderer.FontRegistry.bundled_mono, .mono_size = 14 };
    var out: std.Io.Writer.Allocating = .init(std.testing.allocator);
    defer out.deinit();
    try std.zon.stringify.serialize(settings, .{}, &out.writer);
    const text = try out.toOwnedSliceSentinel(0);
    defer std.testing.allocator.free(text);
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    // SAFETY: fromSlice sets it before returning.
    var diagnostics: std.zon.parse.Diagnostics = undefined;
    const read = try std.zon.parse.fromSlice(FontSettings, .{ .gpa = arena.allocator(), .arena = arena.allocator(), .source = text, .diagnostics = &diagnostics, .ignore_unknown_fields = true });
    try std.testing.expect(settings.same(read));
}
