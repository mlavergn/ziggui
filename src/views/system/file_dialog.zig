//! The system's open and save panels (NSOpenPanel / NSSavePanel, IFileDialog,
//! the XDG portal), through the installed `FileDialogBackend`. Asynchronous:
//! the panel runs alongside the loop and the backend reports its outcome
//! later, possibly on another thread (`finish` copies the path, publishes
//! it atomically and wakes the loop); the app takes it with `takeResult` from
//! its per-frame hook or body.
//! One panel at a time. With no backend (headless, in tests, unless a test
//! installs `TestFileDialog`) nothing is shown: opening returns false.
//!
//! Where a panel starts: `open` and `save` take a `directory`, always a
//! folder to open in. The older `openFile`, `openFolder` and `saveFile` take
//! SDL's `default_location`, where a trailing `/` decides: `/Applications/`
//! opens in Applications, `/Applications` opens `/` with Applications selected.

const std = @import("std");
const log = std.log.scoped(.ziggui_file_dialog);
const mod = @import("module.zig");
const events = @import("events");

/// What an open panel offers and where it starts (`FileDialog.open`).
pub const FileDialogOptions = struct {
    const Self = @This();

    /// The file filters by extension, possibly empty; used wherever `content_types` is not.
    filters: []const mod.FileFilter = &.{},
    /// macOS Uniform Type Identifiers the panel accepts ("com.apple.application-bundle" for apps, "public.image"); ignored elsewhere, where `filters` apply.
    content_types: []const []const u8 = &.{},
    /// The folder the panel opens in, with or without its trailing `/`; null for the platform's choice.
    directory: ?[]const u8 = null,
    /// The panel's title, or null for the platform's.
    title: ?[]const u8 = null,
    /// The accept button's label, or null for "Open".
    prompt: ?[]const u8 = null,
};

/// What a save panel offers and where it starts (`FileDialog.save`).
pub const FileSaveOptions = struct {
    const Self = @This();

    /// The file filters by extension, possibly empty.
    filters: []const mod.FileFilter = &.{},
    /// The folder the panel opens in, with or without its trailing `/`; null for the platform's choice.
    directory: ?[]const u8 = null,
    /// The name the panel's field starts with, or null for none.
    file_name: ?[]const u8 = null,
    /// The panel's title, or null for the platform's.
    title: ?[]const u8 = null,
    /// The accept button's label, or null for "Save".
    prompt: ?[]const u8 = null,
};

/// What a finished panel returned.
pub const FileDialogResult = union(enum) {
    const Self = @This();

    /// No panel finished since the last take (still open, or none shown).
    none,
    /// The user canceled (or the panel failed).
    canceled,
    /// The user picked a file; caller owns the path.
    picked: []u8,
};

/// The open panel and its pending result. One per process (`shared`).
pub const FileDialog = struct {
    const Self = @This();

    /// A panel is showing, its result not yet taken (UI thread only).
    showing: bool = false,

    /// The panel finished; set from the platform's thread by `finish`.
    done: std.atomic.Value(bool) = std.atomic.Value(bool).init(false),

    /// The picked path, copied whole from `path_allocator`; null when
    /// canceled. Guarded by `done`.
    path: ?[]u8 = null,

    /// Holds `path` between the platform's thread and `takeResult` on the UI
    /// thread, so it must be thread-safe.
    const path_allocator = std.heap.page_allocator;

    /// The process's dialog state.
    var shared_dialog: Self = .{};

    /// The backend panels are shown through, installed by the SDL runtime as
    /// its loop starts; null headless and in tests, unless a test installs one.
    var installed_backend: ?*const mod.FileDialogBackend = null;

    /// Installs the backend panels are shown through; the SDL runtime calls
    /// this as its loop starts and ends.
    ///
    /// - `backend`: the platform's panels; null for none.
    pub fn setBackend(backend: ?*const mod.FileDialogBackend) void {
        installed_backend = backend;
    }

    /// The process's dialog state.
    ///
    /// - Returns: the shared file dialog.
    pub fn shared() *Self {
        return &shared_dialog;
    }

    /// Shows the open panel for one file. A package type (an app bundle,
    /// `com.apple.application-bundle`) must be named in `content_types`: on
    /// macOS an extension filter (`app`) names a data type, which no package
    /// conforms to, so the panel greys every app out. Pass
    /// `.{ .content_types = &.{"com.apple.application-bundle"}, .directory = "/Applications" }`
    /// to pick an app (`filters` too, for the other platforms). Packages are
    /// picked whole, never opened as folders. Poll `takeResult` each frame for
    /// the outcome. Call from the UI thread.
    ///
    /// - `self`: the dialog state.
    /// - `options`: the filters, content types, folder, title and prompt; copied, so they need not outlive the call.
    /// - Returns: false if a panel is already up, or none could be shown (no backend).
    pub fn open(self: *Self, options: FileDialogOptions) bool {
        log.debug("{s}:{d} :: {s}", .{ @src().file, @src().line, @src().fn_name });
        return self.show(.{
            .kind = .openFile,
            .filters = options.filters,
            .content_types = options.content_types,
            .directory = options.directory,
            .title = options.title,
            .prompt = options.prompt,
        });
    }

    /// Shows the save panel; the OS asks before replacing a file. Poll
    /// `takeResult` each frame for the chosen path. Call from the UI thread.
    ///
    /// - `self`: the dialog state.
    /// - `options`: the filters, folder, starting name, title and prompt; copied, so they need not outlive the call.
    /// - Returns: false if a panel is already up, or none could be shown (no backend).
    pub fn save(self: *Self, options: FileSaveOptions) bool {
        log.debug("{s}:{d} :: {s}", .{ @src().file, @src().line, @src().fn_name });
        return self.show(.{
            .kind = .saveFile,
            .filters = options.filters,
            .directory = options.directory,
            .file_name = options.file_name,
            .title = options.title,
            .prompt = options.prompt,
        });
    }

    /// Shows the open panel for one file. `default_location` is read as SDL
    /// reads it: a folder only when it ends in `/` ("/Applications/");
    /// without one it names a file to select in its parent ("/Applications"
    /// opens `/`). `open` takes an unambiguous `directory`, and content types.
    /// Poll `takeResult` each frame for the outcome. Call from the UI thread.
    ///
    /// - `self`: the dialog state.
    /// - `filters`: the file filters, possibly empty; copied, so they need not outlive the call.
    /// - `default_location`: the folder ending in `/` to open in, or a file to select, or null.
    /// - Returns: false if a panel is already up, or none could be shown (no backend).
    pub fn openFile(self: *Self, filters: []const mod.FileFilter, default_location: ?[*:0]const u8) bool {
        log.debug("{s}:{d} :: {s}", .{ @src().file, @src().line, @src().fn_name });
        return self.show(.{ .kind = .openFile, .filters = filters, .default_location = Self.spanOf(default_location) });
    }

    /// Shows the open panel for one folder. `default_location` follows the
    /// trailing-`/` rule of `openFile`: "/Users/ada/" opens in ada's home,
    /// "/Users/ada" opens `/Users` with ada selected. Poll `takeResult` each
    /// frame for the chosen folder. Call from the UI thread.
    ///
    /// - `self`: the dialog state.
    /// - `default_location`: the folder ending in `/` to open in, or a folder to select, or null.
    /// - Returns: false if a panel is already up, or none could be shown (no backend).
    pub fn openFolder(self: *Self, default_location: ?[*:0]const u8) bool {
        log.debug("{s}:{d} :: {s}", .{ @src().file, @src().line, @src().fn_name });
        return self.show(.{ .kind = .openFolder, .default_location = Self.spanOf(default_location) });
    }

    /// Shows the save panel. `default_location` is a folder ending in `/`, or
    /// a path whose last part is the name the field starts with
    /// (`/Users/ada/Downloads/notes.txt`); `save` takes the two apart. The OS
    /// asks before replacing a file. Poll `takeResult` each frame for the
    /// chosen path. Call from the UI thread.
    ///
    /// - `self`: the dialog state.
    /// - `filters`: the file filters, possibly empty; copied, so they need not outlive the call.
    /// - `default_location`: the folder ending in `/`, or folder and name, to start at, or null.
    /// - Returns: false if a panel is already up, or none could be shown (no backend).
    pub fn saveFile(self: *Self, filters: []const mod.FileFilter, default_location: ?[*:0]const u8) bool {
        log.debug("{s}:{d} :: {s}", .{ @src().file, @src().line, @src().fn_name });
        return self.show(.{ .kind = .saveFile, .filters = filters, .default_location = Self.spanOf(default_location) });
    }

    /// Reports whether a panel is showing (its result not yet taken).
    ///
    /// - `self`: the dialog state.
    /// - Returns: true while one is open.
    pub fn isOpen(self: *const Self) bool {
        return self.showing;
    }

    /// Collects the finished panel's outcome, once. Call from the UI thread.
    ///
    /// - `self`: the dialog state.
    /// - `allocator`: owns a picked path's copy.
    /// - Returns: `.none` while the panel is still up (or when none was shown); `.picked` hands the caller an allocator-owned copy of the chosen path.
    pub fn takeResult(self: *Self, allocator: std.mem.Allocator) FileDialogResult {
        if (!self.showing) return .none;
        if (!self.done.load(.acquire)) return .none;
        self.showing = false;
        const path = self.path orelse return .canceled;
        self.path = null;
        defer Self.path_allocator.free(path);
        const copy = allocator.dupe(u8, path) catch {
            log.err("picked path dropped: no memory to copy its {d} bytes", .{path.len});
            return .canceled;
        };
        return .{ .picked = copy };
    }

    /// Records a finished panel's outcome for `takeResult`: a whole copy of
    /// the picked path (never a cut one, which would name another file), or a
    /// cancel, and wakes the loop (`RunLoop`, `.app`) so the next pass
    /// takes it. A backend calls it once per panel it showed, from any thread.
    ///
    /// - `self`: the dialog state.
    /// - `picked`: the chosen path, or null when canceled or failed.
    pub fn finish(self: *Self, picked: ?[]const u8) void {
        self.path = null;
        if (picked) |path| {
            self.path = Self.path_allocator.dupe(u8, path) catch blk: {
                log.err("picked path reported as canceled: no memory to copy its {d} bytes", .{path.len});
                break :blk null;
            };
        }
        self.done.store(true, .release);
        events.RunLoop.main.wake(.app);
    }

    /// Hands a request to the backend, unless a panel is up or there is none.
    ///
    /// - `self`: the dialog state.
    /// - `request`: the panel.
    /// - Returns: true when it is up.
    fn show(self: *Self, request: mod.FileDialogRequest) bool {
        if (self.showing) return false;
        const backend = installed_backend orelse {
            log.warn("no file dialog backend: the panel was not shown", .{});
            return false;
        };
        self.showing = true;
        self.done.store(false, .release);
        if (!backend.show(&request)) {
            log.warn("the platform could not show the panel", .{});
            self.showing = false;
            return false;
        }
        return true;
    }

    /// A C location as a slice.
    ///
    /// - `location`: the location, or null.
    /// - Returns: its bytes, or null.
    fn spanOf(location: ?[*:0]const u8) ?[]const u8 {
        const pointer = location orelse return null;
        return std.mem.span(pointer);
    }
};

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    std.testing.refAllDecls(FileDialog);
}

test "file dialog: nothing is shown without a backend" {
    FileDialog.setBackend(null);
    var dialog = FileDialog{};
    try std.testing.expect(!dialog.open(.{ .directory = "/Applications" }));
    try std.testing.expect(!dialog.openFile(&.{}, null));
    try std.testing.expect(!dialog.openFolder("/tmp/"));
    try std.testing.expect(!dialog.saveFile(&.{}, "/tmp/notes.txt"));
    try std.testing.expect(!dialog.save(.{ .file_name = "notes.txt" }));
    try std.testing.expect(!dialog.isOpen());
    try std.testing.expect(dialog.takeResult(std.testing.allocator) == .none);
}

test "file dialog: a path longer than any fixed buffer is handed over whole" {
    const allocator = std.testing.allocator;
    var dialog = FileDialog{ .showing = true };
    const long_path = try allocator.alloc(u8, 9000);
    defer allocator.free(long_path);
    @memset(long_path, 'a');
    long_path[0] = '/';
    long_path[long_path.len - 1] = 'z';
    dialog.finish(long_path);
    const result = dialog.takeResult(allocator);
    try std.testing.expect(result == .picked);
    defer allocator.free(result.picked);
    try std.testing.expectEqualStrings(long_path, result.picked);
    try std.testing.expect(dialog.takeResult(allocator) == .none);
}

test "file dialog: a finished panel wakes the loop" {
    const allocator = std.testing.allocator;
    var dialog = FileDialog{ .showing = true };
    // Headless there is no poster: a post is only recorded.
    _ = events.RunLoop.main.take();
    dialog.finish("/tmp/picked.txt");
    try std.testing.expect(events.RunLoop.main.take().contains(.app));
    const result = dialog.takeResult(allocator);
    defer allocator.free(result.picked);
    try std.testing.expectEqualStrings("/tmp/picked.txt", result.picked);
}

test "file dialog: a cancel is reported once" {
    const allocator = std.testing.allocator;
    var dialog = FileDialog{ .showing = true };
    try std.testing.expect(dialog.takeResult(allocator) == .none);
    dialog.finish(null);
    try std.testing.expect(dialog.takeResult(allocator) == .canceled);
    try std.testing.expect(dialog.takeResult(allocator) == .none);
}

test "file dialog: open hands the backend its options, and the answer lands once" {
    const allocator = std.testing.allocator;
    const fake = mod.TestFileDialog.install();
    defer fake.uninstall();
    const dialog = FileDialog.shared();
    const filters = [_]mod.FileFilter{.{ .name = "Apps", .pattern = "app" }};
    try std.testing.expect(dialog.open(.{
        .filters = &filters,
        .content_types = &.{"com.apple.application-bundle"},
        .directory = "/Applications",
        .title = "Choose an App",
        .prompt = "Choose",
    }));
    try std.testing.expect(dialog.isOpen());
    try std.testing.expect(fake.isUp());
    // One at a time: a second panel is refused while the first is up.
    try std.testing.expect(!dialog.openFolder(null));
    try std.testing.expectEqual(@as(usize, 1), fake.shown);

    const seen = fake.request();
    try std.testing.expectEqual(mod.FileDialogKind.openFile, seen.kind);
    try std.testing.expectEqualStrings("/Applications/", fake.location().?);
    try std.testing.expectEqualStrings("/Applications", seen.directory.?);
    try std.testing.expectEqual(@as(usize, 1), seen.content_types.len);
    try std.testing.expectEqualStrings("com.apple.application-bundle", seen.content_types[0]);
    try std.testing.expectEqualStrings("Apps", seen.filters[0].name);
    try std.testing.expectEqualStrings("app", seen.filters[0].pattern);
    try std.testing.expectEqualStrings("Choose an App", seen.title.?);
    try std.testing.expectEqualStrings("Choose", seen.prompt.?);

    try std.testing.expect(dialog.takeResult(allocator) == .none);
    fake.answer("/Applications/Safari.app");
    try std.testing.expect(!fake.isUp());
    const result = dialog.takeResult(allocator);
    try std.testing.expect(result == .picked);
    defer allocator.free(result.picked);
    try std.testing.expectEqualStrings("/Applications/Safari.app", result.picked);
    try std.testing.expect(dialog.takeResult(allocator) == .none);
    try std.testing.expect(!dialog.isOpen());
}

test "file dialog: save starts in its folder with its name, and a cancel lands once" {
    const allocator = std.testing.allocator;
    const fake = mod.TestFileDialog.install();
    defer fake.uninstall();
    const dialog = FileDialog.shared();
    try std.testing.expect(dialog.save(.{ .directory = "/Users/ada/Downloads", .file_name = "notes.txt" }));
    try std.testing.expectEqual(mod.FileDialogKind.saveFile, fake.request().kind);
    try std.testing.expectEqualStrings("/Users/ada/Downloads/notes.txt", fake.location().?);
    fake.cancel();
    try std.testing.expect(dialog.takeResult(allocator) == .canceled);
    try std.testing.expect(dialog.takeResult(allocator) == .none);
}

test "file dialog: the legacy calls keep their location as given" {
    const allocator = std.testing.allocator;
    const fake = mod.TestFileDialog.install();
    defer fake.uninstall();
    const dialog = FileDialog.shared();
    try std.testing.expect(dialog.openFile(&.{}, "/Applications"));
    try std.testing.expectEqualStrings("/Applications", fake.location().?);
    try std.testing.expectEqual(@as(?[]const u8, null), fake.request().directory);
    fake.cancel();
    try std.testing.expect(dialog.takeResult(allocator) == .canceled);

    try std.testing.expect(dialog.openFolder(null));
    try std.testing.expectEqual(mod.FileDialogKind.openFolder, fake.request().kind);
    try std.testing.expectEqual(@as(?[]const u8, null), fake.location());
    fake.cancel();
    try std.testing.expect(dialog.takeResult(allocator) == .canceled);
}

test "file dialog: a panel the platform refuses is not left open" {
    const fake = mod.TestFileDialog.install();
    defer fake.uninstall();
    fake.refuse_show = true;
    const dialog = FileDialog.shared();
    try std.testing.expect(!dialog.open(.{}));
    try std.testing.expect(!dialog.isOpen());
    try std.testing.expectEqual(@as(usize, 0), fake.shown);
}
