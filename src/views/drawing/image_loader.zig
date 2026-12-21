//! Images by key, fetched by the app's function and decoded off the UI
//! thread, kept once loaded: SwiftUI's `AsyncImage`, with the fetching the
//! app's own (ziggui holds no network client).

const std = @import("std");
const log = std.log.scoped(.ziggui_image_loader);
const mod = @import("module.zig");
const views = @import("../module.zig");
const renderer = @import("renderer");
const task = @import("task");

/// How an `ImageLoader` gets an image's bytes: the app's function, run on a
/// background thread (an HTTP fetch, a cache read).
pub const ImageLoaderFetch = struct {
    const Self = @This();

    /// What the function gets back.
    context: *anyopaque,
    /// Fetches a key's encoded bytes, off the UI thread.
    ///
    /// - `context`: `context`.
    /// - `allocator`: owns the returned bytes.
    /// - `key`: the image's key (a URL).
    /// - Returns: the bytes, or null when there are none.
    function: *const fn (context: *anyopaque, allocator: std.mem.Allocator, key: []const u8) ?[]u8,
};

/// Where a key's image stands.
const ImageLoaderState = enum {
    const Self = @This();

    /// Asked for; waiting for its batch.
    pending,
    /// Loaded.
    ready,
    /// Fetched or decoded nothing: never asked again.
    failed,
};

/// One key's image.
const ImageLoaderEntry = struct {
    const Self = @This();

    /// Where it stands.
    state: ImageLoaderState = .pending,
    /// The image, once ready; its pixels owned by the loader.
    image: ?renderer.Image = null,
    /// When it was last asked for, on the loader's own count: the least
    /// recently asked for goes first past `capacity`.
    used: u64 = 0,
};

/// A batch of keys a task fetches and decodes. Its loader owns it: the task
/// fills it and marks it finished, then wakes the UI thread with a callback
/// on the loader (`Task.main`), and the loader takes it as that callback runs
/// or at its next ask, whichever comes first. The queue holds only the
/// callback, so a loader going (`Task.forget`) leaves nothing queued to free.
const ImageLoaderBatch = struct {
    const Self = @This();

    /// Thread-safe; owns the keys and the images.
    allocator: std.mem.Allocator,
    /// The keys, owned.
    keys: [][]u8,
    /// Each key's image, once decoded.
    images: []?renderer.Image,
    /// Set by the task once it touches the batch no more; the loader takes
    /// it only then. Stored with `.release` after the last write to `images`
    /// and loaded with `.acquire`, so a loader reading true sees every image.
    finished: std.atomic.Value(bool) = std.atomic.Value(bool).init(false),

    /// Frees the batch and what it still holds (images its loader did not take).
    ///
    /// - `self`: the batch; freed.
    pub fn deinit(self: *Self) void {
        for (self.images) |found| if (found) |image| mod.ImageDecoder.free(self.allocator, image);
        for (self.keys) |key| self.allocator.free(key);
        self.allocator.free(self.images);
        self.allocator.free(self.keys);
        self.allocator.destroy(self);
    }

    /// Fetches and decodes the batch's keys (nothing more once canceled, its
    /// loader going), marks it finished, then wakes the UI thread to take it.
    /// Never dereferences the loader: `landed` only carries its address.
    ///
    /// - `handle`: the task's own handle, which the hand-back is tagged with,
    ///   so a canceled task's is dropped on any `Io` (a fiber one too).
    /// - `self`: the batch.
    /// - `io`: the task's IO, asked whether it was canceled.
    /// - `fetch`: the app's fetch.
    /// - `max_side`: the largest side kept.
    /// - `landed`: the loader's callback taking the batch, run on the UI thread.
    fn work(handle: task.Task, self: *Self, io: std.Io, fetch: ImageLoaderFetch, max_side: u32, landed: views.Callback) void {
        // Nothing to decode with (headless, in tests): nothing fetched.
        const decodes = mod.ImageDecoder.hasBackend();
        for (self.keys, self.images) |key, *slot| {
            if (!decodes) break;
            io.checkCancel() catch break;
            const bytes = fetch.function(fetch.context, self.allocator, key) orelse continue;
            defer self.allocator.free(bytes);
            slot.* = mod.ImageDecoder.decode(self.allocator, bytes, max_side);
        }
        // The last touch of the batch: the loader may take and free it from here on.
        self.finished.store(true, .release);
        // Dropped when the loader is forgotten (its context), with nothing to
        // free; dropped for want of room, the loader's next ask takes the batch.
        task.Task.main(.{ .callback = landed, .task = handle });
    }
};

/// Images by key (a logo's URL), each fetched by the app's function and
/// decoded (`ImageDecoder`, scaled to `max_side`) on a background task in
/// batches, then kept: at most `capacity` of them, the least recently asked
/// for going first (and fetched again if asked for after). App-owned at a
/// stable address. `image` answers what is loaded and asks for what is not;
/// the loop wakes as a batch lands, so a view asking each frame draws the
/// image once it comes. A key that fails is not asked again while it is kept.
/// The batch out is the loader's own: its task touches the batch alone,
/// never the loader, and `deinit` frees the batch once the task has ended.
pub const ImageLoader = struct {
    const Self = @This();

    /// The most keys one task fetches.
    const batch_limit: usize = 12;

    /// Thread-safe; owns the keys and the images.
    allocator: std.mem.Allocator,
    /// The tasks' scheduler.
    io: std.Io,
    /// The app's fetch.
    fetch: ImageLoaderFetch,
    /// The largest side an image is kept at, in pixels.
    max_side: u32,
    /// Every key asked for, owned, and its image.
    entries: std.StringHashMapUnmanaged(ImageLoaderEntry) = .empty,
    /// Keys asked for and not yet in a batch (borrowed from `entries`).
    waiting: std.ArrayList([]const u8) = .empty,
    /// The batch out, owned, until the loader takes it; null when none is.
    out: ?*ImageLoaderBatch = null,
    /// The task filling the batch out, to wait for as the loader goes.
    task: task.Task = .{},
    /// The most images kept decoded.
    capacity: usize = 256,
    /// Counts asks, for `ImageLoaderEntry.used`.
    asks: u64 = 0,

    /// Creates a loader.
    ///
    /// - `allocator`: thread-safe; owns the keys and the images.
    /// - `io`: the tasks' scheduler.
    /// - `fetch`: the app's fetch, run off the UI thread.
    /// - `max_side`: the largest side an image is kept at, in pixels.
    /// - Returns: the loader.
    pub fn init(allocator: std.mem.Allocator, io: std.Io, fetch: ImageLoaderFetch, max_side: u32) Self {
        log.debug("{s}:{d} :: {s}", .{ @src().file, @src().line, @src().fn_name });
        const self = Self{ .allocator = allocator, .io = io, .fetch = fetch, .max_side = max_side };
        return self;
    }

    /// Cancels a batch that is out and waits for its task to end (it fetches
    /// nothing more once canceled), so the app's fetch is never called after;
    /// drops the callback that would land it (`Task.forget` on the loader,
    /// its context); then frees the batch, unread, and every image. Called
    /// off the loop (an app's `deinit` after `App.run`), as the wait blocks.
    ///
    /// - `self`: the loader.
    pub fn deinit(self: *Self) void {
        log.debug("{s}:{d} :: {s}", .{ @src().file, @src().line, @src().fn_name });
        task.Task.forget(self);
        self.task.wait();
        if (self.out) |batch| {
            // Unfinished only when the wait gave up (logged): left, never
            // freed under a task that may still write it.
            if (batch.finished.load(.acquire)) batch.deinit() else log.warn("an image batch is left to its task", .{});
            self.out = null;
        }
        var entries = self.entries.iterator();
        while (entries.next()) |entry| {
            if (entry.value_ptr.image) |kept| mod.ImageDecoder.free(self.allocator, kept);
            self.allocator.free(entry.key_ptr.*);
        }
        self.entries.deinit(self.allocator);
        self.waiting.deinit(self.allocator);
    }

    /// A key's image: the loaded one, else null, having asked for it.
    ///
    /// - `self`: the loader.
    /// - `key`: the image's key; copied when first asked for.
    /// - Returns: the image, or null while it loads or when it failed.
    pub fn image(self: *Self, key: []const u8) ?renderer.Image {
        if (key.len == 0) return null;
        // A batch whose wake was lost lands here; keys left waiting go out.
        self.land();
        self.asks += 1;
        if (self.entries.getPtr(key)) |entry| {
            entry.used = self.asks;
            return entry.image;
        }
        const owned = self.allocator.dupe(u8, key) catch |err| {
            log.warn("image not asked for: {s}", .{@errorName(err)});
            return null;
        };
        self.entries.put(self.allocator, owned, .{ .used = self.asks }) catch |err| {
            log.warn("image not asked for: {s}", .{@errorName(err)});
            self.allocator.free(owned);
            return null;
        };
        self.waiting.append(self.allocator, owned) catch |err| {
            // Not left pending forever: forgotten, so a later ask tries again.
            log.warn("image not asked for: {s}", .{@errorName(err)});
            _ = self.entries.remove(owned);
            self.allocator.free(owned);
            return null;
        };
        self.next();
        return null;
    }

    /// Whether a batch is out or keys wait for one.
    ///
    /// - `self`: the loader.
    /// - Returns: true while images load.
    pub fn busy(self: *const Self) bool {
        return self.out != null or self.waiting.items.len > 0;
    }

    /// Takes the batch out once its task has finished it, then sends the
    /// next; with none out, sends the next. Run by the batch's callback on
    /// the UI thread, and at each ask, so a batch whose callback the queue
    /// dropped still lands.
    ///
    /// - `self`: the loader.
    fn land(self: *Self) void {
        if (self.out) |batch| {
            if (!batch.finished.load(.acquire)) return;
            self.out = null;
            self.take(batch);
            batch.deinit();
        }
        self.next();
    }

    /// Sends out the next batch, unless one is out.
    ///
    /// - `self`: the loader.
    fn next(self: *Self) void {
        if (self.out != null or self.waiting.items.len == 0) return;
        const count = @min(batch_limit, self.waiting.items.len);
        const batch = self.makeBatch(self.waiting.items[0..count]) catch |err| {
            log.warn("images not loaded: {s}", .{@errorName(err)});
            return;
        };
        self.waiting.replaceRangeAssumeCapacity(0, count, &.{});
        // Out before the task starts, as with no thread to be had it runs here.
        self.out = batch;
        self.task = task.Task.init(self.io, self, ImageLoaderBatch.work, .{ batch, self.io, self.fetch, self.max_side, views.Callback.init(Self, self, Self.land) });
    }

    /// A batch of keys, copied for the task.
    ///
    /// - `self`: the loader.
    /// - `keys`: the keys.
    /// - Returns: the batch; propagates allocation failure.
    fn makeBatch(self: *Self, keys: []const []const u8) !*ImageLoaderBatch {
        const batch = try self.allocator.create(ImageLoaderBatch);
        errdefer self.allocator.destroy(batch);
        const copies = try self.allocator.alloc([]u8, keys.len);
        var made: usize = 0;
        errdefer {
            for (copies[0..made]) |copy| self.allocator.free(copy);
            self.allocator.free(copies);
        }
        for (keys, copies) |key, *copy| {
            copy.* = try self.allocator.dupe(u8, key);
            made += 1;
        }
        const images = try self.allocator.alloc(?renderer.Image, keys.len);
        @memset(images, null);
        batch.* = .{ .allocator = self.allocator, .keys = copies, .images = images };
        return batch;
    }

    /// Takes a finished batch's images (moved out of it); `land` frees the
    /// batch and sends the next.
    ///
    /// - `self`: the loader.
    /// - `batch`: the batch.
    fn take(self: *Self, batch: *ImageLoaderBatch) void {
        for (batch.keys, batch.images) |key, *slot| {
            const entry = self.entries.getPtr(key) orelse continue;
            if (slot.*) |decoded| {
                // Its `used` stays when it was asked for: a just-landed image
                // is among the newest, never the first evicted.
                entry.state = .ready;
                entry.image = decoded;
                slot.* = null;
            } else entry.state = .failed;
        }
        self.evict();
    }

    /// Lets go of the least recently asked-for images past `capacity` (a key
    /// still waiting for its batch stays).
    ///
    /// - `self`: the loader.
    fn evict(self: *Self) void {
        while (self.entries.count() - self.pendingCount() > self.capacity) {
            var oldest: ?[]const u8 = null;
            var oldest_used: u64 = std.math.maxInt(u64);
            var entries = self.entries.iterator();
            while (entries.next()) |entry| {
                if (entry.value_ptr.state == .pending or entry.value_ptr.used >= oldest_used) continue;
                oldest = entry.key_ptr.*;
                oldest_used = entry.value_ptr.used;
            }
            const key = oldest orelse return;
            const removed = self.entries.fetchRemove(key).?;
            if (removed.value.image) |kept| mod.ImageDecoder.free(self.allocator, kept);
            self.allocator.free(removed.key);
        }
    }

    /// How many keys wait for a batch, or are in the one out.
    ///
    /// - `self`: the loader.
    /// - Returns: the count.
    fn pendingCount(self: *const Self) usize {
        var count: usize = 0;
        var entries = self.entries.valueIterator();
        while (entries.next()) |entry| {
            if (entry.state == .pending) count += 1;
        }
        return count;
    }
};

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
}

/// The tests' fetch and decoder: every key but "missing" fetches its own
/// bytes, which decode to a 1 × 1 image of the first byte.
const TestImages = struct {
    const Self = @This();

    /// The decoder's backend.
    const backend: mod.ImageDecoderBackend = .{ .decode = Self.decodeOf };

    /// How many keys were fetched; `.monotonic`, a count the test reads
    /// only after the batches landed (`finished`'s release and acquire).
    fetched: std.atomic.Value(usize) = std.atomic.Value(usize).init(0),

    /// Fetches a key.
    ///
    /// - `context`: the test images.
    /// - `allocator`: owns the bytes.
    /// - `key`: the key.
    /// - Returns: its bytes, or null for "missing".
    fn fetchOf(context: *anyopaque, allocator: std.mem.Allocator, key: []const u8) ?[]u8 {
        const self: *Self = @ptrCast(@alignCast(context));
        _ = self.fetched.fetchAdd(1, .monotonic);
        if (std.mem.eql(u8, key, "missing")) return null;
        return allocator.dupe(u8, key) catch |err| {
            log.warn("test image not fetched: {s}", .{@errorName(err)});
            return null;
        };
    }

    /// Decodes bytes to a 1 × 1 image of the first byte.
    ///
    /// - `allocator`: owns the pixels.
    /// - `bytes`: the bytes.
    /// - Returns: the image.
    fn decodeOf(allocator: std.mem.Allocator, bytes: []const u8) ?renderer.Image {
        const pixels = allocator.alloc(u8, 4) catch |err| {
            log.warn("test image not decoded: {s}", .{@errorName(err)});
            return null;
        };
        @memset(pixels, bytes[0]);
        return .{ .width = 1, .height = 1, .pixels = pixels };
    }
};

test "image loader fetches and decodes off the UI thread, keeps what loaded and never asks a failed key again" {
    mod.ImageDecoder.setBackend(&TestImages.backend);
    defer mod.ImageDecoder.setBackend(null);
    var images = TestImages{};
    var loader = ImageLoader.init(std.testing.allocator, std.testing.io, .{ .context = &images, .function = TestImages.fetchOf }, 64);
    defer loader.deinit();

    try std.testing.expect(loader.image("a") == null);
    try std.testing.expect(loader.image("missing") == null);
    var polls: usize = 0;
    while (loader.busy()) : (polls += 1) {
        if (polls == 5000) return error.Timeout;
        try std.testing.io.sleep(std.Io.Duration.fromMilliseconds(1), .awake);
        task.Task.drain();
    }
    try std.testing.expectEqual(@as(u8, 'a'), loader.image("a").?.pixels[0]);
    try std.testing.expect(loader.image("missing") == null);
    try std.testing.expectEqual(@as(usize, 2), images.fetched.load(.monotonic));
}

test "image loader keeps at most its capacity, letting the least recently asked for go" {
    mod.ImageDecoder.setBackend(&TestImages.backend);
    defer mod.ImageDecoder.setBackend(null);
    var images = TestImages{};
    var loader = ImageLoader.init(std.testing.allocator, std.testing.io, .{ .context = &images, .function = TestImages.fetchOf }, 64);
    defer loader.deinit();
    loader.capacity = 2;
    for ([_][]const u8{ "a", "b", "c" }) |key| {
        _ = loader.image(key);
        var polls: usize = 0;
        while (loader.busy()) : (polls += 1) {
            if (polls == 5000) return error.Timeout;
            try std.testing.io.sleep(std.Io.Duration.fromMilliseconds(1), .awake);
            task.Task.drain();
        }
        // "a" asked for again each time: "b" is the least recent when "c" lands.
        _ = loader.image("a");
    }
    try std.testing.expectEqual(@as(usize, 2), loader.entries.count());
    try std.testing.expect(loader.entries.get("b") == null);
    try std.testing.expect(loader.image("a") != null and loader.image("c") != null);
}

test "image loader keeps an image that just landed over older ones" {
    mod.ImageDecoder.setBackend(&TestImages.backend);
    defer mod.ImageDecoder.setBackend(null);
    var images = TestImages{};
    var loader = ImageLoader.init(std.testing.allocator, std.testing.io, .{ .context = &images, .function = TestImages.fetchOf }, 64);
    defer loader.deinit();
    loader.capacity = 2;
    // "a" and "b" land, then "c" is asked for and lands: "a" is the least
    // recently asked for and goes, never "c", the one just landed.
    for ([_][]const u8{ "a", "b", "c" }) |key| {
        _ = loader.image(key);
        var polls: usize = 0;
        while (loader.busy()) : (polls += 1) {
            if (polls == 5000) return error.Timeout;
            try std.testing.io.sleep(std.Io.Duration.fromMilliseconds(1), .awake);
            task.Task.drain();
        }
    }
    try std.testing.expect(loader.entries.get("a") == null);
    try std.testing.expect(loader.entries.get("c").?.state == .ready);
}

test "image loader fetches nothing it could not decode" {
    mod.ImageDecoder.setBackend(null);
    var images = TestImages{};
    var loader = ImageLoader.init(std.testing.allocator, std.testing.io, .{ .context = &images, .function = TestImages.fetchOf }, 64);
    defer loader.deinit();
    // No decoder (headless): the key is asked for and fails without a fetch.
    _ = loader.image("logo");
    var polls: usize = 0;
    while (loader.busy()) : (polls += 1) {
        if (polls == 5000) return error.Timeout;
        try std.testing.io.sleep(std.Io.Duration.fromMilliseconds(1), .awake);
        task.Task.drain();
    }
    try std.testing.expectEqual(@as(usize, 0), images.fetched.load(.monotonic));
    try std.testing.expect(loader.entries.get("logo").?.state == .failed);
}

test "image loader freed while its batch's callback is queued leaves a later drain nothing of it" {
    mod.ImageDecoder.setBackend(&TestImages.backend);
    defer mod.ImageDecoder.setBackend(null);
    var images = TestImages{};
    const loader = try std.testing.allocator.create(ImageLoader);
    loader.* = ImageLoader.init(std.testing.allocator, std.testing.io, .{ .context = &images, .function = TestImages.fetchOf }, 64);
    _ = loader.image("a");
    // The task returns once its callback is queued, before any drain.
    loader.task.wait();
    try std.testing.expect(task.Task.pending());
    loader.deinit();
    std.testing.allocator.destroy(loader);
    // The callback on the freed loader was dropped with it: the drain runs
    // nothing on it, and the batch was freed with the loader.
    task.Task.drain();
    try std.testing.expect(!task.Task.pending());
    try std.testing.expectEqual(@as(usize, 1), images.fetched.load(.monotonic));
}

test "image loader takes a batch whose callback was dropped at the next ask, and sends keys left waiting" {
    mod.ImageDecoder.setBackend(&TestImages.backend);
    defer mod.ImageDecoder.setBackend(null);
    const allocator = std.testing.allocator;
    var images = TestImages{};
    var loader = ImageLoader.init(allocator, std.testing.io, .{ .context = &images, .function = TestImages.fetchOf }, 64);
    defer loader.deinit();
    _ = loader.image("a");
    var polls: usize = 0;
    while (loader.busy()) : (polls += 1) {
        if (polls == 5000) return error.Timeout;
        try std.testing.io.sleep(std.Io.Duration.fromMilliseconds(1), .awake);
        task.Task.drain();
    }
    // A finished batch whose callback the queue dropped (no room for it),
    // and a key waiting behind it, which nothing new asked for sends.
    for ([_][]const u8{ "poster", "late" }) |key| {
        const owned = try allocator.dupe(u8, key);
        loader.entries.put(allocator, owned, .{}) catch |err| {
            allocator.free(owned);
            return err;
        };
    }
    try loader.waiting.append(allocator, loader.entries.getKey("late").?);
    const batch = try loader.makeBatch(&.{"poster"});
    batch.images[0] = TestImages.decodeOf(allocator, "poster");
    batch.finished.store(true, .release);
    loader.out = batch;
    // An ask for a key already loaded lands the batch and sends the next.
    try std.testing.expectEqual(@as(u8, 'a'), loader.image("a").?.pixels[0]);
    try std.testing.expectEqual(@as(u8, 'p'), loader.entries.get("poster").?.image.?.pixels[0]);
    try std.testing.expect(loader.out != null and loader.waiting.items.len == 0);
    polls = 0;
    while (loader.busy()) : (polls += 1) {
        if (polls == 5000) return error.Timeout;
        try std.testing.io.sleep(std.Io.Duration.fromMilliseconds(1), .awake);
        task.Task.drain();
    }
    try std.testing.expectEqual(@as(u8, 'l'), loader.image("late").?.pixels[0]);
}
