//! Linux desktop integration: the running executable's freedesktop entry
//! (`.desktop` file) and icon, installed, checked and removed.

const std = @import("std");
const log = std.log.scoped(.ziggui_desktop_install);
const sdl = @import("../module.zig");
const views = @import("views");
const sdl_c = @import("sdl_c");

/// The per-user entry's path for the running executable, and its app ID.
const EntryPaths = struct {
    const Self = @This();

    /// The `.desktop` file's path.
    desktop: [:0]const u8,
    /// The icon's path.
    icon: [:0]const u8,
    /// The app ID (the executable's basename).
    id: []const u8,
    /// The running executable's path.
    executable: []const u8,
};

/// A file's identity: the device it is on and its inode there.
const FileId = struct {
    const Self = @This();

    /// The device, major and minor packed.
    device: u64,
    /// The inode.
    inode: u64,

    /// Reads the identity of the regular file at `path`, links followed.
    ///
    /// - `path`: the file.
    /// - Returns: its device and inode, or null when it is missing or not a regular file.
    fn of(path: [:0]const u8) ?Self {
        // statx directly: std.Io's file stat has no device, and this file
        // takes no `Io` (B.4.c).
        // SAFETY: statx fills it whenever it succeeds, the only case read.
        var info: std.os.linux.Statx = undefined;
        const mask: std.os.linux.STATX = .{ .TYPE = true, .INO = true };
        if (std.os.linux.errno(std.os.linux.statx(std.os.linux.AT.FDCWD, path.ptr, 0, mask, &info)) != .SUCCESS) return null;
        if (info.mode & std.os.linux.S.IFMT != std.os.linux.S.IFREG) return null;
        return .{ .device = (@as(u64, info.dev_major) << 32) | info.dev_minor, .inode = info.ino };
    }

    /// Reports whether the user may run the file at `path`, as a launcher's
    /// `PATH` lookup asks (GLib's `g_find_program_in_path`: `access(X_OK)`).
    ///
    /// - `path`: the file.
    /// - Returns: true when it can be executed.
    fn isExecutable(path: [:0]const u8) bool {
        // access directly: std.Io has no execute-permission check (B.4.c).
        return std.os.linux.errno(std.os.linux.faccessat(std.os.linux.AT.FDCWD, path.ptr, std.os.linux.X_OK, 0)) == .SUCCESS;
    }

    /// Reports whether two identities are one file.
    ///
    /// - `self`: one file.
    /// - `other`: the other.
    /// - Returns: true when device and inode both match.
    fn same(self: *const Self, other: Self) bool {
        return self.device == other.device and self.inode == other.inode;
    }
};

/// Installs, checks and removes the running executable's freedesktop entry.
/// Stateless: every call reads the file system.
pub const DesktopInstall = struct {
    const Self = @This();

    /// The key that names an entry's command line, with its `=` as `install`
    /// writes it.
    const exec_key = "Exec=";

    /// The longest file name Linux allows (`NAME_MAX`), so the longest bare
    /// program name a `PATH` lookup can find.
    const max_command_bytes = 255;

    /// Installs a freedesktop entry for the running executable:
    /// `$XDG_DATA_HOME/applications/<exe>.desktop` (default `~/.local/share`)
    /// plus the icon at `icons/hicolor/256x256/apps/<exe>.png`.
    ///
    /// Why: on Wayland a runtime window icon (`AppConfig.icon_png`) needs the
    /// `xdg_toplevel_icon_v1` protocol, which KDE Plasma supports but GNOME does
    /// not; GNOME instead matches the window's app ID (SDL uses the executable
    /// name) to a .desktop file and shows *its* icon (Dock, Activities, Alt-Tab).
    /// The entry also puts the app in the launcher. Re-run after moving the
    /// executable.
    ///
    /// - `name`: the app's display name.
    /// - `icon_png`: the icon as PNG bytes.
    /// - Returns: false off Linux or on any I/O failure (logged).
    pub fn install(name: []const u8, icon_png: []const u8) bool {
        if (sdl.os_tag != .linux) return false;
        var executable_buffer: [4096]u8 = undefined;
        var data_buffer: [4096]u8 = undefined;
        var desktop_buffer: [4096]u8 = undefined;
        var icon_buffer: [4096]u8 = undefined;
        const paths = Self.entryPaths(&executable_buffer, &data_buffer, &desktop_buffer, &icon_buffer) orelse {
            log.err("no desktop entry: cannot find the executable's path or the data folder", .{});
            return false;
        };
        if (!Self.createParentDirectory(paths.icon)) return false;
        if (!sdl_c.SDL_SaveFile(paths.icon.ptr, icon_png.ptr, icon_png.len)) return Self.logInstallError(paths.icon);
        if (!Self.createParentDirectory(paths.desktop)) return false;
        // Each value escaped per the Desktop Entry Specification, so a path with
        // spaces, quotes, `$`, `%` or backslashes means what it says (a path that
        // cannot be written, with a control character in it, is refused). Exec is
        // quoted; Icon is the absolute path so no icon-theme cache refresh is
        // needed; StartupWMClass ties X11 windows to the entry too (Wayland
        // matches by file name = app ID). Sized for the worst case: every byte of
        // a 4096-byte path escaped to four.
        var exec_value_buffer: [4 * 4096 + 8]u8 = undefined;
        var name_buffer: [2 * 256]u8 = undefined;
        var icon_value_buffer: [2 * 4096]u8 = undefined;
        var id_buffer: [2 * 4096]u8 = undefined;
        const exec_value = views.DesktopEntry.execValue(&exec_value_buffer, paths.executable, false) orelse return Self.logUnwritable("executable path", paths.executable);
        const name_value = views.DesktopEntry.stringValue(&name_buffer, name) orelse return Self.logUnwritable("name", name);
        const icon_value = views.DesktopEntry.stringValue(&icon_value_buffer, paths.icon) orelse return Self.logUnwritable("icon path", paths.icon);
        const id_value = views.DesktopEntry.stringValue(&id_buffer, paths.id) orelse return Self.logUnwritable("app ID", paths.id);
        var entry_buffer: [exec_value_buffer.len + name_buffer.len + icon_value_buffer.len + id_buffer.len + 256]u8 = undefined;
        const entry = std.mem.print(&entry_buffer,
            \\[Desktop Entry]
            \\Type=Application
            \\Name={s}
            \\Exec={s}
            \\Icon={s}
            \\StartupWMClass={s}
            \\Terminal=false
            \\Categories=Utility;
            \\
        , .{ name_value, exec_value, icon_value, id_value }) catch return false;
        if (!sdl_c.SDL_SaveFile(paths.desktop.ptr, entry.ptr, entry.len)) return Self.logInstallError(paths.desktop);
        log.info("installed {s} (icon {s})", .{ paths.desktop, paths.icon });
        return true;
    }

    /// Reports whether the running executable has a desktop entry, and whether
    /// it still points here. Linux only. An entry naming its program bare is
    /// looked up on this process's `PATH`, which may not be the desktop
    /// session's a launcher searches (an app started from a shell with its own
    /// `PATH`), so that answer is the likely one, not a certain one. Each call
    /// reads the entry and stats the `PATH` folders: ask on a change (a
    /// settings page opening), not every frame.
    ///
    /// - Returns: the entry's state.
    pub fn state() views.DesktopEntryState {
        if (sdl.os_tag != .linux) return .unsupported;
        var executable_buffer: [4096]u8 = undefined;
        var data_buffer: [4096]u8 = undefined;
        var desktop_buffer: [4096]u8 = undefined;
        var icon_buffer: [4096]u8 = undefined;
        const paths = Self.entryPaths(&executable_buffer, &data_buffer, &desktop_buffer, &icon_buffer) orelse return .missing;
        for ([_][]const u8{ "/usr/share/applications", "/usr/local/share/applications" }) |directory| {
            var system_buffer: [4096]u8 = undefined;
            const system_path = std.mem.printSentinel(&system_buffer, "{s}/{s}.desktop", .{ directory, paths.id }, 0) catch continue;
            if (sdl_c.SDL_GetPathInfo(system_path.ptr, null)) return .system;
        }
        var size: usize = 0;
        const data = sdl_c.SDL_LoadFile(paths.desktop.ptr, &size) orelse return .missing;
        defer sdl_c.SDL_free(data);
        const contents = @as([*]const u8, @ptrCast(data))[0..size];
        // The Exec line `install` writes for this path, escaped alike.
        var wanted_buffer: [4 * 4096 + 16]u8 = undefined;
        @memcpy(wanted_buffer[0..exec_key.len], exec_key);
        const exec_value = views.DesktopEntry.execValue(wanted_buffer[exec_key.len..], paths.executable, false) orelse return .stale;
        if (std.mem.find(u8, contents, wanted_buffer[0 .. exec_key.len + exec_value.len]) != null) return .current;
        // An entry an installer wrote (zigbuildx's layout, `make install`, a
        // package) names the program bare, found on PATH. When that finds this
        // executable the entry is current: rewriting it would change its Exec,
        // and GNOME Shell's app grid keeps an icon's entry as first read, so its
        // icon would go on launching the old command until the shell restarts.
        const command = Self.bareCommand(Self.execLine(contents) orelse return .stale) orelse return .stale;
        const path = Self.environment("PATH") orelse return .stale;
        return if (Self.pathFinds(path, command, paths.executable)) .current else .stale;
    }

    /// Removes the running executable's per-user desktop entry and its icon. A
    /// missing entry counts as removed.
    ///
    /// - Returns: false off Linux or when the entry could not be removed (logged).
    pub fn remove() bool {
        if (sdl.os_tag != .linux) return false;
        var executable_buffer: [4096]u8 = undefined;
        var data_buffer: [4096]u8 = undefined;
        var desktop_buffer: [4096]u8 = undefined;
        var icon_buffer: [4096]u8 = undefined;
        const paths = Self.entryPaths(&executable_buffer, &data_buffer, &desktop_buffer, &icon_buffer) orelse return false;
        for ([_][:0]const u8{ paths.desktop, paths.icon }) |path| {
            if (!sdl_c.SDL_GetPathInfo(path.ptr, null)) continue;
            if (!sdl_c.SDL_RemovePath(path.ptr)) return Self.logInstallError(path);
        }
        return true;
    }

    /// The app ID SDL gives the app's windows by default, which its
    /// per-user entry is named for: the running executable's basename.
    ///
    /// - `buffer`: holds the executable's path.
    /// - Returns: the ID, in the buffer, or null when the executable's path cannot be read (and off Linux).
    pub fn appId(buffer: *[4096]u8) ?[]const u8 {
        if (sdl.os_tag != .linux) return null;
        return Self.idOf(Self.executablePath(buffer) orelse return null);
    }

    /// Finds the `Exec` key's value in a desktop entry's `[Desktop Entry]`
    /// group (an action's group has an `Exec` of its own), spaces around the
    /// `=` ignored as the Desktop Entry Specification says.
    ///
    /// - `contents`: the entry's text.
    /// - Returns: the value up to the line's end, or null when the group has no `Exec` key.
    fn execLine(contents: []const u8) ?[]const u8 {
        var in_main_group = false;
        var lines = std.mem.splitScalar(u8, contents, '\n');
        while (lines.next()) |raw_line| {
            const line = std.mem.trimEnd(u8, raw_line, "\r");
            if (std.mem.startsWith(u8, line, "[")) {
                in_main_group = std.mem.eql(u8, line, "[Desktop Entry]");
                continue;
            }
            if (!in_main_group) continue;
            const equals = std.mem.findScalar(u8, line, '=') orelse continue;
            const key = std.mem.trim(u8, line[0..equals], " \t");
            if (std.mem.eql(u8, key, exec_key[0 .. exec_key.len - 1])) return std.mem.trimStart(u8, line[equals + 1 ..], " \t");
        }
        return null;
    }

    /// Reads an `Exec` value that is one bare program name: no folder, no
    /// arguments, no field code, nothing to unquote or expand.
    ///
    /// - `value`: the `Exec` value.
    /// - Returns: the name, or null when the value is anything else.
    fn bareCommand(value: []const u8) ?[]const u8 {
        if (value.len == 0 or value.len > max_command_bytes) return null;
        if (std.mem.findAny(u8, value, "/ \t\"'\\$%`=;&|<>*?") != null) return null;
        return value;
    }

    /// Reports whether `command`, looked up on `path` as a launcher does (the
    /// first folder holding a regular file of that name the user may run
    /// wins), is the executable at `executable`.
    /// Compared by device and inode, so a link or a linked folder still matches.
    ///
    /// - `path`: the `PATH` value.
    /// - `command`: the bare program name.
    /// - `executable`: the running executable's path.
    /// - Returns: true when the first match is that executable.
    fn pathFinds(path: []const u8, command: []const u8, executable: []const u8) bool {
        var executable_buffer: [4096]u8 = undefined;
        const running = FileId.of(Self.terminated(&executable_buffer, executable) orelse return false) orelse return false;
        var folders = std.mem.splitScalar(u8, path, ':');
        while (folders.next()) |folder| {
            // An empty or relative entry means the working folder, which a launcher's is not.
            if (folder.len == 0 or folder[0] != '/') continue;
            var buffer: [4096]u8 = undefined;
            const candidate = std.mem.printSentinel(&buffer, "{s}/{s}", .{ folder, command }, 0) catch continue;
            const found = FileId.of(candidate) orelse continue;
            // A file the user may not run is passed over, as a launcher passes it.
            if (!FileId.isExecutable(candidate)) continue;
            return found.same(running);
        }
        return false;
    }

    /// Creates the folder `path` goes in, and any missing above it (logged on
    /// failure).
    ///
    /// - `path`: the file whose folder is made.
    /// - Returns: false when it could not be made.
    fn createParentDirectory(path: []const u8) bool {
        const slash = std.mem.findScalarLast(u8, path, '/') orelse return true;
        var buffer: [4096]u8 = undefined;
        const directory = Self.terminated(&buffer, path[0..slash]) orelse return false;
        if (!sdl_c.SDL_CreateDirectory(directory.ptr)) return Self.logInstallError(directory);
        return true;
    }

    /// The running executable's path, its app ID, and where its per-user entry
    /// and icon go (`$XDG_DATA_HOME`, default `~/.local/share`). Null when the
    /// executable's path or the data folder cannot be found, or a path is too
    /// long.
    ///
    /// - `executable_buffer`: holds the executable's path.
    /// - `data_buffer`: holds the data folder's path.
    /// - `desktop_buffer`: holds the entry's path.
    /// - `icon_buffer`: holds the icon's path.
    /// - Returns: the paths, in the buffers, or null.
    fn entryPaths(executable_buffer: *[4096]u8, data_buffer: *[4096]u8, desktop_buffer: *[4096]u8, icon_buffer: *[4096]u8) ?EntryPaths {
        const executable = Self.executablePath(executable_buffer) orelse return null;
        const id = Self.idOf(executable) orelse return null;
        const data_directory = Self.dataDirectory(Self.environment("XDG_DATA_HOME"), Self.environment("HOME"), data_buffer) orelse return null;
        const desktop = std.mem.printSentinel(desktop_buffer, "{s}/applications/{s}.desktop", .{ data_directory, id }, 0) catch return null;
        const icon = std.mem.printSentinel(icon_buffer, "{s}/icons/hicolor/256x256/apps/{s}.png", .{ data_directory, id }, 0) catch return null;
        return .{ .desktop = desktop, .icon = icon, .id = id, .executable = executable };
    }

    /// The running executable's path (`/proc/self/exe`).
    ///
    /// - `buffer`: holds the path.
    /// - Returns: the path, in the buffer, or null when it cannot be read or may have been cut short.
    fn executablePath(buffer: *[4096]u8) ?[]const u8 {
        const length = std.c.readlink("/proc/self/exe", buffer, buffer.len);
        // A path that fills the buffer may have been cut short.
        if (length <= 0 or length >= buffer.len) return null;
        return buffer[0..@intCast(length)];
    }

    /// An executable's app ID: SDL's default, its basename.
    ///
    /// - `executable`: the executable's path.
    /// - Returns: the basename, in `executable`, or null for a path with no folder.
    fn idOf(executable: []const u8) ?[]const u8 {
        return executable[(std.mem.findScalarLast(u8, executable, '/') orelse return null) + 1 ..];
    }

    /// Reads an environment variable through SDL.
    ///
    /// - `name`: the variable.
    /// - Returns: its value, or null when it is unset.
    fn environment(name: [*:0]const u8) ?[]const u8 {
        return if (sdl_c.SDL_getenv(name)) |value| std.mem.span(value) else null;
    }

    /// Copies `path` into `buffer` with a terminating zero, for a C call.
    ///
    /// - `buffer`: holds the copy.
    /// - `path`: the path.
    /// - Returns: the copy, or null when it does not fit.
    fn terminated(buffer: *[4096]u8, path: []const u8) ?[:0]const u8 {
        return std.mem.printSentinel(buffer, "{s}", .{path}, 0) catch null;
    }

    /// The per-user data folder: `$XDG_DATA_HOME` when it is set to an
    /// absolute path (the XDG spec ignores an empty or relative one, which
    /// would put the entry under `/` or the working folder), else
    /// `$HOME/.local/share`.
    ///
    /// - `xdg_data_home`: `$XDG_DATA_HOME`, or null when unset.
    /// - `home`: `$HOME`, or null when unset.
    /// - `data_buffer`: holds the `$HOME`-based path.
    /// - Returns: the folder, or null when neither gives one or it is too long.
    fn dataDirectory(xdg_data_home: ?[]const u8, home: ?[]const u8, data_buffer: *[4096]u8) ?[]const u8 {
        if (xdg_data_home) |value| if (value.len > 0 and value[0] == '/') return value;
        const home_directory = home orelse return null;
        if (home_directory.len == 0) return null;
        return std.mem.print(data_buffer, "{s}/.local/share", .{home_directory}) catch null;
    }

    /// Logs why `value` cannot go in a desktop entry. The value itself is left
    /// out: a control character in it would be written to the log raw.
    ///
    /// - `what`: what the value is (the name, the path).
    /// - `value`: the value.
    /// - Returns: false, for the caller to return.
    fn logUnwritable(what: []const u8, value: []const u8) bool {
        for (value) |byte| if (byte < 0x20 or byte == 0x7f) {
            log.err("no desktop entry: its {s} has a control character", .{what});
            return false;
        };
        log.err("no desktop entry: its {s} is too long ({d} bytes)", .{ what, value.len });
        return false;
    }

    /// Logs a failed write of `path` with SDL's error.
    ///
    /// - `path`: the file that was not written.
    /// - Returns: false, for the caller to return.
    fn logInstallError(path: []const u8) bool {
        log.err("cannot write {s} ({s})", .{ path, sdl_c.SDL_GetError() });
        return false;
    }
};

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    std.testing.refAllDecls(DesktopInstall);
}

test "desktop install: XDG_DATA_HOME counts only when absolute" {
    var data_buffer: [4096]u8 = undefined;
    try std.testing.expectEqualStrings("/data", DesktopInstall.dataDirectory("/data", "/home/user", &data_buffer).?);
    try std.testing.expectEqualStrings("/home/user/.local/share", DesktopInstall.dataDirectory(null, "/home/user", &data_buffer).?);
    try std.testing.expectEqualStrings("/home/user/.local/share", DesktopInstall.dataDirectory("", "/home/user", &data_buffer).?);
    try std.testing.expectEqualStrings("/home/user/.local/share", DesktopInstall.dataDirectory("relative/data", "/home/user", &data_buffer).?);
    try std.testing.expect(DesktopInstall.dataDirectory("", null, &data_buffer) == null);
    try std.testing.expect(DesktopInstall.dataDirectory(null, "", &data_buffer) == null);
}

test "desktop install: the Exec line is read from its own line" {
    try std.testing.expectEqualStrings("ZigGit", DesktopInstall.execLine("[Desktop Entry]\nName=ZigGit\nExec=ZigGit\nIcon=ZigGit\n").?);
    try std.testing.expectEqualStrings("ZigGit", DesktopInstall.execLine("[Desktop Entry]\r\nExec=ZigGit\r\n").?);
    try std.testing.expectEqualStrings("\"/opt/a b/App\"", DesktopInstall.execLine("[Desktop Entry]\nExec=\"/opt/a b/App\"").?);
    try std.testing.expect(DesktopInstall.execLine("[Desktop Entry]\nTryExec=ZigGit\n") == null);
    try std.testing.expectEqualStrings("ZigGit", DesktopInstall.execLine("[Desktop Entry]\nExec = ZigGit\n").?);
    try std.testing.expectEqualStrings("ZigGit", DesktopInstall.execLine("# Exec=Comment\n[Desktop Entry]\nExec=ZigGit\n\n[Desktop Action New]\nExec=Other\n").?);
    // An action's Exec is not the entry's.
    try std.testing.expect(DesktopInstall.execLine("[Desktop Entry]\nName=Zig\nActions=New;\n\n[Desktop Action New]\nExec=Other\n") == null);
    try std.testing.expect(DesktopInstall.execLine("Exec=ZigGit\n") == null);
}

test "desktop install: only a bare program name counts as one" {
    try std.testing.expectEqualStrings("ZigGit", DesktopInstall.bareCommand("ZigGit").?);
    try std.testing.expectEqualStrings("zig-git_2.0", DesktopInstall.bareCommand("zig-git_2.0").?);
    for ([_][]const u8{ "", "/home/user/.local/bin/ZigGit", "\"/home/user/ZigGit\"", "ZigGit %f", "env X=1 ZigGit", "$HOME/ZigGit", "Zig\\ Git" }) |value| {
        try std.testing.expect(DesktopInstall.bareCommand(value) == null);
    }
}

test "desktop install: PATH finds the running executable by its identity" {
    if (comptime sdl.os_tag != .linux) return error.SkipZigTest;
    var temporary = std.testing.tmpDir(.{});
    defer temporary.cleanup();
    const io = std.testing.io;
    try temporary.dir.createDirPath(io, "first");
    try temporary.dir.createDirPath(io, "second");
    try temporary.dir.writeFile(io, .{ .sub_path = "second/App", .data = "app", .flags = .{ .permissions = .executable_file } });
    try temporary.dir.writeFile(io, .{ .sub_path = "other", .data = "other" });
    const root = try temporary.dir.realPathFileAlloc(io, ".", std.testing.allocator);
    defer std.testing.allocator.free(root);
    var buffers: [4][4096]u8 = undefined;
    const executable = try std.mem.print(&buffers[0], "{s}/second/App", .{root});
    const path = try std.mem.print(&buffers[1], "relative::{s}/first:{s}/second", .{ root, root });
    // The first folder lacks it, so the second's is the one a launcher runs.
    try std.testing.expect(DesktopInstall.pathFinds(path, "App", executable));
    try std.testing.expect(!DesktopInstall.pathFinds(path, "Missing", executable));
    // A file of that name earlier on PATH that cannot run is passed over.
    try temporary.dir.writeFile(io, .{ .sub_path = "first/App", .data = "app" });
    try std.testing.expect(DesktopInstall.pathFinds(path, "App", executable));
    // One that can run is what a launcher runs: not this one.
    try temporary.dir.setFilePermissions(io, "first/App", .executable_file, .{});
    try std.testing.expect(!DesktopInstall.pathFinds(path, "App", executable));
    // A link to the executable is the executable.
    try temporary.dir.deleteFile(io, "first/App");
    try temporary.dir.symLink(io, executable, "first/App", .{});
    try std.testing.expect(DesktopInstall.pathFinds(path, "App", executable));
    const other = try std.mem.print(&buffers[2], "{s}/other", .{root});
    try std.testing.expect(!DesktopInstall.pathFinds(path, "App", other));
}
