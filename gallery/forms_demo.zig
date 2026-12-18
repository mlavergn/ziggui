//! The Forms section's cards and the Settings section's setting rows (`FormsDemo`), with the
//! state they bind to.

const std = @import("std");
const log = std.log.scoped(.ziggui_gallery_forms_demo);
const gallery = @import("module.zig");
const ziggui = @import("ziggui");

/// The Forms section's cards (a grouped form, a labeled field, the key-value
/// editor, the token field) and the Settings section's setting rows, with
/// the state they bind to; the setting rows and the grouped form share
/// their two settings.
pub const FormsDemo = struct {
    const Self = @This();

    /// The Settings section's first setting.
    skip_initialize: ziggui.State(bool),

    /// The Settings section's second setting.
    strip_auth: ziggui.State(bool),

    /// The Forms section's header rows.
    headers: ziggui.KeyValueState,

    /// The Forms section's toolsets.
    toolsets: ziggui.TokenFieldState,

    /// Constructs the cards' state with sample headers and tokens.
    ///
    /// - `allocator`: allocator for the state; must outlive the demo.
    /// - Returns: the demo; propagates allocation failure.
    pub fn init(allocator: std.mem.Allocator) !Self {
        log.debug("{s}:{d} :: {s}", .{ @src().file, @src().line, @src().fn_name });

        var self = Self{
            .skip_initialize = ziggui.State(bool).init(allocator, false),
            .strip_auth = ziggui.State(bool).init(allocator, true),
            .headers = ziggui.KeyValueState.init(allocator),
            .toolsets = ziggui.TokenFieldState.init(allocator),
        };
        errdefer self.deinit();
        try self.headers.setPairs(&.{ .{ "Accept", "application/json" }, .{ "X-Trace-Id", "7f3a" } });
        try self.toolsets.setTokens(&.{ "repos", "issues", "pull_requests" });
        return self;
    }

    /// Releases the cards' state; the fields leave the focus as they go.
    ///
    /// - `self`: the forms demo to tear down.
    pub fn deinit(self: *Self) void {
        self.toolsets.deinit();
        self.headers.deinit();
        self.strip_auth.deinit();
        self.skip_initialize.deinit();
    }

    /// The SettingRow card.
    ///
    /// - `self`: the forms demo.
    /// - `theme`: the theme this frame draws with.
    /// - Returns: the card.
    pub fn settingRowCard(self: *Self, theme: ziggui.Theme) ziggui.View {
        return gallery.Card.view(theme, "SettingRow", "ziggui.SettingRow", ziggui.VStack(.{
            ziggui.SettingRow("Skip initialize", "Send standalone requests to a legacy server, without the initialize handshake or a session.", ziggui.Toggle("", self.skip_initialize.binding())),
            ziggui.Divider(),
            ziggui.SettingRow("Strip inbound auth", "", ziggui.Toggle("", self.strip_auth.binding())),
        }).spacing(10));
    }

    /// The grouped form card: two sections, each a bold header over a card
    /// of rows, as SwiftUI's `Form { … }.formStyle(.grouped)`.
    ///
    /// - `self`: the forms demo.
    /// - `theme`: the theme this frame draws with.
    /// - Returns: the card.
    pub fn groupedFormCard(self: *Self, theme: ziggui.Theme) ziggui.View {
        return gallery.Card.view(theme, "A grouped form: sections of rows on cards", "ziggui.GroupedForm · ziggui.GroupedSection · ziggui.GroupedSectionFooter", ziggui.GroupedForm(.{
            ziggui.GroupedSection("Connection", .{
                ziggui.SettingRow("Skip initialize", "Send standalone requests to a legacy server.", ziggui.Toggle("", self.skip_initialize.binding())),
                ziggui.SettingRow("Strip inbound auth", "", ziggui.Toggle("", self.strip_auth.binding())),
            }),
            ziggui.GroupedSectionFooter("", .{
                ziggui.WrappedText("A section without a header is its card alone.").font(.caption),
            }, "A footer sits below its card."),
        }));
    }

    /// The labeled field card: a label over a field drawn in the chrome a
    /// composed field draws around itself, with help under it.
    ///
    /// - `self`: the forms demo.
    /// - `theme`: the theme this frame draws with.
    /// - Returns: the card.
    pub fn labeledFieldCard(self: *Self, theme: ziggui.Theme) ziggui.View {
        _ = self;
        const field = ziggui.FieldChrome(ziggui.Text("https://mcp.deepwiki.com/mcp").truncated().padding(6).frameMaxWidth().frameAlign(.leading));
        return gallery.Card.view(theme, "LabeledField, around a field drawn in FieldChrome", "ziggui.LabeledField · ziggui.FieldChrome", ziggui.LabeledField("Server", field, "Where the client connects; only https is allowed.").frameMaxWidth());
    }

    /// The KeyValueEditor card.
    ///
    /// - `self`: the forms demo.
    /// - `theme`: the theme this frame draws with.
    /// - Returns: the card.
    pub fn keyValueEditorCard(self: *Self, theme: ziggui.Theme) ziggui.View {
        return gallery.Card.view(theme, "KeyValueEditor", "ziggui.KeyValueEditor · ziggui.KeyValueState · ziggui.KeyValueRow", ziggui.KeyValueEditor(&self.headers, "Header", "Value"));
    }

    /// The TokenField card.
    ///
    /// - `self`: the forms demo.
    /// - `theme`: the theme this frame draws with.
    /// - Returns: the card.
    pub fn tokenFieldCard(self: *Self, theme: ziggui.Theme) ziggui.View {
        return gallery.Card.view(theme, "TokenField (Enter commits; commas split)", "ziggui.TokenField", ziggui.TokenField(&self.toolsets, "Add toolsets"));
    }
};

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    std.testing.refAllDecls(FormsDemo);
}

test "the forms demo starts with its sample headers and tokens" {
    var forms_demo = try FormsDemo.init(std.testing.allocator);
    defer forms_demo.deinit();
    try std.testing.expectEqual(@as(usize, 2), forms_demo.headers.count());
    try std.testing.expectEqual(@as(usize, 3), forms_demo.toolsets.tokens().len);
}
