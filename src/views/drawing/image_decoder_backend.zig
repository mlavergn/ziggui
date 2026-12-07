//! The platform's image decoder (PNG and JPEG), as a function pointer: the
//! SDL runtime installs its own as its loop starts, so `ImageDecoder` stays
//! free of C and decodes nothing headless.

const std = @import("std");
const log = std.log.scoped(.ziggui_image_decoder_backend);
const renderer = @import("renderer");

/// One platform's image decoder. Safe to call from any thread.
pub const ImageDecoderBackend = struct {
    const Self = @This();

    /// Decodes an encoded image (PNG or JPEG) into RGBA pixels.
    ///
    /// - `allocator`: owns the returned pixels.
    /// - `bytes`: the encoded image, untrusted.
    /// - Returns: the image, its pixels owned by the caller, or null when it does not decode.
    decode: *const fn (allocator: std.mem.Allocator, bytes: []const u8) ?renderer.Image,
};

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    // Nothing here does I/O to trace.
    _ = log;
}
