//! What a `Badge` says about its subject, and the colors each tone takes.

const std = @import("std");
const log = std.log.scoped(.ziggui_badge_tone);
const views = @import("../module.zig");
const renderer = @import("renderer");

/// What a `Badge` says about its subject: each tone has a soft ground and a
/// strong text color from the published `BuildTokens`.
pub const BadgeTone = enum {
    const Self = @This();

    /// Nothing in particular: a count, a kind, a version.
    neutral,
    /// It worked: connected, passed, saved.
    success,
    /// It failed: an error, a refusal.
    danger,
    /// It needs a look: a mismatch, a deprecation.
    warning,
    /// A notice: an era, a transport.
    info,
    /// The app's own emphasis: the active one, a new one.
    accent,

    /// The tone's soft ground.
    ///
    /// - `self`: the tone.
    /// - `tokens`: the published tokens.
    /// - Returns: the ground color.
    pub fn ground(self: *const Self, tokens: *const views.BuildTokens) renderer.Color {
        return switch (self.*) {
            .neutral => tokens.neutral_soft,
            .success => tokens.success_soft,
            .danger => tokens.danger_soft,
            .warning => tokens.warning_soft,
            .info => tokens.info_soft,
            .accent => tokens.accent_soft,
        };
    }

    /// The tone's strong text color.
    ///
    /// - `self`: the tone.
    /// - `tokens`: the published tokens.
    /// - Returns: the text color.
    pub fn text(self: *const Self, tokens: *const views.BuildTokens) renderer.Color {
        return switch (self.*) {
            .neutral => tokens.secondary_label,
            .success => tokens.added,
            .danger => tokens.removed,
            .warning => tokens.warning,
            .info => tokens.info,
            .accent => tokens.accent_text,
        };
    }
};

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    // Nothing here does I/O to trace.
    _ = log;
}
