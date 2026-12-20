//! Gallery barrel for the ziggui demo window.
//!
//! Re-exports every public type in `gallery/` so the entry point and sibling
//! files import through this module rather than reaching for each other
//! directly. Everything here builds on the `ziggui` module alone, so the gallery's
//! views render and test headless; only `main.zig` links SDL.

const std = @import("std");
const log = std.log.scoped(.ziggui_gallery_module);
const builtin = @import("builtin");
const ziggui = @import("ziggui");

/// Whether this is a debug build.
pub const is_debug = builtin.mode == .debug;

/// Whether this build targets macOS (`main.zig`'s Media Native sample is an AppKit view).
pub const is_macos = builtin.os.tag == .macos;

/// One page of the gallery, in sidebar order.
pub const Section = @import("gallery.zig").Section;
/// The component gallery: its state and the view tree it builds each frame.
pub const Gallery = @import("gallery.zig").Gallery;
/// What the gallery asks of the window it runs in; `main.zig` fills it from `ziggui.App`.
pub const Platform = @import("platform.zig").Platform;
/// What a system file dialog left: nothing yet, a cancel, or the path picked.
pub const FileDialogOutcome = @import("platform.zig").FileDialogOutcome;
/// The panels folded in from zigui's showcase, and their state.
pub const Showcase = @import("showcase.zig").Showcase;
/// A plain-text editor with a find bar and a path dialog, folded in from zigui's edit example.
pub const Editor = @import("editor.zig").Editor;
/// The Lists section's row, outline, disclosure and pane cards, and their state.
pub const ListsDemo = @import("lists_demo.zig").ListsDemo;
/// The Forms section's cards and the Settings section's setting rows, and their state.
pub const FormsDemo = @import("forms_demo.zig").FormsDemo;
/// The Files section's file browser and file dialogs, and their state.
pub const FilesDemo = @import("files_demo.zig").FilesDemo;
/// The Media Video panel: a `VideoPlayer` and its player.
pub const Media = @import("media.zig").Media;
/// The Media Video panel's live-stream card's names.
pub const media_live_names = @import("media.zig").live_names;
/// The Media Video panel's capture card: a camera's or a device screen's live picture.
pub const CaptureDemo = @import("capture_demo.zig").CaptureDemo;
/// The Media Audio section's live microphone card.
pub const MicrophoneDemo = @import("microphone_demo.zig").MicrophoneDemo;
/// The Scenes section's 3D card: a `SceneView` and its scene.
pub const SceneDemo = @import("scene_demo.zig").SceneDemo;
/// The cards for view modifiers no component's card shows: text styling, plain fields, frames, hover rows, fills, accessibility.
pub const ModifiersDemo = @import("modifiers_demo.zig").ModifiersDemo;
/// The Scenes section's sky card: shader modifiers, a light cookie, an environment, tone mapping.
pub const SkyDemo = @import("sky_demo.zig").SkyDemo;
/// The arrow keys of a card's own list of rows (`attach`).
pub const RowKeys = @import("row_keys.zig").RowKeys;
/// The Charts section's cards: `LineChart` and its options.
pub const ChartsDemo = @import("charts_demo.zig").ChartsDemo;
/// The Forms section's Touch ID card: an `AuthenticationContext` and its prompt.
pub const AuthenticationDemo = @import("authentication_demo.zig").AuthenticationDemo;
/// The Windows section's notifications card: `UserNotifications`, its prompt, a post and the last click.
pub const NotificationsDemo = @import("notifications_demo.zig").NotificationsDemo;
/// The Menus & Commands section's recent-projects card: a `MenuTable` with File → Open Recent.
pub const RecentMenus = @import("recent_menus.zig").RecentMenus;
/// What an entry of the recent-projects card's table does.
pub const RecentMenuAction = @import("recent_menus.zig").RecentMenuAction;
/// The Terminal section's card: a `TerminalView` over a toy shell.
pub const TerminalDemo = @import("terminal_demo.zig").TerminalDemo;
/// The Markdown section: a live editor, the source typed and drawn with `MarkdownView` as it changes.
pub const MarkdownDemo = @import("markdown_demo.zig").MarkdownDemo;
/// The Concurrency section's card: a task started on a background thread, its progress on the UI thread, and Cancel.
pub const TaskDemo = @import("task_demo.zig").TaskDemo;
/// The Lists section's time grid card: a guide's evening of programmes.
pub const GuideDemo = @import("guide_demo.zig").GuideDemo;
/// The Lists section's TimeZone card: one fixed moment in the device's zone and clock.
pub const TimeZoneDemo = @import("time_zone_demo.zig").TimeZoneDemo;
/// The Images & Drawing section's ImageLoader card: images by key, fetched and decoded off the UI thread.
pub const ImageLoaderDemo = @import("image_loader_demo.zig").ImageLoaderDemo;
/// The Pickers panel: menu-style pickers in a form, and outside one.
pub const Pickers = @import("pickers.zig").Pickers;
/// The Media Audio section's voice memos card: record, keep as WAV, play back.
pub const VoiceMemos = @import("voice_memos.zig").VoiceMemos;
/// The gallery's icon as a drawn title bar shows it, 16 pixels across.
pub const GalleryMark = @import("gallery_mark.zig").GalleryMark;
/// The Settings panel: an app's settings (`ziggui.Settings`), and their state.
pub const SettingsPanel = @import("settings_panel.zig").SettingsPanel;
/// The Settings section's component and window cards: the Editing pane, the Settings window and the rows the panes share.
pub const ComponentsDemo = @import("components_demo.zig").ComponentsDemo;
/// The gallery's panes the Settings window card is made of.
pub const SettingsPanes = @import("components_demo.zig").SettingsPanes;
/// The Media Web panel: a `WebPage` under a browser's toolbar, and its bookmarks.
pub const WebPanel = @import("web_panel.zig").WebPanel;
/// A saved site of the Media Web panel.
pub const Bookmark = @import("bookmarks.zig").Bookmark;
/// The Media Web panel's saved sites, in memory (`readZon`/`writeZon` for a file).
pub const Bookmarks = @import("bookmarks.zig").Bookmarks;
/// A gallery card: a headline over a rounded group, the names line under it.
pub const Card = @import("card.zig").Card;
/// What every card reads as it builds: whether every state shows, and what the search marks.
pub const CardDisplay = @import("card_display.zig").CardDisplay;
/// The line under each card naming what it shows: selectable, with a copy button.
pub const CardName = @import("card_name.zig").CardName;
/// Where names lines are collected while the tests check the search index.
pub const CardNameRecording = @import("card_name.zig").CardNameRecording;
/// The sidebar's search: its field and the sections it leaves.
pub const SectionSearch = @import("section_search.zig").SectionSearch;
/// One section the sidebar's search keeps, and what in it matched.
pub const SectionMatch = @import("section_search.zig").SectionMatch;
/// One row of a source list, as data: a title, a symbol and a second line.
pub const SourceItem = @import("source_row.zig").SourceItem;
/// A source list's row: a symbol, a title and a second line, for a sidebar `List`.
pub const SourceRow = @import("source_row.zig").SourceRow;
/// What the gallery's sidebar lists: the sections, or the components.
pub const SidebarListing = @import("section_search.zig").SidebarListing;
/// A component the gallery's cards name, and the section that shows it.
pub const SidebarComponent = @import("section_search.zig").SidebarComponent;

// -----------------------------------------------------------------------------
// Test Fixtures

/// The width, in points, the tests draw the gallery at.
pub const test_width: u32 = 480;

/// The height, in points, the tests draw the gallery at.
pub const test_height: u32 = 320;

/// The folder the Files section opens: `fixtures/file_browser`, whose
/// fixed contents keep that section's screenshot the same on every run.
pub const fixtures_path: []const u8 = @import("gallery_config").fixtures_path;

/// The folder holding the font family the gallery registers at launch:
/// `fixtures/fonts` (Noto Serif), so the Text Editor's font menus offer a
/// third family on every run.
pub const fonts_path: []const u8 = @import("gallery_config").fonts_path;

/// The family of the font in `fonts_path` the gallery registers at launch.
pub const fixture_font_family: []const u8 = "Noto Serif";

/// The name the gallery shows itself by: package.zon's `product_name`, as
/// its app bundle is named (`ziggui` when the file names none).
pub const product_name: [:0]const u8 = @import("gallery_config").product_name;

/// The gallery's title (its window and top bar): `product_name` and
/// ziggui's version (`build.zig.zon`'s), as "Zig UI v" and the version.
pub const window_title: [:0]const u8 = std.fmt.comptimePrint("{s} v{f}", .{ product_name, ziggui.version });

// -----------------------------------------------------------------------------
// Unit Tests

test {
    std.testing.refAllDecls(@This());
    // Nothing here does I/O to trace.
    _ = log;
}
