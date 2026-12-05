//! The Pickers panel: one card for a choice of several in each style — a
//! `Picker` in a `Form`, where SwiftUI's `.automatic` style is a pop-up menu
//! (laid out after Mail's Composing settings), `.pickerStyle(.menu)` with
//! and without a prompt, segmented (`Picker` outside a form and
//! `SegmentedControl`), a `RadioGroup` and an `IconSegmentedControl` — its
//! style and Disabled as options; and the `ColorPicker`. Each theme family
//! draws and opens the menu as its platform does.

const std = @import("std");
const log = std.log.scoped(.ziggui_gallery_pickers);
const gallery = @import("module.zig");
const ziggui = @import("ziggui");

/// The message formats.
const format_options = [_][]const u8{ "Plain Text", "Rich Text" };
/// When spelling is checked.
const spelling_options = [_][]const u8{ "As I Type", "When I Click Send", "Never" };
/// Who a copy goes to.
const copy_options = [_][]const u8{ "Cc:", "Bcc:" };
/// How long a sent message can be taken back.
const delay_options = [_][]const u8{ "Off", "10 Seconds", "20 Seconds", "30 Seconds" };
/// The dictionaries to check spelling against; none is chosen at first.
const dictionary_options = [_][]const u8{ "English (US)", "English (UK)", "Français", "Deutsch" };
/// The compact segmented control's panes.
const pane_options = [_][]const u8{ "Request", "Response", "Headers" };
/// The stretched segmented control's appearances.
const appearance_options = [_][]const u8{ "Light", "Dark", "System" };
/// The radio group's choices.
const radio_options = [_][]const u8{ "Automatic", "On", "Off" };
/// The icon segmented control's modes.
const mode_segments = [_]ziggui.IconSegment{ .{ .icon = .gitBranch, .title = "Git" }, .{ .icon = .code, .title = "Files" } };

/// The Picker card's styles, its Style option's choices in order.
const PickerSample = enum {
    const Self = @This();

    /// `Picker`s in a `Form`: pop-up menus.
    form,
    /// `.pickerStyle(.menu)`, with and without a prompt.
    menu,
    /// Segmented: a `Picker` outside a form, and `SegmentedControl`.
    segmented,
    /// A `RadioGroup`.
    radioGroup,
    /// An `IconSegmentedControl`.
    icons,

    /// The Style option's titles, one per style in order, made from `title`.
    const titles = blk: {
        var list: [@typeInfo(Self).@"enum".field_names.len][]const u8 = undefined;
        for (&list, 0..) |*entry, index| {
            const style: Self = @fromBackingInt(index);
            entry.* = style.title();
        }
        const result = list;
        break :blk result;
    };

    /// The style at an index of the Style option, clamped to the styles.
    ///
    /// - `index`: the index.
    /// - Returns: the style.
    fn at(index: i64) Self {
        return @fromBackingInt(@intCast(std.math.clamp(index, 0, titles.len - 1)));
    }

    /// The style's title, as its option and its state name show it.
    ///
    /// - `self`: the style.
    /// - Returns: the title.
    fn title(self: *const Self) []const u8 {
        return switch (self.*) {
            .form => "Form",
            .menu => "Menu",
            .segmented => "Segmented",
            .radioGroup => "Radio Group",
            .icons => "Icons",
        };
    }
};

/// The Pickers panel's choices.
pub const Pickers = struct {
    const Self = @This();

    /// The Picker card's names line: every picker it draws, and its options.
    pub const picker_names = "ziggui.Picker · ziggui.Form · .pickerStyle(.automatic) · .pickerStyle(.menu) · .prompt · .pickerStyle(.segmented) · ziggui.SegmentedControl · ziggui.RadioGroup · ziggui.IconSegmentedControl · .disabled";

    /// The message format (Rich Text).
    format: ziggui.State(i64),
    /// When spelling is checked (As I Type).
    spelling: ziggui.State(i64),
    /// The dictionary spelling is checked against; -1 until one is chosen.
    dictionary: ziggui.State(i64),
    /// Whether a copy goes to myself.
    copy_myself: ziggui.State(bool),
    /// Who the copy goes to (Cc:).
    copy_kind: ziggui.State(i64),
    /// The undo send delay (10 Seconds).
    delay: ziggui.State(i64),
    /// The color picker's color (the blue accent).
    color: ziggui.State(ziggui.Color),
    /// The compact segmented control's pane (Response).
    pane: ziggui.State(i64),
    /// The stretched segmented control's appearance (System).
    appearance: ziggui.State(i64),
    /// The radio group's choice (Automatic).
    radio: ziggui.State(i64),
    /// The icon segmented control's mode (Git).
    mode: ziggui.State(i64),
    /// The Picker card's Style option: a `PickerSample` by index (Form).
    style: ziggui.State(i64),
    /// The Picker card's Disabled option.
    disabled: ziggui.State(bool),

    /// Makes the panel's choices.
    ///
    /// - `allocator`: owns the choices; must outlive the panel.
    /// - Returns: the panel.
    pub fn init(allocator: std.mem.Allocator) Self {
        log.debug("{s}:{d} :: {s}", .{ @src().file, @src().line, @src().fn_name });
        const self = Self{
            .format = ziggui.State(i64).init(allocator, 1),
            .spelling = ziggui.State(i64).init(allocator, 0),
            .dictionary = ziggui.State(i64).init(allocator, -1),
            .copy_myself = ziggui.State(bool).init(allocator, false),
            .copy_kind = ziggui.State(i64).init(allocator, 0),
            .delay = ziggui.State(i64).init(allocator, 1),
            .color = ziggui.State(ziggui.Color).init(allocator, ziggui.Accent.blue.color()),
            .pane = ziggui.State(i64).init(allocator, 1),
            .appearance = ziggui.State(i64).init(allocator, 2),
            .radio = ziggui.State(i64).init(allocator, 0),
            .mode = ziggui.State(i64).init(allocator, 0),
            .style = ziggui.State(i64).init(allocator, 0),
            .disabled = ziggui.State(bool).init(allocator, false),
        };
        return self;
    }

    /// Frees the choices.
    ///
    /// - `self`: the panel.
    pub fn deinit(self: *Self) void {
        self.disabled.deinit();
        self.style.deinit();
        self.mode.deinit();
        self.radio.deinit();
        self.appearance.deinit();
        self.pane.deinit();
        self.color.deinit();
        self.delay.deinit();
        self.copy_kind.deinit();
        self.copy_myself.deinit();
        self.dictionary.deinit();
        self.spelling.deinit();
        self.format.deinit();
    }

    /// Opens the first picker's menu (`--picker-menu`), as a tap on it does.
    ///
    /// - `self`: the panel.
    pub fn openMenu(self: *Self) void {
        ziggui.PickerMenu.shared().open(self.format.binding());
    }

    /// The color picker's card: the picker, and a sample drawn in its color.
    ///
    /// - `self`: the panel.
    /// - `theme`: the theme this frame draws with.
    /// - Returns: the card.
    pub fn colorCard(self: *Self, theme: ziggui.Theme) ziggui.View {
        const chosen = self.color.get();
        return gallery.Card.view(theme, "ColorPicker: one palette under every theme, the choice marked", "ziggui.ColorPicker", ziggui.VStack(.{
            ziggui.ColorPicker("Highlight", self.color.binding()),
            ziggui.HStack(.{
                ziggui.RoundedRectangle(chosen, 4).frame(48, 20),
                ziggui.Text("Text drawn in the color chosen").foregroundStyle(chosen),
            }).spacing(10),
        }).spacing(12).alignment(.leading).frameMaxWidth().frameAlign(.leading));
    }

    /// The Pickers panel: the Picker card, then how each family opens a menu.
    ///
    /// - `self`: the panel.
    /// - `theme`: the theme this frame draws with.
    /// - Returns: the panel's view.
    pub fn panel(self: *Self, theme: ziggui.Theme) ziggui.View {
        return ziggui.VStack(.{
            self.pickerCard(theme),
            ziggui.Text("Each theme opens the menu as its platform does; switch themes in the sidebar.")
                .foregroundStyle(theme.colors.secondary_label).truncated().frameMaxWidth().frameAlign(.leading),
            ziggui.Text("Over the picker, choice checked: macOS, KDE. Below it, choice highlighted: Windows, Material.")
                .foregroundStyle(theme.colors.secondary_label).truncated().frameMaxWidth().frameAlign(.leading),
            ziggui.Text("While the menu is open: ↑ ↓ move, Return chooses, Esc closes.")
                .foregroundStyle(theme.colors.secondary_label).truncated().frameMaxWidth().frameAlign(.leading),
        }).spacing(16);
    }

    /// The Picker card: one choice of several in the style chosen, Disabled
    /// greying it; every state shows each style, then segmented disabled.
    ///
    /// - `self`: the panel.
    /// - `theme`: the theme this frame draws with.
    /// - Returns: the card.
    fn pickerCard(self: *Self, theme: ziggui.Theme) ziggui.View {
        const options = gallery.Card.options(.{
            ziggui.Picker(self.style.binding(), &PickerSample.titles).pickerStyle(.segmented),
            ziggui.Toggle("Disabled", self.disabled.binding()).toggleStyle(.checkbox),
        });
        if (!gallery.CardDisplay.shared().showsEvery(picker_names)) {
            const chosen = PickerSample.at(self.style.get());
            return gallery.Card.viewWith(theme, "Picker: one choice of several, in each style", picker_names, options, self.sample(theme, chosen, self.disabled.get()));
        }
        // In the build arena: the stack keeps the slice until the frame renders.
        const states = ziggui.BuildScope.shared().allocator().alloc(ziggui.View, PickerSample.titles.len + 1) catch @panic("oom");
        for (states[0..PickerSample.titles.len], 0..) |*state, index| {
            const style = PickerSample.at(@intCast(index));
            state.* = gallery.Card.state(theme, style.title(), self.sample(theme, style, false));
        }
        states[PickerSample.titles.len] = gallery.Card.state(theme, "Disabled", self.sample(theme, .segmented, true));
        const every = ziggui.StackBuilder.fromSlice(.vertical, 20, .leading, states);
        return gallery.Card.viewWith(theme, "Picker: one choice of several, in each style", picker_names, options, every);
    }

    /// One style of the Picker card's pickers, each named under it.
    ///
    /// - `self`: the panel.
    /// - `theme`: the theme this frame draws with.
    /// - `style`: the style.
    /// - `disabled`: whether they draw and act disabled.
    /// - Returns: the pickers.
    fn sample(self: *Self, theme: ziggui.Theme, style: PickerSample, disabled: bool) ziggui.View {
        const pickers = switch (style) {
            .form => gallery.Card.sample(theme, "ziggui.Form · ziggui.Picker · .pickerStyle(.automatic)", ziggui.Form(.{
                ziggui.Section(.{
                    ziggui.LabeledContent("Message format:", ziggui.Picker(self.format.binding(), &format_options)),
                    ziggui.LabeledContent("Check spelling:", ziggui.Picker(self.spelling.binding(), &spelling_options)),
                    ziggui.LabeledContent("", ziggui.HStack(.{
                        ziggui.Toggle("Automatically", self.copy_myself.binding()),
                        ziggui.Picker(self.copy_kind.binding(), &copy_options),
                        ziggui.Text("myself"),
                    }).spacing(8)),
                }),
                ziggui.Section(.{
                    ziggui.LabeledContent("Undo send delay:", ziggui.Picker(self.delay.binding(), &delay_options)),
                }),
            })),
            .menu => ziggui.FlowStack(.{
                gallery.Card.sample(theme, ".pickerStyle(.menu)", ziggui.Picker(self.spelling.binding(), &spelling_options).pickerStyle(.menu)),
                gallery.Card.sample(theme, ".pickerStyle(.menu) · .prompt", ziggui.Picker(self.dictionary.binding(), &dictionary_options).pickerStyle(.menu).prompt("Choose a dictionary")),
            }).spacing(16).frameMaxWidth().frameAlign(.leading),
            .segmented => ziggui.VStack(.{
                ziggui.FlowStack(.{
                    gallery.Card.sample(theme, "ziggui.Picker · .pickerStyle(.segmented)", ziggui.Picker(self.spelling.binding(), &spelling_options).pickerStyle(.segmented)),
                    gallery.Card.sample(theme, "ziggui.SegmentedControl", ziggui.SegmentedControl(self.pane.binding(), &pane_options)),
                }).spacing(16).frameMaxWidth().frameAlign(.leading),
                gallery.Card.sample(theme, "ziggui.SegmentedControl · .frameMaxWidth()", ziggui.SegmentedControl(self.appearance.binding(), &appearance_options).frameMaxWidth()),
            }).spacing(14).alignment(.leading),
            .radioGroup => gallery.Card.sample(theme, "ziggui.RadioGroup", ziggui.RadioGroup(self.radio.binding(), &radio_options)),
            .icons => gallery.Card.sample(theme, "ziggui.IconSegmentedControl", ziggui.IconSegmentedControl(self.mode.binding(), &mode_segments)),
        };
        return pickers.disabled(disabled);
    }
};

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    std.testing.refAllDecls(PickerSample);
    _ = gallery;
}

test "the Picker card's Style option names each style, and clamps an index past them" {
    try std.testing.expectEqual(PickerSample.form, PickerSample.at(-1));
    try std.testing.expectEqual(PickerSample.icons, PickerSample.at(99));
    try std.testing.expectEqualStrings("Radio Group", PickerSample.radioGroup.title());
}
