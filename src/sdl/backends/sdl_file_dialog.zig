//! SDL3's native open and save panels (NSOpenPanel / NSSavePanel /
//! IFileDialog / XDG portal) as the `FileDialogBackend` the event loop
//! installs for `FileDialog` as it starts. Asynchronous: the panel runs
//! alongside the loop and SDL invokes the callback later, possibly on another
//! thread, so the callback only hands the path to `FileDialog.finish` (which
//! copies it and publishes it atomically) and pushes a user event to wake
//! `SDL_WaitEvent`.
//!
//! SDL keeps the filters' pointer until the user dismisses the panel, so the
//! backend copies them (the array and its strings) into memory of its own,
//! kept until the next panel shows. On macOS a request naming Uniform Type
//! Identifiers (`content_types`) is shown by `NsOpenPanel` instead: SDL's
//! Cocoa panel types each pattern with `[UTType typeWithFilenameExtension:]`,
//! which conforms to `public.data`, so an extension filter can never offer a
//! package (an `.app`).

const std = @import("std");
const log = std.log.scoped(.ziggui_sdl_file_dialog);
const mod = @import("module.zig");
const views = @import("views");
const sdl_c = @import("sdl_c");

/// SDL's panels as a `FileDialogBackend`.
pub const SdlFileDialog = struct {
    const Self = @This();

    /// The backend the event loop installs.
    pub const backend: views.FileDialogBackend = .{ .show = Self.show };

    /// Holds what the panel up keeps (its filters and their strings), emptied
    /// as the next panel shows; touched on the UI thread only.
    var arena: std.heap.ArenaAllocator = .init(std.heap.page_allocator);

    /// Installs SDL's panels as the ones `FileDialog` shows.
    pub fn install() void {
        views.FileDialog.setBackend(&backend);
    }

    /// Uninstalls them; the loop calls this as it ends. A panel still up
    /// keeps reading its filters, so they are freed only when none is.
    pub fn uninstall() void {
        views.FileDialog.setBackend(null);
        if (!views.FileDialog.shared().isOpen()) _ = arena.reset(.free_all);
    }

    /// The filters as SDL takes them, copied whole into `allocator`.
    ///
    /// - `allocator`: owns the copies; they must outlive the panel.
    /// - `filters`: the filters.
    /// - Returns: the copies; propagates allocation failure.
    pub fn copyFilters(allocator: std.mem.Allocator, filters: []const views.FileFilter) std.mem.Allocator.Error![]sdl_c.SDL_DialogFileFilter {
        const copies = try allocator.alloc(sdl_c.SDL_DialogFileFilter, filters.len);
        for (copies, filters) |*copy, filter| copy.* = .{
            .name = (try allocator.dupeSentinel(u8, filter.name, 0)).ptr,
            .pattern = (try allocator.dupeSentinel(u8, filter.pattern, 0)).ptr,
        };
        return copies;
    }

    /// The request's starting place as SDL's `default_location` reads it (a
    /// directory with its trailing `/`), NUL-terminated.
    ///
    /// - `allocator`: owns the string.
    /// - `request`: the panel.
    /// - Returns: the location, or null when the request names none; propagates allocation failure.
    pub fn locationOf(allocator: std.mem.Allocator, request: *const views.FileDialogRequest) std.mem.Allocator.Error!?[:0]u8 {
        if (!request.hasLocation()) return null;
        var written: std.Io.Writer.Allocating = .init(allocator);
        defer written.deinit();
        request.writeLocation(&written.writer) catch return error.OutOfMemory;
        return try written.toOwnedSliceSentinel(0);
    }

    /// Shows a panel: macOS's own for content types, else SDL's.
    ///
    /// - `request`: the panel, borrowed for the call.
    /// - Returns: true when it is up.
    fn show(request: *const views.FileDialogRequest) bool {
        if (comptime mod.os_tag == .macos) {
            if (request.kind == .openFile and request.content_types.len > 0) {
                if (mod.NsOpenPanel.show(request, mod.App.shared().window)) return true;
                log.info("no native open panel for those content types: SDL's shows the filters", .{});
            }
        }
        _ = arena.reset(.retain_capacity);
        return Self.showSdl(request) catch |err| {
            log.warn("the panel was not shown: {t}", .{err});
            return false;
        };
    }

    /// Shows SDL's panel for a request, its filters and strings copied.
    ///
    /// - `request`: the panel.
    /// - Returns: true when it is up, false when SDL made no properties; propagates allocation failure.
    fn showSdl(request: *const views.FileDialogRequest) std.mem.Allocator.Error!bool {
        const allocator = arena.allocator();
        const filters = try Self.copyFilters(allocator, request.filters);
        const location = try Self.locationOf(allocator, request);
        const properties = sdl_c.SDL_CreateProperties();
        if (properties == 0) return false;
        // SDL copies what it keeps of the properties (the strings) before this returns.
        defer sdl_c.SDL_DestroyProperties(properties);
        _ = sdl_c.SDL_SetPointerProperty(properties, sdl_c.SDL_PROP_FILE_DIALOG_FILTERS_POINTER, if (filters.len > 0) filters.ptr else null);
        _ = sdl_c.SDL_SetNumberProperty(properties, sdl_c.SDL_PROP_FILE_DIALOG_NFILTERS_NUMBER, @intCast(filters.len));
        _ = sdl_c.SDL_SetPointerProperty(properties, sdl_c.SDL_PROP_FILE_DIALOG_WINDOW_POINTER, mod.App.shared().window);
        if (location) |text| _ = sdl_c.SDL_SetStringProperty(properties, sdl_c.SDL_PROP_FILE_DIALOG_LOCATION_STRING, text.ptr);
        if (request.title) |title| _ = sdl_c.SDL_SetStringProperty(properties, sdl_c.SDL_PROP_FILE_DIALOG_TITLE_STRING, (try allocator.dupeSentinel(u8, title, 0)).ptr);
        if (request.prompt) |prompt| _ = sdl_c.SDL_SetStringProperty(properties, sdl_c.SDL_PROP_FILE_DIALOG_ACCEPT_STRING, (try allocator.dupeSentinel(u8, prompt, 0)).ptr);
        _ = sdl_c.SDL_SetBooleanProperty(properties, sdl_c.SDL_PROP_FILE_DIALOG_MANY_BOOLEAN, false);
        sdl_c.SDL_ShowFileDialogWithProperties(Self.typeOf(request.kind), Self.finished, null, properties);
        return true;
    }

    /// SDL's panel type for a request's kind.
    ///
    /// - `kind`: the kind.
    /// - Returns: the panel type.
    fn typeOf(kind: views.FileDialogKind) sdl_c.SDL_FileDialogType {
        return switch (kind) {
            .openFile => sdl_c.SDL_FILEDIALOG_OPENFILE,
            .openFolder => sdl_c.SDL_FILEDIALOG_OPENFOLDER,
            .saveFile => sdl_c.SDL_FILEDIALOG_SAVEFILE,
        };
    }

    /// SDL's dialog callback: records the picked path and wakes the loop.
    ///
    /// - `userdata`: unused.
    /// - `filelist`: the picked paths, null on failure, empty when cancelled.
    /// - `filter`: the filter chosen, unused.
    fn finished(userdata: ?*anyopaque, filelist: [*c]const [*c]const u8, filter: c_int) callconv(.c) void {
        _ = userdata;
        _ = filter;
        const picked: ?[]const u8 = if (filelist != null and filelist[0] != null) std.mem.span(filelist[0]) else null;
        views.FileDialog.shared().finish(picked);
        // Wake the (possibly blocked) event loop so the app polls the result.
        mod.App.shared().wake();
    }
};

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
}

test "SDL's panel keeps its own copy of the filters" {
    var scratch = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer scratch.deinit();
    var name = "Images".*;
    var pattern = "png;gif".*;
    const filters = [_]views.FileFilter{.{ .name = &name, .pattern = &pattern }};
    const copies = try SdlFileDialog.copyFilters(scratch.allocator(), &filters);
    // The caller's strings change (or go) once the call returns; the copies do not.
    @memset(&name, 'x');
    @memset(&pattern, 'x');
    try std.testing.expectEqual(@as(usize, 1), copies.len);
    try std.testing.expectEqualStrings("Images", std.mem.span(copies[0].name));
    try std.testing.expectEqualStrings("png;gif", std.mem.span(copies[0].pattern));
    try std.testing.expectEqual(@as(usize, 0), (try SdlFileDialog.copyFilters(scratch.allocator(), &.{})).len);
}

test "SDL's panel opens in a directory, never selects it in its parent" {
    var scratch = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer scratch.deinit();
    const open = views.FileDialogRequest{ .kind = .openFile, .directory = "/Applications" };
    try std.testing.expectEqualStrings("/Applications/", (try SdlFileDialog.locationOf(scratch.allocator(), &open)).?);
    const legacy = views.FileDialogRequest{ .kind = .openFile, .default_location = "/Applications" };
    try std.testing.expectEqualStrings("/Applications", (try SdlFileDialog.locationOf(scratch.allocator(), &legacy)).?);
    const none = views.FileDialogRequest{ .kind = .openFolder };
    try std.testing.expectEqual(@as(?[:0]u8, null), try SdlFileDialog.locationOf(scratch.allocator(), &none));
}
