//! The gallery's mark in a drawn title bar: a 16-pixel picture of its icon.

const std = @import("std");
const log = std.log.scoped(.ziggui_gallery_gallery_mark);
const ziggui = @import("ziggui");

/// The gallery's icon at the size a drawn title bar shows it
/// (`WindowChrome.icon_side`): an orange Z on a black rounded square, as
/// `assets/icon/zigz.svg` draws it, made at compile time, since a headless
/// build has no decoder for the icon's PNG.
pub const GalleryMark = struct {
    const Self = @This();

    /// The mark's side, in pixels.
    const side: u32 = 16;

    /// The icon's orange (`#ff5f00`).
    const orange = [4]u8{ 0xff, 0x5f, 0x00, 0xff };

    /// The icon's ground.
    const black = [4]u8{ 0x00, 0x00, 0x00, 0xff };

    /// Outside the rounded square.
    const clear = [4]u8{ 0, 0, 0, 0 };

    /// The mark's pixels, made once at compile time.
    const pixels: [side * side * 4]u8 = Self.draw();

    /// The mark.
    pub const image: ziggui.ImagePixels = .{ .width = side, .height = side, .pixels = &pixels };

    /// Draws the mark: each pixel the Z's, the square's or clear.
    ///
    /// - Returns: the pixels, rows top-down.
    fn draw() [side * side * 4]u8 {
        var out: [side * side * 4]u8 = undefined;
        for (0..side) |y| {
            for (0..side) |x| {
                const color = if (!Self.inSquare(x, y)) clear else if (Self.inZ(x, y)) orange else black;
                @memcpy(out[(y * side + x) * 4 ..][0..4], &color);
            }
        }
        return out;
    }

    /// Whether a pixel is inside the square, its corners rounded by three pixels.
    ///
    /// - `x`: the pixel's column.
    /// - `y`: the pixel's row.
    /// - Returns: true inside.
    fn inSquare(x: usize, y: usize) bool {
        const radius = 3;
        const near_x = if (x < radius) radius - x else if (x >= side - radius) x - (side - radius - 1) else 0;
        const near_y = if (y < radius) radius - y else if (y >= side - radius) y - (side - radius - 1) else 0;
        return near_x * near_x + near_y * near_y <= radius * radius;
    }

    /// Whether a pixel is on the Z: its top and bottom bars and the diagonal
    /// between them.
    ///
    /// - `x`: the pixel's column.
    /// - `y`: the pixel's row.
    /// - Returns: true on the Z.
    fn inZ(x: usize, y: usize) bool {
        if (x < 4 or x > 11) return false;
        if (y == 4 or y == 5 or y == 10 or y == 11) return true;
        return y >= 6 and y <= 9 and x + y >= 14 and x + y <= 16;
    }
};

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    // Nothing here does I/O to trace.
    _ = log;
}

test "the mark is whole: its corners clear, its middle the Z's, the rest the ground" {
    const image = GalleryMark.image;
    try std.testing.expect(image.isWhole());
    try std.testing.expectEqual(@as(u8, 0), image.pixels[3]);
    // The top bar's middle, then the ground beside the Z.
    try std.testing.expectEqualSlices(u8, &GalleryMark.orange, image.pixels[(4 * 16 + 8) * 4 ..][0..4]);
    try std.testing.expectEqualSlices(u8, &GalleryMark.black, image.pixels[(8 * 16 + 1) * 4 ..][0..4]);
}
