//! Holds a window's place and its dragged dividers for an app to save and
//! reopen as the user left them.

const std = @import("std");
const log = std.log.scoped(.ziggui_window_memory);
const mod = @import("module.zig");
const views = @import("../module.zig");

/// Holds a window's place and its dragged dividers for the app to save.
///
/// The app keeps the values in its own settings (a `?WindowPlace`, and a
/// struct of `?f32`, one per `SplitState`, null for a divider never dragged)
/// and this beside them, unsaved. Each frame it notes the window
/// (`noteWindow`) and the dividers (`notePanes`), then saves when `due` says
/// they have rested `settle_ms`, so a drag writes once, not once a frame; as
/// the loop ends, `flush` says to save what has not rested yet. Times are the
/// frame's (`FrameClock`), read here: while a change rests, each note asks the
/// loop for the frame it falls due in, so `due` is asked then though no event
/// comes. At launch `restore` puts the dividers back and `AppConfig.restoring`
/// the window.
pub const WindowMemory = struct {
    const Self = @This();

    /// How long the window and the dividers rest before `due` says to save.
    pub const settle_ms: u64 = 500;

    /// When a note last changed the values (the frame's time), until `due`
    /// or `flush` hands them over.
    moved_ms: ?u64 = null,

    /// Notes where the window is. With nothing saved yet (a first launch),
    /// the first place noted is adopted without counting as a move: the
    /// window is where the app opens it anyway, so nothing is written until
    /// the user moves or resizes it.
    ///
    /// - `self`: the memory.
    /// - `saved`: the app's saved place; set to `place` when it differs.
    /// - `place`: where the window is now (`App.shared().mainWindow().place()`); null with no window, which changes nothing.
    pub fn noteWindow(self: *Self, saved: *?mod.WindowPlace, place: ?mod.WindowPlace) void {
        defer self.askForDue();
        const current = place orelse return;
        const old = saved.* orelse {
            saved.* = current;
            return;
        };
        if (std.meta.eql(old, current)) return;
        saved.* = current;
        self.moved_ms = views.FrameClock.shared().time();
    }

    /// Notes where each divider is: a dragged one's size goes into its
    /// field of `panes`; one never dragged keeps what `panes` holds.
    ///
    /// - `self`: the memory.
    /// - `panes`: a pointer to the app's saved sizes, a struct of `?f32`.
    /// - `splits`: a struct of `*SplitState` (or `*const`) with the same field names as `panes`.
    pub fn notePanes(self: *Self, panes: anytype, splits: anytype) void {
        defer self.askForDue();
        inline for (@typeInfo(@TypeOf(panes.*)).@"struct".field_names) |name| {
            const split = @field(splits, name);
            if (split.size >= 0) {
                const old = @field(panes.*, name);
                if (old == null or old.? != split.size) {
                    @field(panes.*, name) = split.size;
                    self.moved_ms = views.FrameClock.shared().time();
                }
            }
        }
    }

    /// Reports whether what moved is to be saved now: it has rested
    /// `settle_ms` by the frame's time. True once per change.
    ///
    /// - `self`: the memory.
    /// - Returns: true when the app should save its settings.
    pub fn due(self: *Self) bool {
        const since = self.moved_ms orelse return false;
        if (views.FrameClock.shared().time() -| since < settle_ms) return false;
        self.moved_ms = null;
        return true;
    }

    /// Reports whether anything moved that `due` has not handed over, and
    /// hands it over: the loop is ending, so it is saved now, rested or not.
    ///
    /// - `self`: the memory.
    /// - Returns: true when the app should save its settings.
    pub fn flush(self: *Self) bool {
        if (self.moved_ms == null) return false;
        self.moved_ms = null;
        return true;
    }

    /// Puts each divider where `panes` says it was dragged; a null field
    /// leaves its divider at its default. Layout clamps a size that no
    /// longer fits.
    ///
    /// - `panes`: the app's saved sizes, a struct of `?f32`.
    /// - `splits`: a struct of `*SplitState` with the same field names as `panes`.
    pub fn restore(panes: anytype, splits: anytype) void {
        inline for (@typeInfo(@TypeOf(panes)).@"struct".field_names) |name| {
            // A size read from a file may be anything: only a real length is kept.
            if (@field(panes, name)) |size| if (std.math.isFinite(size) and size >= 0) {
                @field(splits, name).size = size;
            };
        }
    }

    /// While a change waits for `due`, asks the loop for the frame it falls
    /// due in, as no event may come. Asked on every note, since the frame
    /// clock keeps only the earliest request and a frame meeting an earlier
    /// one (a hover hint) clears it; not once that frame has come (this
    /// pass's `due` takes it), or a request already past would bring one
    /// more pass for nothing.
    ///
    /// - `self`: the memory.
    fn askForDue(self: *const Self) void {
        const since = self.moved_ms orelse return;
        const clock = views.FrameClock.shared();
        if (since + settle_ms > clock.time()) clock.requestFrameAt(since + settle_ms);
    }
};

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    // Nothing here does I/O to trace.
    _ = log;
}

test "window memory: a moved window and a dragged divider are due once they rest, once" {
    var memory: WindowMemory = .{};
    var saved: ?mod.WindowPlace = null;
    var panes: struct { sidebar: ?f32 = null, detail: ?f32 = 200 } = .{};
    var sidebar: views.SplitState = .{};
    var detail: views.SplitState = .{};
    const place: mod.WindowPlace = .{ .x = 40, .y = 60, .width = 1500, .height = 900 };
    const clock = views.FrameClock.shared();
    defer clock.setTime(0);

    // A first launch: where the window opens is adopted, not a move.
    clock.setTime(500);
    memory.noteWindow(&saved, .{ .x = 0, .y = 0, .width = 1200, .height = 800 });
    try std.testing.expect(saved != null);
    try std.testing.expect(memory.moved_ms == null);
    try std.testing.expect(!memory.flush());

    // Each note asks for the frame the change falls due in.
    _ = clock.frameDueIn(std.math.maxInt(u64));
    clock.setTime(1000);
    memory.noteWindow(&saved, place);
    memory.notePanes(&panes, .{ .sidebar = &sidebar, .detail = &detail });
    try std.testing.expectEqual(place, saved.?);
    // Never dragged: the saved size stays.
    try std.testing.expectEqual(@as(?f32, null), panes.sidebar);
    try std.testing.expectEqual(@as(?f32, 200), panes.detail);
    try std.testing.expectEqual(@as(?u64, WindowMemory.settle_ms), clock.frameDueIn(1000));
    clock.setTime(1000 + WindowMemory.settle_ms - 1);
    try std.testing.expect(!memory.due());

    // Still moving: the rest starts again.
    sidebar.size = 300;
    clock.setTime(1200);
    memory.notePanes(&panes, .{ .sidebar = &sidebar, .detail = &detail });
    try std.testing.expectEqual(@as(?f32, 300), panes.sidebar);
    clock.setTime(1000 + WindowMemory.settle_ms);
    try std.testing.expect(!memory.due());
    clock.setTime(1200 + WindowMemory.settle_ms);
    try std.testing.expect(memory.due());
    try std.testing.expect(memory.moved_ms == null);
    clock.setTime(9000);
    try std.testing.expect(!memory.due());

    // Nothing moved: nothing due.
    memory.noteWindow(&saved, place);
    memory.notePanes(&panes, .{ .sidebar = &sidebar, .detail = &detail });
    memory.noteWindow(&saved, null);
    try std.testing.expect(memory.moved_ms == null);
    // Nothing waits: nothing asked for.
    _ = clock.frameDueIn(std.math.maxInt(u64));
    memory.noteWindow(&saved, place);
    try std.testing.expectEqual(@as(?u64, null), clock.frameDueIn(9000));

    // Maximized, then the loop ends: flushed at once, rested or not, once.
    clock.setTime(9100);
    memory.noteWindow(&saved, .{ .x = 40, .y = 60, .width = 1500, .height = 900, .maximized = true });
    try std.testing.expect(!memory.due());
    try std.testing.expect(memory.flush());
    try std.testing.expect(!memory.flush());
    try std.testing.expect(saved.?.maximized);
}

test "window memory: restore puts back the dragged dividers and nothing else" {
    var sidebar: views.SplitState = .{};
    var detail: views.SplitState = .{};
    var other: views.SplitState = .{};
    // Read from a file at run time, as an app's are.
    var panes: struct { sidebar: ?f32 = 300, detail: ?f32 = null, other: ?f32 = std.math.nan(f32) } = .{};
    _ = &panes;
    WindowMemory.restore(panes, .{ .sidebar = &sidebar, .detail = &detail, .other = &other });
    try std.testing.expectEqual(@as(f32, 300), sidebar.size);
    try std.testing.expect(detail.size < 0);
    try std.testing.expect(other.size < 0);
}
