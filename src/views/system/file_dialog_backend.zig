//! The platform's open and save panels, as function pointers: the SDL
//! runtime installs its own as its loop starts (as it does an
//! `AuthenticationBackend`), so `FileDialog` stays free of platform code and
//! an app's headless tests can name it, and tests install `TestFileDialog`.
//! A backend shows a panel and returns at once; it reports the outcome later,
//! from whatever thread the platform answers on, through
//! `FileDialog.finish`, then wakes the window.

const std = @import("std");
const log = std.log.scoped(.ziggui_file_dialog_backend);

/// A file filter, e.g. `.{ .name = "WAV audio", .pattern = "wav;mp3" }`: a
/// label and a semicolon-separated list of extensions without dots (`*` for
/// any file). On macOS an extension names a data type, so a filter cannot
/// offer a package (an app bundle): name that through `content_types`.
pub const FileFilter = struct {
    const Self = @This();

    /// The filter's label, as the panel lists it ("Images").
    name: [:0]const u8,
    /// The extensions it offers, without dots, separated by `;` ("png;gif").
    pattern: [:0]const u8,
};

/// Which panel a request asks for.
pub const FileDialogKind = enum {
    const Self = @This();

    /// Open one file.
    openFile,
    /// Choose one folder.
    openFolder,
    /// Name a file to save.
    saveFile,
};

/// One panel, as `FileDialog` hands it to the backend: borrowed for the
/// `show` call, so a backend copies whatever the panel keeps.
pub const FileDialogRequest = struct {
    const Self = @This();

    /// Which panel.
    kind: FileDialogKind,
    /// The file filters, possibly empty.
    filters: []const FileFilter = &.{},
    /// Uniform Type Identifiers the open panel accepts (macOS; ignored elsewhere and by the other panels).
    content_types: []const []const u8 = &.{},
    /// The folder to open in, always a folder, with or without its trailing `/`.
    directory: ?[]const u8 = null,
    /// The name a save panel's field starts with.
    file_name: ?[]const u8 = null,
    /// A legacy starting place, read as SDL reads one: a folder when it ends in `/`, else a file to select (or name) in its parent.
    default_location: ?[]const u8 = null,
    /// The panel's title, or null for the platform's.
    title: ?[]const u8 = null,
    /// The accept button's label, or null for the platform's ("Open", "Save").
    prompt: ?[]const u8 = null,

    /// Whether the request names a starting place at all.
    ///
    /// - `self`: the request.
    /// - Returns: true when `writeLocation` writes something.
    pub fn hasLocation(self: *const Self) bool {
        if (self.directory) |directory| if (directory.len > 0) return true;
        if (self.nameField().len > 0) return true;
        return self.default_location != null;
    }

    /// Writes the starting place as SDL's `default_location` takes it: the
    /// directory with its trailing `/` (so it is opened, never selected in
    /// its parent), then a save panel's file name; else the legacy location
    /// as given.
    ///
    /// - `self`: the request.
    /// - `writer`: where the location goes.
    /// - Returns: nothing; propagates the writer's failure.
    pub fn writeLocation(self: *const Self, writer: *std.Io.Writer) std.Io.Writer.Error!void {
        const directory = self.directory orelse "";
        const name = self.nameField();
        if (directory.len == 0 and name.len == 0) {
            if (self.default_location) |location| try writer.writeAll(location);
            return;
        }
        if (directory.len > 0) {
            try writer.writeAll(directory);
            if (directory[directory.len - 1] != '/') try writer.writeByte('/');
        }
        try writer.writeAll(name);
    }

    /// The name a save panel's field starts with; an open panel has no such field.
    ///
    /// - `self`: the request.
    /// - Returns: the name, empty for none.
    fn nameField(self: *const Self) []const u8 {
        if (self.kind != .saveFile) return "";
        return self.file_name orelse "";
    }
};

/// One platform's panels. `show` runs on the UI thread; the outcome lands
/// through `FileDialog.finish` on the platform's own thread, and the backend
/// wakes the window once it has.
pub const FileDialogBackend = struct {
    const Self = @This();

    /// Shows a panel and returns at once.
    ///
    /// - `request`: the panel, borrowed for the call.
    /// - Returns: true when it is up (its outcome will be reported); false when none could be shown.
    show: *const fn (request: *const FileDialogRequest) bool,
};

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    // Nothing here does I/O to trace.
    _ = log;
}

test "file dialog request: a directory gains its trailing slash, once" {
    var buffer: [64]u8 = undefined;
    var writer = std.Io.Writer.fixed(&buffer);
    const bare = FileDialogRequest{ .kind = .openFile, .directory = "/Applications" };
    try bare.writeLocation(&writer);
    try std.testing.expectEqualStrings("/Applications/", writer.buffered());

    writer = std.Io.Writer.fixed(&buffer);
    const slashed = FileDialogRequest{ .kind = .openFile, .directory = "/Applications/" };
    try slashed.writeLocation(&writer);
    try std.testing.expectEqualStrings("/Applications/", writer.buffered());

    writer = std.Io.Writer.fixed(&buffer);
    const root = FileDialogRequest{ .kind = .openFolder, .directory = "/" };
    try root.writeLocation(&writer);
    try std.testing.expectEqualStrings("/", writer.buffered());
}

test "file dialog request: a save panel's name follows its folder" {
    var buffer: [64]u8 = undefined;
    var writer = std.Io.Writer.fixed(&buffer);
    const save = FileDialogRequest{ .kind = .saveFile, .directory = "/Users/ada/Downloads", .file_name = "notes.txt" };
    try save.writeLocation(&writer);
    try std.testing.expectEqualStrings("/Users/ada/Downloads/notes.txt", writer.buffered());

    // An open panel has no name field: the name is not written.
    writer = std.Io.Writer.fixed(&buffer);
    const open = FileDialogRequest{ .kind = .openFile, .directory = "/tmp", .file_name = "ignored" };
    try open.writeLocation(&writer);
    try std.testing.expectEqualStrings("/tmp/", writer.buffered());
}

test "file dialog request: a legacy location is written as given" {
    var buffer: [64]u8 = undefined;
    var writer = std.Io.Writer.fixed(&buffer);
    const legacy = FileDialogRequest{ .kind = .openFile, .default_location = "/Applications" };
    try std.testing.expect(legacy.hasLocation());
    try legacy.writeLocation(&writer);
    try std.testing.expectEqualStrings("/Applications", writer.buffered());

    const none = FileDialogRequest{ .kind = .openFile, .directory = "" };
    try std.testing.expect(!none.hasLocation());
    writer = std.Io.Writer.fixed(&buffer);
    try none.writeLocation(&writer);
    try std.testing.expectEqual(@as(usize, 0), writer.buffered().len);
}
