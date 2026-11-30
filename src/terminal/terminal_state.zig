//! What a `TerminalView` keeps between frames: its program's callbacks, its
//! font size and colours, its scroll through the history, its selection, and
//! the keyboard focus it takes.

const std = @import("std");
const log = std.log.scoped(.ziggui_terminal_state);
const mod = @import("module.zig");
const renderer = @import("renderer");
const views = @import("views");
const zigtty = @import("zigtty");

/// What a mouse report says happened (xterm's mouse protocols).
const MouseReport = enum {
    const Self = @This();

    /// The primary button went down.
    press,
    /// It came up.
    release,
    /// The pointer moved with it held.
    motion,
    /// The wheel turned away from the user.
    wheelUp,
    /// The wheel turned toward the user.
    wheelDown,
};

/// A `TerminalView`'s state, owned by the app at a stable address (one per
/// terminal pane, beside the `zigtty.VtScreen` it draws). The view owns no
/// process: it sends what is typed, pasted and clicked to `on_input`, which
/// the app writes to its program's pseudo-terminal, and tells `on_resize`
/// the columns and rows it fits, which the app gives the pseudo-terminal and
/// the screen. Between frames it keeps the scroll through the screen's
/// history, the selection, and whether the view holds the keyboard
/// (`focus`, a `views.KeyResponder`).
///
/// Keys: the app's key handler (`App.setKeyHandler`) sees each key first;
/// what it leaves, the terminal encodes (`TerminalKeys`), apart from its own
/// shortcuts: ⌘C / ⌘V / ⌘A on macOS, Ctrl+Shift+C / V / A elsewhere, copy,
/// paste and select all, Shift+Insert pastes, and Shift+Page Up / Down scroll
/// the history.
pub const TerminalState = struct {
    const Self = @This();

    /// The most lines one paint sends for the wheel (alternate screen, mouse reports).
    const max_wheel_lines: f32 = 20;
    /// The most reply bytes kept for a program while no `on_input` takes
    /// them: a terminal that only shows output never grows without end.
    const max_held_replies: usize = 4096;

    /// Copies the selection to the clipboard and reads pastes from it.
    allocator: std.mem.Allocator,
    /// The text size, in points: the cells, and so the columns and rows, follow it.
    font_size: f32 = 13,
    /// The palette, or null for `TerminalColors.forTheme` of the window's theme.
    colors: ?mod.TerminalColors = null,
    /// The left Option (macOS) or left Alt is Meta
    /// (`TerminalKeyModes.alt_is_meta`): off by default on macOS, as in
    /// Terminal.app, so Option types the characters a layout puts on it
    /// (`|`, `@`, `[` on European layouts); on elsewhere, as in xterm. The
    /// right Alt (AltGr) always types.
    option_as_meta: bool = !mod.is_macos,
    /// Receives what the program is sent; null drops it.
    on_input: ?mod.TerminalInputCallback = null,
    /// Told the size the view fits; null leaves the screen as it is.
    on_resize: ?mod.TerminalResizeCallback = null,
    /// The scroll through the history, in points from the first line's top.
    scroll: views.ScrollState = .{},
    /// What the wheel moves while the program takes it (the alternate screen,
    /// mouse reporting): its travel is sent to the program, never shown.
    wheel: views.ScrollState = .{},
    /// The selection.
    selection: mod.TerminalSelection = .{},
    /// The grid the last paint fitted.
    grid: mod.TerminalGrid = .{},
    /// The size last told to `on_resize`.
    reported_columns: u16 = 0,
    /// The rows last told to `on_resize`.
    reported_rows: u16 = 0,
    /// The screen last built or drawn, app-owned: `TerminalView` sets it as
    /// it builds, so keys reach the screen the frame shows.
    screen: ?*zigtty.VtScreen = null,
    /// The screen the last paint laid out, so a screen the app swaps in is
    /// reset and told its size (`screen` already names it by then).
    laid_out_screen: ?*zigtty.VtScreen = null,
    /// The frame that last drew the view, so keys reach it only while it shows.
    drawn_in: ?views.FrameStamp = null,
    /// The `VtScreen.line` index on the top row at the last paint.
    first_line: usize = 0,
    /// How far the lines were drawn above their rows, in points.
    line_offset: f32 = 0,
    /// The screen's `history_dropped` at the last paint.
    seen_dropped: u64 = 0,
    /// Whether the typed text after a key the terminal sent itself is dropped
    /// (Alt+B's composed `∫`, an Alt-letter's own letter on Linux).
    swallow_text: bool = false,
    /// Where the pointer is in a drag, in points.
    drag_point: renderer.Point = .{ .x = 0, .y = 0 },
    /// Where a plain press was, until a drag leaves its cell.
    pending_anchor: ?mod.TerminalPosition = null,
    /// Whether the press under way picked words or lines (a double or triple click).
    selecting_by_clicks: bool = false,
    /// Whether the press under way is reported to the program (mouse tracking).
    reporting_press: bool = false,
    /// The cell the press under way was last reported in: a motion is
    /// reported only into another cell, as xterm does.
    reported_cell: mod.TerminalCellPoint = .{ .column = 0, .row = 0 },

    /// A terminal's state with no callbacks yet.
    ///
    /// - `allocator`: copies the selection and reads pastes.
    /// - Returns: the state.
    pub fn init(allocator: std.mem.Allocator) Self {
        const self = Self{ .allocator = allocator };
        return self;
    }

    /// Lets go of the keyboard focus, wherever it is held, and of a drag under
    /// way on the view: the state is going away.
    ///
    /// - `self`: the state.
    pub fn deinit(self: *Self) void {
        views.Focus.shared().forgetResponder(self);
        views.PointerInput.shared().forgetDrag(self);
    }

    /// Gives the terminal the keyboard: keys and typed text go to its program.
    /// A tap on the view does this.
    ///
    /// - `self`: the state.
    pub fn focus(self: *Self) void {
        views.Focus.shared().setResponder(views.KeyResponder.init(Self, self, Self.keyDown, Self.typeText));
    }

    /// Reports whether the terminal holds the keyboard.
    ///
    /// - `self`: the state.
    /// - Returns: true when it does.
    pub fn isFocused(self: *const Self) bool {
        return views.Focus.shared().holdsResponder(self);
    }

    /// Takes a key-down (the `KeyResponder`'s): the terminal's own shortcuts,
    /// else the key's bytes to the program. Only while the view is shown.
    ///
    /// - `self`: the state.
    /// - `keycode`: the SDL keycode.
    /// - `modifiers`: the modifier mask.
    /// - Returns: true when the terminal took the key.
    pub fn keyDown(self: *Self, keycode: u32, modifiers: u16) bool {
        self.swallow_text = false;
        if (!self.isShown()) return false;
        const screen = self.screen orelse return false;
        const shift = (modifiers & views.SdlKey.shift_mask) != 0;
        const ctrl = (modifiers & views.SdlKey.ctrl_mask) != 0;
        // The terminal's own shortcuts: ⌘ on macOS, Ctrl+Shift elsewhere (Ctrl alone is the program's).
        const shortcut = if (mod.is_macos) (modifiers & views.SdlKey.gui_mask) != 0 and !ctrl else ctrl and shift;
        if (shortcut) switch (keycode) {
            'c' => return self.copySelection() or !mod.is_macos,
            'v' => {
                self.pasteClipboard();
                return true;
            },
            'a' => {
                self.selectAll();
                return true;
            },
            else => {},
        };
        if (shift and keycode == views.SdlKey.insert) {
            self.pasteClipboard();
            return true;
        }
        if (shift and !screen.alternate and (keycode == views.SdlKey.page_up or keycode == views.SdlKey.page_down)) {
            const page = @as(f32, @floatFromInt(@max(self.grid.rows, 2) - 1)) * self.grid.cell_height;
            self.scroll.scrollBy(if (keycode == views.SdlKey.page_up) -page else page);
            return true;
        }
        var buffer: [mod.TerminalKeys.max_bytes]u8 = undefined;
        const modes: mod.TerminalKeyModes = .{ .application_cursor = screen.application_cursor, .alt_is_meta = self.option_as_meta };
        const bytes = mod.TerminalKeys.encode(keycode, modifiers, modes, &buffer) orelse return false;
        self.sendTyped(bytes);
        // A character key that sent its own bytes may also type text; that
        // text is not the program's. Any other key leaves the text after it
        // alone: macOS sends a Backspace before replacing a character
        // (press-and-hold accents), then the replacement as text.
        self.swallow_text = mod.TerminalKeys.typesText(keycode);
        return true;
    }

    /// Takes typed text (the `KeyResponder`'s): it goes to the program as
    /// typed, IME composition included, unless it belongs to a key already sent.
    ///
    /// - `self`: the state.
    /// - `typed`: the UTF-8 text.
    /// - Returns: true when the terminal took it.
    pub fn typeText(self: *Self, typed: []const u8) bool {
        if (!self.isShown()) return false;
        if (self.swallow_text) {
            self.swallow_text = false;
            return true;
        }
        self.sendTyped(typed);
        return true;
    }

    /// Pastes text into the program: newlines as Return, bracketed when the
    /// program asked (`zigtty.VtScreen.bracketed_paste`).
    ///
    /// - `self`: the state.
    /// - `text`: the text.
    pub fn paste(self: *Self, text: []const u8) void {
        const bracketed = if (self.screen) |screen| screen.bracketed_paste else false;
        const bytes = mod.TerminalKeys.paste(self.allocator, text, bracketed) catch |err| {
            log.warn("paste not sent: {s}", .{@errorName(err)});
            return;
        };
        defer self.allocator.free(bytes);
        self.sendTyped(bytes);
    }

    /// Pastes the clipboard's text, if it holds any (`paste`). On macOS an
    /// app's Edit menu takes ⌘V before the window sees it: its Paste calls
    /// this (and its Copy `copySelection`) while `isFocused`.
    ///
    /// - `self`: the state.
    pub fn pasteClipboard(self: *Self) void {
        const text = views.Clipboard.text(self.allocator) orelse return;
        defer self.allocator.free(text);
        self.paste(text);
    }

    /// Copies the selection to the clipboard.
    ///
    /// - `self`: the state.
    /// - Returns: true when something was selected and copied.
    pub fn copySelection(self: *Self) bool {
        const copied = (self.selectedText(self.allocator) catch |err| {
            log.warn("selection not copied: {s}", .{@errorName(err)});
            return false;
        }) orelse return false;
        defer self.allocator.free(copied);
        views.Clipboard.setText(self.allocator, copied);
        return true;
    }

    /// The selected text.
    ///
    /// - `self`: the state.
    /// - `allocator`: owns the text.
    /// - Returns: the text, caller-owned, or null when nothing is selected; propagates allocation failure.
    pub fn selectedText(self: *const Self, allocator: std.mem.Allocator) std.mem.Allocator.Error!?[]u8 {
        const screen = self.screen orelse return null;
        if (self.selection.isEmpty()) return null;
        const selected: []u8 = try self.selection.text(allocator, screen);
        return selected;
    }

    /// Selects the whole history and screen.
    ///
    /// - `self`: the state.
    pub fn selectAll(self: *Self) void {
        const screen = self.screen orelse return;
        const last = screen.history_dropped + screen.lineCount() - 1;
        self.selection.select(.{ .line = screen.history_dropped, .column = 0 }, .{ .line = last, .column = screen.columns - 1 });
    }

    /// Scrolls to the screen (the history's end): where typing takes it.
    ///
    /// - `self`: the state.
    pub fn scrollToBottom(self: *Self) void {
        self.scroll.scrollToBottom();
    }

    /// Reports whether the frame that last drew the view is still its
    /// window's latest: a terminal the app no longer draws takes no keys.
    ///
    /// - `self`: the state.
    /// - Returns: true while it shows.
    pub fn isShown(self: *const Self) bool {
        const stamp = self.drawn_in orelse return false;
        return views.BuildScope.shared().isLatest(stamp);
    }

    /// Brings the state to one paint: keeps the grid, tells `on_resize` a new
    /// size, sends the screen's queued replies to the program, answers its
    /// colour queries with `colors`, and settles the scroll (the wheel's
    /// travel goes to the program while it takes it). `TerminalView` calls
    /// it as it paints, before drawing.
    ///
    /// - `self`: the state.
    /// - `screen`: the screen drawn.
    /// - `grid`: the grid the view fits.
    /// - `colors`: the palette it draws in.
    pub fn layOut(self: *Self, screen: *zigtty.VtScreen, grid: mod.TerminalGrid, colors: mod.TerminalColors) void {
        if (self.laid_out_screen != screen) {
            self.selection.clear();
            self.seen_dropped = screen.history_dropped;
            self.scroll = .{};
            // A new screen has its own size, whatever the last one was told.
            self.reported_columns = 0;
            self.reported_rows = 0;
        }
        self.laid_out_screen = screen;
        self.screen = screen;
        self.grid = grid;
        if (grid.columns != self.reported_columns or grid.rows != self.reported_rows) {
            self.reported_columns = grid.columns;
            self.reported_rows = grid.rows;
            if (self.on_resize) |callback| callback.call(grid.columns, grid.rows);
        }
        screen.setReplyColors(mod.TerminalColors.channels(colors.foreground), mod.TerminalColors.channels(colors.background));
        self.sendReplies(screen);
        self.settleScroll(screen);
    }

    /// Writes the program's output to `screen` and answers what it asked at
    /// once (the cursor's place, the colors, in the colors the terminal draws
    /// in, the window's theme's before its first paint), so a program waiting
    /// on an answer runs on while the terminal is not drawn (another tab, a
    /// hidden window). An app writes its program's output through it;
    /// `layOut` answers what was written to the screen directly, as it paints.
    ///
    /// - `self`: the state.
    /// - `screen`: the screen the program writes to.
    /// - `bytes`: the program's output.
    /// - Returns: nothing; propagates the screen's failure to take the output.
    pub fn feed(self: *Self, screen: *zigtty.VtScreen, bytes: []const u8) !void {
        const colors = self.colors orelse mod.TerminalColors.forTheme(views.BuildScope.shared().theme());
        screen.setReplyColors(mod.TerminalColors.channels(colors.foreground), mod.TerminalColors.channels(colors.background));
        try screen.write(bytes);
        self.sendReplies(screen);
    }

    /// The scroll state the view's wheel region moves: the history's, or
    /// while the program takes the wheel, the one whose travel goes to it.
    ///
    /// - `self`: the state.
    /// - Returns: the state.
    pub fn wheelTarget(self: *Self) *views.ScrollState {
        const screen = self.screen orelse return &self.scroll;
        return if (Self.programTakesWheel(screen)) &self.wheel else &self.scroll;
    }

    /// What the view's press, drag and release call: selection, or the
    /// program's own mouse reports.
    ///
    /// - `self`: the state.
    /// - Returns: the callback.
    pub fn dragCallback(self: *Self) views.DragCallback {
        return .{ .context = self, .function = Self.dragMoved, .end = Self.dragEnded, .begin = Self.dragBegan };
    }

    /// The cell under a point, as a position in the history and screen: the
    /// line the last paint drew there, though output since has dropped old
    /// lines (kept to the lines the screen still has).
    ///
    /// - `self`: the state.
    /// - `point`: the point, in points.
    /// - Returns: the position, null before the first paint.
    pub fn positionAt(self: *const Self, point: renderer.Point) ?mod.TerminalPosition {
        const screen = self.screen orelse return null;
        const cell = self.grid.cellAt(.{ .x = point.x, .y = point.y + self.line_offset });
        // `first_line` counts from the lines kept at that paint (`seen_dropped`).
        const drawn: i64 = @as(i64, @intCast(self.seen_dropped + self.first_line)) + cell.row;
        const first: i64 = @intCast(screen.history_dropped);
        const last: i64 = first + @as(i64, @intCast(screen.lineCount() - 1));
        return .{ .line = @intCast(std.math.clamp(drawn, first, last)), .column = @min(cell.column, screen.columns - 1) };
    }

    /// Sends the screen's queued replies to the program, once. Without an
    /// `on_input` yet (output fed before the app's first frame binds it) they
    /// wait for one, up to `max_held_replies` bytes.
    ///
    /// - `self`: the state.
    /// - `screen`: the screen.
    fn sendReplies(self: *Self, screen: *zigtty.VtScreen) void {
        if (screen.pendingReplies().len == 0) return;
        const callback = self.on_input orelse {
            if (screen.pendingReplies().len > max_held_replies) {
                log.warn("terminal replies dropped: {d} bytes and no on_input to send them to", .{screen.pendingReplies().len});
                screen.clearReplies();
            }
            return;
        };
        // Taken off the screen before the program hears them: an app that
        // echoes locally feeds from inside `on_input`, which would send these
        // again, and a reply queued meanwhile would grow the list being read.
        const replies = self.allocator.dupe(u8, screen.pendingReplies()) catch |err| {
            log.warn("terminal replies not sent: {s}", .{@errorName(err)});
            screen.clearReplies();
            return;
        };
        defer self.allocator.free(replies);
        screen.clearReplies();
        callback.call(replies);
    }

    /// Settles the scroll for a paint: the history's when the program does
    /// not take the wheel (kept at the end while it was, held on its lines
    /// as old ones leave), else the wheel's travel sent to the program.
    ///
    /// - `self`: the state.
    /// - `screen`: the screen.
    fn settleScroll(self: *Self, screen: *const zigtty.VtScreen) void {
        const cell = self.grid.cell_height;
        const viewport = @as(f32, @floatFromInt(self.grid.rows)) * cell;
        const dropped = screen.history_dropped -| self.seen_dropped;
        self.seen_dropped = screen.history_dropped;
        if (Self.programTakesWheel(screen)) {
            if (self.wheel.viewport_height > 0) {
                const travel = self.wheel.offset - self.wheel.viewport_height;
                const lines = std.math.clamp(@trunc(travel / cell), -max_wheel_lines, max_wheel_lines);
                if (lines != 0) self.sendWheel(screen, @intFromFloat(lines));
                self.wheel.offset = viewport + (travel - lines * cell);
            } else self.wheel.offset = viewport;
            self.wheel.viewport_height = viewport;
            self.wheel.content_height = viewport * 3;
            self.first_line = screen.historyCount();
            self.line_offset = 0;
            self.scroll.scrollToBottom();
            return;
        }
        // At the end before this paint's lines: kept at the end after them.
        const at_end = self.scroll.offset >= self.scroll.maxOffset() - 0.5;
        if (!at_end) self.scroll.offset -= @as(f32, @floatFromInt(dropped)) * cell;
        self.scroll.viewport_height = viewport;
        self.scroll.content_height = @as(f32, @floatFromInt(screen.lineCount())) * cell;
        self.scroll.offset = if (at_end) self.scroll.maxOffset() else std.math.clamp(self.scroll.offset, 0, self.scroll.maxOffset());
        const first = @floor(self.scroll.offset / cell);
        self.first_line = @intFromFloat(first);
        self.line_offset = self.scroll.offset - first * cell;
    }

    /// Whether the program takes the wheel: on the alternate screen (as
    /// arrows) or while it tracks the mouse (as wheel reports).
    ///
    /// - `screen`: the screen.
    /// - Returns: true when it does.
    fn programTakesWheel(screen: *const zigtty.VtScreen) bool {
        return screen.alternate or screen.mouse_tracking != .off;
    }

    /// Sends the wheel's travel to the program: wheel reports while it
    /// tracks the mouse, else (the alternate screen) arrow keys.
    ///
    /// - `self`: the state.
    /// - `screen`: the screen.
    /// - `lines`: lines of travel, positive toward the user (down).
    fn sendWheel(self: *Self, screen: *const zigtty.VtScreen, lines: i32) void {
        const count: u32 = @abs(lines);
        for (0..count) |_| {
            if (screen.mouse_tracking != .off) {
                // At the pointer's cell, as xterm reports it (tmux scrolls the pane under it).
                const cell: mod.TerminalCellPoint = if (self.wheel.wheel_point) |point| self.grid.cellAt(point) else .{ .column = self.grid.columns / 2, .row = self.grid.rows / 2 };
                self.report(screen, if (lines > 0) .wheelDown else .wheelUp, cell);
                continue;
            }
            var buffer: [mod.TerminalKeys.max_bytes]u8 = undefined;
            const key = if (lines > 0) views.SdlKey.down_arrow else views.SdlKey.up_arrow;
            const bytes = mod.TerminalKeys.encode(key, 0, .{ .application_cursor = screen.application_cursor }, &buffer) orelse continue;
            self.send(bytes);
        }
    }

    /// Sends a mouse report as the program asked for it: SGR
    /// (`ESC[<b;x;yM`) with mode 1006, else xterm's bytes (`ESC[M` and three
    /// bytes, cells past 223 left unreported).
    ///
    /// - `self`: the state.
    /// - `screen`: the screen.
    /// - `kind`: what happened.
    /// - `cell`: where, as a column and a visible row.
    fn report(self: *Self, screen: *const zigtty.VtScreen, kind: MouseReport, cell: mod.TerminalCellPoint) void {
        const column: u32 = @as(u32, cell.column) + 1;
        const row: u32 = @intCast(std.math.clamp(cell.row, 0, @as(i32, self.grid.rows) - 1) + 1);
        const button: u32 = switch (kind) {
            .press, .release => 0,
            .motion => 32,
            .wheelUp => 64,
            .wheelDown => 65,
        };
        // The longest report, SGR's with a five-digit column and row, is 18 bytes.
        var buffer: [32]u8 = undefined;
        if (screen.mouse_sgr) {
            const bytes = std.mem.print(&buffer, "\x1b[<{d};{d};{d}{c}", .{ button, column, row, @as(u8, if (kind == .release) 'm' else 'M') }) catch unreachable;
            return self.send(bytes);
        }
        if (column > 223 or row > 223) return;
        const code: u32 = if (kind == .release) 3 else button;
        const bytes = std.mem.print(&buffer, "\x1b[M{c}{c}{c}", .{ @as(u8, @intCast(32 + code)), @as(u8, @intCast(32 + column)), @as(u8, @intCast(32 + row)) }) catch unreachable;
        self.send(bytes);
    }

    /// Sends what the person typed or pasted: the selection goes and the view
    /// returns to the end of the history, as a terminal does.
    ///
    /// - `self`: the state.
    /// - `bytes`: the input.
    fn sendTyped(self: *Self, bytes: []const u8) void {
        self.selection.clear();
        self.scrollToBottom();
        self.send(bytes);
    }

    /// Sends bytes to the program.
    ///
    /// - `self`: the state.
    /// - `bytes`: the input.
    fn send(self: *const Self, bytes: []const u8) void {
        if (self.on_input) |callback| callback.call(bytes);
    }

    /// A press on the view (the drag callback's `begin`): takes the keyboard,
    /// then reports the press to a program tracking the mouse (unless Shift
    /// is held, which always selects), or starts a selection: a word on a
    /// double click, a line on a triple, from the anchor with Shift.
    ///
    /// - `context`: the state.
    /// - `tag`: unused.
    fn dragBegan(context: ?*anyopaque, tag: usize) void {
        _ = tag;
        const self: *Self = @ptrCast(@alignCast(context.?));
        const input = views.PointerInput.shared();
        self.focus();
        self.drag_point = input.press_point;
        self.reporting_press = false;
        self.selecting_by_clicks = false;
        self.pending_anchor = null;
        const screen = self.screen orelse return;
        if (screen.mouse_tracking != .off and !input.clickShift()) {
            self.reporting_press = true;
            self.reported_cell = self.grid.cellAt(self.drag_point);
            self.report(screen, .press, self.reported_cell);
            return;
        }
        const at = self.positionAt(self.drag_point) orelse return;
        const clicks = input.tapCount();
        if (clicks >= 3) {
            self.selection.selectLine(screen, at.line);
            self.selecting_by_clicks = true;
        } else if (clicks == 2) {
            self.selection.selectWord(screen, at);
            self.selecting_by_clicks = true;
        } else if (input.clickShift() and !self.selection.isEmpty()) {
            self.selection.head = at;
        } else {
            self.selection.clear();
            self.pending_anchor = at;
        }
    }

    /// The pointer moved in a drag (the drag callback's `function`): extends
    /// the selection, scrolling the history as the pointer leaves the view's
    /// top or bottom, or reports the motion to a program tracking it.
    ///
    /// - `context`: the state.
    /// - `delta_x`: the move across, in points.
    /// - `delta_y`: the move down.
    fn dragMoved(context: ?*anyopaque, delta_x: f32, delta_y: f32) void {
        const self: *Self = @ptrCast(@alignCast(context.?));
        self.drag_point = .{ .x = self.drag_point.x + delta_x, .y = self.drag_point.y + delta_y };
        const screen = self.screen orelse return;
        if (self.reporting_press) {
            if (screen.mouse_tracking == .buttonMotion or screen.mouse_tracking == .anyMotion) {
                const cell = self.grid.cellAt(self.drag_point);
                if (cell.column == self.reported_cell.column and cell.row == self.reported_cell.row) return;
                self.reported_cell = cell;
                self.report(screen, .motion, cell);
            }
            return;
        }
        if (self.selecting_by_clicks) return;
        // Past the top or bottom, the history scrolls a line at a time.
        const bottom = self.grid.origin.y + @as(f32, @floatFromInt(self.grid.rows)) * self.grid.cell_height;
        if (self.drag_point.y < self.grid.origin.y) self.scroll.scrollBy(-self.grid.cell_height);
        if (self.drag_point.y > bottom) self.scroll.scrollBy(self.grid.cell_height);
        const at = self.positionAt(self.drag_point) orelse return;
        if (self.pending_anchor) |anchor| {
            if (anchor.line == at.line and anchor.column == at.column) return;
            self.selection.select(anchor, at);
            self.pending_anchor = null;
            return;
        }
        if (!self.selection.isEmpty()) self.selection.head = at;
    }

    /// The press ended (the drag callback's `end`): a report of the release
    /// to a program tracking the mouse.
    ///
    /// - `context`: the state.
    fn dragEnded(context: ?*anyopaque) void {
        const self: *Self = @ptrCast(@alignCast(context.?));
        self.pending_anchor = null;
        if (!self.reporting_press) return;
        self.reporting_press = false;
        const screen = self.screen orelse return;
        if (screen.mouse_tracking == .press) return;
        self.report(screen, .release, self.grid.cellAt(self.drag_point));
    }
};

// -----------------------------------------------------------------------------
// Unit Tests

/// Collects what a terminal sends its program, for the tests.
const TestProgram = struct {
    const Self = @This();

    /// What was sent, in order.
    received: std.ArrayList(u8) = .empty,
    /// The last size told.
    columns: u16 = 0,
    /// The last rows told.
    rows: u16 = 0,

    /// Frees what was sent.
    ///
    /// - `self`: the program.
    fn deinit(self: *Self) void {
        self.received.deinit(std.testing.allocator);
    }

    /// Takes sent bytes.
    ///
    /// - `self`: the program.
    /// - `bytes`: the bytes.
    fn input(self: *Self, bytes: []const u8) void {
        self.received.appendSlice(std.testing.allocator, bytes) catch @panic("oom");
    }

    /// Takes a size.
    ///
    /// - `self`: the program.
    /// - `columns`: the columns.
    /// - `rows`: the rows.
    fn resize(self: *Self, columns: u16, rows: u16) void {
        self.columns = columns;
        self.rows = rows;
    }

    /// A terminal state drawn once over `screen` in a 10×4 grid of 8×16
    /// cells, sending to this program, so it takes keys.
    ///
    /// - `self`: the program it sends to.
    /// - `screen`: the screen.
    /// - Returns: the state.
    fn terminal(self: *Self, screen: *zigtty.VtScreen) TerminalState {
        var state = TerminalState.init(std.testing.allocator);
        state.on_input = mod.TerminalInputCallback.init(Self, self, Self.input);
        state.on_resize = mod.TerminalResizeCallback.init(Self, self, Self.resize);
        state.drawn_in = views.BuildScope.shared().stamp();
        state.layOut(screen, mod.TerminalGrid.fitCells(.{ .x = 0, .y = 0, .width = 88, .height = 72 }, 8, 16, 12), mod.TerminalColors.dark);
        return state;
    }
};

test {
    std.testing.refAllDecls(@This());
    // Nothing here does I/O to trace.
    _ = log;
}

test "a terminal tells its size, sends keys and typing, and drops the text a sent key types" {
    var screen = try zigtty.VtScreen.initWithOptions(std.testing.allocator, 10, 4, .{ .mode = .terminal });
    defer screen.deinit();
    var program: TestProgram = .{};
    defer program.deinit();
    var state = program.terminal(&screen);
    defer state.deinit();
    try std.testing.expectEqual(@as(u16, 10), program.columns);
    try std.testing.expectEqual(@as(u16, 4), program.rows);

    try std.testing.expect(state.typeText("ls"));
    try std.testing.expect(state.keyDown(views.SdlKey.enter, 0));
    // With Option as Meta, Alt+B sends Meta-b; the "∫" macOS types for it goes nowhere.
    state.option_as_meta = true;
    try std.testing.expect(state.keyDown('b', views.SdlKey.left_alt_mask));
    try std.testing.expect(state.typeText("∫"));
    // A printable key is left to its text.
    try std.testing.expect(!state.keyDown('x', 0));
    try std.testing.expect(state.typeText("x"));
    try std.testing.expectEqualStrings("ls\r\x1bbx", program.received.items);

    // A Backspace then text, as macOS replaces a character from its accent menu: both reach the program.
    program.received.clearRetainingCapacity();
    try std.testing.expect(state.keyDown(views.SdlKey.backspace, 0));
    try std.testing.expect(state.typeText("é"));
    try std.testing.expectEqualStrings("\x7fé", program.received.items);

    // Application cursor mode turns the arrows into SS3.
    program.received.clearRetainingCapacity();
    try screen.write("\x1b[?1h");
    try std.testing.expect(state.keyDown(views.SdlKey.up_arrow, 0));
    try std.testing.expectEqualStrings("\x1bOA", program.received.items);
}

test "a screen swapped in as the view builds is told the size and starts unselected" {
    var first = try zigtty.VtScreen.initWithOptions(std.testing.allocator, 10, 4, .{ .mode = .terminal });
    defer first.deinit();
    var program: TestProgram = .{};
    defer program.deinit();
    var state = program.terminal(&first);
    defer state.deinit();
    state.selectAll();
    try std.testing.expect(!state.selection.isEmpty());
    program.columns = 0;
    program.rows = 0;

    // The app restarts its shell on a new screen: `TerminalView` names it as
    // it builds, then the paint lays it out in the same grid.
    var second = try zigtty.VtScreen.initWithOptions(std.testing.allocator, 80, 24, .{ .mode = .terminal });
    defer second.deinit();
    state.screen = &second;
    state.layOut(&second, state.grid, mod.TerminalColors.dark);
    try std.testing.expectEqual(@as(u16, 10), program.columns);
    try std.testing.expectEqual(@as(u16, 4), program.rows);
    try std.testing.expect(state.selection.isEmpty());
}

test "Option types its characters on macOS by default, Alt is Meta elsewhere, and AltGr always types" {
    var screen = try zigtty.VtScreen.initWithOptions(std.testing.allocator, 10, 4, .{ .mode = .terminal });
    defer screen.deinit();
    var program: TestProgram = .{};
    defer program.deinit();
    var state = program.terminal(&screen);
    defer state.deinit();
    try std.testing.expectEqual(!mod.is_macos, state.option_as_meta);
    // The right Alt is AltGr on many layouts: its "@" is typed, Meta or not.
    state.option_as_meta = true;
    try std.testing.expect(!state.keyDown('q', views.SdlKey.right_alt_mask));
    try std.testing.expect(state.typeText("@"));
    // Option not Meta: ⌥7's "|" on a German Mac is typed.
    state.option_as_meta = false;
    try std.testing.expect(!state.keyDown('7', views.SdlKey.left_alt_mask));
    try std.testing.expect(state.typeText("|"));
    try std.testing.expectEqualStrings("@|", program.received.items);
}

test "output fed in is answered at once, drawn or not, in the theme's colors before a paint" {
    var screen = try zigtty.VtScreen.initWithOptions(std.testing.allocator, 10, 4, .{ .mode = .terminal });
    defer screen.deinit();
    var program: TestProgram = .{};
    defer program.deinit();
    // Never drawn: a hidden tab's terminal, its program asking at startup.
    var state = TerminalState.init(std.testing.allocator);
    defer state.deinit();
    state.on_input = mod.TerminalInputCallback.init(TestProgram, &program, TestProgram.input);
    const scope = views.BuildScope.shared();
    const saved_theme = scope.theme();
    defer scope.setTheme(saved_theme);
    scope.setTheme(renderer.MacosTheme.light);
    try state.feed(&screen, "\x1b[2;3H\x1b[6n\x1b]11;?\x07");
    const background = mod.TerminalColors.channels(mod.TerminalColors.forTheme(renderer.MacosTheme.light).background);
    var expected_buffer: [64]u8 = undefined;
    const expected = try std.mem.print(&expected_buffer, "\x1b[2;3R\x1b]11;rgb:{x:0>2}{x:0>2}/{x:0>2}{x:0>2}/{x:0>2}{x:0>2}\x1b\\", .{ background[0], background[0], background[1], background[1], background[2], background[2] });
    try std.testing.expectEqualStrings(expected, program.received.items);
    try std.testing.expectEqualStrings("", screen.pendingReplies());
}

test "answers to output fed before the program is bound wait for it" {
    var screen = try zigtty.VtScreen.initWithOptions(std.testing.allocator, 10, 4, .{ .mode = .terminal });
    defer screen.deinit();
    var program: TestProgram = .{};
    defer program.deinit();
    var state = TerminalState.init(std.testing.allocator);
    defer state.deinit();
    // The program asks at startup, before the app's first frame binds `on_input`.
    try state.feed(&screen, "\x1b[2;3H\x1b[6n");
    try std.testing.expectEqualStrings("\x1b[2;3R", screen.pendingReplies());
    state.on_input = mod.TerminalInputCallback.init(TestProgram, &program, TestProgram.input);
    try state.feed(&screen, "");
    try std.testing.expectEqualStrings("\x1b[2;3R", program.received.items);
    try std.testing.expectEqualStrings("", screen.pendingReplies());
}

test "a terminal answers its program's queries as it lays out" {
    var screen = try zigtty.VtScreen.initWithOptions(std.testing.allocator, 10, 4, .{ .mode = .terminal });
    defer screen.deinit();
    var program: TestProgram = .{};
    defer program.deinit();
    var state = program.terminal(&screen);
    defer state.deinit();
    try screen.write("\x1b[2;3H\x1b[6n");
    state.layOut(&screen, state.grid, mod.TerminalColors.dark);
    try std.testing.expectEqualStrings("\x1b[2;3R", program.received.items);
    try std.testing.expectEqualStrings("", screen.pendingReplies());
}

test "a program that echoes the terminal's answers back hears each once" {
    const Echo = struct {
        const Self = @This();
        /// What was sent, in order.
        received: std.ArrayList(u8) = .empty,
        /// The terminal it echoes into.
        state: *TerminalState,
        /// The screen it echoes onto.
        screen: *zigtty.VtScreen,
        /// Takes sent bytes and echoes them into the terminal, as a local echo does.
        ///
        /// - `self`: the echo.
        /// - `bytes`: the bytes.
        fn input(self: *Self, bytes: []const u8) void {
            self.received.appendSlice(std.testing.allocator, bytes) catch @panic("oom");
            self.state.feed(self.screen, bytes) catch @panic("oom");
        }
    };
    var screen = try zigtty.VtScreen.initWithOptions(std.testing.allocator, 10, 4, .{ .mode = .terminal });
    defer screen.deinit();
    var state = TerminalState.init(std.testing.allocator);
    defer state.deinit();
    var echo: Echo = .{ .state = &state, .screen = &screen };
    defer echo.received.deinit(std.testing.allocator);
    state.on_input = mod.TerminalInputCallback.init(Echo, &echo, Echo.input);
    try state.feed(&screen, "\x1b[2;3H\x1b[6n");
    try std.testing.expectEqualStrings("\x1b[2;3R", echo.received.items);
    try std.testing.expectEqualStrings("", screen.pendingReplies());
}

test "a paste is bracketed when the program asks" {
    var screen = try zigtty.VtScreen.initWithOptions(std.testing.allocator, 10, 4, .{ .mode = .terminal });
    defer screen.deinit();
    var program: TestProgram = .{};
    defer program.deinit();
    var state = program.terminal(&screen);
    defer state.deinit();
    state.paste("a\nb");
    try screen.write("\x1b[?2004h");
    state.paste("c");
    try std.testing.expectEqualStrings("a\rb\x1b[200~c\x1b[201~", program.received.items);
}

test "the wheel scrolls the history, and new output keeps the end in view" {
    var screen = try zigtty.VtScreen.initWithOptions(std.testing.allocator, 10, 4, .{ .mode = .terminal, .scrollback_limit = 100 });
    defer screen.deinit();
    var program: TestProgram = .{};
    defer program.deinit();
    var state = program.terminal(&screen);
    defer state.deinit();
    for (0..10) |_| try screen.write("line\r\n");
    state.layOut(&screen, state.grid, mod.TerminalColors.dark);
    try std.testing.expectEqual(screen.historyCount(), state.first_line);
    // Up three lines: held there while more output comes.
    state.wheelTarget().scrollBy(-3 * state.grid.cell_height);
    state.layOut(&screen, state.grid, mod.TerminalColors.dark);
    const held = state.first_line;
    try std.testing.expectEqual(screen.historyCount() - 3, held);
    try screen.write("more\r\n");
    state.layOut(&screen, state.grid, mod.TerminalColors.dark);
    try std.testing.expectEqual(held, state.first_line);
    // Typing returns to the end.
    _ = state.typeText("q");
    state.layOut(&screen, state.grid, mod.TerminalColors.dark);
    try std.testing.expectEqual(screen.historyCount(), state.first_line);
}

test "on the alternate screen the wheel sends arrows, and with mouse tracking wheel reports" {
    var screen = try zigtty.VtScreen.initWithOptions(std.testing.allocator, 10, 4, .{ .mode = .terminal, .scrollback_limit = 100 });
    defer screen.deinit();
    var program: TestProgram = .{};
    defer program.deinit();
    var state = program.terminal(&screen);
    defer state.deinit();
    try screen.write("\x1b[?1049h");
    state.layOut(&screen, state.grid, mod.TerminalColors.dark);
    state.wheelTarget().scrollBy(2 * state.grid.cell_height);
    state.layOut(&screen, state.grid, mod.TerminalColors.dark);
    try std.testing.expectEqualStrings("\x1b[B\x1b[B", program.received.items);

    program.received.clearRetainingCapacity();
    try screen.write("\x1b[?1000;1006h");
    state.wheelTarget().scrollBy(-1 * state.grid.cell_height);
    state.layOut(&screen, state.grid, mod.TerminalColors.dark);
    try std.testing.expectEqualStrings("\x1b[<64;6;3M", program.received.items);

    // A wheel over a cell is reported there: the third column of the top row.
    program.received.clearRetainingCapacity();
    state.wheelTarget().scrollBy(-1 * state.grid.cell_height);
    state.wheelTarget().wheel_point = .{ .x = 4 + 8 * 2 + 1, .y = 4 + 1 };
    state.layOut(&screen, state.grid, mod.TerminalColors.dark);
    try std.testing.expectEqualStrings("\x1b[<64;3;1M", program.received.items);
}

test "a press finds the line the last paint drew, though output since dropped old lines" {
    var screen = try zigtty.VtScreen.initWithOptions(std.testing.allocator, 10, 4, .{ .mode = .terminal, .scrollback_limit = 2 });
    defer screen.deinit();
    try screen.write("a\r\nb\r\nc\r\nd\r\ne\r\nf");
    var program: TestProgram = .{};
    defer program.deinit();
    // Drawn with "c" on the top row, "a" and "b" above it in the history.
    var state = program.terminal(&screen);
    defer state.deinit();
    const drawn_top = screen.history_dropped + state.first_line;
    // Two more lines before the next paint: "a" and "b" leave the history.
    try state.feed(&screen, "\r\ng\r\nh");
    try std.testing.expect(screen.history_dropped > state.seen_dropped);
    const position = state.positionAt(.{ .x = 4 + 1, .y = 4 + 1 }).?;
    try std.testing.expectEqual(drawn_top, position.line);
}

test "a drag selects, a double click picks a word, and the selection copies" {
    var screen = try zigtty.VtScreen.initWithOptions(std.testing.allocator, 10, 4, .{ .mode = .terminal });
    defer screen.deinit();
    var program: TestProgram = .{};
    defer program.deinit();
    var state = program.terminal(&screen);
    defer state.deinit();
    try screen.write("hello you");
    const clipboard = views.TestClipboard.install();
    defer clipboard.uninstall();

    const input = views.PointerInput.shared();
    const callback = state.dragCallback();
    // A press on "h", a drag to "o".
    input.press_point = .{ .x = 4 + 1, .y = 4 + 1 };
    input.setTapCount(1);
    callback.begin.?(callback.context, 0);
    try std.testing.expect(state.isFocused());
    try std.testing.expect(state.selection.isEmpty());
    callback.function(callback.context, 8 * 4, 0);
    callback.end.?(callback.context);
    try std.testing.expect(state.copySelection());
    try std.testing.expectEqualStrings("hello", clipboard.contents());

    // A double click on "you".
    input.press_point = .{ .x = 4 + 8 * 7 + 1, .y = 4 + 1 };
    input.setTapCount(2);
    defer input.setTapCount(1);
    callback.begin.?(callback.context, 0);
    callback.end.?(callback.context);
    const word = (try state.selectedText(std.testing.allocator)).?;
    defer std.testing.allocator.free(word);
    try std.testing.expectEqualStrings("you", word);
    views.Focus.shared().clear();
}

test "a press goes to a program tracking the mouse, Shift still selects" {
    var screen = try zigtty.VtScreen.initWithOptions(std.testing.allocator, 10, 4, .{ .mode = .terminal });
    defer screen.deinit();
    var program: TestProgram = .{};
    defer program.deinit();
    var state = program.terminal(&screen);
    defer state.deinit();
    try screen.write("\x1b[?1002;1006h");
    const callback = state.dragCallback();
    views.PointerInput.shared().press_point = .{ .x = 4 + 8 * 2 + 1, .y = 4 + 16 + 1 };
    callback.begin.?(callback.context, 0);
    callback.function(callback.context, 8, 0);
    // Moves inside the same cell report nothing more.
    callback.function(callback.context, 1, 0);
    callback.function(callback.context, 1, 1);
    callback.end.?(callback.context);
    try std.testing.expectEqualStrings("\x1b[<0;3;2M\x1b[<32;4;2M\x1b[<0;4;2m", program.received.items);
    views.Focus.shared().clear();
}

test "a terminal the app stopped drawing takes no keys" {
    var screen = try zigtty.VtScreen.initWithOptions(std.testing.allocator, 10, 4, .{ .mode = .terminal });
    defer screen.deinit();
    var program: TestProgram = .{};
    defer program.deinit();
    var state = program.terminal(&screen);
    defer state.deinit();
    state.drawn_in = .{ .popover_window = false, .number = views.BuildScope.shared().frame_number -% 1 };
    try std.testing.expect(!state.keyDown(views.SdlKey.enter, 0));
    try std.testing.expect(!state.typeText("x"));
    try std.testing.expectEqualStrings("", program.received.items);
}
