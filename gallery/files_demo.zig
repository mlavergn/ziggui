//! The Files section (`FilesDemo`): a `FileBrowser` over the fixture folder and the system's
//! open and save panels, with the state they bind to.

const std = @import("std");
const log = std.log.scoped(.ziggui_gallery_files_demo);
const gallery = @import("module.zig");
const ziggui = @import("ziggui");

/// The Files section: a `FileBrowser` over the fixture folder and the
/// system's open and save panels, with the state they bind to.
pub const FilesDemo = struct {
    const Self = @This();

    /// Allocates the state the panels bind to.
    allocator: std.mem.Allocator,

    /// Whether the Files section's path bar turns into its field as the panel
    /// next builds (`--path-entry`): after the first frame's section change,
    /// which drops the keyboard.
    path_entry_on_show: bool = false,

    /// The Files section's folder: `fixtures/file_browser` at start.
    files: ziggui.FileBrowserState,

    /// Whether the Files section shows only text files (`FileBrowserState.shows_file`).
    text_only: ziggui.State(bool),

    /// The window the Files section's Open and Save buttons show the
    /// system's panels over; `main.zig` fills it, and headless it stays empty.
    platform: gallery.Platform = .{},

    /// Where the dialog on show started, held until its outcome is taken (SDL
    /// may read it until then); null with none on show.
    dialog_location: ?[:0]u8 = null,

    /// What the last dialog left, in words; null before one finished.
    dialog_said: ?[]u8 = null,

    /// Constructs the section's state, the fixture folder listed.
    ///
    /// - `allocator`: allocator for the state; must outlive the demo.
    /// - Returns: the demo; propagates allocation failure.
    pub fn init(allocator: std.mem.Allocator) !Self {
        log.debug("{s}:{d} :: {s}", .{ @src().file, @src().line, @src().fn_name });

        var self = Self{
            .allocator = allocator,
            // The gallery has no `Io` of its own to hand down; the global one
            // cannot run work concurrently, so the fixture folder is listed in
            // place and shows in the first frame of a screenshot.
            .files = ziggui.FileBrowserState.init(allocator, std.Io.Threaded.global_single_threaded.io()),
            .text_only = ziggui.State(bool).init(allocator, false),
        };
        errdefer self.deinit();
        try self.files.open(gallery.fixtures_path);
        return self;
    }

    /// Releases the section's state and what its dialogs left.
    ///
    /// - `self`: the files demo to tear down.
    pub fn deinit(self: *Self) void {
        if (self.dialog_said) |said| self.allocator.free(said);
        if (self.dialog_location) |location| self.allocator.free(location);
        self.text_only.deinit();
        self.files.deinit();
    }

    /// The Files section: a `FileBrowser` over the fixture folder with a
    /// text-files-only filter, what it would pick, and the system's open and
    /// save panels (`FileDialog`) started in the folder on show.
    ///
    /// - `self`: the files demo.
    /// - `theme`: the theme this frame draws with.
    /// - Returns: the panel's view.
    pub fn filesPanel(self: *Self, theme: ziggui.Theme) ziggui.View {
        const allocator = ziggui.BuildScope.shared().allocator();
        const secondary = ziggui.BuildScope.shared().tokens().secondary_label;
        self.files.shows_file = if (self.text_only.get()) Self.isText else null;
        if (self.path_entry_on_show) {
            self.path_entry_on_show = false;
            self.files.beginPathEntry() catch @panic("oom");
        }
        const said = if (self.files.pickAlloc(allocator) catch @panic("oom")) |pick|
            allocator.print("Picks the {s} {s}", .{ if (pick.kind == .directory) "folder" else "file", pick.path }) catch @panic("oom")
        else
            "Picks nothing: the selection does not show (hidden, or filtered out).";
        return ziggui.VStack(.{
            gallery.Card.view(theme, "FileBrowser: a tap selects and gives it the arrow keys, a double-click or Return opens a folder", "ziggui.FileBrowser · FileBrowserState.shows_file", ziggui.VStack(.{
                ziggui.FileBrowser(&self.files).frameHeight(200),
                ziggui.Toggle("Only .txt and .md files (folders always show)", self.text_only.binding()).toggleStyle(.checkbox),
            }).spacing(10).alignment(.leading)),
            ziggui.Text(said).foregroundStyle(secondary).truncated().frameMaxWidth().frameAlign(.leading),
            gallery.Card.view(theme, "FileDialog: the system's open and save panels, started in the folder on show", "ziggui.FileDialog.open · .saveFile · .resultsPublisher · View.onReceive", ziggui.VStack(.{
                ziggui.HStack(.{
                    ziggui.Button("Open File…", ziggui.Callback.attempt(Self, self, Self.openFile, "open panel not shown")),
                    ziggui.Button("Save As…", ziggui.Callback.attempt(Self, self, Self.saveFile, "save panel not shown")),
                    ziggui.Spacer(),
                }).spacing(10),
                ziggui.Text(self.dialog_said orelse "No panel shown yet.").foregroundStyle(secondary).truncated().frameMaxWidth().frameAlign(.leading),
            }).spacing(10).alignment(.leading)).onReceive(ziggui.FileDialog.shared().resultsPublisher(), .{ .context = @as(?*anyopaque, self), .function = Self.receiveDialog }),
        }).spacing(16);
    }

    /// Whether the Files section's filter shows a file: a `.txt` or `.md` one.
    ///
    /// - `name`: the file's name.
    /// - Returns: true for a text file.
    fn isText(name: []const u8) bool {
        return std.mem.endsWith(u8, name, ".txt") or std.mem.endsWith(u8, name, ".md");
    }

    /// Shows the system's open-file panel in the folder on show.
    ///
    /// - `self`: the files demo.
    /// - Returns: nothing; propagates allocation failure.
    fn openFile(self: *Self) std.mem.Allocator.Error!void {
        const location = try self.allocator.dupeSentinel(u8, self.files.path.items, 0);
        try self.showDialog(location, self.platform.openFile(location));
    }

    /// Shows the system's save panel in the folder on show, its name "Untitled.txt".
    ///
    /// - `self`: the files demo.
    /// - Returns: nothing; propagates allocation failure.
    fn saveFile(self: *Self) std.mem.Allocator.Error!void {
        const location = try std.Io.Dir.path.joinZ(self.allocator, &.{ self.files.path.items, "Untitled.txt" });
        try self.showDialog(location, self.platform.saveFile(location));
    }

    /// Keeps a shown dialog's starting place until its outcome is taken, or
    /// says why none showed.
    ///
    /// - `self`: the files demo.
    /// - `location`: where it was asked to start, owned by `self.allocator`.
    /// - `shown`: whether the platform showed it.
    /// - Returns: nothing; propagates allocation failure.
    fn showDialog(self: *Self, location: [:0]u8, shown: bool) std.mem.Allocator.Error!void {
        if (!shown) {
            self.allocator.free(location);
            try self.say(if (self.dialog_location == null) "No window to show a panel over." else "A panel is already up.");
            return;
        }
        self.dialog_location = location;
    }

    /// A finished dialog's outcome, as `FileDialog.resultsPublisher()` sends
    /// it on the UI thread (`.onReceive` on the card).
    ///
    /// - `context`: the files demo.
    /// - `result`: the outcome; its path borrowed for the call.
    fn receiveDialog(context: ?*anyopaque, result: ziggui.FileDialogResult) void {
        const self: *Self = @ptrCast(@alignCast(context.?));
        self.takeDialog(result) catch @panic("oom");
    }

    /// Takes a finished dialog's outcome into `dialog_said`, and lets its
    /// starting place go.
    ///
    /// - `self`: the files demo.
    /// - `result`: the outcome; its path borrowed for the call.
    /// - Returns: nothing; propagates allocation failure.
    fn takeDialog(self: *Self, result: ziggui.FileDialogResult) std.mem.Allocator.Error!void {
        switch (result) {
            .canceled => try self.say("Cancelled."),
            .picked => |path| {
                const words = try self.allocator.print("Picked {s}", .{path});
                defer self.allocator.free(words);
                try self.say(words);
            },
        }
        if (self.dialog_location) |location| self.allocator.free(location);
        self.dialog_location = null;
    }

    /// Replaces what the Files section says about its dialogs.
    ///
    /// - `self`: the files demo.
    /// - `words`: the new words, copied.
    /// - Returns: nothing; propagates allocation failure.
    fn say(self: *Self, words: []const u8) std.mem.Allocator.Error!void {
        const copy = try self.allocator.dupe(u8, words);
        if (self.dialog_said) |said| self.allocator.free(said);
        self.dialog_said = copy;
    }
};

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    std.testing.refAllDecls(FilesDemo);
}

test "the File Browser panel opens the fixture folder, listed at once" {
    var files_demo = try FilesDemo.init(std.testing.allocator);
    defer files_demo.deinit();
    try std.testing.expect(!files_demo.files.loading());
    try std.testing.expect(files_demo.files.failure == null);
    try std.testing.expect(std.mem.endsWith(u8, files_demo.files.path.items, "file_browser"));
    // Folders first, by name; the hidden `.settings` listed but not shown.
    try std.testing.expectEqualStrings("Documents", files_demo.files.nodes[0].name);
    try std.testing.expectEqualStrings("Photos", files_demo.files.nodes[1].name);
    try std.testing.expectEqualStrings("Projects", files_demo.files.nodes[2].name);
    try std.testing.expectEqualStrings(".settings", files_demo.files.nodes[3].name);
    try std.testing.expect(!files_demo.files.shows(files_demo.files.nodes[3]));
}

test "the File Browser panel's filter keeps folders and text files, and its panels say what they left" {
    const Probe = struct {
        const Self = @This();

        /// Whether the last panel was asked to start at the name "Untitled.txt".
        var asked_untitled = false;

        /// Shows a panel: notes whether it starts at "Untitled.txt".
        ///
        /// - `location`: where it starts.
        /// - Returns: true.
        fn show(location: [:0]const u8) bool {
            Self.asked_untitled = std.mem.endsWith(u8, location, "Untitled.txt");
            return true;
        }
    };
    var files_demo = try FilesDemo.init(std.testing.allocator);
    defer files_demo.deinit();
    const window = try ziggui.TestWindow.create(std.testing.allocator);
    defer window.destroy();

    // Headless, the buttons show nothing and say so.
    try files_demo.openFile();
    try std.testing.expectEqualStrings("No window to show a panel over.", files_demo.dialog_said.?);
    try std.testing.expect(files_demo.dialog_location == null);

    files_demo.text_only.set(true);
    window.begin(ziggui.MacosTheme.light);
    _ = files_demo.filesPanel(ziggui.MacosTheme.light);
    window.end();
    for (files_demo.files.nodes) |node| {
        const shown = (node.kind == .directory and !node.hidden) or std.mem.eql(u8, node.name, "readme.txt");
        try std.testing.expectEqual(shown, files_demo.files.shows(node));
    }

    // A panel starts in the folder on show and keeps that place until its
    // outcome arrives, which the card hears through `.onReceive`.
    const rx = ziggui.Rx.shared();
    try rx.start(std.testing.allocator, std.testing.io);
    defer rx.stop();
    defer ziggui.ReceiveTable.shared().clear();
    files_demo.platform = .{ .save_file_fn = Probe.show };
    try files_demo.saveFile();
    try std.testing.expect(Probe.asked_untitled);
    try std.testing.expect(files_demo.dialog_location != null);
    window.begin(ziggui.MacosTheme.light);
    _ = files_demo.filesPanel(ziggui.MacosTheme.light);
    window.end();
    ziggui.FileDialog.shared().finish("/tmp/notes.txt");
    // The outcome lands at one pass; the card hears it at the next.
    ziggui.Task.drain();
    ziggui.Task.drain();
    try std.testing.expectEqualStrings("Picked /tmp/notes.txt", files_demo.dialog_said.?);
    try std.testing.expect(files_demo.dialog_location == null);
}
