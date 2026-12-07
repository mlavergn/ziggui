//! The Images & Drawing section's ImageLoader card: images by key, fetched
//! by the gallery's own function and decoded on a background task, drawn as
//! they land; a key with no bytes fails and is not asked again.

const std = @import("std");
const log = std.log.scoped(.ziggui_gallery_image_loader_demo);
const gallery = @import("module.zig");
const ziggui = @import("ziggui");

/// The gallery's icon, as encoded PNG bytes: what the card's fetch hands back.
const icon_png = @embedFile("gallery_icon_png");

/// The ImageLoader card: three keys, two that fetch the gallery's icon (at
/// two sizes) and one with no bytes, each drawn as it lands or shown as
/// loading or failed. Its loader is made once the gallery has its `std.Io`
/// (`io`, set by `main.zig`); headless there is no decoder, and it says so.
pub const ImageLoaderDemo = struct {
    const Self = @This();

    /// The card's names, searched and recorded.
    const names = "ziggui.ImageLoader · ImageLoader.image · ziggui.ImageLoaderFetch · ziggui.ImageDecoder";
    /// The keys the card asks for: the icon, the icon again kept smaller, and one with no bytes.
    const keys = [_][]const u8{ "icon", "icon:small", "missing" };
    /// The largest side images are kept at.
    const max_side: u32 = 96;

    /// Backs the loader.
    allocator: std.mem.Allocator,
    /// The app's scheduler, set by `main.zig`; null until then (and in tests).
    io: ?std.Io = null,
    /// The loader, made the first time the card draws with an `io`.
    loader: ?ziggui.ImageLoader = null,

    /// A card with no loader yet.
    ///
    /// - `allocator`: backs the loader.
    /// - Returns: the demo.
    pub fn init(allocator: std.mem.Allocator) Self {
        const self = Self{ .allocator = allocator };
        return self;
    }

    /// Frees the loader, waiting for a batch still out (off the loop).
    ///
    /// - `self`: the demo.
    pub fn deinit(self: *Self) void {
        if (self.loader) |*loader| loader.deinit();
        self.loader = null;
    }

    /// The card: each key's image, or what stands in for it.
    ///
    /// - `self`: the demo, at a stable address while drawn.
    /// - `theme`: the theme drawn in.
    /// - Returns: the card.
    pub fn card(self: *Self, theme: ziggui.Theme) ziggui.View {
        const title = "ImageLoader: images by key, fetched and decoded off the UI thread";
        const io = self.io orelse return gallery.Card.view(theme, title, names, Self.note(theme, "No std.Io here (headless): nothing is fetched."));
        if (!ziggui.ImageDecoder.hasBackend()) return gallery.Card.view(theme, title, names, Self.note(theme, "No decoder here (headless): images decode in a window."));
        if (self.loader == null) self.loader = ziggui.ImageLoader.init(self.allocator, io, .{ .context = self, .function = Self.fetchOf }, max_side);
        const loader = &self.loader.?;
        // In the build arena: the stack keeps the slice until the frame renders.
        const tiles = ziggui.BuildScope.shared().allocator().alloc(ziggui.View, keys.len) catch @panic("oom");
        for (keys, tiles) |key, *shown| shown.* = Self.tile(theme, loader, key);
        return gallery.Card.view(theme, title, names, ziggui.StackBuilder.fromSlice(.horizontal, 20, .top, tiles));
    }

    /// One key: its image once it landed, else "Loading" or "Failed".
    ///
    /// - `theme`: the theme drawn in.
    /// - `loader`: the loader.
    /// - `key`: the key.
    /// - Returns: the tile, the key under it.
    fn tile(theme: ziggui.Theme, loader: *ziggui.ImageLoader, key: []const u8) ziggui.View {
        const side: f32 = if (std.mem.endsWith(u8, key, ":small")) 32 else 72;
        const shown = if (loader.image(key)) |image|
            ziggui.Image(image).frameWidth(side).frameHeight(side)
        else
            ziggui.Text(if (loader.busy()) "Loading…" else "Failed").font(.footnote).foregroundStyle(theme.colors.secondary_label).frameWidth(72).frameHeight(72);
        return ziggui.VStack(.{ shown, ziggui.Text(key).font(.footnote).monospaced().foregroundStyle(theme.colors.secondary_label) }).spacing(6).alignment(.center);
    }

    /// A line saying why nothing loads here.
    ///
    /// - `theme`: the theme drawn in.
    /// - `words`: the line.
    /// - Returns: the view.
    fn note(theme: ziggui.Theme, words: []const u8) ziggui.View {
        return ziggui.Text(words).foregroundStyle(theme.colors.secondary_label);
    }

    /// The card's fetch, off the UI thread: the icon's bytes for the icon's
    /// keys, none for any other.
    ///
    /// - `context`: the demo, unused.
    /// - `allocator`: owns the returned bytes.
    /// - `key`: the key.
    /// - Returns: the bytes, or null for a key with none.
    fn fetchOf(context: *anyopaque, allocator: std.mem.Allocator, key: []const u8) ?[]u8 {
        _ = context;
        if (!std.mem.startsWith(u8, key, "icon")) return null;
        return allocator.dupe(u8, icon_png) catch |err| {
            log.warn("icon not fetched: {s}", .{@errorName(err)});
            return null;
        };
    }
};

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
}

test "image loader demo: the fetch hands back the icon's bytes, and none for a missing key" {
    var demo = ImageLoaderDemo.init(std.testing.allocator);
    defer demo.deinit();
    const bytes = ImageLoaderDemo.fetchOf(&demo, std.testing.allocator, "icon").?;
    defer std.testing.allocator.free(bytes);
    try std.testing.expect(std.mem.startsWith(u8, bytes, "\x89PNG"));
    try std.testing.expect(ImageLoaderDemo.fetchOf(&demo, std.testing.allocator, "missing") == null);
}
