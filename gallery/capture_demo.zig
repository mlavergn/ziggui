//! The Media Video section's capture card (`CaptureDemo`).

const std = @import("std");
const log = std.log.scoped(.ziggui_gallery_capture_demo);
const gallery = @import("module.zig");
const ziggui = @import("ziggui");

/// The Media Video panel's capture card: the cameras and the iPhone and iPad
/// screens on USB, listed when asked (listing turns the screens on), one of
/// them shown live by a `CapturePreview` once started. Nothing is captured
/// until Start is pressed, so the gallery asks for camera access only then.
pub const CaptureDemo = struct {
    const Self = @This();

    /// The card's names, for its names line and the search index.
    pub const names = "ziggui.CapturePreview · ziggui.CaptureSession · ziggui.CaptureSource";

    /// Owns the session, the selection and the listed sources.
    allocator: std.mem.Allocator,
    /// The live capture.
    session: ziggui.CaptureSession,
    /// The source the picker chose, an index into `sources`.
    selected: ziggui.State(i64),
    /// The sources last listed, owned (`CaptureSource.free`).
    sources: []ziggui.CaptureSource = &.{},
    /// The sources' names, for the picker; their strings are `sources`'.
    titles: [][]const u8 = &.{},
    /// Whether the sources were listed yet.
    listed: bool = false,

    /// Constructs the card, idle, nothing listed.
    ///
    /// - `allocator`: allocator for the session and the lists; must outlive the card.
    /// - Returns: the card.
    pub fn init(allocator: std.mem.Allocator) Self {
        log.debug("{s}:{d} :: {s}", .{ @src().file, @src().line, @src().fn_name });
        const self = Self{
            .allocator = allocator,
            .session = ziggui.CaptureSession.init(allocator),
            .selected = ziggui.State(i64).init(allocator, 0),
        };
        return self;
    }

    /// Stops the capture and frees the lists.
    ///
    /// - `self`: the card.
    pub fn deinit(self: *Self) void {
        log.debug("{s}:{d} :: {s}", .{ @src().file, @src().line, @src().fn_name });
        self.session.deinit();
        self.selected.deinit();
        self.freeSources();
    }

    /// The card: the source picker and its buttons as its options, over the
    /// preview and what the session reports.
    ///
    /// - `self`: the card.
    /// - `theme`: the theme this frame draws with.
    /// - Returns: the card's view.
    pub fn card(self: *Self, theme: ziggui.Theme) ziggui.View {
        const running = self.session.sourceId() != null;
        const options = gallery.Card.options(.{
            ziggui.Button("List Sources", ziggui.Callback.init(Self, self, Self.listSources)).help("List the cameras and the iPhone and iPad screens on USB"),
            if (self.titles.len != 0) ziggui.Picker(self.selected.binding(), self.titles).pickerStyle(.menu).help("The source to show") else ziggui.Empty(),
            if (running)
                ziggui.Button("Stop", ziggui.Callback.init(Self, self, Self.stop)).help("Stop the capture")
            else
                ziggui.Button("Start", ziggui.Callback.init(Self, self, Self.start)).disabled(self.titles.len == 0).help("Show the chosen source live; macOS asks for camera access the first time"),
            ziggui.Toggle("Mute", self.mutedBinding()).toggleStyle(.checkbox).help("Mute the source's sound (a device screen's)"),
        });
        const content = ziggui.VStack(.{
            gallery.Card.sample(theme, "ziggui.CapturePreview", ziggui.CapturePreview(&self.session).cornerRadius(8).frameHeight(300)),
            ziggui.Text(self.describe()).foregroundStyle(ziggui.BuildScope.shared().tokens().secondary_label).truncated().frameMaxWidth().frameAlign(.leading),
        }).spacing(8);
        return gallery.Card.viewWith(theme, "CapturePreview: a camera's or an iPhone's screen, live, as QuickTime shows it", names, options, content);
    }

    /// Lists the sources again, screens included, keeping the chosen one
    /// chosen by its id wherever it now falls in the list (else the first).
    ///
    /// - `self`: the card.
    fn listSources(self: *Self) void {
        const sources = ziggui.CaptureSource.list(self.allocator, .{ .screens = true }) catch |err| {
            log.warn("cannot list capture sources [{t}]", .{err});
            return;
        };
        const titles = self.allocator.alloc([]const u8, sources.len) catch |err| {
            log.warn("cannot list capture sources [{t}]", .{err});
            ziggui.CaptureSource.free(self.allocator, sources);
            return;
        };
        for (sources, titles) |source, *title| title.* = source.name;
        const kept = Self.indexOf(sources, self.chosenId());
        self.freeSources();
        self.sources = sources;
        self.titles = titles;
        self.listed = true;
        self.selected.set(@intCast(kept orelse 0));
    }

    /// Starts the chosen source, with its sound.
    ///
    /// - `self`: the card.
    fn start(self: *Self) void {
        const index: usize = @intCast(self.selected.get());
        if (index >= self.sources.len) return;
        self.session.start(self.sources[index].id, .{ .audio = true }) catch |err| log.warn("cannot start the capture [{t}]", .{err});
    }

    /// Stops the capture.
    ///
    /// - `self`: the card.
    fn stop(self: *Self) void {
        self.session.stop();
    }

    /// The Mute toggle's binding to the session's sound.
    ///
    /// - `self`: the card, which outlives the frame.
    /// - Returns: the binding.
    fn mutedBinding(self: *Self) ziggui.Binding(bool) {
        return .{ .context = self, .get_fn = Self.isMuted, .set_fn = Self.setMuted };
    }

    /// Whether the sound is muted, for the toggle.
    ///
    /// - `context`: the card.
    /// - Returns: true while muted.
    fn isMuted(context: *anyopaque) bool {
        const self: *Self = @ptrCast(@alignCast(context));
        return self.session.isMuted();
    }

    /// Mutes or unmutes, from the toggle.
    ///
    /// - `context`: the card.
    /// - `muted`: whether it is muted.
    fn setMuted(context: *anyopaque, muted: bool) void {
        const self: *Self = @ptrCast(@alignCast(context));
        self.session.setMuted(muted);
    }

    /// What the session reports, for a person.
    ///
    /// - `self`: the card.
    /// - Returns: the line, static or in the build arena.
    fn describe(self: *const Self) []const u8 {
        const sample = self.session.sample;
        return switch (sample.state) {
            .idle => if (!self.listed) "List Sources finds the cameras and the iPhone and iPad screens on USB (a screen appears a moment after the first listing)." else if (self.sources.len == 0) "No sources: this runtime has no capture, or no camera is connected." else "Choose a source and press Start.",
            .starting => "Starting…",
            .running => ziggui.BuildScope.shared().allocator().print("Live, {d}×{d}", .{ sample.width, sample.height }) catch @panic("oom"),
            .interrupted => "Interrupted: the source was disconnected, or another app took it.",
            .failed => sample.failure,
            .permissionDenied => "Camera access is off for this app: System Settings › Privacy & Security › Camera.",
            .unsupported => "This runtime has no capture (headless, or not macOS).",
        };
    }

    /// Frees the listed sources and their titles.
    ///
    /// - `self`: the card.
    fn freeSources(self: *Self) void {
        ziggui.CaptureSource.free(self.allocator, self.sources);
        self.allocator.free(self.titles);
        self.sources = &.{};
        self.titles = &.{};
    }

    /// The id of the source the picker chose, while the list has it.
    ///
    /// - `self`: the card.
    /// - Returns: the id, borrowed from `sources`; null with none chosen.
    fn chosenId(self: *const Self) ?[]const u8 {
        const index = std.math.cast(usize, self.selected.get()) orelse return null;
        return if (index < self.sources.len) self.sources[index].id else null;
    }

    /// Where the source with `id` falls in `sources`.
    ///
    /// - `sources`: a listing.
    /// - `id`: the id to find, or null.
    /// - Returns: its index; null when `id` is null or not listed.
    fn indexOf(sources: []const ziggui.CaptureSource, id: ?[]const u8) ?usize {
        const wanted = id orelse return null;
        for (sources, 0..) |source, index| {
            if (std.mem.eql(u8, source.id, wanted)) return index;
        }
        return null;
    }
};

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
}

test "capture demo: a re-listing keeps the chosen source by its id" {
    const before = [_]ziggui.CaptureSource{ .{ .id = "a", .name = "Camera", .kind = .camera }, .{ .id = "b", .name = "iPhone", .kind = .screen } };
    const after = [_]ziggui.CaptureSource{ .{ .id = "c", .name = "iPad", .kind = .screen }, .{ .id = "b", .name = "iPhone", .kind = .screen } };
    try std.testing.expectEqual(@as(?usize, 1), CaptureDemo.indexOf(&after, before[1].id));
    try std.testing.expectEqual(@as(?usize, null), CaptureDemo.indexOf(&after, before[0].id));
    try std.testing.expectEqual(@as(?usize, null), CaptureDemo.indexOf(&after, null));
}

test "capture demo: lists nothing headless and starts nothing" {
    var demo = CaptureDemo.init(std.testing.allocator);
    defer demo.deinit();
    demo.listSources();
    try std.testing.expect(demo.listed);
    try std.testing.expectEqual(0, demo.sources.len);
    demo.start();
    try std.testing.expect(demo.session.sourceId() == null);
}
