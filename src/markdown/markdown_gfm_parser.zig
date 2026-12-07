//! A zigmarkgfm parser with GitHub's extensions attached, set up one way
//! for `MarkdownDocument` and `MarkdownInlineParser`.

const std = @import("std");
const log = std.log.scoped(.ziggui_markdown_gfm_parser);
const zigmarkgfm = @import("zigmarkgfm");

/// A zigmarkgfm parser with the core GitHub extensions registered and the
/// named ones attached, its registry beside it. Heap-allocated in the
/// scratch it is made in, as the parser keeps pointers to the registry's
/// extensions; a tree it parses is freed before it is destroyed.
pub const MarkdownGfmParser = struct {
    const Self = @This();

    /// Holds this parser and everything it allocates.
    scratch: std.mem.Allocator,
    /// The core extensions, registered.
    registry: zigmarkgfm.Registry,
    /// The parser, the named extensions attached.
    parser: zigmarkgfm.Parser,

    /// Makes a parser with the extensions named attached; a name not
    /// registered is passed over.
    ///
    /// - `scratch`: holds the parser, its registry and its trees.
    /// - `extension_names`: the GitHub extensions to attach ("table",
    ///   "strikethrough", "autolink").
    /// - Returns: the parser; propagates allocation failure and the
    ///   extensions' failure to register.
    pub fn create(scratch: std.mem.Allocator, extension_names: []const []const u8) !*Self {
        const self = try scratch.create(Self);
        errdefer scratch.destroy(self);
        self.scratch = scratch;
        self.registry = try zigmarkgfm.Registry.init(scratch);
        errdefer self.registry.deinit();
        try zigmarkgfm.CoreExtensions.ensureRegistered(&self.registry);
        self.parser = try zigmarkgfm.Parser.init(scratch, zigmarkgfm.Options.default);
        errdefer self.parser.deinit();
        for (extension_names) |name| {
            if (self.registry.findSyntaxExtension(name)) |syntax_extension| _ = try self.parser.attachSyntaxExtension(syntax_extension);
        }
        return self;
    }

    /// Frees the parser, then its registry and itself.
    ///
    /// - `self`: the parser.
    pub fn destroy(self: *Self) void {
        self.parser.deinit();
        self.registry.deinit();
        self.scratch.destroy(self);
    }

    /// A registered extension, by name.
    ///
    /// - `self`: the parser.
    /// - `name`: the extension's name.
    /// - Returns: the extension, or null when none is registered under it.
    pub fn extension(self: *const Self, name: []const u8) ?*zigmarkgfm.SyntaxExtension {
        return self.registry.findSyntaxExtension(name);
    }
};

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    // Nothing here does I/O to trace.
    _ = log;
}

test "a parser attaches the extensions named and passes over unknown ones" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    const parser = try MarkdownGfmParser.create(arena.allocator(), &.{ "table", "no such extension" });
    defer parser.destroy();
    try std.testing.expect(parser.extension("table") != null);
    try std.testing.expect(parser.extension("no such extension") == null);
}
