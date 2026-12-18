//! Three dots bouncing in a phase-shifted wave: an inline "thinking…" indicator.

// View constructors are PascalCase functions, as in SwiftUI.
// zlint-disable case-convention

const std = @import("std");
const log = std.log.scoped(.ziggui_loading_dots);
const views = @import("../module.zig");
const renderer = @import("renderer");

/// A dot's diameter.
const diameter: f32 = 16;

/// How high a dot bounces.
const amplitude: f32 = 10;

/// Milliseconds per wave.
const cycle_ms: u64 = 1000;

/// One bouncing dot.
const LoadingDot = struct {
    const Self = @This();

    /// The dot at `phase` of the wave.
    ///
    /// - `phase`: how far through the wave, 0 to 1.
    /// - `index`: which dot (0, 1, 2).
    /// - `color`: its color.
    /// - Returns: the dot, padded to its lift.
    fn view(phase: f32, index: f32, color: renderer.Color) views.View {
        // Phase-shift each dot so they bounce in sequence; lift ∈ [0, amplitude].
        const angle = (phase - index * 0.18) * std.math.tau;
        const lift = amplitude * 0.5 * (1.0 + @sin(angle));
        // Frame is `diameter + amplitude` tall so the top/bottom padding (which sums
        // to `amplitude`) leaves a full `diameter`-sized circle — padding shares the
        // frame with the shape, so a `diameter`-tall frame would shrink the dot instead.
        return views.Circle(color)
            .frameWidth(diameter)
            .frameHeight(diameter + amplitude)
            .paddingInsets(.{ .top = amplitude - lift, .bottom = lift });
    }
};

/// Three dots bouncing in a phase-shifted wave — an inline "thinking…" indicator
/// (e.g. a streaming chat reply). It moves on its own while drawn: it reads the
/// frame's time from `FrameClock` (the loop sets it each pass; a headless frame
/// or a test sets it, so it draws the same at the same time) and asks the clock
/// for the next frame, at the display's interval, under the frame-rate cap.
///
/// - `color`: the dots' color.
/// - Returns: the view.
pub fn LoadingDots(color: renderer.Color) views.View {
    const clock = views.FrameClock.shared();
    const time_ms = clock.time();
    const phase = @as(f32, @floatFromInt(time_ms % cycle_ms)) / @as(f32, @floatFromInt(cycle_ms));
    clock.requestFrameAt(time_ms + clock.frameInterval());
    return views.HStack(.{ LoadingDot.view(phase, 0, color), LoadingDot.view(phase, 1, color), LoadingDot.view(phase, 2, color) }).spacing(7);
}

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    // Nothing here does I/O to trace.
    _ = log;
}

test "loading dots ask for the next frame, so they bounce on their own" {
    const window = try views.TestWindow.create(std.testing.allocator);
    defer window.destroy();
    const clock = views.FrameClock.shared();
    _ = clock.frameDueIn(std.math.maxInt(u64));
    clock.setTime(1000);
    defer clock.setTime(0);
    window.begin(renderer.MacosTheme.light);
    _ = LoadingDots(renderer.Color.black);
    window.end();
    try std.testing.expectEqual(@as(?u64, clock.frameInterval()), clock.frameDueIn(1000));
}
