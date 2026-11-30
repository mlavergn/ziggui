//! The terminal: `TerminalView` draws a zigtty `VtScreen` and takes the keys,
//! typing, pastes and mouse its program reads. Built only when the build asks
//! for it (`-Dterminal`, `.terminal = true`), over the lazy `zigtty`
//! dependency; the root `ziggui` barrel re-exports these names then.

const std = @import("std");
const log = std.log.scoped(.ziggui_terminal_module);
const builtin = @import("builtin");

/// Whether the build is for macOS, where ⌘ (not Ctrl+Shift) copies and pastes.
pub const is_macos = builtin.os.tag == .macos;

/// The zigtty library the terminal draws (`Pty`, `PtySession`, `VtScreen`, …):
/// an app's own use of it should go through this, so its types are the view's.
pub const zigtty = @import("zigtty");

/// A terminal pane over app-owned state and a `zigtty.VtScreen`.
pub const TerminalView = @import("terminal_view.zig").TerminalView;
/// What a `TerminalView` keeps between frames: callbacks, font size, scroll, selection, focus.
pub const TerminalState = @import("terminal_state.zig").TerminalState;
/// What a terminal's cells are drawn in: defaults, cursor, selection, the 16 ANSI colours.
pub const TerminalColors = @import("terminal_colors.zig").TerminalColors;
/// Encodes key-downs and pastes as a VT program reads them.
pub const TerminalKeys = @import("terminal_keys.zig").TerminalKeys;
/// The program's modes that change what a key sends.
pub const TerminalKeyModes = @import("terminal_keys.zig").TerminalKeyModes;
/// Receives the bytes a terminal sends its program.
pub const TerminalInputCallback = @import("terminal_input_callback.zig").TerminalInputCallback;
/// Told the columns and rows a terminal fits.
pub const TerminalResizeCallback = @import("terminal_resize_callback.zig").TerminalResizeCallback;
/// Where a terminal's cells fall, and how many fit.
pub const TerminalGrid = @import("terminal_grid.zig").TerminalGrid;
/// A cell under the pointer: its column and visible row.
pub const TerminalCellPoint = @import("terminal_grid.zig").TerminalCellPoint;
/// The text selected in a terminal.
pub const TerminalSelection = @import("terminal_selection.zig").TerminalSelection;
/// A cell of a screen's history or rows, by a line number that stays with its line.
pub const TerminalPosition = @import("terminal_selection.zig").TerminalPosition;
/// Paints a screen's cells, selection and cursor into a display list.
pub const TerminalPainter = @import("terminal_painter.zig").TerminalPainter;
/// The faces a terminal draws its cells in.
pub const TerminalFaces = @import("terminal_painter.zig").TerminalFaces;

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    // Nothing here does I/O to trace.
    _ = log;
}
