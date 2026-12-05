//! A gallery card: a headline over a rounded group holding what it shows,
//! with the names of what it shows under it. A card showing one component
//! in several states offers them as options above its group, or draws them
//! all while the gallery shows every state; its samples carry their own
//! names, each copied by its own button, in place of the line under the
//! card. What the sidebar's search typed is marked on every card.

const std = @import("std");
const log = std.log.scoped(.ziggui_gallery_card);
const gallery = @import("module.zig");
const ziggui = @import("ziggui");

/// The card every gallery section is built of: its headline, the content on
/// the secondary ground in the theme's corner radius, and a names line
/// (`CardName`) under it.
pub const Card = struct {
    const Self = @This();

    /// The room around the content inside the card, in points.
    const inset: f32 = 14;

    /// The highlighter's ink behind a match of the search: yellow in either scheme.
    const highlight_ground = ziggui.Color.fromRgb8(255, 224, 51);

    /// The text over the highlighter: dark in either scheme, so it reads on the yellow.
    const highlight_ink = ziggui.Color.fromRgb8(28, 28, 30);

    /// A card.
    ///
    /// - `theme`: the theme this frame draws with.
    /// - `title`: the card's headline.
    /// - `names`: what it shows, as code names it (`ziggui.Table`, a modifier
    ///   as `.popover`), drawn under it.
    /// - `content`: what it shows; wrapped before the card pads it, so its own
    ///   padding, frame and ground stay its own.
    /// - Returns: the card.
    pub fn view(theme: ziggui.Theme, title: []const u8, names: []const u8, content: ziggui.View) ziggui.View {
        return ziggui.VStack(.{
            Self.headlineView(theme, title),
            ziggui.VStack(.{
                Self.groupView(theme, content),
                gallery.CardName.shared().view(names, theme.colors.secondary_label),
            }).spacing(4).frameMaxWidth(),
        }).spacing(8).frameMaxWidth();
    }

    /// A card offering options over what it shows: a row of them between
    /// its headline and its group, left out while the card draws every state
    /// (`gallery.CardDisplay.showsEvery`), as its content then does. Its components
    /// are named inline (`Card.sample`), so no names line is drawn under it.
    ///
    /// - `theme`: the theme this frame draws with.
    /// - `title`: the card's headline.
    /// - `names`: everything it can show, as code names it: not drawn, but
    ///   searched (`gallery.CardDisplay.showsEvery`) and recorded for the search
    ///   index's tests.
    /// - `options_row`: the options row (`Card.options`), or null for none.
    /// - `content`: what it shows in the options chosen, or in every state.
    /// - Returns: the card.
    pub fn viewWith(theme: ziggui.Theme, title: []const u8, names: []const u8, options_row: ?ziggui.View, content: ziggui.View) ziggui.View {
        gallery.CardName.shared().record(names);
        const headline = Self.headlineView(theme, title);
        const group = Self.groupView(theme, content);
        const shown_options = if (gallery.CardDisplay.shared().showsEvery(names)) null else options_row;
        if (shown_options) |row| return ziggui.VStack(.{ headline, row, group }).spacing(8).frameMaxWidth();
        return ziggui.VStack(.{ headline, group }).spacing(8).frameMaxWidth();
    }

    /// A card's options row: its choices and switches, leading, 16 points apart.
    ///
    /// - `views`: the options (a segmented `Picker`, a checkbox `Toggle`), a tuple literal.
    /// - Returns: the row.
    pub fn options(views: anytype) ziggui.View {
        return ziggui.HStack(views ++ .{ziggui.Spacer()}).spacing(16).frameMaxWidth();
    }

    /// One thing a card shows, its name under it as code writes it
    /// (`ziggui.Button`), marked where it holds the search, with a button
    /// that copies it (`CardName.inlineName`).
    ///
    /// - `theme`: the theme this frame draws with.
    /// - `name`: the name.
    /// - `content`: what it names.
    /// - Returns: the sample.
    pub fn sample(theme: ziggui.Theme, name: []const u8, content: ziggui.View) ziggui.View {
        return ziggui.VStack(.{
            content,
            gallery.CardName.shared().inlineName(name, theme.colors.secondary_label),
        }).spacing(4).alignment(.leading);
    }

    /// One state of several drawn while every state shows: its name over it
    /// in a footnote, so a screenshot says which is which.
    ///
    /// - `theme`: the theme this frame draws with.
    /// - `name`: the state's name ("Disabled").
    /// - `content`: the state.
    /// - Returns: the state, named.
    pub fn state(theme: ziggui.Theme, name: []const u8, content: ziggui.View) ziggui.View {
        return ziggui.VStack(.{
            ziggui.Text(name).font(.footnote).fontWeight(.semibold).foregroundStyle(theme.colors.secondary_label).frameMaxWidth().frameAlign(.leading),
            content,
        }).spacing(8).alignment(.leading).frameMaxWidth();
    }

    /// A text drawn plainly, or, where it holds what the search typed, with
    /// each match on the highlighter's yellow.
    ///
    /// - `text`: the text; kept until the frame renders.
    /// - `font`: its font.
    /// - `monospaced`: whether it draws in the monospaced face.
    /// - `weight`: its weight while marked (a rich text's runs take their
    ///   own), or null for the regular weight.
    /// - `color`: its color.
    /// - Returns: the text, on one line or wrapped as a caption wraps.
    pub fn marked(text: []const u8, font: ziggui.Font, monospaced: bool, weight: ?ziggui.FontWeight, color: ziggui.Color) ziggui.View {
        const ranges = gallery.CardDisplay.shared().matches(ziggui.BuildScope.shared().allocator(), text);
        return Self.markedAt(text, ranges, font, monospaced, weight, color);
    }

    /// A text drawn plainly, or with the ranges given on the highlighter's
    /// yellow: `marked`, for a caller that found them already.
    ///
    /// - `text`: the text; kept until the frame renders.
    /// - `ranges`: where the search falls in it (`CardDisplay.matches`).
    /// - `font`: its font.
    /// - `monospaced`: whether it draws in the monospaced face.
    /// - `weight`: its weight while marked, or null for the regular weight.
    /// - `color`: its color.
    /// - Returns: the text.
    pub fn markedAt(text: []const u8, ranges: []const ziggui.TextRange, font: ziggui.Font, monospaced: bool, weight: ?ziggui.FontWeight, color: ziggui.Color) ziggui.View {
        const allocator = ziggui.BuildScope.shared().allocator();
        if (ranges.len == 0) {
            const plain = ziggui.Text(text).font(font).foregroundStyle(color);
            return if (monospaced) plain.monospaced() else plain;
        }
        const spans = ziggui.HighlightSpans.build(allocator, text, ranges, null, .{
            .plain = .{ .text = "", .weight = weight, .mono = monospaced },
            .marked = .{ .text = "", .weight = weight, .mono = monospaced, .color = highlight_ink, .background = highlight_ground },
        }) catch @panic("oom");
        return ziggui.RichText(spans).font(font).foregroundStyle(color);
    }

    /// A card's headline, marked where it holds the search.
    ///
    /// - `theme`: the theme this frame draws with.
    /// - `title`: the headline.
    /// - Returns: the headline, at the leading edge.
    fn headlineView(theme: ziggui.Theme, title: []const u8) ziggui.View {
        return Self.marked(title, .headline, false, theme.typography.headline.weight, theme.colors.label).frameMaxWidth().frameAlign(.leading);
    }

    /// A card's group: what it shows on the secondary ground, in the theme's corner radius.
    ///
    /// - `theme`: the theme this frame draws with.
    /// - `content`: what it shows; wrapped before it is padded, so its own
    ///   padding, frame and ground stay its own.
    /// - Returns: the group.
    fn groupView(theme: ziggui.Theme, content: ziggui.View) ziggui.View {
        return ziggui.StackBuilder.make(.vertical, 0, .leading, .{content})
            .frameMaxWidth()
            .padding(inset)
            .background(theme.colors.secondary_background)
            .cornerRadius(theme.metrics.corner_radius)
            .frameMaxWidth();
    }
};

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    std.testing.refAllDecls(Card);
    // Nothing here does I/O to trace.
    _ = log;
}
