//! A terminal: a `zigtty.VtScreen` drawn as its program left it, taking keys,
//! typing, pastes, the wheel and the mouse for the program.

// View constructors are PascalCase functions, as in SwiftUI (see CLAUDE.md).
// zlint-disable case-convention

const std = @import("std");
const log = std.log.scoped(.ziggui_terminal_view);
const mod = @import("module.zig");
const renderer = @import("renderer");
const views = @import("views");
const zigtty = @import("zigtty");

/// A terminal view over its app-owned state and screen: what one frame
/// hands its canvas, from the build arena.
const TerminalFrame = struct {
    const Self = @This();

    /// The view's state.
    state: *mod.TerminalState,
    /// The screen it draws.
    screen: *zigtty.VtScreen,

    /// Paints the terminal (the canvas's draw): fits the grid to the frame
    /// and tells the app a new size, sends the screen's replies, settles
    /// the scroll, draws the cells and the cursor, then registers the press,
    /// drag and wheel regions.
    ///
    /// - `self`: the frame's terminal.
    /// - `graphics`: what the canvas draws with.
    /// - `rect`: the view's frame.
    /// - Returns: nothing; propagates allocation failure.
    fn draw(self: *const Self, graphics: *views.GraphicsContext, rect: renderer.Rect) std.mem.Allocator.Error!void {
        const context = graphics.context;
        const state = self.state;
        const faces = mod.TerminalFaces.of(context);
        const colors = state.colors orelse mod.TerminalColors.forTheme(context.theme);
        state.layOut(self.screen, mod.TerminalGrid.fit(rect, faces.regular.face, state.font_size), colors);
        state.drawn_in = views.BuildScope.shared().stamp();
        const painter: mod.TerminalPainter = .{
            .display_list = graphics.display_list,
            .scale = context.scale,
            .faces = faces,
            .font_size = state.font_size,
            .grid = state.grid,
            .colors = colors,
            .selection = &state.selection,
            .focused = state.isFocused(),
            .first_line = state.first_line,
            .line_offset = state.line_offset,
            .gamma = renderer.TextPainter.shared().gamma(),
        };
        try painter.paint(self.screen, rect);
        try context.hit_regions.append(context.arena, .{ .rect = rect, .action = .{ .drag = state.dragCallback() }, .disabled = context.disabled, .pointer_style = .horizontalText });
        if (context.scroll_regions) |regions| try regions.append(context.arena, .{ .rect = rect, .state = state.wheelTarget() });
    }
};

/// A terminal pane: `screen`'s cells in a monospaced face at
/// `state.font_size` (256 colours and 24-bit, bold, italic, underline,
/// strikethrough, inverse, faint), the cursor in its shape, the history
/// scrolled with the wheel or trackpad, and a selection dragged, double-
/// clicked (a word) or triple-clicked (a line) to copy. It fills the space
/// offered; the columns and rows that fit go to `state.on_resize`, so the
/// app resizes its pseudo-terminal and `screen`. A tap gives it the
/// keyboard: keys (as `TerminalKeys` encodes them for the program's modes),
/// typed and IME text, pastes (bracketed when the program asked) and, while
/// the program tracks the mouse, presses and the wheel go to
/// `state.on_input`, as do the screen's replies to the program's queries.
/// The view owns no process: the app feeds the program's output to
/// `screen.write` and wakes the window (`RunLoop.main.wake(.app)`) when it does.
///
/// - `state`: the view's state, app-owned at a stable address.
/// - `screen`: the screen it draws, app-owned at a stable address; a
///   `.terminal` screen (`zigtty.VtScreen.initWithOptions`) for a program a
///   person uses, with a `scrollback_limit` for a history to scroll.
/// - Returns: the view.
pub fn TerminalView(state: *mod.TerminalState, screen: *zigtty.VtScreen) views.View {
    const frame = views.BuildScope.shared().allocator().create(TerminalFrame) catch @panic("oom");
    frame.* = .{ .state = state, .screen = screen };
    // Keys reach it from the frame that builds it on.
    state.screen = screen;
    return views.Canvas(TerminalFrame, frame, TerminalFrame.draw).pointerStyle(.horizontalText).accessibilityLabel("Terminal");
}

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    // Nothing here does I/O to trace.
    _ = log;
}

test "a terminal fills its frame, draws its cells' colours and cursor, and takes a press" {
    const allocator = std.testing.allocator;
    var screen = try zigtty.VtScreen.initWithOptions(allocator, 40, 10, .{ .mode = .terminal, .scrollback_limit = 10 });
    defer screen.deinit();
    var state = mod.TerminalState.init(allocator);
    defer state.deinit();
    state.colors = mod.TerminalColors.dark;
    // The app's side: the screen takes the size the view fits.
    const Program = struct {
        const Self = @This();

        screen: *zigtty.VtScreen,

        /// Resizes the screen to the view.
        ///
        /// - `self`: the program.
        /// - `columns`: the view's columns.
        /// - `rows`: the view's rows.
        fn resize(self: *Self, columns: u16, rows: u16) void {
            self.screen.resize(columns, rows) catch @panic("oom");
        }
    };
    var program: Program = .{ .screen = &screen };
    state.on_resize = mod.TerminalResizeCallback.init(Program, &program, Program.resize);
    // Two red cells, a 24-bit green one, then the cursor after "ok".
    try screen.write("\x1b[41m  \x1b[48;2;0;200;0m \x1b[m ok");

    const window = try views.TestWindow.create(allocator);
    defer window.destroy();
    window.begin(renderer.MacosTheme.light);
    const view = TerminalView(&state, &screen);
    window.end();
    var frame = try window.render(view, 300, 120);
    defer frame.deinit();

    const grid = state.grid;
    try std.testing.expect(grid.columns > 10 and grid.rows > 3);
    try std.testing.expectEqual(grid.columns, screen.columns);
    try std.testing.expectEqual(grid.rows, screen.rows);
    const at = struct {
        const Self = @This();

        /// The colour at a cell's middle.
        ///
        /// - `framebuffer`: the drawn pixels.
        /// - `cells`: the view's grid.
        /// - `column`: the cell's column.
        /// - `row`: the cell's row.
        /// - Returns: the pixel's colour.
        fn cell(framebuffer: *const renderer.Framebuffer, cells: mod.TerminalGrid, column: u16, row: u16) renderer.Color {
            const rect = cells.cellRect(column, row, 1);
            return framebuffer.at(@intFromFloat(rect.x + rect.width / 2), @intFromFloat(rect.y + rect.height / 2));
        }
    };
    try std.testing.expect(at.cell(&frame, grid, 0, 0).approxEql(mod.TerminalColors.dark.ansi[1], 0.02));
    try std.testing.expect(at.cell(&frame, grid, 2, 0).approxEql(renderer.Color.fromRgb8(0, 200, 0), 0.02));
    try std.testing.expect(at.cell(&frame, grid, 20, 5).approxEql(mod.TerminalColors.dark.background, 0.02));
    // Unfocused, the cursor is an outline: its cell's middle stays the background.
    try std.testing.expect(at.cell(&frame, grid, 6, 0).approxEql(mod.TerminalColors.dark.background, 0.02));

    // A press takes the keyboard; the focused cursor is a filled block.
    try std.testing.expect(window.tap(.{ .x = 50, .y = 50 }));
    try std.testing.expect(state.isFocused());
    views.PointerInput.shared().endDrag();
    window.begin(renderer.MacosTheme.light);
    const focused = TerminalView(&state, &screen);
    window.end();
    var second = try window.render(focused, 300, 120);
    defer second.deinit();
    try std.testing.expect(at.cell(&second, grid, 6, 0).approxEql(mod.TerminalColors.dark.cursor, 0.02));
    // The wheel lands on the terminal's history.
    try std.testing.expect(window.scrolls.items.len > 0 and window.scrolls.items[window.scrolls.items.len - 1].state == &state.scroll);
    views.Focus.shared().clear();
}
