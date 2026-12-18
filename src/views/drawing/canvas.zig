//! A view that paints itself through a callback.

// View constructors are PascalCase functions, as in SwiftUI.
// zlint-disable case-convention

const std = @import("std");
const log = std.log.scoped(.ziggui_canvas);
const mod = @import("module.zig");
const views = @import("../module.zig");
const renderer = @import("renderer");

/// A view that paints itself: `draw(context, graphics, frame)` runs at paint time, for
/// charts and other one-off graphics. It fills the space it is offered, so
/// give it a frame. `context` must outlive the frame (the build arena does).
///
/// - `T`: the context's type.
/// - `context`: what `draw` gets back.
/// - `draw`: paints the view into its frame.
/// - Returns: the view.
pub fn Canvas(comptime T: type, context: *const T, comptime draw: fn (*const T, *mod.GraphicsContext, renderer.Rect) std.mem.Allocator.Error!void) views.View {
    return .{ .kind = .{ .canvas = .{ .context = context, .draw = struct {
        const Self = @This();

        /// Draws through the typed `draw`.
        ///
        /// - `pointer`: the context.
        /// - `graphics`: what it draws with.
        /// - `rect`: the view's frame.
        /// - Returns: nothing; propagates allocation failure.
        fn call(pointer: *const anyopaque, graphics: *mod.GraphicsContext, rect: renderer.Rect) std.mem.Allocator.Error!void {
            try draw(@ptrCast(@alignCast(pointer)), graphics, rect);
        }
    }.call } } };
}

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    // Nothing here does I/O to trace.
    _ = log;
}
