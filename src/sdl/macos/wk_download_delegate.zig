//! WebKit's downloads for `WebPage` on macOS: one shared `WKDownloadDelegate`
//! saving each download into the user's Downloads folder under a name of its
//! own (`name (2).ext` beside an existing `name.ext`), and telling the page it
//! came from as it starts, finishes or fails (`WebPage.reportDownload`).
//!
//! `WkWebViewBackend` hands a download over (`adopt`) once WebKit makes one:
//! a link marked to download, a response the page cannot show or sent as an
//! attachment, or the context menu's Download Linked File. A page going away
//! mid-download is forgotten (`forget`); the file still completes.

const std = @import("std");
const log = std.log.scoped(.ziggui_wk_download_delegate);
const mod = @import("module.zig");
const sdl = @import("../module.zig");
const views = @import("views");

/// One download in flight.
const DownloadSlot = struct {
    const Self = @This();

    /// The `WKDownload`, retained.
    download: mod.Id = null,

    /// The page told about it; null once that page is gone.
    page: ?*views.WebPage = null,

    /// The file's name as saved.
    filename: [255]u8 = undefined,

    /// How much of `filename` is used.
    filename_length: usize = 0,

    /// The file's full path.
    path: [1024]u8 = undefined,

    /// How much of `path` is used.
    path_length: usize = 0,
};

/// The downloads every macOS `WebPage` makes.
pub const WkDownloadDelegate = struct {
    const Self = @This();

    /// The most downloads followed at once; more still download, unreported.
    const max_downloads: usize = 32;

    /// The longest name `safeName` makes: room left in `DownloadSlot.filename` for ` (999)`.
    const max_name_bytes: usize = 255 - " (999)".len;

    /// The longest extension a cut name keeps (`.pdf`, `.tar.gz`'s `.gz`).
    const max_extension_bytes: usize = 16;

    /// `NSDownloadsDirectory`.
    const downloads_directory: u64 = 15;

    /// `NSUserDomainMask`.
    const user_domain: u64 = 1;

    /// A completion handler taking the destination `NSURL`.
    const DestinationInvoke = fn (*anyopaque, mod.Id) callconv(.c) void;

    /// The downloads in flight.
    var slots: [max_downloads]DownloadSlot = @splat(.{});

    /// The shared delegate, made on first need.
    var delegate: mod.Id = null;

    /// Follows a download WebKit made for `page`: it becomes the delegate's,
    /// which picks its file and reports on it.
    ///
    /// - `download`: the `WKDownload`.
    /// - `page`: the page it came from.
    pub fn adopt(download: mod.Id, page: *views.WebPage) void {
        log.debug("{s}:{d} :: {s}", .{ @src().file, @src().line, @src().fn_name });
        const shared = Self.sharedDelegate();
        if (shared == null or download == null) return;
        mod.ObjectiveC.send(void, download, "setDelegate:", .{shared});
        const slot = for (&slots) |*candidate| {
            if (candidate.download == null) break candidate;
        } else {
            log.warn("a download goes unreported: {d} are in flight", .{max_downloads});
            return;
        };
        slot.* = .{ .download = mod.ObjectiveC.retain(download), .page = page };
    }

    /// Stops reporting to a page that is going away; its downloads complete all the same.
    ///
    /// - `page`: the page.
    pub fn forget(page: *views.WebPage) void {
        for (&slots) |*slot| {
            if (slot.page == page) slot.page = null;
        }
    }

    /// The shared delegate.
    ///
    /// - Returns: the delegate, or null when the runtime will not make it.
    fn sharedDelegate() mod.Id {
        if (delegate != null) return delegate;
        const class = mod.ObjectiveC.defineClass("ZigguiWebDownload", "NSObject", &.{
            .{ .selector = "download:decideDestinationUsingResponse:suggestedFilename:completionHandler:", .implementation = @ptrCast(&Self.decideDestination), .types = "v@:@@@@?" },
            .{ .selector = "downloadDidFinish:", .implementation = @ptrCast(&Self.finished), .types = "v@:@" },
            .{ .selector = "download:didFailWithError:resumeData:", .implementation = @ptrCast(&Self.failed), .types = "v@:@@@" },
        });
        if (class == null) return null;
        delegate = mod.ObjectiveC.new("ZigguiWebDownload");
        return delegate;
    }

    /// `-[ZigguiWebDownload download:decideDestinationUsingResponse:suggestedFilename:completionHandler:]`:
    /// a file of its own in the Downloads folder, then the page is told it started.
    ///
    /// - `receiver`: the delegate; unused.
    /// - `selector`: the message; unused.
    /// - `download`: the `WKDownload`.
    /// - `response`: the response; unused.
    /// - `suggested`: the name the page suggests.
    /// - `completion`: the handler taking the destination `NSURL` (nil cancels).
    fn decideDestination(receiver: mod.Id, selector: mod.Id, download: mod.Id, response: mod.Id, suggested: mod.Id, completion: *anyopaque) callconv(.c) void {
        _ = receiver;
        _ = selector;
        _ = response;
        const answer = mod.ObjectiveCBlock(DestinationInvoke).invokerOf(completion);
        // One past `max_downloads` has no slot: it is saved all the same, through
        // a slot of its own here, and never reported.
        const followed = Self.slotFor(download);
        var unfollowed: DownloadSlot = .{};
        const slot = followed orelse &unfollowed;
        const folder = Self.downloadsFolder();
        const url = if (folder.len == 0) blk: {
            log.warn("no file for a download: the Downloads folder is not known", .{});
            break :blk null;
        } else if (!Self.choosePath(slot, folder, mod.ObjectiveC.utf8(suggested))) blk: {
            log.warn("no file for a download: no free name fits in the Downloads folder", .{});
            break :blk null;
        } else Self.fileUrl(slot.path[0..slot.path_length]);
        if (url == null) {
            if (followed) |kept| Self.free(kept);
            return answer(completion, null);
        }
        answer(completion, url);
        if (followed) |kept| Self.report(kept, .started, "");
    }

    /// A file `NSURL` for a path.
    ///
    /// - `path`: the path.
    /// - Returns: the URL (autoreleased), or nil for a path too long or not UTF-8, which `fileURLWithPath:` would throw on.
    fn fileUrl(path: []const u8) mod.Id {
        var terminated: [1025]u8 = undefined;
        if (path.len >= terminated.len) return null;
        @memcpy(terminated[0..path.len], path);
        terminated[path.len] = 0;
        const string = mod.ObjectiveC.string(@ptrCast(&terminated));
        if (string == null) return null;
        return mod.ObjectiveC.send(mod.Id, mod.ObjectiveC.class("NSURL"), "fileURLWithPath:", .{string});
    }

    /// `-[ZigguiWebDownload downloadDidFinish:]`: the page is told the file is complete.
    ///
    /// - `receiver`: the delegate; unused.
    /// - `selector`: the message; unused.
    /// - `download`: the `WKDownload`.
    fn finished(receiver: mod.Id, selector: mod.Id, download: mod.Id) callconv(.c) void {
        _ = receiver;
        _ = selector;
        const slot = Self.slotFor(download) orelse return;
        Self.report(slot, .finished, "");
        Self.free(slot);
    }

    /// `-[ZigguiWebDownload download:didFailWithError:resumeData:]`: the page is told why it stopped.
    ///
    /// - `receiver`: the delegate; unused.
    /// - `selector`: the message; unused.
    /// - `download`: the `WKDownload`.
    /// - `failure`: the `NSError`.
    /// - `resume_data`: what would resume it; unused.
    fn failed(receiver: mod.Id, selector: mod.Id, download: mod.Id, failure: mod.Id, resume_data: mod.Id) callconv(.c) void {
        _ = receiver;
        _ = selector;
        _ = resume_data;
        const slot = Self.slotFor(download) orelse return;
        const reason = mod.ObjectiveC.utf8(mod.ObjectiveC.send(mod.Id, failure, "localizedDescription", .{}));
        Self.report(slot, .failed, if (reason.len > 0) reason else "The download failed.");
        Self.free(slot);
    }

    /// Tells the slot's page where its download stands, when the page is still there.
    ///
    /// - `slot`: the download.
    /// - `state`: where it stands.
    /// - `failure`: why it failed; empty otherwise.
    fn report(slot: *const DownloadSlot, state: views.WebPageDownloadState, failure: []const u8) void {
        const page = slot.page orelse return;
        page.reportDownload(.{ .filename = slot.filename[0..slot.filename_length], .path = slot.path[0..slot.path_length], .state = state, .failure = failure });
    }

    /// The slot following a download.
    ///
    /// - `download`: the `WKDownload`.
    /// - Returns: the slot, or null when it is not followed.
    fn slotFor(download: mod.Id) ?*DownloadSlot {
        if (download == null) return null;
        for (&slots) |*slot| {
            if (slot.download == download) return slot;
        }
        return null;
    }

    /// Lets a download go: its slot is free again.
    ///
    /// - `slot`: the download.
    fn free(slot: *DownloadSlot) void {
        mod.ObjectiveC.release(slot.download);
        slot.* = .{};
    }

    /// The user's Downloads folder.
    ///
    /// - Returns: its path, valid until the autorelease pool drains; empty when the system names none.
    fn downloadsFolder() []const u8 {
        const manager = mod.ObjectiveC.send(mod.Id, mod.ObjectiveC.class("NSFileManager"), "defaultManager", .{});
        const urls = mod.ObjectiveC.send(mod.Id, manager, "URLsForDirectory:inDomains:", .{ downloads_directory, user_domain });
        const folder = mod.ObjectiveC.send(mod.Id, urls, "firstObject", .{});
        if (folder == null) return "";
        return mod.ObjectiveC.utf8(mod.ObjectiveC.send(mod.Id, folder, "path", .{}));
    }

    /// Picks the slot's file: the suggested name made safe, or `name (2).ext`
    /// and on while a file of that name is there.
    ///
    /// - `slot`: the download.
    /// - `folder`: the Downloads folder.
    /// - `suggested`: the page's suggested name.
    /// - Returns: false when no name fits.
    fn choosePath(slot: *DownloadSlot, folder: []const u8, suggested: []const u8) bool {
        var name_buffer: [255]u8 = undefined;
        const name = Self.safeName(&name_buffer, suggested);
        const dot = std.mem.findScalarLast(u8, name, '.');
        const stem = if (dot) |at| if (at > 0) name[0..at] else name else name;
        const extension = if (dot) |at| if (at > 0) name[at..] else "" else "";
        var attempt: usize = 1;
        while (attempt < 1000) : (attempt += 1) {
            const filename = (if (attempt == 1)
                std.mem.print(&slot.filename, "{s}", .{name})
            else
                std.mem.print(&slot.filename, "{s} ({d}){s}", .{ stem, attempt, extension })) catch return false;
            const path = std.mem.print(&slot.path, "{s}/{s}", .{ folder, filename }) catch return false;
            slot.filename_length = filename.len;
            slot.path_length = path.len;
            if (!Self.exists(path)) return true;
        }
        return false;
    }

    /// A file name with no path separators or colons, never empty or hidden,
    /// and short enough to number (`max_name_bytes`); a long one keeps its
    /// extension and loses the end of its stem, never half a character.
    ///
    /// - `buffer`: where the name is made; at least `max_name_bytes` long.
    /// - `suggested`: the page's suggestion, UTF-8.
    /// - Returns: the name, a slice of `buffer`.
    fn safeName(buffer: []u8, suggested: []const u8) []const u8 {
        const trimmed = std.mem.trim(u8, suggested, " .\t\r\n");
        if (trimmed.len == 0) return "download";
        const limit = @min(buffer.len, max_name_bytes);
        const dot = std.mem.findScalarLast(u8, trimmed, '.');
        const extension = if (trimmed.len > limit) if (dot) |at| if (at > 0 and trimmed.len - at <= max_extension_bytes) trimmed[at..] else "" else "" else "";
        const stem = Self.utf8Prefix(trimmed[0 .. trimmed.len - extension.len], limit - extension.len);
        @memcpy(buffer[0..stem.len], stem);
        @memcpy(buffer[stem.len..][0..extension.len], extension);
        const name = buffer[0 .. stem.len + extension.len];
        for (name) |*char| {
            if (char.* == '/' or char.* == ':' or char.* < 0x20) char.* = '-';
        }
        return name;
    }

    /// The longest start of `text` within `limit` bytes that ends on a whole UTF-8 character.
    ///
    /// - `text`: UTF-8 text.
    /// - `limit`: the most bytes.
    /// - Returns: a slice of `text`.
    fn utf8Prefix(text: []const u8, limit: usize) []const u8 {
        if (text.len <= limit) return text;
        var length = limit;
        // Back off the continuation bytes (10xxxxxx) of a character the cut would split.
        while (length > 0 and (text[length] & 0xC0) == 0x80) length -= 1;
        return text[0..length];
    }

    /// Whether a file is at `path`.
    ///
    /// - `path`: the path.
    /// - Returns: true when something is there.
    fn exists(path: []const u8) bool {
        var terminated: [1025]u8 = undefined;
        if (path.len >= terminated.len) return true;
        @memcpy(terminated[0..path.len], path);
        terminated[path.len] = 0;
        // A path that is not UTF-8 counts as taken: it could never be saved to.
        const string = mod.ObjectiveC.string(@ptrCast(&terminated));
        if (string == null) return true;
        const manager = mod.ObjectiveC.send(mod.Id, mod.ObjectiveC.class("NSFileManager"), "defaultManager", .{});
        return mod.ObjectiveC.send(u8, manager, "fileExistsAtPath:", .{string}) != 0;
    }
};

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
}

test "wk download delegate makes a suggested name safe" {
    var buffer: [255]u8 = undefined;
    try std.testing.expectEqualStrings("report-2026.pdf", WkDownloadDelegate.safeName(&buffer, "report/2026.pdf"));
    try std.testing.expectEqualStrings("a-b", WkDownloadDelegate.safeName(&buffer, " a:b "));
    try std.testing.expectEqualStrings("download", WkDownloadDelegate.safeName(&buffer, "..."));
}

test "wk download delegate cuts a long name on a whole character, keeping its extension" {
    var buffer: [255]u8 = undefined;
    // One letter and 85 three-byte characters: 256 bytes, the cut falling mid-character.
    var suggested_buffer: [300]u8 = undefined;
    var suggested_writer = std.Io.Writer.fixed(&suggested_buffer);
    try suggested_writer.writeAll("a");
    for (0..85) |_| try suggested_writer.writeAll("\u{6587}");
    try suggested_writer.writeAll(".pdf");
    const suggested = suggested_writer.buffered();
    const name = WkDownloadDelegate.safeName(&buffer, suggested);
    try std.testing.expect(name.len <= WkDownloadDelegate.max_name_bytes);
    try std.testing.expect(std.unicode.utf8ValidateSlice(name));
    try std.testing.expect(std.mem.endsWith(u8, name, ".pdf"));
    try std.testing.expect(std.mem.startsWith(u8, name, "a\u{6587}"));
    // A long name with no short extension is cut as a whole.
    const long: [300]u8 = @splat('x');
    const plain = WkDownloadDelegate.safeName(&buffer, &long);
    try std.testing.expectEqual(WkDownloadDelegate.max_name_bytes, plain.len);
}

test "wk download delegate numbers a long name already taken, within the name's room" {
    if (comptime sdl.os_tag != .macos) return error.SkipZigTest;
    const pool = mod.ObjectiveC.pushPool();
    defer mod.ObjectiveC.popPool(pool);
    var temporary = std.testing.tmpDir(.{});
    defer temporary.cleanup();
    const folder = try temporary.dir.realPathFileAlloc(std.testing.io, ".", std.testing.allocator);
    defer std.testing.allocator.free(folder);
    var suggested_buffer: [310]u8 = undefined;
    var suggested_writer = std.Io.Writer.fixed(&suggested_buffer);
    for (0..100) |_| try suggested_writer.writeAll("\u{6587}");
    try suggested_writer.writeAll(".pdf");
    const suggested = suggested_writer.buffered();
    var slot: DownloadSlot = .{};
    try std.testing.expect(WkDownloadDelegate.choosePath(&slot, folder, suggested));
    try temporary.dir.writeFile(std.testing.io, .{ .sub_path = slot.filename[0..slot.filename_length], .data = "x" });
    try std.testing.expect(WkDownloadDelegate.choosePath(&slot, folder, suggested));
    const numbered = slot.filename[0..slot.filename_length];
    try std.testing.expect(std.mem.endsWith(u8, numbered, " (2).pdf"));
    try std.testing.expect(std.unicode.utf8ValidateSlice(numbered));
    try std.testing.expect(WkDownloadDelegate.fileUrl(slot.path[0..slot.path_length]) != null);
}

test "wk download delegate numbers a name already taken in the folder" {
    if (comptime sdl.os_tag != .macos) return error.SkipZigTest;
    const pool = mod.ObjectiveC.pushPool();
    defer mod.ObjectiveC.popPool(pool);
    var temporary = std.testing.tmpDir(.{});
    defer temporary.cleanup();
    try temporary.dir.writeFile(std.testing.io, .{ .sub_path = "movie.mp4", .data = "x" });
    const folder = try temporary.dir.realPathFileAlloc(std.testing.io, ".", std.testing.allocator);
    defer std.testing.allocator.free(folder);
    var slot: DownloadSlot = .{};
    try std.testing.expect(WkDownloadDelegate.choosePath(&slot, folder, "movie.mp4"));
    try std.testing.expectEqualStrings("movie (2).mp4", slot.filename[0..slot.filename_length]);
    try std.testing.expect(WkDownloadDelegate.choosePath(&slot, folder, "notes"));
    try std.testing.expectEqualStrings("notes", slot.filename[0..slot.filename_length]);
}
