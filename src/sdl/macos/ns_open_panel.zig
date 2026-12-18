//! The macOS open panel ziggui shows itself, for a `FileDialogRequest` that
//! names Uniform Type Identifiers: AppKit's `NSOpenPanel` through the
//! Objective-C runtime, its `allowedContentTypes` the `UTType`s the
//! identifiers name. SDL's own Cocoa panel types every filter pattern with
//! `[UTType typeWithFilenameExtension:]`, which conforms to `public.data`, so
//! a package (`com.apple.application-bundle`, an `.app`) can never be picked
//! through a filter; named by its identifier here, it can, picked whole
//! (`treatsFilePackagesAsDirectories` off).
//!
//! The panel runs as a sheet on SDL's window (alone when there is none), on
//! the UI thread. The completion handler, an `ObjectiveCBlock` capturing the
//! panel (retained until it runs, copied by AppKit into memory of its own),
//! hands the picked path to `FileDialog.finish`, which wakes the loop. Every
//! selector is checked with `respondsToSelector:` before it is sent, since an
//! Objective-C exception would abort the process; when something is missing
//! (an older system, an identifier no `UTType` knows) `show` returns false
//! and the caller shows SDL's panel instead. macOS only.

const std = @import("std");
const log = std.log.scoped(.ziggui_ns_open_panel);
const mod = @import("module.zig");
const sdl = @import("../module.zig");
const views = @import("views");
const sdl_c = @import("sdl_c");

/// The completion handler's function: the block, the `NSModalResponse`.
const CompletionInvoke = fn (block: *anyopaque, response: isize) callconv(.c) void;

/// AppKit's open panel, for content types.
pub const NsOpenPanel = struct {
    const Self = @This();

    /// `NSModalResponseOK`: the user picked.
    const response_ok: isize = 1;
    /// `NSUTF8StringEncoding`.
    const utf8_encoding: usize = 4;
    /// The panel selectors `show` sends, each checked first.
    const panel_selectors = [_][*:0]const u8{
        "setCanChooseFiles:",
        "setCanChooseDirectories:",
        "setAllowsMultipleSelection:",
        "setTreatsFilePackagesAsDirectories:",
        "setAllowedContentTypes:",
        "setDirectoryURL:",
        "setTitle:",
        "setPrompt:",
        "beginWithCompletionHandler:",
        "beginSheetModalForWindow:completionHandler:",
        "URLs",
    };

    /// Shows the open panel for one file of the request's content types, in
    /// its directory, and returns at once; the outcome lands through
    /// `FileDialog.finish`.
    ///
    /// - `request`: the panel, borrowed for the call.
    /// - `window`: SDL's window, the sheet's parent; null shows the panel alone.
    /// - Returns: true when it is up; false when AppKit lacks what it needs, or no identifier names a type.
    pub fn show(request: *const views.FileDialogRequest, window: ?*sdl_c.SDL_Window) bool {
        log.debug("{s}:{d} :: {s}", .{ @src().file, @src().line, @src().fn_name });
        const pool = mod.ObjectiveC.pushPool();
        defer mod.ObjectiveC.popPool(pool);
        const panel_class = mod.ObjectiveC.class("NSOpenPanel");
        if (panel_class == null or !Self.answers(panel_class, "openPanel")) return false;
        const panel = mod.ObjectiveC.send(mod.Id, panel_class, "openPanel", .{});
        if (panel == null) return false;
        for (panel_selectors) |selector| {
            if (Self.answers(panel, selector)) continue;
            log.info("NSOpenPanel does not answer {s}", .{selector});
            return false;
        }
        const types = Self.contentTypes(request.content_types);
        if (types == null) return false;

        mod.ObjectiveC.send(void, panel, "setCanChooseFiles:", .{@as(u8, 1)});
        mod.ObjectiveC.send(void, panel, "setCanChooseDirectories:", .{@as(u8, 0)});
        mod.ObjectiveC.send(void, panel, "setAllowsMultipleSelection:", .{@as(u8, 0)});
        mod.ObjectiveC.send(void, panel, "setTreatsFilePackagesAsDirectories:", .{@as(u8, 0)});
        mod.ObjectiveC.send(void, panel, "setAllowedContentTypes:", .{types});
        if (request.directory) |directory| {
            const url = if (directory.len > 0) Self.directoryUrl(directory) else null;
            if (url != null) mod.ObjectiveC.send(void, panel, "setDirectoryURL:", .{url});
        }
        if (request.title) |title| mod.ObjectiveC.send(void, panel, "setTitle:", .{Self.string(title)});
        if (request.prompt) |prompt| mod.ObjectiveC.send(void, panel, "setPrompt:", .{Self.string(prompt)});

        // Held until the completion runs, which releases it.
        _ = mod.ObjectiveC.retain(panel);
        // AppKit copies the block before this returns; the panel outlives the copy's call.
        var block = mod.ObjectiveCBlock(CompletionInvoke).init(&Self.completed, panel);
        const handler: *anyopaque = @ptrCast(&block);
        const ns_window = Self.nsWindow(window);
        if (ns_window != null) {
            mod.ObjectiveC.send(void, panel, "beginSheetModalForWindow:completionHandler:", .{ ns_window, handler });
        } else {
            mod.ObjectiveC.send(void, panel, "beginWithCompletionHandler:", .{handler});
        }
        return true;
    }

    /// The panel's completion, on the UI thread: records the picked path (or
    /// a cancel; `finish` wakes the loop) and lets the panel go.
    ///
    /// - `block`: AppKit's copy of the block, capturing the panel.
    /// - `response`: how the panel ended.
    fn completed(block: *anyopaque, response: isize) callconv(.c) void {
        const panel = mod.ObjectiveCBlock(CompletionInvoke).contextOf(block);
        const pool = mod.ObjectiveC.pushPool();
        defer mod.ObjectiveC.popPool(pool);
        views.FileDialog.shared().finish(if (response == response_ok) Self.pickedPath(panel) else null);
        mod.ObjectiveC.release(panel);
    }

    /// The path the panel's first URL names.
    ///
    /// - `panel`: the panel.
    /// - Returns: the path, valid while the pool around the call lives; null when it names none.
    fn pickedPath(panel: mod.Id) ?[]const u8 {
        const urls = mod.ObjectiveC.send(mod.Id, panel, "URLs", .{});
        if (urls == null) return null;
        const url = mod.ObjectiveC.send(mod.Id, urls, "firstObject", .{});
        if (url == null) return null;
        const path = mod.ObjectiveC.utf8(mod.ObjectiveC.send(mod.Id, url, "path", .{}));
        return if (path.len > 0) path else null;
    }

    /// The `UTType`s the identifiers name, as an autoreleased `NSArray`; an
    /// identifier no type knows is left out.
    ///
    /// - `identifiers`: the Uniform Type Identifiers.
    /// - Returns: the array, or null when `UTType` is missing or no identifier names a type.
    fn contentTypes(identifiers: []const []const u8) mod.Id {
        const type_class = mod.ObjectiveC.class("UTType");
        if (type_class == null or !Self.answers(type_class, "typeWithIdentifier:")) {
            log.info("UniformTypeIdentifiers has no UTType here", .{});
            return null;
        }
        const types = mod.ObjectiveC.send(mod.Id, mod.ObjectiveC.class("NSMutableArray"), "array", .{});
        if (types == null) return null;
        var count: usize = 0;
        for (identifiers) |identifier| {
            const content_type = mod.ObjectiveC.send(mod.Id, type_class, "typeWithIdentifier:", .{Self.string(identifier)});
            if (content_type == null) {
                log.info("no UTType is named {s}", .{identifier});
                continue;
            }
            mod.ObjectiveC.send(void, types, "addObject:", .{content_type});
            count += 1;
        }
        return if (count > 0) types else null;
    }

    /// An autoreleased file `NSURL` for a folder.
    ///
    /// - `directory`: the folder's path.
    /// - Returns: the URL, or nil.
    fn directoryUrl(directory: []const u8) mod.Id {
        const path = Self.string(directory);
        if (path == null) return null;
        return mod.ObjectiveC.send(mod.Id, mod.ObjectiveC.class("NSURL"), "fileURLWithPath:isDirectory:", .{ path, @as(u8, 1) });
    }

    /// An autoreleased `NSString` from UTF-8 that need not be NUL-terminated.
    ///
    /// - `text`: the string.
    /// - Returns: the string object, or nil when it is not UTF-8.
    fn string(text: []const u8) mod.Id {
        const allocated = mod.ObjectiveC.send(mod.Id, mod.ObjectiveC.class("NSString"), "alloc", .{});
        const created = mod.ObjectiveC.send(mod.Id, allocated, "initWithBytes:length:encoding:", .{ @as(?*const anyopaque, text.ptr), text.len, utf8_encoding });
        mod.ObjectiveC.autorelease(created);
        return created;
    }

    /// SDL's window's `NSWindow`.
    ///
    /// - `window`: SDL's window, or null.
    /// - Returns: the `NSWindow`, or nil.
    fn nsWindow(window: ?*sdl_c.SDL_Window) mod.Id {
        const sdl_window = window orelse return null;
        return sdl_c.SDL_GetPointerProperty(sdl_c.SDL_GetWindowProperties(sdl_window), sdl_c.SDL_PROP_WINDOW_COCOA_WINDOW_POINTER, null);
    }

    /// Whether an object (or a class, for its class methods) answers a selector.
    ///
    /// - `object`: the object or class.
    /// - `selector`: the selector's name.
    /// - Returns: true when it does.
    fn answers(object: mod.Id, selector: [*:0]const u8) bool {
        return mod.ObjectiveC.send(u8, object, "respondsToSelector:", .{mod.ObjectiveC.selectorNamed(selector)}) != 0;
    }
};

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
}

test "the open panel's content types are the UTTypes the identifiers name" {
    if (comptime sdl.os_tag != .macos) return error.SkipZigTest;
    const pool = mod.ObjectiveC.pushPool();
    defer mod.ObjectiveC.popPool(pool);
    // No panel is made: only the types it would accept.
    const types = NsOpenPanel.contentTypes(&.{ "com.apple.application-bundle", "org.example.no-such-type" });
    try std.testing.expect(types != null);
    try std.testing.expectEqual(@as(usize, 1), mod.ObjectiveC.send(usize, types, "count", .{}));
    try std.testing.expectEqual(@as(mod.Id, null), NsOpenPanel.contentTypes(&.{"org.example.no-such-type"}));
    const url = NsOpenPanel.directoryUrl("/Applications");
    try std.testing.expectEqualStrings("/Applications", mod.ObjectiveC.utf8(mod.ObjectiveC.send(mod.Id, url, "path", .{})));
    try std.testing.expect(mod.ObjectiveC.send(u8, url, "hasDirectoryPath", .{}) != 0);
}
