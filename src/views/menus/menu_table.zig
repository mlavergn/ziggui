//! An app's menus as one table: the drawn menu bar off macOS and the native
//! menu bar on macOS are both built from it, and a choice comes back as the
//! app's own action.

const std = @import("std");
const log = std.log.scoped(.ziggui_menu_table);
const mod = @import("module.zig");
const views = @import("../module.zig");

/// Which systems a menu entry shows on.
pub const MenuOnly = enum {
    const Self = @This();

    /// macOS and the rest.
    all,
    /// macOS only.
    mac,
    /// Everything but macOS (macOS's application menu holds Settings and Quit).
    other,
};

/// One entry a listing entry lists (`MenuTable.Entry.listing`): a recent
/// repository under File → Open Recent. An empty title is a separator; an
/// entry with no action is drawn disabled ("No Recent Repositories").
pub const ListedMenuItem = struct {
    const Self = @This();

    /// The entry's title, or empty for a separator.
    title: []const u8 = "",
    /// What choosing it does; null draws it disabled.
    action: ?views.Callback = null,
};

/// How a drawn menu bar spells a menu entry's key, off macOS.
const MenuKeyText = struct {
    const Self = @This();

    /// A key with no Shift or Option: `⌘X` as `ctrl+X`, a bare shortcut letter as `ctrl+<key>`.
    ///
    /// - `allocator`: owns the text.
    /// - `hint`: the entry's key as the app writes it (`⌘R`, `d`), or empty.
    /// - `shortcut`: the entry's command shortcut, or empty.
    /// - Returns: the key's text, `hint` itself when it needs no change; propagates allocation failure.
    fn plain(allocator: std.mem.Allocator, hint: []const u8, shortcut: []const u8) ![]const u8 {
        const command = "⌘";
        if (std.mem.startsWith(u8, hint, command)) {
            const rest = try std.ascii.allocUpperString(allocator, hint[command.len..]);
            return allocator.print("ctrl+{s}", .{rest});
        }
        if (hint.len > 0 or shortcut.len == 0) return hint;
        const key = try std.ascii.allocUpperString(allocator, shortcut);
        return allocator.print("ctrl+{s}", .{key});
    }
};

/// One entry; a separator when `title` is empty.
///
/// - `Context`: what the table's entries act on (the app).
/// - `Action`: what choosing an entry does.
/// - Returns: the type.
fn MenuTableEntry(comptime Context: type, comptime Action: type) type {
    return struct {
        const Self = @This();

        /// The menu it is in, as the titles name it.
        menu: []const u8,
        /// Its title, or empty for a separator.
        title: []const u8 = "",
        /// The key the app's status line names for it, shown beside the title, or empty.
        hint: []const u8 = "",
        /// The ⌘ (Ctrl off macOS) shortcut, one character, or empty.
        shortcut: [:0]const u8 = "",
        /// Shift is part of the shortcut (⇧⌘U; Ctrl+Shift+U off macOS).
        shift: bool = false,
        /// Option is part of the shortcut (⌥⌘O; Ctrl+Alt+O off macOS).
        option: bool = false,
        /// Control is part of the shortcut (⌃⌘M). Off macOS, where Ctrl
        /// is the command key already, the entry has no shortcut.
        control: bool = false,
        /// What choosing it does; null for a separator.
        does: ?Action = null,
        /// Where it shows.
        only: MenuOnly = .all,
        /// Makes it a list the app fills as it runs (Open Recent): on
        /// macOS a submenu titled `title`, swapped by the app through
        /// `App.replaceSubmenu` with `listedCommands`' entries; in the
        /// drawn bar a heading titled `title` over the entries, built
        /// again with the bar. `does` is unused.
        ///
        /// - `context`: what the listing reads (the app).
        /// - `allocator`: the menus' allocator, which owns what it returns.
        /// - Returns: the entries listed now; propagates allocation failure.
        listing: ?*const fn (context: *Context, allocator: std.mem.Allocator) std.mem.Allocator.Error![]const ListedMenuItem = null,
        /// Whether it can be chosen now, asked as its menu opens and
        /// before its shortcut or its choice acts (SwiftUI's `.disabled`,
        /// inverted); null is always. A listing's greys its submenu (on
        /// macOS) or its entries (in the drawn bar).
        ///
        /// - `context`: what the question reads (the app).
        /// - Returns: true when it can be chosen.
        enabled: ?*const fn (context: *Context) bool = null,

        /// Whether the entry can be chosen now: its `enabled`, or always.
        ///
        /// - `self`: the entry.
        /// - `context`: what the question reads.
        /// - Returns: true when it can be chosen.
        pub fn isEnabled(self: *const Self, context: *Context) bool {
            const enabled = self.enabled orelse return true;
            return enabled(context);
        }

        /// Whether the entry shows on this system.
        ///
        /// - `self`: the entry.
        /// - `mac`: this is macOS.
        /// - Returns: true when it shows.
        pub fn shows(self: *const Self, mac: bool) bool {
            return switch (self.only) {
                .all => true,
                .mac => mac,
                .other => !mac,
            };
        }

        /// Whether the entry has a shortcut on this system: one character,
        /// and no Control off macOS.
        ///
        /// - `self`: the entry.
        /// - `mac`: this is macOS.
        /// - Returns: true when it has one.
        pub fn hasShortcut(self: *const Self, mac: bool) bool {
            return self.shortcut.len == 1 and (mac or !self.control);
        }

        /// How a drawn menu bar spells its key: `ctrl+shift+U`, `ctrl+alt+O`,
        /// else as `MenuKeyText.plain` spells a plain one.
        ///
        /// - `self`: the entry.
        /// - `allocator`: owns the text.
        /// - Returns: the text, or empty; propagates allocation failure.
        fn keyText(self: *const Self, allocator: std.mem.Allocator) ![]const u8 {
            if (!self.hasShortcut(false)) return if (self.hint.len > 0) MenuKeyText.plain(allocator, self.hint, "") else "";
            if (self.hint.len > 0 or (!self.shift and !self.option)) return MenuKeyText.plain(allocator, self.hint, self.shortcut);
            const key = try std.ascii.allocUpperString(allocator, self.shortcut);
            return allocator.print("ctrl+{s}{s}{s}", .{ if (self.shift) "shift+" else "", if (self.option) "alt+" else "", key });
        }
    };
}

/// What a built menu's entry calls: the table, the context and the entry, in the menus' allocator.
///
/// - `Context`: what the table's entries act on (the app).
/// - `Action`: what choosing an entry does.
/// - Returns: the type.
fn MenuTableChoice(comptime Context: type, comptime Action: type) type {
    return struct {
        const Self = @This();

        /// The table.
        table: *const MenuTable(Context, Action),
        /// What the entry acts on.
        context: *Context,
        /// The entry.
        entry: *const MenuTableEntry(Context, Action),

        /// Chooses the entry.
        ///
        /// - `self`: the choice.
        fn fire(self: *Self) void {
            self.table.choose(self.context, self.entry);
        }

        /// Whether the entry can be chosen now.
        ///
        /// - `self`: the choice.
        /// - Returns: the entry's `enabled` answer.
        fn allowed(self: *Self) bool {
            return self.entry.isEnabled(self.context);
        }

        /// What a built entry asks as its menu opens: null for an entry
        /// that is always enabled.
        ///
        /// - `self`: the choice.
        /// - Returns: the callback, or null.
        fn enabledWhen(self: *Self) ?mod.EnabledCallback {
            if (self.entry.enabled == null) return null;
            return mod.EnabledCallback.init(Self, self, Self.allowed);
        }
    };
}

/// What a built macOS menu asks to know whether it shows: the table,
/// the context and the menu's title, in the menus' allocator.
///
/// - `Context`: what the table's entries act on (the app).
/// - `Action`: what choosing an entry does.
/// - Returns: the type.
fn MenuTableShown(comptime Context: type, comptime Action: type) type {
    return struct {
        const Self = @This();

        /// The table.
        table: *const MenuTable(Context, Action),
        /// What the question reads.
        context: *Context,
        /// The menu's title.
        title: []const u8,

        /// Whether the menu shows now.
        ///
        /// - `self`: the question.
        /// - Returns: the table's `menu_shown` answer.
        fn shown(self: *Self) bool {
            return self.table.shows(self.context, self.title);
        }
    };
}

/// An app's menus, as a table of entries that each name one of the app's `Action`s.
///
/// The app writes its entries once, menu by menu (an entry with no title is a
/// separator), with the titles of its menus on macOS and elsewhere. From
/// that the table builds the window's drawn menu bar (`barMenus`), macOS's
/// menu bar (`commandMenus`), and finds the ⌘ / Ctrl shortcut a key is
/// (`chooseShortcut`); every choice calls `perform(context, action)`, where
/// the app decides what runs (and what a modal holds back). An entry's
/// `enabled` (SwiftUI's `.disabled`, inverted) is asked as its menu opens:
/// macOS greys it in `validateMenuItem:`, the drawn bar as it draws, and its
/// shortcut and its choice do nothing while it says no. Keep the table a
/// `const` the app declares once: the menus' callbacks point back at it.
///
/// - `Context`: what `perform` acts on (the app).
/// - `Action`: what an entry does (the app's union or enum).
/// - Returns: the table type.
pub fn MenuTable(comptime Context: type, comptime Action: type) type {
    return struct {
        const Self = @This();

        /// Every entry, menu by menu, in order.
        entries: []const Entry,
        /// The menus on macOS, after the application menu, in order.
        mac_titles: []const []const u8,
        /// The drawn menus elsewhere, in order.
        other_titles: []const []const u8,
        /// A drawn menu's width, in points.
        width: f32,
        /// Does an entry's action.
        ///
        /// - `context`: the app's context.
        /// - `action`: the chosen entry's action.
        perform: *const fn (context: *Context, action: Action) void,
        /// Whether a menu shows now (a Deck menu only while a pad is
        /// connected); null shows every menu. A menu it says no to is gone
        /// from both bars, its shortcuts with it (`chooseKey`): `barMenus`
        /// leaves it out, so the app builds the drawn bar again when the
        /// answer changes (an open menu follows its title, `MenuBarState.follow`);
        /// macOS's bar holds every menu and hides this one (`CommandMenu.shown_when`,
        /// asked as the bar is built and again at each pass of the loop).
        ///
        /// - `context`: what the question reads (the app).
        /// - `title`: the menu's title.
        /// - Returns: true when it shows.
        menu_shown: ?*const fn (context: *Context, title: []const u8) bool = null,

        /// One entry; a separator when `title` is empty (`MenuTableEntry`).
        pub const Entry = MenuTableEntry(Context, Action);

        /// Whether a menu shows now: `menu_shown`'s answer, or always.
        ///
        /// - `self`: the table.
        /// - `context`: what the question reads.
        /// - `title`: the menu's title.
        /// - Returns: true when it shows.
        pub fn shows(self: *const Self, context: *Context, title: []const u8) bool {
            const shown = self.menu_shown orelse return true;
            return shown(context, title);
        }

        /// The menus on this system, in order.
        ///
        /// - `self`: the table.
        /// - `mac`: this is macOS.
        /// - Returns: the titles.
        pub fn titlesFor(self: *const Self, mac: bool) []const []const u8 {
            return if (mac) self.mac_titles else self.other_titles;
        }

        /// Does what an entry says; a separator, or an entry disabled now,
        /// does nothing.
        ///
        /// - `self`: the table.
        /// - `context`: what the action acts on.
        /// - `entry`: the entry chosen.
        pub fn choose(self: *const Self, context: *Context, entry: *const Entry) void {
            log.debug("{s}:{d} :: {s}", .{ @src().file, @src().line, @src().fn_name });

            const action = entry.does orelse return;
            if (!entry.isEnabled(context)) return;
            self.perform(context, action);
        }

        /// Chooses the entry whose shortcut is `char` on this system: Ctrl+<char> off macOS, where no native menu takes it.
        /// A capital letter is the letter with Shift, as `Key` reads one, so
        /// Ctrl+Shift+Z is never Ctrl+Z's entry. It hears no Alt, so
        /// Ctrl+Alt+O reaches Ctrl+O's entry: `chooseKey`, given the whole
        /// key, tells them apart. A disabled entry's shortcut is no shortcut.
        ///
        /// - `self`: the table.
        /// - `context`: what the action acts on.
        /// - `char`: the key typed with the command modifier.
        /// - `mac`: this is macOS.
        /// - Returns: true when an entry took it.
        pub fn chooseShortcut(self: *const Self, context: *Context, char: u21, mac: bool) bool {
            return self.chooseKey(context, .{ .char = char, .command = true, .shift = char >= 'A' and char <= 'Z' }, mac);
        }

        /// Chooses the entry whose shortcut is `key`, modifiers and all
        /// (Ctrl+Shift+U, Ctrl+Alt+O off macOS, ⌃⌘M on macOS). A letter's
        /// Shift must match; a key that is not a letter also takes the entry
        /// without Shift when no entry has Shift with it, so Ctrl++ (Shift and
        /// =, on most keyboards) is still its shortcut. AltGr typing a
        /// layout's character (`Key.alt_graph`) is no shortcut, nor is a
        /// disabled entry's, nor one in a menu `menu_shown` hides: the key
        /// goes on, as macOS passes a disabled or hidden item's key
        /// equivalent to the window.
        ///
        /// - `self`: the table.
        /// - `context`: what the action acts on.
        /// - `key`: the key, with `command` held.
        /// - `mac`: this is macOS.
        /// - Returns: true when an entry took it.
        pub fn chooseKey(self: *const Self, context: *Context, key: views.Key, mac: bool) bool {
            if (!key.command or key.alt_graph) return false;
            const typed = key.char orelse return false;
            if (typed > 0x7f) return false;
            const char = std.ascii.toLower(@intCast(typed));
            const letter = std.ascii.isAlphabetic(char);
            for ([_]bool{ true, false }) |exact| for (self.entries) |*entry| {
                if (!entry.hasShortcut(mac) or !entry.shows(mac) or std.ascii.toLower(entry.shortcut[0]) != char) continue;
                if (entry.option != key.alt or entry.control != key.control) continue;
                if (entry.shift != key.shift and (exact or entry.shift or letter)) continue;
                if (!entry.isEnabled(context) or !self.shows(context, entry.menu)) continue;
                self.choose(context, entry);
                return true;
            };
            return false;
        }

        /// The entry titled `title`, for a test or a key that names one.
        ///
        /// - `self`: the table.
        /// - `title`: the entry's title.
        /// - Returns: the entry, or null.
        pub fn find(self: *const Self, title: []const u8) ?*const Entry {
            for (self.entries) |*entry| if (std.mem.eql(u8, entry.title, title)) return entry;
            return null;
        }

        /// The window's drawn menu bar: each menu shown now (`shows`) with the
        /// entries shown on this system, keyed as `Entry.keyText` spells them.
        ///
        /// - `self`: the table; a `const` that outlives the menus.
        /// - `allocator`: owns the menus; they live as long as the app keeps them.
        /// - `context`: what the entries act on; it must not move afterwards.
        /// - `mac`: this is macOS (a headless check draws the bar there too).
        /// - Returns: the menus; propagates allocation failure.
        pub fn barMenus(self: *const Self, allocator: std.mem.Allocator, context: *Context, mac: bool) ![]const mod.MenuBarMenu {
            const all = self.titlesFor(mac);
            var kept: std.ArrayList([]const u8) = .empty;
            defer kept.deinit(allocator);
            for (all) |title| if (self.shows(context, title)) try kept.append(allocator, title);
            const titles = kept.items;
            const menus = try allocator.alloc(mod.MenuBarMenu, titles.len);
            for (menus, titles) |*menu, title| {
                var items: std.ArrayList(mod.MenuBarItem) = .empty;
                for (self.entries) |*entry| {
                    if (!std.mem.eql(u8, entry.menu, title) or !entry.shows(mac)) continue;
                    if (entry.title.len == 0) {
                        try items.append(allocator, .{});
                        continue;
                    }
                    const choice = try allocator.create(MenuTableChoice(Context, Action));
                    choice.* = .{ .table = self, .context = context, .entry = entry };
                    if (entry.listing) |listing| {
                        try items.append(allocator, .{ .title = entry.title, .heading = true });
                        for (try listing(context, allocator)) |listed| try items.append(allocator, .{ .title = listed.title, .enabled = listed.action != null, .enabled_when = choice.enabledWhen(), .action = listed.action });
                        continue;
                    }
                    try items.append(allocator, .{
                        .title = entry.title,
                        .key_text = try entry.keyText(allocator),
                        .enabled_when = choice.enabledWhen(),
                        .action = views.Callback.init(MenuTableChoice(Context, Action), choice, MenuTableChoice(Context, Action).fire),
                    });
                }
                menu.* = .{ .title = title, .items = try items.toOwnedSlice(allocator), .width = self.width };
            }
            return menus;
        }

        /// macOS's menu bar after the application menu: each entry shown there,
        /// its hint beside its title when it has no ⌘ shortcut (which macOS
        /// draws itself), and every menu, each asking `menu_shown` whether it
        /// shows (`CommandMenu.shown_when`) when the table has one.
        ///
        /// - `self`: the table; a `const` that outlives the menus.
        /// - `allocator`: owns the menus, for the process's life.
        /// - `context`: what the entries act on; it must not move afterwards.
        /// - Returns: the menus; propagates allocation failure.
        pub fn commandMenus(self: *const Self, allocator: std.mem.Allocator, context: *Context) ![]const mod.CommandMenu {
            const titles = self.titlesFor(true);
            const menus = try allocator.alloc(mod.CommandMenu, titles.len);
            for (menus, titles) |*menu, title| {
                var items: std.ArrayList(mod.CommandItem) = .empty;
                for (self.entries) |*entry| {
                    if (!std.mem.eql(u8, entry.menu, title) or !entry.shows(true)) continue;
                    if (entry.title.len == 0) {
                        try items.append(allocator, .{});
                        continue;
                    }
                    const choice = try allocator.create(MenuTableChoice(Context, Action));
                    choice.* = .{ .table = self, .context = context, .entry = entry };
                    if (entry.listing != null) {
                        try items.append(allocator, .{ .title = try allocator.dupeSentinel(u8, entry.title, 0), .submenu = try Self.listedCommands(entry, allocator, context), .replaceable = true, .enabled_when = choice.enabledWhen() });
                        continue;
                    }
                    const shown = if (entry.hint.len > 0 and entry.shortcut.len == 0) try allocator.print("{s}    {s}", .{ entry.title, entry.hint }) else entry.title;
                    try items.append(allocator, .{
                        .title = try allocator.dupeSentinel(u8, shown, 0),
                        .key = entry.shortcut,
                        .shift = entry.shift,
                        .control = entry.control,
                        .option = entry.option,
                        .enabled_when = choice.enabledWhen(),
                        .action = views.Callback.init(MenuTableChoice(Context, Action), choice, MenuTableChoice(Context, Action).fire),
                    });
                }
                const shown_when: ?mod.EnabledCallback = if (self.menu_shown == null) null else shown: {
                    const question = try allocator.create(MenuTableShown(Context, Action));
                    question.* = .{ .table = self, .context = context, .title = title };
                    break :shown mod.EnabledCallback.init(MenuTableShown(Context, Action), question, MenuTableShown(Context, Action).shown);
                };
                menu.* = .{ .title = try allocator.dupeSentinel(u8, title, 0), .items = try items.toOwnedSlice(allocator), .shown_when = shown_when };
            }
            return menus;
        }

        /// A listing entry's entries as macOS's submenu holds them, for the
        /// first build and for each `App.replaceSubmenu` after it.
        ///
        /// - `entry`: the listing entry.
        /// - `allocator`: owns the entries and their titles; they must live
        ///   until the submenu is swapped again.
        /// - `context`: what the listing reads.
        /// - Returns: the entries, none for an entry that lists nothing, each
        ///   title's invalid UTF-8 replaced (AppKit refuses such a title) and
        ///   one with no action disabled; propagates allocation failure.
        pub fn listedCommands(entry: *const Entry, allocator: std.mem.Allocator, context: *Context) std.mem.Allocator.Error![]const mod.CommandItem {
            const listing = entry.listing orelse return &.{};
            const listed = try listing(context, allocator);
            const items = try allocator.alloc(mod.CommandItem, listed.len);
            for (items, listed) |*item, listed_item| {
                const cleaned = try views.DisplayText.cleanAlloc(allocator, listed_item.title);
                defer if (cleaned.ptr != listed_item.title.ptr) allocator.free(cleaned);
                item.* = .{ .title = try allocator.dupeSentinel(u8, cleaned, 0), .enabled = listed_item.action != null, .action = listed_item.action };
            }
            return items;
        }

        /// Whether every entry shown on a system belongs to one of that system's menus: an app's tests call it.
        ///
        /// - `self`: the table.
        /// - Returns: true when none is orphaned.
        pub fn wellFormed(self: *const Self) bool {
            for (self.entries) |entry| {
                for ([_]bool{ true, false }) |mac| {
                    if (!entry.shows(mac)) continue;
                    var known = false;
                    for (self.titlesFor(mac)) |title| known = known or std.mem.eql(u8, title, entry.menu);
                    if (!known) return false;
                }
            }
            return true;
        }
    };
}

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    std.testing.refAllDecls(TestMenus.Table);
}

/// A small app's menus, for the tests.
const TestMenus = struct {
    const Self = @This();

    /// What the test app's entries do.
    const Action = enum {
        const Self = @This();

        open,
        refresh,
        quit,
        usage,
        add,
        pane,
    };
    /// The test app: what was done last.
    const App = struct {
        const Self = @This();

        /// The last action performed.
        last: ?Action = null,
        /// What the Recent listing lists.
        recents: []const []const u8 = &.{},
        /// The recent chosen last.
        opened: ?usize = null,
        /// Whether the Keys menu shows (`showsMenu`).
        keys_shown: bool = true,

        /// Notes a recent chosen.
        ///
        /// - `self`: the app.
        /// - `index`: the recent.
        fn open(self: *App, index: usize) void {
            self.opened = index;
        }
    };

    /// A recent's choice, in the menus' allocator.
    const Recent = struct {
        const Self = @This();

        /// The app.
        app: *App,
        /// The recent.
        index: usize,

        /// Opens the recent.
        ///
        /// - `self`: the choice.
        fn fire(self: *Recent) void {
            self.app.open(self.index);
        }
    };

    /// The Recent listing: each recent, or a disabled line with none.
    ///
    /// - `app`: the test app.
    /// - `allocator`: the menus' allocator.
    /// - Returns: the entries; propagates allocation failure.
    fn recents(app: *App, allocator: std.mem.Allocator) std.mem.Allocator.Error![]const ListedMenuItem {
        if (app.recents.len == 0) return allocator.dupe(ListedMenuItem, &.{.{ .title = "None" }});
        const items = try allocator.alloc(ListedMenuItem, app.recents.len);
        for (items, app.recents, 0..) |*item, title, index| {
            const choice = try allocator.create(Recent);
            choice.* = .{ .app = app, .index = index };
            item.* = .{ .title = title, .action = views.Callback.init(Recent, choice, Recent.fire) };
        }
        return items;
    }
    /// Shows the Keys menu only while the app says so.
    ///
    /// - `app`: the test app.
    /// - `title`: the menu.
    /// - Returns: true when it shows.
    fn showsMenu(app: *App, title: []const u8) bool {
        return app.keys_shown or !std.mem.eql(u8, title, "Keys");
    }

    /// The table type.
    const Table = MenuTable(App, Action);

    /// Notes the action.
    ///
    /// - `app`: the test app.
    /// - `action`: what the entry does.
    fn perform(app: *App, action: Action) void {
        app.last = action;
    }

    /// The table.
    const table = Table{
        .entries = &.{
            .{ .menu = "File", .title = "Open…", .shortcut = "o", .does = .open },
            .{ .menu = "File", .only = .other },
            .{ .menu = "File", .title = "Quit", .shortcut = "q", .does = .quit, .only = .other },
            .{ .menu = "Go", .title = "Refresh", .hint = "r", .does = .refresh },
            .{ .menu = "Keys", .title = "Usage", .shortcut = "u", .shift = true, .does = .usage },
            .{ .menu = "Keys", .title = "Add", .shortcut = "o", .option = true, .does = .add },
            .{ .menu = "Keys", .title = "Pane", .shortcut = "m", .control = true, .does = .pane },
            .{ .menu = "Go", .title = "Recent", .listing = recents },
        },
        .mac_titles = &.{ "File", "Go", "Keys" },
        .other_titles = &.{ "File", "Go", "Keys" },
        .width = 200,
        .perform = perform,
    };
};

test "menu table builds both menu bars from one table, and routes a choice to the app's action" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    const allocator = arena.allocator();
    var app: TestMenus.App = .{};
    try std.testing.expect(TestMenus.table.wellFormed());

    // Off macOS: Quit and its separator show; the hint becomes the key text.
    const drawn = try TestMenus.table.barMenus(allocator, &app, false);
    try std.testing.expectEqual(@as(usize, 3), drawn[0].items.len);
    try std.testing.expectEqualStrings("ctrl+O", drawn[0].items[0].key_text);
    try std.testing.expectEqualStrings("r", drawn[1].items[0].key_text);
    drawn[1].items[0].action.?.call();
    try std.testing.expectEqual(@as(?TestMenus.Action, .refresh), app.last);

    // On macOS: no Quit (the application menu has it); a hint with no ⌘ shortcut goes beside the title.
    const native = try TestMenus.table.commandMenus(allocator, &app);
    try std.testing.expectEqual(@as(usize, 1), native[0].items.len);
    try std.testing.expectEqualStrings("Refresh    r", native[1].items[0].title);
    native[0].items[0].action.?.call();
    try std.testing.expectEqual(@as(?TestMenus.Action, .open), app.last);

    // Ctrl+Q off macOS; ⌘Q on macOS is the application menu's, not the table's.
    try std.testing.expect(TestMenus.table.chooseShortcut(&app, 'q', false));
    try std.testing.expectEqual(@as(?TestMenus.Action, .quit), app.last);
    try std.testing.expect(!TestMenus.table.chooseShortcut(&app, 'q', true));
    try std.testing.expect(TestMenus.table.find("Open…") != null);
}

test "a menu the app hides is gone from both bars, and its shortcuts with it" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    const allocator = arena.allocator();
    var app: TestMenus.App = .{ .keys_shown = false };
    var table = TestMenus.table;
    table.menu_shown = TestMenus.showsMenu;

    const hidden = try table.barMenus(allocator, &app, false);
    try std.testing.expectEqual(@as(usize, 2), hidden.len);
    try std.testing.expectEqualStrings("Go", hidden[1].title);
    // macOS's bar holds every menu, each asking whether it shows.
    const native = try table.commandMenus(allocator, &app);
    try std.testing.expectEqual(@as(usize, 3), native.len);
    try std.testing.expect(native[0].shown_when.?.call());
    try std.testing.expect(!native[2].shown_when.?.call());
    // A hidden menu's shortcut is no shortcut, on either system.
    try std.testing.expect(!table.chooseKey(&app, .{ .char = 'U', .command = true, .shift = true }, false));
    try std.testing.expect(!table.chooseKey(&app, .{ .char = 'U', .command = true, .shift = true }, true));
    try std.testing.expectEqual(@as(?TestMenus.Action, null), app.last);

    app.keys_shown = true;
    const shown = try table.barMenus(allocator, &app, false);
    try std.testing.expectEqual(@as(usize, 3), shown.len);
    try std.testing.expectEqualStrings("Keys", shown[2].title);
    try std.testing.expect(native[2].shown_when.?.call());
    try std.testing.expect(table.chooseKey(&app, .{ .char = 'U', .command = true, .shift = true }, false));
    try std.testing.expectEqual(@as(?TestMenus.Action, .usage), app.last);
}

test "a table that hides no menu asks macOS's menus nothing" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    var app: TestMenus.App = .{};
    for (try TestMenus.table.commandMenus(arena.allocator(), &app)) |menu| try std.testing.expect(menu.shown_when == null);
}

test "menu table shortcuts carry Shift, Option and Control" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    const allocator = arena.allocator();
    var app: TestMenus.App = .{};

    // The drawn bar spells them; Control's has no shortcut off macOS.
    const drawn = try TestMenus.table.barMenus(allocator, &app, false);
    try std.testing.expectEqualStrings("ctrl+shift+U", drawn[2].items[0].key_text);
    try std.testing.expectEqualStrings("ctrl+alt+O", drawn[2].items[1].key_text);
    try std.testing.expectEqualStrings("", drawn[2].items[2].key_text);
    // The native menus carry the modifiers.
    const native = try TestMenus.table.commandMenus(allocator, &app);
    try std.testing.expect(native[2].items[0].shift and native[2].items[1].option and native[2].items[2].control);

    // Ctrl+Shift+U is Usage; Ctrl+U alone is nothing.
    try std.testing.expect(TestMenus.table.chooseKey(&app, .{ .char = 'U', .command = true, .shift = true }, false));
    try std.testing.expectEqual(@as(?TestMenus.Action, .usage), app.last);
    try std.testing.expect(!TestMenus.table.chooseKey(&app, .{ .char = 'u', .command = true }, false));
    // Ctrl+Alt+O is Add, Ctrl+O is Open; a letter with Shift is never its unshifted entry.
    try std.testing.expect(TestMenus.table.chooseKey(&app, .{ .char = 'o', .command = true, .alt = true }, false));
    try std.testing.expectEqual(@as(?TestMenus.Action, .add), app.last);
    app.last = null;
    try std.testing.expect(!TestMenus.table.chooseKey(&app, .{ .char = 'O', .command = true, .shift = true }, false));
    try std.testing.expect(!TestMenus.table.chooseShortcut(&app, 'O', false));
    try std.testing.expectEqual(@as(?TestMenus.Action, null), app.last);
    // A capital is the letter with Shift, as `Key` reads it.
    try std.testing.expect(TestMenus.table.chooseShortcut(&app, 'U', false));
    try std.testing.expectEqual(@as(?TestMenus.Action, .usage), app.last);
    // AltGr typing a character is no shortcut.
    try std.testing.expect(!TestMenus.table.chooseKey(&app, .{ .char = 'o', .command = true, .alt = true, .alt_graph = true }, false));
    // Control's shortcut is macOS's alone, and there it needs Control.
    try std.testing.expect(!TestMenus.table.chooseKey(&app, .{ .char = 'm', .command = true }, false));
    try std.testing.expect(TestMenus.table.chooseKey(&app, .{ .char = 'm', .command = true, .control = true }, true));
    try std.testing.expectEqual(@as(?TestMenus.Action, .pane), app.last);
    try std.testing.expect(!TestMenus.table.chooseKey(&app, .{ .char = 'm', .command = true }, true));
}

test "menu table takes a key that is not a letter with Shift as the unshifted entry's" {
    const Probe = struct {
        const Self = @This();

        /// The action last done.
        last: ?u8 = null,

        /// Records an action.
        ///
        /// - `self`: the probe.
        /// - `action`: what was done.
        fn perform(self: *Self, action: u8) void {
            self.last = action;
        }
    };
    const table: MenuTable(Probe, u8) = .{
        .entries = &.{
            .{ .menu = "View", .title = "Bigger", .shortcut = "=", .does = 1 },
            .{ .menu = "View", .title = "Smaller", .shortcut = "-", .does = 2 },
            .{ .menu = "View", .title = "Other", .shortcut = "1", .shift = true, .does = 3 },
            .{ .menu = "View", .title = "First", .shortcut = "1", .does = 4 },
        },
        .mac_titles = &.{"View"},
        .other_titles = &.{"View"},
        .width = 200,
        .perform = Probe.perform,
    };
    var probe: Probe = .{};
    // Ctrl+Shift+= is Bigger, there being no shifted =.
    try std.testing.expect(table.chooseKey(&probe, .{ .char = '=', .command = true, .shift = true }, false));
    try std.testing.expectEqual(@as(?u8, 1), probe.last);
    // A shifted entry is chosen over the unshifted one, and only with Shift.
    try std.testing.expect(table.chooseKey(&probe, .{ .char = '1', .command = true, .shift = true }, false));
    try std.testing.expectEqual(@as(?u8, 3), probe.last);
    try std.testing.expect(table.chooseKey(&probe, .{ .char = '1', .command = true }, false));
    try std.testing.expectEqual(@as(?u8, 4), probe.last);
}

test "a listing entry is a replaceable submenu on macOS and a heading over its entries in the drawn bar" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    const allocator = arena.allocator();
    var app: TestMenus.App = .{};

    // None listed: the disabled line alone.
    const empty = try TestMenus.table.barMenus(allocator, &app, false);
    try std.testing.expectEqual(@as(usize, 3), empty[1].items.len);
    try std.testing.expect(empty[1].items[1].heading);
    try std.testing.expectEqualStrings("Recent", empty[1].items[1].title);
    try std.testing.expect(!empty[1].items[2].selectable());

    app.recents = &.{ "app", "lib" };
    const drawn = try TestMenus.table.barMenus(allocator, &app, false);
    try std.testing.expectEqual(@as(usize, 4), drawn[1].items.len);
    try std.testing.expectEqualStrings("lib", drawn[1].items[3].title);
    drawn[1].items[3].action.?.call();
    try std.testing.expectEqual(@as(?usize, 1), app.opened);

    const native = try TestMenus.table.commandMenus(allocator, &app);
    const recent = native[1].items[1];
    try std.testing.expectEqualStrings("Recent", recent.title);
    try std.testing.expect(recent.replaceable);
    try std.testing.expectEqual(@as(usize, 2), recent.submenu.len);
    recent.submenu[0].action.?.call();
    try std.testing.expectEqual(@as(?usize, 0), app.opened);

    // What a swap hands macOS: the listing as it is now, a title that is
    // not UTF-8 (a folder's name off a network volume) cleaned.
    app.recents = &.{ "other", "bad\xff" };
    const swapped = try TestMenus.Table.listedCommands(TestMenus.table.find("Recent").?, allocator, &app);
    try std.testing.expectEqual(@as(usize, 2), swapped.len);
    try std.testing.expectEqualStrings("other", swapped[0].title);
    try std.testing.expectEqualStrings("bad\u{FFFD}", swapped[1].title);
}

test "a disabled entry greys in both menu bars, and its shortcut and its choice do nothing" {
    const Probe = struct {
        const Self = @This();

        /// What the entries ask: whether there is something to act on.
        open: bool = false,
        /// The action last done.
        last: ?u8 = null,

        /// Records an action.
        ///
        /// - `self`: the probe.
        /// - `action`: what was done.
        fn perform(self: *Self, action: u8) void {
            self.last = action;
        }

        /// Whether the entries that need something open can be chosen.
        ///
        /// - `self`: the probe.
        /// - Returns: `open`.
        fn isOpen(self: *Self) bool {
            return self.open;
        }

        /// The listing: one entry.
        ///
        /// - `self`: the probe.
        /// - `allocator`: the menus' allocator.
        /// - Returns: the entries; propagates allocation failure.
        fn listed(_: *Self, allocator: std.mem.Allocator) std.mem.Allocator.Error![]const ListedMenuItem {
            const Pick = struct {
                const Self = @This();

                /// Does nothing.
                fn pick(_: ?*anyopaque) void {}
            };
            return allocator.dupe(ListedMenuItem, &.{.{ .title = "One", .action = .{ .function = Pick.pick } }});
        }
    };
    const table: MenuTable(Probe, u8) = .{
        .entries = &.{
            .{ .menu = "File", .title = "Always", .shortcut = "a", .does = 1 },
            .{ .menu = "File", .title = "Close", .shortcut = "w", .does = 2, .enabled = Probe.isOpen },
            .{ .menu = "File", .title = "Recent", .listing = Probe.listed, .enabled = Probe.isOpen },
        },
        .mac_titles = &.{"File"},
        .other_titles = &.{"File"},
        .width = 200,
        .perform = Probe.perform,
    };
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    const allocator = arena.allocator();
    var probe: Probe = .{};

    // The drawn bar asks as it draws: built once, it follows the answer.
    const drawn = try table.barMenus(allocator, &probe, false);
    const items = drawn[0].items;
    try std.testing.expect(items[0].isEnabled() and items[0].enabled_when == null);
    try std.testing.expect(!items[1].isEnabled() and !items[1].selectable());
    // The listing's heading, then its entry, greyed with it.
    try std.testing.expect(!items[3].selectable());
    try std.testing.expectEqual(@as(?usize, 0), drawn[0].nextSelectable(1, 1));
    probe.open = true;
    try std.testing.expect(items[1].selectable() and items[3].selectable());
    probe.open = false;

    // macOS's entries carry the question; the always-enabled one asks none.
    const native = try table.commandMenus(allocator, &probe);
    const commands = native[0].items;
    try std.testing.expect(commands[0].enabled_when == null and commands[0].isEnabled());
    try std.testing.expect(!commands[1].isEnabled());
    try std.testing.expect(commands[2].replaceable and !commands[2].isEnabled());
    probe.open = true;
    try std.testing.expect(commands[1].isEnabled() and commands[2].isEnabled());
    probe.open = false;

    // The shortcut of a disabled entry is refused, and the key goes on.
    try std.testing.expect(!table.chooseShortcut(&probe, 'w', false));
    try std.testing.expect(!table.chooseKey(&probe, .{ .char = 'w', .command = true }, true));
    try std.testing.expectEqual(@as(?u8, null), probe.last);
    // A choice that slipped past a stale menu does nothing either.
    commands[1].action.?.call();
    items[1].action.?.call();
    try std.testing.expectEqual(@as(?u8, null), probe.last);
    // Enabled, it acts.
    probe.open = true;
    try std.testing.expect(table.chooseShortcut(&probe, 'w', false));
    try std.testing.expectEqual(@as(?u8, 2), probe.last);
}

test "a listed entry with no action is disabled in what a swap hands macOS, and an enabled one stays enabled" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    const allocator = arena.allocator();
    var app: TestMenus.App = .{};
    const recent = TestMenus.table.find("Recent").?;
    const none = try TestMenus.Table.listedCommands(recent, allocator, &app);
    try std.testing.expect(!none[0].enabled and !none[0].isEnabled());
    app.recents = &.{"app"};
    const some = try TestMenus.Table.listedCommands(recent, allocator, &app);
    try std.testing.expect(some[0].enabled and some[0].isEnabled());
}

test "a drawn menu spells ⌘ as ctrl+, and a bare shortcut as ctrl+<key>" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    const allocator = arena.allocator();
    try std.testing.expectEqualStrings("ctrl+R", try MenuKeyText.plain(allocator, "⌘R", ""));
    try std.testing.expectEqualStrings("ctrl+,", try MenuKeyText.plain(allocator, "", ","));
    try std.testing.expectEqualStrings("e", try MenuKeyText.plain(allocator, "e", "e"));
}
