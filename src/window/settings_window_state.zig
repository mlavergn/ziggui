//! What an app's Settings window keeps across frames: the tab shown,
//! whether its sheet is up, and its width.

const std = @import("std");
const log = std.log.scoped(.ziggui_settings_window_state);
const renderer = @import("renderer");

/// A `SettingsWindow`'s and a `SettingsSheet`'s state, app-owned at a stable
/// address (the bindings point at it): the selected tab, whether the sheet is
/// presented, and the width the settings draw at.
pub const SettingsWindowState = struct {
    const Self = @This();

    /// The selected tab's index; clamped to the tabs as the window draws.
    selection: i64 = 0,

    /// Whether the settings are presented in their sheet.
    presented: bool = false,

    /// The width the settings draw at, in points, as SwiftUI's `.frame(width:)` on them.
    width: f32 = 500,

    /// The selected tab, as `Settings` binds it.
    ///
    /// - `self`: the state.
    /// - Returns: the binding.
    pub fn selectionBinding(self: *Self) renderer.Binding(i64) {
        return .{ .context = self, .get_fn = Self.boundSelection, .set_fn = Self.bindSelection };
    }

    /// Whether the sheet is presented, as `.sheet` binds it.
    ///
    /// - `self`: the state.
    /// - Returns: the binding.
    pub fn presentedBinding(self: *Self) renderer.Binding(bool) {
        return .{ .context = self, .get_fn = Self.boundPresented, .set_fn = Self.bindPresented };
    }

    /// Presents the sheet.
    ///
    /// - `self`: the state.
    pub fn present(self: *Self) void {
        self.presented = true;
    }

    /// Dismisses the sheet.
    ///
    /// - `self`: the state.
    pub fn dismiss(self: *Self) void {
        self.presented = false;
    }

    /// Reads the selected tab.
    ///
    /// - `context`: the state.
    /// - Returns: the index.
    fn boundSelection(context: *anyopaque) i64 {
        const self: *Self = @ptrCast(@alignCast(context));
        return self.selection;
    }

    /// Keeps the selected tab.
    ///
    /// - `context`: the state.
    /// - `index`: the index.
    fn bindSelection(context: *anyopaque, index: i64) void {
        const self: *Self = @ptrCast(@alignCast(context));
        self.selection = index;
    }

    /// Reads whether the sheet is presented.
    ///
    /// - `context`: the state.
    /// - Returns: the flag.
    fn boundPresented(context: *anyopaque) bool {
        const self: *Self = @ptrCast(@alignCast(context));
        return self.presented;
    }

    /// Keeps whether the sheet is presented.
    ///
    /// - `context`: the state.
    /// - `presented`: the flag.
    fn bindPresented(context: *anyopaque, presented: bool) void {
        const self: *Self = @ptrCast(@alignCast(context));
        self.presented = presented;
    }
};

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    // Nothing here does I/O to trace.
    _ = log;
}

test "the state's bindings read and keep the tab and the sheet" {
    var state: SettingsWindowState = .{};
    state.selectionBinding().set(2);
    try std.testing.expectEqual(@as(i64, 2), state.selection);
    try std.testing.expectEqual(@as(i64, 2), state.selectionBinding().get());
    state.present();
    try std.testing.expect(state.presentedBinding().get());
    state.presentedBinding().set(false);
    try std.testing.expect(!state.presented);
}
