//! The typographic scale, mirroring SwiftUI's `Font.TextStyle` cases.

const std = @import("std");
const log = std.log.scoped(.ziggui_typography);
const mod = @import("module.zig");

/// A theme's text styles.
pub const Typography = struct {
    const Self = @This();

    /// `.largeTitle`.
    large_title: mod.TextStyle,
    /// `.title`.
    title: mod.TextStyle,
    /// `.title2`.
    title2: mod.TextStyle,
    /// `.title3`.
    title3: mod.TextStyle,
    /// `.headline`.
    headline: mod.TextStyle,
    /// `.body`, the default.
    body: mod.TextStyle,
    /// `.callout`.
    callout: mod.TextStyle,
    /// `.subheadline`.
    subheadline: mod.TextStyle,
    /// `.footnote`.
    footnote: mod.TextStyle,
    /// `.caption`.
    caption: mod.TextStyle,
    /// `.caption2`.
    caption2: mod.TextStyle,

    /// The default font for unstyled text.
    ///
    /// - `self`: the scale.
    /// - Returns: the body style.
    pub fn defaultStyle(self: *const Self) mod.TextStyle {
        return self.body;
    }

    /// The scale with every style's size multiplied, weights and line heights kept.
    ///
    /// - `self`: the scale.
    /// - `factor`: what each size is multiplied by; 1 leaves them.
    /// - Returns: the scaled copy.
    pub fn scaled(self: *const Self, factor: f32) Self {
        var copy = self.*;
        inline for (@typeInfo(Self).@"struct".field_names) |name| @field(copy, name).size *= factor;
        return copy;
    }
};

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    // Nothing here does I/O to trace.
    _ = log;
}

test "a scaled typography multiplies every size and keeps the weights" {
    const base = mod.MacosTheme.light.typography;
    const larger = base.scaled(1.5);
    try std.testing.expectEqual(base.body.size * 1.5, larger.body.size);
    try std.testing.expectEqual(base.caption2.size * 1.5, larger.caption2.size);
    try std.testing.expectEqual(base.headline.weight, larger.headline.weight);
    try std.testing.expectEqual(base.title.line_height, larger.title.line_height);
    try std.testing.expectEqual(base, base.scaled(1));
}
