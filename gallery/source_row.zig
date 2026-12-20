//! A source list's row in the gallery: what `Sidebar`'s items drew, now built for a `List`.

const std = @import("std");
const log = std.log.scoped(.ziggui_gallery_source_row);
const ziggui = @import("ziggui");

/// One row of a source list, as data: what `SourceRow.list` draws.
pub const SourceItem = struct {
    const Self = @This();

    /// The row's title.
    title: []const u8,
    /// A leading symbol, if any.
    icon: ?ziggui.IconName = null,
    /// A second line under the title, if any.
    detail: ?[]const u8 = null,
};

/// A row of a `List` drawn as a window's source list (`ListStyle.sidebar`):
/// an optional leading symbol, a title, and an optional second line, as
/// SwiftUI's sidebar rows are a `Label` over a subtitle.
pub const SourceRow = struct {
    const Self = @This();

    /// The row's view: the symbol at the theme's row size, the title cut off
    /// at the tail, the detail under it in the subheadline style and the
    /// secondary color the row's selection calls for.
    ///
    /// - `icon`: the leading symbol, or null for none.
    /// - `title`: the title.
    /// - `detail`: the second line, or null for none.
    /// - `selected`: whether the list selects this row.
    /// - `focused`: whether the list has the keyboard focus.
    /// - Returns: the row.
    pub fn view(icon: ?ziggui.IconName, title: []const u8, detail: ?[]const u8, selected: bool, focused: bool) ziggui.View {
        const text = ziggui.Text(title).truncated();
        const label = if (detail) |second| ziggui.VStack(.{
            text,
            ziggui.Text(second).font(.subheadline).foregroundStyle(ziggui.SelectableRowStyle.secondaryText(selected, focused)).truncated(),
        }).spacing(2).alignment(.leading) else text;
        const symbol = icon orelse return label;
        return ziggui.HStack(.{ ziggui.Icon(symbol, ziggui.SelectableRowStyle.iconSize(), null), label }).spacing(8);
    }

    /// A source list of `items`, each row named by its position, selecting
    /// one, scrolled by `scroll`, whose address is the list's focus identity.
    ///
    /// - `items`: the rows.
    /// - `selection`: the selected row's position, app-owned.
    /// - `scroll`: the list's scroll position, app-owned.
    /// - Returns: the list.
    pub fn list(items: []const SourceItem, selection: ziggui.Binding(?u64), scroll: *ziggui.ScrollState) ziggui.View {
        const rows = ziggui.BuildScope.shared().allocator().alloc(ziggui.View, items.len) catch @panic("oom");
        const focused = ziggui.Focus.shared().holdsView(scroll);
        const selected = selection.get();
        for (items, rows, 0..) |item, *row, index| row.* = Self.view(item.icon, item.title, item.detail, selected == index, focused);
        return ziggui.List(.{ .selection = selection, .style = .sidebar, .scroll = scroll }, @as([]const ziggui.View, rows));
    }
};

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    // Nothing here does I/O to trace.
    _ = log;
}
