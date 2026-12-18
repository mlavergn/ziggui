//! A picker over a selected index: its options side by side (segmented),
//! or a pop-up menu, as `.pickerStyle()` and the theme family's platform say.

// View constructors are PascalCase functions, as in SwiftUI.
// zlint-disable case-convention

const std = @import("std");
const log = std.log.scoped(.ziggui_picker);
const mod = @import("module.zig");
const views = @import("../module.zig");
const renderer = @import("renderer");

/// A picker bound to a selected index, as SwiftUI's `Picker`: segmented, or
/// a pop-up menu in a `Form` or with `.pickerStyle(.menu)`; a pop-up under
/// `.buttonStyle(.borderless)` draws no ground, its title and mark alone,
/// as wide as its chosen title (Xcode's find bar menus): its row places it.
///
/// - `selection`: the chosen option's index.
/// - `options`: the options' titles.
/// - Returns: the view.
pub fn Picker(selection: renderer.Binding(i64), options: []const []const u8) views.View {
    return mod.ControlKeys.picker(.{ .kind = .{ .picker = .{ .selection = selection, .options = options } } }, selection, options.len);
}

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    // Nothing here does I/O to trace.
    _ = log;
}
