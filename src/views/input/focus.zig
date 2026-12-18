//! The keyboard focus: the text field, view or responder keys go to, and a
//! field caret's blink.

const std = @import("std");
const log = std.log.scoped(.ziggui_focus);
const mod = @import("module.zig");
const views = @import("../module.zig");
const renderer = @import("renderer");

/// The view holding the keyboard focus in place of a field (`.focusable`):
/// who it is, its window, and whether the keyboard gave it the focus.
pub const FocusedView = struct {
    const Self = @This();

    /// Its region's `id` (`FocusRegion.id`).
    id: u64,
    /// Its window (`BuildScope.window`, 0 for the main window).
    window: u32 = 0,
    /// Whether Tab or ⇧Tab gave it the focus, rather than a press or
    /// `.focused`: an activating view (a button) shows its ring only then.
    by_keyboard: bool = false,
};

/// What a `.focused` binding read when a frame last drew its view, so a
/// change the app made shows apart from one the focus made.
const SeenBinding = struct {
    const Self = @This();

    /// The view's `id`.
    id: u64,
    /// Its window.
    window: u32,
    /// What the binding read once kept level.
    value: bool,
    /// The frame that drew the view then (`BuildScope.stamp`'s number).
    frame: u64 = 0,
    /// Whether the focus left the view (a press or Tab elsewhere) since: a
    /// view not drawn then (scrolled away) gives its binding up when it is
    /// drawn again, rather than taking the focus back.
    left: bool = false,
};

/// A text field or a focusable view and where it was drawn, for
/// `Focus.advance`'s reading order.
const FocusPlace = struct {
    const Self = @This();

    /// The field, or null for a view.
    field: ?*views.TextFieldState = null,
    /// The view's region, by index into the frame's focus regions, or null for a field.
    region: ?usize = null,
    /// Where it was drawn.
    rect: renderer.Rect,

    /// Whether one field reads before another: on the same row (their tops
    /// within half the shorter's height) the leading one, else the higher.
    ///
    /// - `context`: none.
    /// - `first`: one field.
    /// - `second`: the other.
    /// - Returns: true when `first` comes first.
    fn readsBefore(context: void, first: Self, second: Self) bool {
        _ = context;
        const same_row = @abs(first.rect.y - second.rect.y) < @min(first.rect.height, second.rect.height) / 2;
        return if (same_row) first.rect.x < second.rect.x else first.rect.y < second.rect.y;
    }
};

/// What one window held of the keyboard while another had it (`Focus.park`).
const ParkedFocus = struct {
    const Self = @This();

    /// The window, by its number (`BuildScope.window`, 0 for the main window).
    window: u32,
    /// The field it had focused, if any.
    field: ?*views.TextFieldState = null,
    /// The view taking its keys, if any.
    responder: ?mod.KeyResponder = null,
    /// The focusable view it had focused, if any.
    view: ?FocusedView = null,
};

/// The focused text field (or the focusable view, or the `KeyResponder`,
/// taking the keys in its place), for routing keyboard events, and the
/// caret's blink phase. One of the three at a time.
/// Managed by the app's event loop (and taps on fields). With several
/// windows each keeps its own: the loop parks the one window's focus as
/// another comes to the front and gives it back when it returns.
pub const Focus = struct {
    const Self = @This();

    /// The most windows whose focus is kept while another has the keyboard.
    pub const max_parked: usize = 32;

    /// How many `.focused` bindings are remembered before those no frame
    /// drew lately are let go (more are kept while drawn).
    pub const seen_prune_at: usize = 64;

    /// How many frames a binding the focus left is remembered without being drawn.
    pub const left_kept_frames: u64 = 3600;

    /// The focused field, if any.
    focused_field: ?*views.TextFieldState = null,

    /// Counts each change of the focused field (`fieldChanges`), so what
    /// follows the focus (the on-screen keyboard) tells a new field from a
    /// freed one at the same address without keeping its pointer.
    field_changes: u64 = 0,

    /// The view taking the keys in place of a field (a terminal), if any.
    focused_responder: ?mod.KeyResponder = null,

    /// The focusable view taking the keys in place of a field, if any.
    focused_view: ?FocusedView = null,

    /// What each `.focused` binding read when last drawn, in the process's
    /// allocator (as `BuildScope`'s window frame counts): it lasts across frames.
    seen: std.ArrayListUnmanaged(SeenBinding) = .empty,

    /// The window at the front, taking the keyboard (`unpark`); 0, the main
    /// window, until another comes forward. A view drawn in another window
    /// keeps its `.focused` binding against that window's parked focus.
    front_window: u32 = 0,

    /// The focus of windows not at the front, `parked_count` of them.
    parked: [max_parked]ParkedFocus = undefined,

    /// How many of `parked` are held.
    parked_count: usize = 0,

    /// The caret's blink phase. The event loop flips it while a field is focused
    /// and holds it on while typing; tests and headless renders keep it on.
    caret_on: bool = true,

    /// The current thread's focus.
    threadlocal var shared_focus: Self = .{};

    /// The current thread's focus.
    ///
    /// - Returns: the shared focus.
    pub fn shared() *Self {
        return &shared_focus;
    }

    /// The focused text field, if any.
    ///
    /// - `self`: the focus.
    /// - Returns: the field, or null.
    pub fn focused(self: *const Self) ?*views.TextFieldState {
        return self.focused_field;
    }

    /// How many times the focused field has changed: equal across two reads
    /// only while the same field kept the focus.
    ///
    /// - `self`: the focus.
    /// - Returns: the count.
    pub fn fieldChanges(self: *const Self) u64 {
        return self.field_changes;
    }

    /// Focuses a text field, unfocusing the one before it.
    ///
    /// - `self`: the focus.
    /// - `field`: the field.
    pub fn set(self: *Self, field: *views.TextFieldState) void {
        if (self.focused_field) |previous| {
            if (previous != field) previous.focused = false;
        }
        field.focused = true;
        self.changeField(field);
        self.focused_responder = null;
        self.leaveView();
    }

    /// Clears the keyboard focus: no field, no view, and no responder.
    ///
    /// - `self`: the focus.
    pub fn clear(self: *Self) void {
        if (self.focused_field) |previous| previous.focused = false;
        self.changeField(null);
        self.focused_responder = null;
        self.leaveView();
    }

    /// Drops every reference to `field`: it is no longer focused, here or
    /// in a window parked behind another. Its `TextFieldState.deinit` calls
    /// this, so a freed field is never written to.
    ///
    /// - `self`: the focus.
    /// - `field`: the field going away.
    pub fn forget(self: *Self, field: *const views.TextFieldState) void {
        if (self.focused_field == field) self.changeField(null);
        for (self.parked[0..self.parked_count]) |*held| {
            if (held.field == field) held.field = null;
        }
    }

    /// Gives the keys to a view that reads them itself (a terminal) in
    /// place of a text field: the focused field, if any, loses the focus.
    ///
    /// - `self`: the focus.
    /// - `key_responder`: what takes the keys.
    pub fn setResponder(self: *Self, key_responder: mod.KeyResponder) void {
        if (self.focused_field) |previous| previous.focused = false;
        self.changeField(null);
        self.leaveView();
        self.focused_responder = key_responder;
    }

    /// The view taking the keys in place of a field, if any.
    ///
    /// - `self`: the focus.
    /// - Returns: the responder, or null.
    pub fn responder(self: *const Self) ?mod.KeyResponder {
        return self.focused_responder;
    }

    /// Reports whether the view with state `context` takes the keys now.
    ///
    /// - `self`: the focus.
    /// - `context`: the responder's state.
    /// - Returns: true when it does.
    pub fn holdsResponder(self: *const Self, context: *const anyopaque) bool {
        const held = self.focused_responder orelse return false;
        return held.context == context;
    }

    /// Drops every reference to the responder over `context`, here and in
    /// parked windows: its state is going away.
    ///
    /// - `self`: the focus.
    /// - `context`: the responder's state.
    pub fn forgetResponder(self: *Self, context: *const anyopaque) void {
        if (self.holdsResponder(context)) self.focused_responder = null;
        for (self.parked[0..self.parked_count]) |*held| {
            if (held.responder) |parked_responder| if (parked_responder.context == context) {
                held.responder = null;
            };
        }
    }

    /// Keeps the focus for `window` while another window takes the
    /// keyboard, then clears it: the loop calls it as the keyboard leaves
    /// that window. A window already parked is parked again; with
    /// `max_parked` windows held the oldest is dropped.
    ///
    /// - `self`: the focus.
    /// - `window`: the window losing the keyboard (`BuildScope.window`, 0 for the main window).
    pub fn park(self: *Self, window: u32) void {
        self.dropParked(window);
        if (self.focused_field != null or self.focused_responder != null or self.focused_view != null) {
            if (self.parked_count == max_parked) {
                std.mem.copyForwards(ParkedFocus, self.parked[0 .. max_parked - 1], self.parked[1..max_parked]);
                self.parked_count -= 1;
            }
            self.parked[self.parked_count] = .{ .window = window, .field = self.focused_field, .responder = self.focused_responder, .view = self.focused_view };
            self.parked_count += 1;
        }
        self.clear();
    }

    /// Gives `window` back the focus it had when parked, replacing the
    /// current one: the loop calls it as the keyboard comes back to it.
    ///
    /// - `self`: the focus.
    /// - `window`: the window gaining the keyboard.
    pub fn unpark(self: *Self, window: u32) void {
        self.front_window = window;
        const held = for (self.parked[0..self.parked_count], 0..) |entry, index| {
            if (entry.window == window) break index;
        } else {
            self.clear();
            return;
        };
        const entry = self.parked[held];
        self.dropParked(window);
        self.clear();
        if (entry.field) |field| self.set(field);
        if (entry.responder) |parked_responder| self.setResponder(parked_responder);
        if (entry.view) |view| self.focused_view = view;
    }

    /// The focusable view taking the keys in place of a field, if any.
    ///
    /// - `self`: the focus.
    /// - Returns: the view, or null.
    pub fn focusedView(self: *const Self) ?FocusedView {
        return self.focused_view;
    }

    /// Reports whether the view `id` drawn in `window` has the focus.
    ///
    /// - `self`: the focus.
    /// - `id`: the view's region's `id`.
    /// - `window`: its window.
    /// - Returns: true when it does.
    pub fn isFocusedView(self: *const Self, id: u64, window: u32) bool {
        const view = self.focused_view orelse return false;
        return view.id == id and view.window == window;
    }

    /// Reports whether the view identified by `state`'s address has the
    /// focus in the window being built: a list asks it of its own state
    /// (`VirtualList` of its `ScrollState`, `Table` of its `TableState`) to
    /// draw its selection in the active color.
    ///
    /// - `self`: the focus.
    /// - `state`: the view's app-owned state.
    /// - Returns: true when it does.
    pub fn holdsView(self: *const Self, state: *const anyopaque) bool {
        return self.isFocusedView(@intFromPtr(state), views.BuildScope.shared().window);
    }

    /// Gives the focus to a frame's view, the field, view or responder
    /// that had it losing it.
    ///
    /// - `self`: the focus.
    /// - `region`: the view, as its window's latest frame drew it.
    /// - `by_keyboard`: whether Tab or ⇧Tab gave it, rather than a press or `.focused`.
    pub fn focusView(self: *Self, region: mod.FocusRegion, by_keyboard: bool) void {
        if (self.focused_field) |previous| previous.focused = false;
        self.changeField(null);
        self.focused_responder = null;
        if (self.focused_view) |view| if (view.id != region.id or view.window != region.window) self.leaveView();
        self.focused_view = .{ .id = region.id, .window = region.window, .by_keyboard = by_keyboard };
    }

    /// A left press at `point`: the field, view or responder that had the
    /// keyboard loses it, and the innermost view under the point that a
    /// press focuses (focusable, enabled, `FocusInteractions.takesPress`,
    /// not under an overlay's scrim) takes it. A tap then may focus a field
    /// instead. The event loop calls it as the button goes down, before the tap.
    ///
    /// - `self`: the focus.
    /// - `hits`: the window's latest frame's hit regions, for its overlays' scrims.
    /// - `regions`: its focus regions, a parent before what it holds.
    /// - `point`: where the press landed, in the window's points.
    pub fn press(self: *Self, hits: []const mod.HitRegion, regions: []const mod.FocusRegion, point: renderer.Point) void {
        self.clear();
        const start = Self.scrimEnd(hits);
        var index = regions.len;
        while (index > 0) {
            index -= 1;
            const region = regions[index];
            if (!region.focusable or region.disabled or !region.interactions.takesPress() or region.hit_mark < start) continue;
            if (region.rect.contains(point)) return self.focusView(region, false);
        }
    }

    /// Gives a key to the focused view and, while each leaves it, to the
    /// views around it in turn (the focus chain, `FocusRegion.hear`). A
    /// focused view its window's latest frame did not draw loses the focus,
    /// so a view no longer shown never takes a key; one under an overlay's
    /// scrim (a sheet, an alert) keeps it but hears nothing until the
    /// overlay goes.
    ///
    /// - `self`: the focus.
    /// - `hits`: the window's latest frame's hit regions, for its overlays' scrims.
    /// - `regions`: its focus regions.
    /// - `key`: the key.
    /// - Returns: whether a view took it.
    pub fn dispatchKey(self: *Self, hits: []const mod.HitRegion, regions: []const mod.FocusRegion, key: mod.Key) bool {
        const view = self.focused_view orelse return false;
        var at = mod.FocusRegion.find(regions, view.id, view.window) orelse {
            self.focused_view = null;
            return false;
        };
        if (regions[at].hit_mark < Self.scrimEnd(hits)) return false;
        // At most one step per region: a parent found later in the list (one
        // not drawn this frame sharing an id) can never walk a cycle.
        var steps: usize = 0;
        while (steps < regions.len) : (steps += 1) {
            const region = regions[at];
            if (!region.disabled and region.hear(key)) return true;
            const parent = region.parent orelse return false;
            at = mod.FocusRegion.find(regions, parent, region.window) orelse return false;
        }
        return false;
    }

    /// Keeps a view's `.focused` binding and the focus level as a frame
    /// draws the view: a change the app made to the binding since the last
    /// frame moves the focus (true gives the view the focus, false takes it
    /// away), and otherwise the binding is set to whether the view has the
    /// focus. A view the frame before did not draw (a menu reopened, a pane
    /// shown again) reads as new: a binding true then gives it the focus.
    /// The painter calls it for each region with a binding.
    ///
    /// - `self`: the focus.
    /// - `region`: the view, as this frame draws it.
    pub fn keepBinding(self: *Self, region: mod.FocusRegion) void {
        const binding = region.binding orelse return;
        const value = binding.get();
        // A window behind another keeps its bindings against its parked focus.
        if (region.window != self.front_window) return self.keepParkedBinding(region, binding, value);
        const has = self.isFocusedView(region.id, region.window);
        const frame = views.BuildScope.shared().stamp().number;
        const known = self.seenIndex(region.id, region.window);
        // Seen only in an older frame: the view went away and is back, so its binding is read afresh,
        // unless the focus was moved elsewhere meanwhile: then the binding gives way.
        const seen = if (known) |index| (if (self.seen.items[index].frame +% 1 >= frame) index else null) else null;
        const gave_way = seen == null and known != null and self.seen.items[known.?].left;
        const changed_by_app = if (gave_way) false else if (seen) |index| self.seen.items[index].value != value else value;
        if (changed_by_app) {
            if (value and !has and region.focusable and !region.disabled) self.focusView(region, false);
            if (!value and has) self.focused_view = null;
        } else if (value != has) binding.set(has);
        self.noteSeen(region.id, region.window, binding.get(), frame);
    }

    /// Forgets what a closed window had focused, and what its views'
    /// `.focused` bindings read.
    ///
    /// - `self`: the focus.
    /// - `window`: the window's number.
    pub fn forgetWindow(self: *Self, window: u32) void {
        self.dropParked(window);
        var kept: usize = 0;
        for (self.seen.items) |entry| {
            if (entry.window == window) continue;
            self.seen.items[kept] = entry;
            kept += 1;
        }
        self.seen.shrinkRetainingCapacity(kept);
    }

    /// Submits the focused text field: fires its `.onSubmit` callback if it has
    /// one. A no-op when nothing is focused or no callback was set. The app
    /// calls this on Enter.
    ///
    /// - `self`: the focus.
    pub fn submit(self: *const Self) void {
        if (self.focused_field) |field| {
            if (field.on_submit) |callback| callback.call();
        }
    }

    /// Moves the focus to the next text field or focusable view, or the
    /// previous one, wrapping, as Tab and ⇧Tab do in SwiftUI on macOS with
    /// keyboard navigation on: in reading order by where they sit, top to
    /// bottom and, along a row, leading to trailing. A field's text is
    /// selected, so typing replaces it; a view is focused from the keyboard
    /// (`FocusedView.by_keyboard`). A `TextEditor` takes Tab itself, to
    /// indent. Only what was drawn after the last overlay's scrim takes
    /// part when one is up, so a sheet's or an alert's fields and views
    /// cycle among themselves and never reach the window under it. With
    /// nothing focused, Tab goes to the first and ⇧Tab to the last.
    ///
    /// - `self`: the focus.
    /// - `hits`: the frame's hit regions, in drawing order.
    /// - `regions`: the frame's focus regions.
    /// - `backward`: ⇧Tab: the previous rather than the next.
    /// - Returns: true when one took the focus; false with none to take it.
    pub fn advance(self: *Self, hits: []const mod.HitRegion, regions: []const mod.FocusRegion, backward: bool) bool {
        // A scrim covers everything drawn before it.
        const start = Self.scrimEnd(hits);
        // Every field and focusable view drawn takes a place: as many as the frame has.
        const places_buffer = std.heap.page_allocator.alloc(FocusPlace, hits.len - start + regions.len) catch |err| {
            log.warn("focus not moved: {s}", .{@errorName(err)});
            return false;
        };
        defer std.heap.page_allocator.free(places_buffer);
        var count: usize = 0;
        for (hits[start..]) |region| {
            if (region.disabled) continue;
            // A secure field's region focuses it; another field's places its caret too.
            const field = switch (region.action) {
                .focus => |field| field,
                .textClick => |click| click.state,
                else => continue,
            };
            // A field with two regions takes one place, its first.
            if (Self.fieldPlace(places_buffer[0..count], field) != null) continue;
            places_buffer[count] = .{ .field = field, .rect = region.rect };
            count += 1;
        }
        for (regions, 0..) |region, index| {
            if (!region.focusable or region.disabled or region.hit_mark < start) continue;
            // Clipped away: out of sight, out of the loop.
            if (!(region.rect.width > 0 and region.rect.height > 0)) continue;
            places_buffer[count] = .{ .region = index, .rect = region.rect };
            count += 1;
        }
        if (count == 0) return false;
        const places = places_buffer[0..count];
        // Few places, and a row test that is not quite an order: insertion sort keeps it sane.
        std.sort.insertion(FocusPlace, places, {}, FocusPlace.readsBefore);
        const at = if (self.focused_field) |current| Self.fieldPlace(places, current) else self.viewPlace(places, regions);
        const next = if (at) |index|
            (if (backward) (index + count - 1) % count else (index + 1) % count)
        else if (backward) count - 1 else 0;
        if (places[next].field) |field| {
            self.set(field);
            field.selectAll();
        } else self.focusView(regions[places[next].region.?], true);
        return true;
    }

    /// Sets the caret's blink phase.
    ///
    /// - `self`: the focus.
    /// - `on`: whether the caret shows.
    pub fn setCaretVisible(self: *Self, on: bool) void {
        self.caret_on = on;
    }

    /// Whether the caret shows this frame.
    ///
    /// - `self`: the focus.
    /// - Returns: the blink phase.
    pub fn caretVisible(self: *const Self) bool {
        return self.caret_on;
    }

    /// Keeps a `.focused` binding level in a window behind another: true
    /// gives the view that window's parked focus (taken back as the window
    /// comes forward), and the binding reads whether the parked focus is it.
    ///
    /// - `self`: the focus.
    /// - `region`: the view, as its window's frame draws it.
    /// - `binding`: its binding.
    /// - `value`: what the binding reads.
    fn keepParkedBinding(self: *Self, region: mod.FocusRegion, binding: renderer.Binding(bool), value: bool) void {
        const frame = views.BuildScope.shared().stamp().number;
        const held = self.parkedIndex(region.window);
        const has = if (held) |index| (if (self.parked[index].view) |view| view.id == region.id else false) else false;
        const seen = self.seenIndex(region.id, region.window);
        const changed_by_app = if (seen) |index| self.seen.items[index].value != value else value;
        if (changed_by_app and value and !has and region.focusable and !region.disabled) {
            self.dropParked(region.window);
            if (self.parked_count < max_parked) {
                self.parked[self.parked_count] = .{ .window = region.window, .view = .{ .id = region.id, .window = region.window } };
                self.parked_count += 1;
            }
        } else if (changed_by_app and !value and has) {
            self.parked[held.?].view = null;
        } else if (value != has) binding.set(has);
        self.noteSeen(region.id, region.window, binding.get(), frame);
    }

    /// Removes a window's parked focus, if any.
    ///
    /// - `self`: the focus.
    /// - `window`: the window's number.
    fn dropParked(self: *Self, window: u32) void {
        var kept: usize = 0;
        for (self.parked[0..self.parked_count]) |entry| {
            if (entry.window == window) continue;
            self.parked[kept] = entry;
            kept += 1;
        }
        self.parked_count = kept;
    }

    /// Where the last overlay's scrim ends among a frame's hit regions:
    /// what was drawn before it is covered.
    ///
    /// - `hits`: the frame's hit regions, in drawing order.
    /// - Returns: the index past the last scrim, 0 with none.
    fn scrimEnd(hits: []const mod.HitRegion) usize {
        var end: usize = 0;
        for (hits, 0..) |region, index| {
            if (region.action == .dismiss) end = index + 1;
        }
        return end;
    }

    /// Where a field is among places, if it is there.
    ///
    /// - `places`: the places.
    /// - `field`: the field.
    /// - Returns: its index, or null.
    fn fieldPlace(places: []const FocusPlace, field: *const views.TextFieldState) ?usize {
        for (places, 0..) |place, index| {
            if (place.field == field) return index;
        }
        return null;
    }

    /// Where the focused view is among places, if it is there.
    ///
    /// - `self`: the focus.
    /// - `places`: the places.
    /// - `regions`: the frame's focus regions the places index.
    /// - Returns: its index, or null.
    fn viewPlace(self: *const Self, places: []const FocusPlace, regions: []const mod.FocusRegion) ?usize {
        const view = self.focused_view orelse return null;
        for (places, 0..) |place, index| {
            const region = regions[place.region orelse continue];
            if (region.id == view.id and region.window == view.window) return index;
        }
        return null;
    }

    /// Where a binding's last value is kept, if it is.
    ///
    /// - `self`: the focus.
    /// - `id`: the view's `id`.
    /// - `window`: its window.
    /// - Returns: its index into `seen`, or null.
    fn seenIndex(self: *const Self, id: u64, window: u32) ?usize {
        for (self.seen.items, 0..) |entry, index| {
            if (entry.id == id and entry.window == window) return index;
        }
        return null;
    }

    /// Where a window's parked focus is kept, if it is.
    ///
    /// - `self`: the focus.
    /// - `window`: the window.
    /// - Returns: its index into `parked`, or null.
    fn parkedIndex(self: *const Self, window: u32) ?usize {
        for (self.parked[0..self.parked_count], 0..) |entry, index| {
            if (entry.window == window) return index;
        }
        return null;
    }

    /// Sets the focused field, counting the change (`field_changes`) when it is another.
    ///
    /// - `self`: the focus.
    /// - `field`: the field, or null for none.
    fn changeField(self: *Self, field: ?*views.TextFieldState) void {
        if (self.focused_field != field) self.field_changes +%= 1;
        self.focused_field = field;
    }

    /// The focused view loses the focus to something else: its binding
    /// gives way if it is drawn again only after a frame without it.
    ///
    /// - `self`: the focus.
    fn leaveView(self: *Self) void {
        const view = self.focused_view orelse return;
        if (self.seenIndex(view.id, view.window)) |index| self.seen.items[index].left = true;
        self.focused_view = null;
    }

    /// Remembers what a view's binding read as a frame drew it. Past
    /// `seen_prune_at` entries, those of `window` its last two frames did not
    /// draw are let go first (they read as new when drawn again anyway),
    /// unless the focus left them, which they must still hear.
    ///
    /// - `self`: the focus.
    /// - `id`: the view's `id`.
    /// - `window`: its window.
    /// - `value`: what the binding reads now.
    /// - `frame`: the frame drawing the view.
    fn noteSeen(self: *Self, id: u64, window: u32, value: bool, frame: u64) void {
        if (self.seenIndex(id, window)) |index| {
            self.seen.items[index] = .{ .id = id, .window = window, .value = value, .frame = frame };
            return;
        }
        if (self.seen.items.len >= seen_prune_at) {
            var kept: usize = 0;
            for (self.seen.items) |entry| {
                // One the focus left is kept for a while (a scroll away and back), not for good.
                const age = frame -% entry.frame;
                const stale = entry.window == window and age > 1 and (!entry.left or age > left_kept_frames);
                if (stale) continue;
                self.seen.items[kept] = entry;
                kept += 1;
            }
            self.seen.shrinkRetainingCapacity(kept);
        }
        // The process's allocator, as `BuildScope`'s window frame counts: kept across frames.
        self.seen.append(std.heap.page_allocator, .{ .id = id, .window = window, .value = value, .frame = frame }) catch |err| {
            log.warn("focus binding not remembered: {s}", .{@errorName(err)});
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

test "focus: Tab follows reading order within a sheet, never the window under its scrim" {
    var behind = views.TextFieldState.init(std.testing.allocator);
    defer behind.deinit();
    var name = views.TextFieldState.init(std.testing.allocator);
    defer name.deinit();
    var city = views.TextFieldState.init(std.testing.allocator);
    defer city.deinit();
    var zip = views.TextFieldState.init(std.testing.allocator);
    defer zip.deinit();
    try zip.setText("old");
    var shown = renderer.State(bool).init(std.testing.allocator, true);
    defer shown.deinit();
    // Drawn out of order: the second row's trailing field first, then the top row's, then the second row's leading one.
    const regions = [_]mod.HitRegion{
        .{ .rect = .{ .x = 0, .y = 0, .width = 100, .height = 20 }, .action = .{ .focus = &behind }, .disabled = false },
        .{ .rect = .{ .x = 0, .y = 0, .width = 400, .height = 400 }, .action = .{ .dismiss = shown.binding() }, .disabled = false },
        .{ .rect = .{ .x = 160, .y = 40, .width = 80, .height = 20 }, .action = .{ .focus = &zip }, .disabled = false },
        .{ .rect = .{ .x = 10, .y = 10, .width = 230, .height = 20 }, .action = .{ .focus = &name }, .disabled = false },
        .{ .rect = .{ .x = 10, .y = 41, .width = 140, .height = 20 }, .action = .{ .focus = &city }, .disabled = false },
    };
    const focus = Focus.shared();
    defer focus.clear();
    // Nothing focused: the first in reading order.
    try std.testing.expect(focus.advance(&regions, &.{}, false));
    try std.testing.expectEqual(&name, focus.focused().?);
    try std.testing.expect(focus.advance(&regions, &.{}, false));
    try std.testing.expectEqual(&city, focus.focused().?);
    try std.testing.expect(focus.advance(&regions, &.{}, false));
    try std.testing.expectEqual(&zip, focus.focused().?);
    // Its text is selected, so typing replaces it.
    try std.testing.expect(zip.hasSelection());
    // On past the last: back to the sheet's first, not the field behind it; ⇧Tab goes back.
    try std.testing.expect(focus.advance(&regions, &.{}, false));
    try std.testing.expectEqual(&name, focus.focused().?);
    try std.testing.expect(focus.advance(&regions, &.{}, true));
    try std.testing.expectEqual(&zip, focus.focused().?);
    try std.testing.expect(!name.focused);
}

test "focus: a responder takes the keys in place of a field, and each window keeps its own focus" {
    const Probe = struct {
        const Self = @This();

        /// How many keys and texts it took.
        taken: u32 = 0,

        /// Takes every key.
        ///
        /// - `self`: the probe.
        /// - `keycode`: the key's `SDL_Keycode`.
        /// - `modifiers`: its `SDL_Keymod` mask.
        /// - Returns: true.
        fn key(self: *Self, keycode: u32, modifiers: u16) bool {
            _ = keycode;
            _ = modifiers;
            self.taken += 1;
            return true;
        }

        /// Takes all typing.
        ///
        /// - `self`: the probe.
        /// - `typed`: the text.
        /// - Returns: true.
        fn text(self: *Self, typed: []const u8) bool {
            _ = typed;
            self.taken += 1;
            return true;
        }
    };
    var name = views.TextFieldState.init(std.testing.allocator);
    defer name.deinit();
    var probe: Probe = .{};
    const focus = Focus.shared();
    defer focus.clear();

    focus.set(&name);
    focus.setResponder(mod.KeyResponder.init(Probe, &probe, Probe.key, Probe.text));
    try std.testing.expect(!name.focused and focus.focused() == null);
    try std.testing.expect(focus.holdsResponder(&probe));
    try std.testing.expect(focus.responder().?.keyDown('x', 0));
    // A field taking the focus takes it from the responder.
    focus.set(&name);
    try std.testing.expect(focus.responder() == null and name.focused);

    // The main window's field waits while window 3 has its responder.
    focus.park(0);
    try std.testing.expect(!name.focused and focus.focused() == null);
    focus.unpark(3);
    focus.setResponder(mod.KeyResponder.init(Probe, &probe, Probe.key, Probe.text));
    focus.park(3);
    focus.unpark(0);
    try std.testing.expectEqual(&name, focus.focused().?);
    focus.park(0);
    focus.unpark(3);
    try std.testing.expect(focus.holdsResponder(&probe));
    // A responder going away is forgotten wherever it is held.
    focus.park(3);
    focus.forgetResponder(&probe);
    focus.unpark(3);
    try std.testing.expect(focus.responder() == null);
    // So is a closed window's focus.
    focus.forgetWindow(0);
    focus.unpark(0);
    try std.testing.expect(focus.focused() == null);
}

test "focus: the field changes count each new field, and a freed field's address reused reads as a change" {
    var focus = Focus{};
    var first = views.TextFieldState.init(std.testing.allocator);
    defer first.deinit();
    var second = views.TextFieldState.init(std.testing.allocator);
    defer second.deinit();

    focus.set(&first);
    const after_first = focus.fieldChanges();
    focus.set(&first);
    try std.testing.expectEqual(after_first, focus.fieldChanges());
    focus.set(&second);
    try std.testing.expect(focus.fieldChanges() != after_first);

    // The focused field forgotten (freed), then the same address focused again:
    // equal pointers, but the count tells them apart.
    const before_forget = focus.fieldChanges();
    focus.forget(&second);
    focus.set(&second);
    try std.testing.expect(focus.fieldChanges() != before_forget);
    try std.testing.expectEqual(@as(?*views.TextFieldState, &second), focus.focused());
}
