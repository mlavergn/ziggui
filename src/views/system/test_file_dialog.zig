//! A fake `FileDialogBackend` for tests, the views' and an app's: one panel
//! at a time, its request kept for the test to inspect, answered by the test
//! with `answer` or `cancel`, as the user would answer the system's panel. Its
//! state is one shared value, since a backend's pointers carry no context.

const std = @import("std");
const log = std.log.scoped(.ziggui_test_file_dialog);
const mod = @import("module.zig");

/// The fake file dialog: install it, drive it, uninstall it.
pub const TestFileDialog = struct {
    const Self = @This();

    /// The one fake.
    var instance: Self = .{};
    /// The room the last request's copy is kept in.
    // SAFETY: `show` copies into it through `copy_allocator` before `request` reads it.
    var copy_buffer: [16 * 1024]u8 = undefined;

    /// The fake's backend.
    const backend: mod.FileDialogBackend = .{ .show = Self.show };

    /// Refuses to show a panel, as a platform that cannot.
    refuse_show: bool = false,
    /// How many panels were shown.
    shown: usize = 0,
    /// Whether a panel is up.
    up: bool = false,
    /// The last panel's request, copied into `copy_buffer`.
    last_request: mod.FileDialogRequest = .{ .kind = .openFile },
    /// The last panel's starting place as the platform would get it, null for none.
    last_location: ?[]const u8 = null,
    /// Holds the copies, emptied at each panel.
    copy_allocator: std.heap.FixedBufferAllocator = std.heap.FixedBufferAllocator.init(&copy_buffer),

    /// Installs the fake, fresh, as the backend `FileDialog` shows panels through.
    ///
    /// - Returns: the fake, to drive.
    pub fn install() *Self {
        instance = .{};
        mod.FileDialog.setBackend(&backend);
        return &instance;
    }

    /// Uninstalls the fake, landing a cancel on a panel still up and taking
    /// any outcome not taken, so the shared dialog is free for the next test.
    ///
    /// - `self`: the fake.
    pub fn uninstall(self: *Self) void {
        if (self.up) self.cancel();
        switch (mod.FileDialog.shared().takeResult(std.heap.page_allocator)) {
            .picked => |path| std.heap.page_allocator.free(path),
            .none, .canceled => {},
        }
        mod.FileDialog.setBackend(null);
    }

    /// Picks `path` in the panel up, as the user would; nothing without one.
    ///
    /// - `self`: the fake.
    /// - `path`: the path picked.
    pub fn answer(self: *Self, path: []const u8) void {
        if (!self.up) return;
        self.up = false;
        mod.FileDialog.shared().finish(path);
    }

    /// Cancels the panel up, as the user would; nothing without one.
    ///
    /// - `self`: the fake.
    pub fn cancel(self: *Self) void {
        if (!self.up) return;
        self.up = false;
        mod.FileDialog.shared().finish(null);
    }

    /// Whether a panel is up.
    ///
    /// - `self`: the fake.
    /// - Returns: true while one is.
    pub fn isUp(self: *const Self) bool {
        return self.up;
    }

    /// The last panel's request: its kind, filters, content types, folder, name, title and prompt.
    ///
    /// - `self`: the fake.
    /// - Returns: the copy, valid until the next panel.
    pub fn request(self: *const Self) *const mod.FileDialogRequest {
        return &self.last_request;
    }

    /// The last panel's starting place, as the platform would get it (a directory with its trailing `/`).
    ///
    /// - `self`: the fake.
    /// - Returns: the location, or null when none was named.
    pub fn location(self: *const Self) ?[]const u8 {
        return self.last_location;
    }

    /// Shows the fake panel, keeping a copy of its request.
    ///
    /// - `incoming`: the request.
    /// - Returns: true, or false when refusing (or the copy does not fit, logged).
    fn show(incoming: *const mod.FileDialogRequest) bool {
        if (instance.refuse_show) return false;
        instance.copy_allocator.reset();
        instance.keep(incoming) catch |err| {
            log.warn("the fake's request copy does not fit its {d} bytes [{t}]", .{ copy_buffer.len, err });
            return false;
        };
        instance.shown += 1;
        instance.up = true;
        return true;
    }

    /// Copies a request into the fake's room.
    ///
    /// - `self`: the fake.
    /// - `incoming`: the request.
    /// - Returns: nothing; propagates running out of room.
    fn keep(self: *Self, incoming: *const mod.FileDialogRequest) std.mem.Allocator.Error!void {
        const allocator = self.copy_allocator.allocator();
        const filters = try allocator.alloc(mod.FileFilter, incoming.filters.len);
        for (filters, incoming.filters) |*filter, source| filter.* = .{
            .name = try allocator.dupeSentinel(u8, source.name, 0),
            .pattern = try allocator.dupeSentinel(u8, source.pattern, 0),
        };
        const content_types = try allocator.alloc([]const u8, incoming.content_types.len);
        for (content_types, incoming.content_types) |*content_type, source| content_type.* = try allocator.dupe(u8, source);
        self.last_request = .{
            .kind = incoming.kind,
            .filters = filters,
            .content_types = content_types,
            .directory = try Self.dupeOptional(allocator, incoming.directory),
            .file_name = try Self.dupeOptional(allocator, incoming.file_name),
            .default_location = try Self.dupeOptional(allocator, incoming.default_location),
            .title = try Self.dupeOptional(allocator, incoming.title),
            .prompt = try Self.dupeOptional(allocator, incoming.prompt),
        };
        self.last_location = null;
        if (incoming.hasLocation()) {
            var written: std.Io.Writer.Allocating = .init(allocator);
            incoming.writeLocation(&written.writer) catch return error.OutOfMemory;
            self.last_location = written.written();
        }
    }

    /// Copies an optional string.
    ///
    /// - `allocator`: owns the copy.
    /// - `value`: the string, or null.
    /// - Returns: the copy, or null.
    fn dupeOptional(allocator: std.mem.Allocator, value: ?[]const u8) std.mem.Allocator.Error!?[]const u8 {
        const text = value orelse return null;
        return try allocator.dupe(u8, text);
    }
};

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
}

test "the fake refuses a panel when told to, and answers only the panel up" {
    const fake = TestFileDialog.install();
    defer fake.uninstall();
    fake.refuse_show = true;
    try std.testing.expect(!mod.FileDialog.shared().openFile(&.{}, null));
    try std.testing.expectEqual(@as(usize, 0), fake.shown);
    fake.refuse_show = false;
    // No panel: an answer lands nowhere.
    fake.answer("/tmp/ignored");
    try std.testing.expect(mod.FileDialog.shared().takeResult(std.testing.allocator) == .none);
}

test "uninstalling the fake frees the shared dialog for the next panel" {
    const fake = TestFileDialog.install();
    try std.testing.expect(mod.FileDialog.shared().open(.{}));
    fake.uninstall();
    try std.testing.expect(!mod.FileDialog.shared().isOpen());

    const again = TestFileDialog.install();
    defer again.uninstall();
    try std.testing.expect(mod.FileDialog.shared().open(.{}));
    again.answer("/tmp/picked");
}
