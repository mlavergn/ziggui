//! The documents macOS hands the app to open (`open -a <app> <path>`,
//! Finder's Open With, a file dropped on the Dock icon): an `aevt/odoc`
//! Apple event. AppKit's own handler suspends that event, and with SDL
//! (which calls `finishLaunching` itself) it replies only after a five-second
//! timeout, holding back a launching app's window until then. This handler
//! takes the event's paths at once, so the event is answered as it returns,
//! and the loop hands them to the app's drop handler on its next pass, as
//! SDL's drop did.

const std = @import("std");
const log = std.log.scoped(.ziggui_open_documents);
const mod = @import("module.zig");
const sdl = @import("../module.zig");

/// The `aevt/odoc` handler and the paths it took, waiting for the loop.
pub const OpenDocuments = struct {
    const Self = @This();

    /// `kCoreEventClass`.
    pub const event_class: u32 = Self.fourCharCode("aevt");
    /// `kAEOpenDocuments`.
    pub const event_id: u32 = Self.fourCharCode("odoc");
    /// `keyDirectObject`: the event's list of files.
    pub const direct_object: u32 = Self.fourCharCode("----");
    /// The class answering the event (`handleOpenDocuments:withReplyEvent:`).
    const class_name = "ZigguiOpenDocuments";

    /// The paths taken, oldest first, each owned (`std.heap.c_allocator`).
    paths: std.ArrayList([]u8) = .empty,
    /// The handler object, kept for the process; null until `install`.
    handler: mod.Id = null,

    /// The process's documents.
    var shared_documents: Self = .{};

    /// The process's documents.
    ///
    /// - Returns: the singleton.
    pub fn shared() *Self {
        return &shared_documents;
    }

    /// Answers `aevt/odoc` from here on, in place of AppKit's handler. Call
    /// after `SDL_Init`, which runs `finishLaunching` (where AppKit installs
    /// its own), and before the loop first pumps events, where a launch's
    /// event waits. A second call does nothing.
    ///
    /// - `self`: the documents.
    pub fn install(self: *Self) void {
        if (self.handler != null) return;
        const class = mod.ObjectiveC.defineClass(class_name, "NSObject", &.{
            .{ .selector = "handleOpenDocuments:withReplyEvent:", .implementation = @ptrCast(&Self.handleOpenDocuments), .types = "v@:@@" },
        });
        if (class == null) return log.warn("cannot define {s}; AppKit answers open-document events", .{class_name});
        self.handler = mod.ObjectiveC.new(class_name);
        const manager = mod.ObjectiveC.send(mod.Id, mod.ObjectiveC.class("NSAppleEventManager"), "sharedAppleEventManager", .{});
        mod.ObjectiveC.send(void, manager, "setEventHandler:andSelector:forEventClass:andEventID:", .{ self.handler, mod.ObjectiveC.selectorNamed("handleOpenDocuments:withReplyEvent:"), event_class, event_id });
    }

    /// Hands each path taken to `handler`, oldest first, and forgets them;
    /// with no handler they are dropped.
    ///
    /// - `self`: the documents.
    /// - `handler`: the app's drop handler, or null for none.
    pub fn deliver(self: *Self, handler: ?*const fn (path: []const u8) void) void {
        if (self.paths.items.len == 0) return;
        defer self.forget();
        const drop = handler orelse return log.info("{d} documents to open, and no drop handler", .{self.paths.items.len});
        for (self.paths.items) |path| drop(path);
    }

    /// Takes the files an `aevt/odoc` event names: a list in its direct
    /// object, or a single file there.
    ///
    /// - `self`: the documents.
    /// - `event`: the `NSAppleEventDescriptor`.
    pub fn take(self: *Self, event: mod.Id) void {
        const files = mod.ObjectiveC.send(mod.Id, event, "paramDescriptorForKeyword:", .{direct_object});
        if (files == null) return log.warn("an open-document event names no files", .{});
        const count = mod.ObjectiveC.send(isize, files, "numberOfItems", .{});
        if (count == 0) return self.keep(files);
        var index: isize = 1;
        while (index <= count) : (index += 1) self.keep(mod.ObjectiveC.send(mod.Id, files, "descriptorAtIndex:", .{index}));
    }

    /// Frees the paths taken.
    ///
    /// - `self`: the documents.
    fn forget(self: *Self) void {
        for (self.paths.items) |path| std.heap.c_allocator.free(path);
        self.paths.clearAndFree(std.heap.c_allocator);
    }

    /// Keeps one file's path, its bytes as the file system spells them.
    ///
    /// - `self`: the documents.
    /// - `file`: the file's descriptor (an alias, a bookmark or a URL).
    fn keep(self: *Self, file: mod.Id) void {
        const url = mod.ObjectiveC.send(mod.Id, file, "fileURLValue", .{});
        const spelled = mod.ObjectiveC.send(?[*:0]const u8, url, "fileSystemRepresentation", .{}) orelse return log.warn("an open-document event names something that is not a file", .{});
        const path = std.heap.c_allocator.dupe(u8, std.mem.span(spelled)) catch |err| return log.warn("cannot keep a document to open: {s}", .{@errorName(err)});
        self.paths.append(std.heap.c_allocator, path) catch |err| {
            std.heap.c_allocator.free(path);
            return log.warn("cannot keep a document to open: {s}", .{@errorName(err)});
        };
    }

    /// The `aevt/odoc` handler: takes the paths and asks the UI thread to
    /// hand them over (`App.noteSystemRequest`). The event is answered as
    /// this returns.
    ///
    /// - `receiver`: the handler object; unused.
    /// - `selector`: the selector; unused.
    /// - `event`: the event.
    /// - `reply`: the reply event; unused.
    fn handleOpenDocuments(receiver: mod.Id, selector: mod.Id, event: mod.Id, reply: mod.Id) callconv(.c) void {
        _ = receiver;
        _ = selector;
        _ = reply;
        Self.shared().take(event);
        sdl.App.noteSystemRequest();
    }

    /// A four-character code as Apple's headers spell one (`'aevt'`).
    ///
    /// - `text`: the four characters.
    /// - Returns: the code.
    fn fourCharCode(comptime text: *const [4]u8) u32 {
        return std.mem.readInt(u32, text, .big);
    }
};

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
}

test "the codes are Apple's" {
    try std.testing.expectEqual(@as(u32, 0x61657674), OpenDocuments.event_class);
    try std.testing.expectEqual(@as(u32, 0x6f646f63), OpenDocuments.event_id);
    try std.testing.expectEqual(@as(u32, 0x2d2d2d2d), OpenDocuments.direct_object);
}

/// The paths a test's drop handler heard.
const Heard = struct {
    const Self = @This();

    /// The paths, in order.
    var paths: std.ArrayList([]u8) = .empty;

    /// Keeps a path, as an app's drop handler would open it.
    ///
    /// - `path`: the path.
    fn drop(path: []const u8) void {
        const copy = std.testing.allocator.dupe(u8, path) catch @panic("oom");
        Self.paths.append(std.testing.allocator, copy) catch @panic("oom");
    }

    /// Frees what was heard.
    fn clear() void {
        for (Self.paths.items) |path| std.testing.allocator.free(path);
        Self.paths.clearAndFree(std.testing.allocator);
    }
};

test "an open-document event's files reach the drop handler, oldest first, once" {
    if (comptime sdl.os_tag != .macos) return error.SkipZigTest;
    const pool = mod.ObjectiveC.pushPool();
    defer mod.ObjectiveC.popPool(pool);
    defer Heard.clear();
    const descriptor = mod.ObjectiveC.class("NSAppleEventDescriptor");
    const files = mod.ObjectiveC.send(mod.Id, descriptor, "listDescriptor", .{});
    for ([_][*:0]const u8{ "/tmp/ziggui open/one.txt", "/tmp" }) |path| {
        const url = mod.ObjectiveC.send(mod.Id, mod.ObjectiveC.class("NSURL"), "fileURLWithPath:", .{mod.ObjectiveC.string(path)});
        // Index 0 appends.
        mod.ObjectiveC.send(void, files, "insertDescriptor:atIndex:", .{ mod.ObjectiveC.send(mod.Id, descriptor, "descriptorWithFileURL:", .{url}), @as(isize, 0) });
    }
    const make = mod.ObjectiveC.messenger(fn (mod.Id, mod.Id, u32, u32, mod.Id, i16, i32) callconv(.c) mod.Id);
    const event = make(descriptor, mod.ObjectiveC.selectorNamed("appleEventWithEventClass:eventID:targetDescriptor:returnID:transactionID:"), OpenDocuments.event_class, OpenDocuments.event_id, null, -1, 0);
    mod.ObjectiveC.send(void, event, "setParamDescriptor:forKeyword:", .{ files, OpenDocuments.direct_object });

    var documents: OpenDocuments = .{};
    documents.take(event);
    documents.deliver(&Heard.drop);
    try std.testing.expectEqual(@as(usize, 2), Heard.paths.items.len);
    try std.testing.expectEqualStrings("/tmp/ziggui open/one.txt", Heard.paths.items[0]);
    // A folder's URL keeps no trailing slash in its file-system spelling.
    try std.testing.expectEqualStrings("/tmp", Heard.paths.items[1]);
    // Delivered once: nothing is left for the next pass.
    documents.deliver(&Heard.drop);
    try std.testing.expectEqual(@as(usize, 2), Heard.paths.items.len);
}

test "documents with no drop handler are dropped, not kept" {
    if (comptime sdl.os_tag != .macos) return error.SkipZigTest;
    const pool = mod.ObjectiveC.pushPool();
    defer mod.ObjectiveC.popPool(pool);
    const url = mod.ObjectiveC.send(mod.Id, mod.ObjectiveC.class("NSURL"), "fileURLWithPath:", .{mod.ObjectiveC.string("/tmp")});
    const file = mod.ObjectiveC.send(mod.Id, mod.ObjectiveC.class("NSAppleEventDescriptor"), "descriptorWithFileURL:", .{url});
    var documents: OpenDocuments = .{};
    documents.keep(file);
    try std.testing.expectEqual(@as(usize, 1), documents.paths.items.len);
    documents.deliver(null);
    try std.testing.expectEqual(@as(usize, 0), documents.paths.items.len);
}
