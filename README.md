# ziggui

> A SwiftUI-style GUI library for Zig: a pure-Zig renderer, its views, and an SDL3 runtime, behind one import.

## Overview

ziggui is the GUI layer shared by a family of native Zig desktop apps. You describe the window as a tree of SwiftUI-shaped views (`VStack`, `Toggle`, `NavigationSplitView`, `GeometryReader`, …), rebuilt each frame from your app's state. ziggui lays it out, draws it in the platform's own look, and routes input back to your code. Names follow SwiftUI's wherever SwiftUI has one, so the API reads like SwiftUI written in Zig.

Three things set it apart:

- **One look across the apps.** Beyond the standard views, ziggui owns the parts every app on it draws alike: the window frame, the menu bar, notices, questions, empty panes and key hints. Apps built on it look and behave the same and follow one design guide ([`../styleguide/GUIDESIGN.md`](../styleguide/GUIDESIGN.md)).
- **Event-driven.** The loop sleeps until input, a change signalled from another thread or a frame a view asked for; an idle app wakes on no timer, and a pass whose work changed nothing draws nothing. Work started from the UI on a background thread hands its results back to the UI thread through `Task`, which wakes the loop, and what services and the loop report (a notification's click, Touch ID's answer, a player's state, a key, a quit) comes as streams, so nothing polls.
- **Pure Zig down to the pixels.** Layout, text, themes and a software rasterizer need no C and no window, so every view tests headless and screenshots render byte for byte the same on every run. On screen, the same frame goes through the GPU.
- **One import.** An app writes `ziggui.VStack`, `ziggui.Theme`, `ziggui.App`; the build hands its executable the SDL runtime and its tests a core without it.

### Features

- **Views:** text and rich text, buttons, toggles and checkboxes, control groups (toolbar pills of icon buttons, toggles and choices), sliders, steppers, pickers (segmented, or a pop-up menu drawn as each platform draws one), text fields, secure fields, a text editor (any registered TrueType family, undo and redo, find and replace in an Xcode-style bar (match case; contains, whole word, starts or ends with), indentation, LF or CRLF), a color picker, images, Lucide icons, shapes, gradients, and a `Canvas` that draws through a `GraphicsContext`.
- **Layout and navigation:** stacks, flow stacks, grids (SwiftUI's `Grid` and `GridRow`, columns as wide as their widest cell, and lazy grids), scroll views, lists that select one row or several (⇧ and ⌘ as on a Mac), in sections, plain or as a sidebar's source list, with disclosure groups and outlines, rows dragged to reorder and cells dragged onto each other (`.draggable` and `.dropDestination` over a `Transferable`, the drag preview following the pointer over everything), tabs, navigation stacks and split views, menus and context menus, sheets, alerts (centred, or with their top held still while their height changes) and popovers.
- **Widgets for real apps:** a virtual list, a television guide's time grid (channels down, programmes along a timeline, built only while in view), a table that scales from a few fitted rows to millions built only while in view (sortable, resizable, selection by row ID), a diff view with selection, hunk actions, outlined blocks and find, split views, a browser's or editor's tab bar (reorderable, with unsaved-changes dots), hover popovers and hints, chat pieces, reorderable and renamable rows, a token field, a find bar, and an in-window file-or-folder picker.
- **Drawers:** a sidebar and an inspector that slide in and out beside the content, resize by dragging their edge, widen the window when it is too narrow for them, and come with toggle buttons for the title bar.
- **Keyboard:** SwiftUI's focus model: a click or Tab gives the keyboard to a list, table, outline, sidebar or control, which then takes its own keys (arrows, Home, End, Page Up and Down, Return, Space; ⇧ extends a selection of rows or diff lines) and keeps the row it moved to in sight; `.focusable`, `.focused`, `.onKeyPress`, `.onMoveCommand` and `.onExitCommand` give any view the same.
- **Settings:** `Settings`, `Form`, `Section` and `LabeledContent` lay out a settings window as macOS does (or as grouped cards, `GroupedForm`), and plain values save the look, fonts, editor and power choices.
- **Components and the window:** ziggui groups its UI by level. Views are single pieces of content; components are several views assembled into a reusable piece of content; the window holds the frame around the content. Every name stays flat in `ziggui`.
  - **Components:** a chat transcript of bubbles with code and quotes inside, which keeps the newest message in sight, holds the reader's place when they scroll up, and measures and builds only the messages near the view (`ChatTranscript`), a television guide's grid (`TimeGrid`), a diff view with selection, hunk actions, outlined blocks and find (`DiffView` and its variants), a name/value editor (`KeyValueEditor`), a System Info sheet (`SystemInfoView`), a theme picker (`ThemePicker`), and Settings panes, each in one shape over a value the app saves (`section`, `page`, `tab`, Restore Defaults): `AppearancePane` (light or dark, high contrast, theme family, accent, macOS look), `FontsPane` (the interface's and the monospaced families and sizes), `EditingPane` (an editor's faces, indentation, line endings, gutter, wrapping and colors) and `PowerPane` (whether the screensaver and sleep may come while the app is open).
  - **The window:** a drawn title bar with Windows', GNOME's or macOS's window buttons (`TitleBar`, `WindowButtons`), a tab bar, notice and status bars, the window's top laid out by one set of options with the drawers' toggles: macOS's top band beside the traffic lights, or elsewhere the app's own title bar with its icon, menus and window buttons, placed on their platform's side (`WindowChrome`, `TopBarOptions`), and a Settings window holding the panes' tabs beside an app's own, in place or in a sheet with Done (`SettingsWindow`, `SettingsSheet`).
- **Charts:** `LineChart` and `BarChart`, after Swift Charts.
- **3D scenes:** `SceneView` draws an app-owned scene graph after SceneKit (meshes, textured materials, lights, shadows, translucency, shader modifiers, an orbiting camera), ray traced on Metal (Apple silicon) and on Vulkan GPUs with ray queries; on Metal also microfacet materials, bloom, exposure that adapts to the view, sky light by the way a surface faces, ambient occlusion, aerial haze and a tone curve as the eye sees. The gallery's lighthouse scene shows them all, each with its own toggle.
- **Themes:** five native-looking families (macOS, Windows 10, Windows 2000, KDE Plasma, Material), macOS in the look of the Mac it runs on by default (macOS 26's Liquid Glass, or macOS 27's flat controls) or in either one chosen, each light and dark with an accent color; an app with its own design system can recolor every widget.
- **Rendering:** SDL_GPU on Metal, Vulkan or Direct3D 12, falling back automatically to a multi-core software rasterizer.
- **The app's frame:** the macOS top band, or a drawn title bar (Windows', GNOME's or macOS's window buttons, the system's or the theme family's) and in-window menu bar elsewhere, both built from one menu table whose entries grey out when the app says so; a notice strip, confirm alerts, empty states, a key-hint status line, and a window that reopens where it was left.
- **Several windows:** windows opened at run time beside the main one (one per document or project, a settings or usage window), each drawn from its own state with its own sheets, alerts, popovers, focus and scroll, its own close question, and a place to save and reopen it at. Windows can be moved, and the app hears when displays come and go. A click that brings a window forward only does that, unless a menu or popover is open on top in it (one that opened by hovering aside): then it lands there, as on a platform menu. The app runs while any window is open.
- **Terminal:** `TerminalView` draws a zigtty `VtScreen`: 256-colour and 24-bit colour, bold, italic, underline, inverse, the cursor's shapes, scrollback, selection and copy, bracketed paste, keys encoded as xterm sends them, Option or AltGr typing a layout's characters, and mouse reporting. The app owns the process and its pseudo-terminal and feeds the terminal its output. Built only with the `terminal` option (see Configuration).
- **Markdown:** `MarkdownView` draws a `MarkdownDocument`, GitHub Flavored Markdown parsed once by zigmarkgfm (pure Zig): headings, styled prose with links, code, quotes, lists and tables (on a `Grid`, columns aligned as the table says), in the theme's colors, and a paragraph of images (a logo, a row of badges) from pixels the app supplies, @2x ones at their size in points, scaled down to the width the view is given. Markdown is treated as untrusted: a `javascript:`, `vbscript:` or `file:` link, or a `data:` link other than a picture, keeps its text but opens nothing, and no nesting can overflow the stack. `MarkdownInlineParser` reads inline-only Markdown as Apple's `AttributedString(markdown:)` does with `.inlineOnlyPreservingWhitespace` (no block syntax, every space and newline kept, GitHub's autolinks and strikethrough) and `MarkdownInlineText` draws it. Built only with the `markdown` option (see Configuration).
- **Timelines:** `TimelineView`, after SwiftUI's, redraws its content on a schedule (periodic, every minute, every frame, or at given times) while it is drawn: a clock, a live count, an animation, with no timer in the app.
- **Values across threads:** `Observable(T)` holds a value any thread may set and the UI reads, the latest kept: a change wakes the loop, a burst of them once, and is sent to its `publisher()`. Plain values are copied; data that owns memory is handed over as a pointer and read in place.
- **Streams:** zigrx (`../zigrx`, RxJS 7's operators between threads) as `ziggui.rx`, on one runtime (`ziggui.Rx`) whose scheduler is the UI thread's (`RunLoop.main.scheduler()`, Combine's `.receive(on: RunLoop.main)`). Services and the app's loop hand out publishers in Combine's naming (`UserNotifications.responsesPublisher()`, `FileDialog.shared().resultsPublisher()`, `App.shared().keyPublisher()`), `PassthroughSubject` and `CurrentValueSubject` make an app's own (an owner made and freed again and again calls their `deinit` from its own, which frees the subject once no one listens), and `.onReceive(publisher, callback)` hears one on the UI thread while a view is drawn, as SwiftUI's does (state its callback points at ends those subscriptions from its `deinit` with `ReceiveTable.shared().forget(self)`). A key, text, mouse or quit event asks for an answer (`event.reply.handle()`, `request.cancel()`).
- **The loop and its clock:** named after AppKit's `NSApplication`: `App.timestamp()` is the frame's time, `App.setWindowsNeedUpdate(ms)` asks for a frame, `App.postEvent()` wakes the loop from any thread and `App.waker(Hook)` fills a library's change hook; `App.accessibilityReduceMotion()` says whether the person asked the system to reduce motion; tests set the time with `App.setTimestamp(ms)` and Reduce Motion with `App.setAccessibilityReduceMotion(on)`, check a frame was asked for with `App.frameDueIn(now)` and what woke the loop with `App.nextEvent()`. They are `App`'s statics in both builds, so app code and its tests share them. `App.shared()` is NSApp (`terminate`, `effectiveAppearance`, `mainWindow`, `keyWindow`, `windows`, `openWindow`), and each window a `Window`, after `NSWindow` (`miniaturize`, `zoom`, `performClose`, `close`, `setTitle`, `place`, …).
- **Background work:** `Task`, after Swift's, is how the UI talks to the app's `std.Io` scheduler: `Task.init` runs work on a background thread and cancels it when its owner goes, `Task.detached` keeps it running, `Task.main` schedules results back onto the UI thread, and a task's handle cancels it. ziggui owns no threads and picks none. `Task` is zigtask's (`../zigtask`), the one implementation ziggui and zigtui share.
- **Desktop integration:** native menus, a status item or tray icon with a popover window, system notifications with buttons (macOS, Linux and Windows; on macOS from an app bundle), clipboard, file dialogs, revealing files in Finder or Explorer, Linux desktop entries, the system's Reduce Motion (`App.accessibilityReduceMotion()`, kept current as it changes), the screensaver and sleep allowed by default and kept away while the app is open when the person turns them off in its settings (`PowerSettings`, its Settings toggles or Power page `PowerPane`, applied by `PowerAssertions`; SDL alone would hold the screensaver off), and keeping an app to one running copy, a second launch bringing the first forward on every OS.
- **Media:** a video player after `AVPlayer` with standard controls, an audio player bar, per-player audio output, live-stream playback tuned for latency (macOS), microphone recording, a live microphone feed for talk-back and calls, tapped on the audio thread or read each frame (`AudioInput`) and clip playback, a live camera or iPhone and iPad screen over USB (`CapturePreview` over a `CaptureSession`, macOS for now), and a system-info view for bug reports.
- **Native and web views:** platform views placed by layout, and `WebPage`/`WebView` after SwiftUI's (WebKit, WebKitGTK, WebView2) with message bridges, and on macOS new-window requests, downloads to the Downloads folder, private browsing and Safari's Web Inspector. A few macOS extras need WebKit's private API (see Configuration).
- **Security:** Touch ID through `AuthenticationContext` and secrets in the login keychain through `Keychain` (macOS).

A component gallery shows every view in every theme, grouped as SwiftUI's documentation groups them, with a searchable sidebar. A card shows one component in its states, chosen with the options above it or all at once with the top bar's Every State switch; each sample is named in code under it, with a button that copies the name, and what the search typed is marked in yellow. The gallery runs as one copy: a second launch brings the first forward.

### Apps built on ziggui

```
ziggit ───┐
zigagent ─┤
zigmcp ───┤
zigr2 ────┼─► ziggui ─► SDL3 (built from the 3.4.20 release)
zigiptv ──┤
zigcode ──┤
zigbase ──┘  (the template new apps start from)
```

- **ziggit:** a git client: CLI, TUI, web UI and native app over the local `git`.
- **zigagent:** many AI agent sessions (Claude, Codex, Grok, Gemini, Copilot, Apple on-device) watched from one control screen.
- **zigmcp:** an MCP client and endpoint, with a native explorer.
- **zigr2:** Cloudflare R2 object storage, with a native browser.
- **zigiptv:** an IPTV data manager and HLS relay, with a native player.
- **zigcode:** a development environment for agentic coding.
- **zigbase:** the template a new app starts from.

ziggui includes what used to be the separate zigui library (since 1.0.0) and zigwebview package (since 2.2.0). [`MIGRATION.md`](MIGRATION.md) lists each release's breaking changes, before and after.

## Requirements

- Zig 0.17.1 or later (0.17.0 miscompiles `@intCast` in optimized builds).
- A sibling checkout of `../styleguide` for `make format`, `make lint` and `make validate`.
- Sibling checkouts of `../zigtask` and `../zigrx`, cloned on the first build when missing.
- Nothing to install for SDL3: Zig fetches the release and builds it on first use.

| Platform | Status |
| --- | --- |
| macOS (Apple Silicon) | Full support, including video, web pages and ray-traced 3D scenes |
| Linux (x86_64, ARM) | Full support; video through GStreamer and web pages through WebKitGTK under X11 (both loaded at run time if installed); ray-traced 3D scenes on a Vulkan GPU with ray queries |
| Windows (x86_64) | Full support: video through Media Foundation, web pages through the WebView2 runtime Windows 10 and 11 ship; built with mingw (MSVC untested) |
| tvOS (Apple TV, simulator) | The runtime runs: one full-screen window, the Siri Remote as keys, the system keyboard for text fields, video through AVFoundation; no web pages, menus, tray or gallery. Needs the patched Zig from `../zig17` and an app that starts through `App.runMain`. Run in the simulator, not yet on a device |

## Setup

```sh
git clone git@github.com:mlavergn/ziggui.git
cd ziggui
make               # build, format, test, then this platform's gallery app
make test          # headless: never builds SDL or opens a window
make validate      # clean, format, lint, build, test
```

`make macos`, `make linux` and `make windows` build the gallery as that platform's app: the macOS bundle in `zig-out/`, named for `package.zon`'s `product_name` (on a Mac only), or `bin/` (and, on Linux, a desktop entry and icon) under `zig-out/<cpu>-linux-gnu` or `zig-out/<cpu>-windows`, for both x86_64 and ARM64. Linux and Windows cross-build from any host; `LINUX_ARCHS=aarch64` or `WINDOWS_ARCHS=x86_64` builds one CPU. `make` runs the host's.

`make linux-deb` packages the Linux gallery as a `.deb` (and an `.rpm`) for each CPU, under `zig-out/x86_64-linux-gnu/package` and `zig-out/aarch64-linux-gnu/package`, from any host. It installs under `/usr` with its desktop entry, icon and sample files, needs only glibc 2.30 or later, and is unsigned. `package.zon` holds what the package says about itself, and the gallery app's name and bundle identifier, which the macOS bundle and the Linux app use too.

## Configuration

Build options, beyond Zig's standard target and optimize:

- `-Dtest-filter=<text>`: run only the unit tests whose names match.
- `-Dterminal` (or `b.dependency("ziggui", .{ ..., .terminal = true })`): build `TerminalView` over the lazy `zigtty` dependency (`../zigtty`, cloned from `git@github.com:mlavergn/zigtty.git`). On by default only when ziggui is the root build; an app that never asks never fetches zigtty. Without it `ziggui.TerminalView` and its types are `void` and `ziggui.has_terminal` is false.
- `-Dmarkdown` (or `b.dependency("ziggui", .{ ..., .markdown = true })`): build `MarkdownView`, `MarkdownDocument` and inline-only Markdown (`MarkdownInlineParser`, `MarkdownInlineText`) over the lazy `zigmarkgfm` dependency (`../zigmarkgfm`, cloned from `git@github.com:mlavergn/zigmarkgfm.git`). On by default only when ziggui is the root build; an app that never asks never fetches zigmarkgfm. Without it they are `void` and `ziggui.has_markdown` is false. An app using zigmarkgfm itself reaches it as `ziggui.zigmarkgfm`, or passes it the same `.target` and `.optimize`, so the build holds one copy.
- `-Dsdl3-prefix=<dir>`: link a prebuilt SDL3 (`include/`, `lib/`) instead of building the release. 3D scenes are then never ray traced.
- `-Dwindows-console`: keep a console window for the Windows gallery.
- `-Dgallery-data=<dir>`: where the gallery reads its sample files (`file_browser/`, `fonts/`); by default this checkout's `fixtures/`. `make linux-deb` sets `/usr/share/ziggui-gallery`, where the package installs them.
- `-Dwebkit-private-api` (or `linkApp(…, .{ .webkit_private_api = true })`): enable, on macOS, `WebPage.setMediaVolume`, the context menu's Download Linked File and in-app developer tools (`WebPage.setDeveloperTools`, `showInspector`). **It uses WebKit's private API: unsupported, liable to break in any macOS release, and grounds for Mac App Store rejection.** Off by default, and then absent from the binary.

Environment variables the runtime reads:

- `ZIGGUI_SOFTWARE`: render with the software rasterizer instead of the GPU.
- `ZIGGUI_FRAME_LOG`: log per-frame timing, what woke the loop (a change or work), and the passes that drew nothing, to standard error.
- `ZIGGUI_RASTER_WORKERS=<n>`: rasterize a software-drawn window on `n` workers (1: the UI thread alone; 0 or unset: the logical CPUs, at most 16).
- `ZIGGUI_D3D12_WARP`: Windows only, draw with Direct3D 12 on WARP (the CPU renderer), so 3D scenes draw where SDL cannot use the GPU.
- `ZIGGUI_POPOVER_WINDOW_DUMP=<absolute path>`: write the popover window's frame to a file.
- `ZIGGUI_NO_FROST`: macOS only, leave the window glass off.

ziggui keeps no settings of its own; apps save their window place, splits and appearance themselves. Secrets go in the system keychain through `Keychain`, never in files.

## Usage

Run the component gallery in a window, or render it headless:

```sh
make app           # the gallery in a window (its .app bundle on macOS)
make app-install   # macOS: the same bundle copied to ~/Applications

zig build gallery -Doptimize=ReleaseFast
zig-out/bin/ziggui-gallery --screenshot out.bmp --section 7
zig-out/bin/ziggui-gallery --screenshot gpu.bmp --section 7 --gpu              # through the GPU, offscreen
zig-out/bin/ziggui-gallery --screenshot rt.bmp --section 21 --gpu --ray-traced # the 3D scene, ray traced
zig-out/bin/ziggui-gallery --screenshot all.bmp --section 3 --every-state      # every card in all its states
```

To use ziggui in an app, add it to `build.zig.zon`, then give the executable the app module from `linkApp` (which builds and links SDL3) and the tests the core module (which never does), both under the name `ziggui`:

```zig
const ziggui_dep = b.dependency("ziggui", .{ .target = target, .optimize = optimize });
const ziggui_build = @import("ziggui");
exe.root_module.addImport("ziggui", ziggui_build.linkApp(ziggui_dep, .{ .target = target, .optimize = optimize }));
tests.root_module.addImport("ziggui", ziggui_dep.module("ziggui"));
```

A window is your state plus a function that turns it into views:

```zig
const std = @import("std");
const ziggui = @import("ziggui");

const Counter = struct {
    const Self = @This();

    count: u32 = 0,

    fn increment(self: *Self) void {
        self.count += 1;
    }

    fn body(self: *Self) ziggui.View {
        const label = ziggui.BuildScope.shared().allocator().print("Tapped {d} times", .{self.count}) catch @panic("oom");
        return ziggui.VStack(.{
            ziggui.Text(label).font(.title),
            ziggui.Button("Tap me", ziggui.Callback.init(Self, self, Self.increment)),
        }).spacing(12).padding(24);
    }
};

pub fn main(init: std.process.Init) !void {
    var counter: Counter = .{};
    try ziggui.App.shared().run(init.gpa, init.io, Counter, &counter, .{ .title = "Counter", .width = 360, .height = 200 }, Counter.body, null);
}
```

`body` runs each frame, and what it builds lives in that frame's arena. Test a window headless with `ziggui.Screenshot`, or draw and tap it with `ziggui.TestWindow`. The apps above are full examples.

More windows open at run time, from a tap or a menu command, each over its own state:

```zig
const Project = struct {
    const Self = @This();

    window: ziggui.Window = ziggui.Window.init(.main),
    dirty: bool = false,

    fn body(self: *Self) ziggui.View {
        _ = self;
        return ziggui.Text("A project").padding(24);
    }

    fn shouldClose(self: *Self, window: ziggui.WindowId) bool {
        _ = window;
        return !self.dirty; // false keeps it open: ask in a sheet, then ziggui.Window.init(window).close()
    }
};

// In a tap or menu handler, with `run` under way:
project.window = try ziggui.App.shared().openWindow(Project, project, .{
    .title = "Flow — project",
    .width = 1280,
    .height = 800,
    .min_width = 900,
    .min_height = 560,
    .place = saved_place, // project.window.place() from the `closed` handler, saved
    .should_close = Project.shouldClose,
}, Project.body);
// Later: project.window.makeKeyAndOrderFront(), .setTitle(...), .close(); App.shared().keyWindow().
```

A sidebar and an inspector are drawers over app-owned `DrawerState`s, which slide them, let their edges drag, and hold the width to save (`size`, as `WindowMemory` keeps a split's); the top bar places their toggles:

```zig
const Mail = struct {
    const Self = @This();

    sidebar: ziggui.DrawerState = .{},
    inspector: ziggui.DrawerState = .{ .shown = false },

    fn body(self: *Self) ziggui.View {
        const bar = ziggui.WindowChrome.topBarWith(.{
            .sidebar = self.sidebar.binding(),
            .inspector = self.inspector.binding(),
        }, ziggui.Text("Mail").font(.headline), true);
        const detail = ziggui.Text("Inbox").inspector(self.inspector.binding(), ziggui.Text("Details").padding(12));
        return ziggui.VStack(.{
            bar,
            ziggui.NavigationSplitView(.{ .column_visibility = self.sidebar.visibilityBinding() }, ziggui.Text("Mailboxes"), detail),
        }).spacing(0);
    }
};
```

A terminal pane draws a `VtScreen` the app feeds from its program, and hands back what is typed (build with `.terminal = true`, and reach zigtty as `ziggui.zigtty` so the types agree):

```zig
var screen = try ziggui.VtScreen.initWithOptions(gpa, 80, 24, .{ .mode = .terminal, .scrollback_limit = 10_000 });
var terminal = ziggui.TerminalState.init(gpa);
terminal.on_input = ziggui.TerminalInputCallback.init(Shell, &shell, Shell.write); // bytes for the pty
terminal.on_resize = ziggui.TerminalResizeCallback.init(Shell, &shell, Shell.resize); // pty.resize + screen.resize
// In body: ziggui.TerminalView(&terminal, &screen)
// As output arrives: try screen.write(bytes); ziggui.App.postEvent();
```

Background work starts from the UI on the app's `std.Io`, and hands its result back to the UI thread, which wakes the loop:

```zig
const Listing = struct {
    const Self = @This();

    folder: *Folder, // read only on the UI thread, in `adopt`
    names: [][]u8,
    arena: std.heap.ArenaAllocator,

    pub fn deinit(self: *Self) void { // a result that never lands (canceled, its owner gone)
        var arena = self.arena;
        arena.deinit();
    }
};

// On a tap: canceled when the folder goes (Task.forget(folder) in its deinit).
folder.task = ziggui.Task.init(io, folder, Folder.list, .{ io, folder, path_copy });

// On the background thread, holding only what it was given:
fn list(io: std.Io, folder: *Folder, path: []const u8) !void {
    const listing = try read(io, folder, path); // a *Listing in its own arena
    ziggui.Task.main(.{ .payload = listing, .function = Folder.adopt }); // runs on the UI thread, next pass
}
```

## Architecture

```
src/events/     pure Zig: the run loop's signal, which any thread posts, and the streams' runtime and subjects
src/observable/ pure Zig: `Observable`, a value any thread sets and the UI reads
src/renderer/   pure Zig: geometry, layout, color, rasterizer, GPU scene, text, themes, state
src/scenes/     pure Zig: the 3D scene graph (math, nodes, geometry, materials, lights, cameras)
src/views/      the views: the engine, controls, drawing, layout, lists, text, media, web, and the widget groups
src/charts/     line and bar charts, after Swift Charts, composed on the views
src/components/ several views assembled: chat transcript, time grid, diff, Settings panes, system info
src/window/     the frame around the content: title bar, window buttons, tab bar, notices, the Settings window
src/terminal/   `TerminalView`, over zigtty (the `terminal` option)
src/markdown/   `MarkdownView`, over zigmarkgfm (the `markdown` option)
src/app/        the half of `App` both builds have: the loop and its clock
src/sdl/        the SDL3 runtime (ziggui.sdl, each directory below a namespace: ziggui.sdl.gpu, …)
  window/       each window's drawing, windows opened at run time, the popover, the tray
  backends/     the platform services each OS's code backs: video, audio, web and native views, clipboard, dialogs
  gpu/          SDL_GPU drawing: the UI, 3D scenes, Vulkan ray tracing
  macos/        AppKit, AVFoundation (its UIKit host on tvOS too), WebKit, UserNotifications, Metal ray tracing
  windows/      Win32, WebView2, Media Foundation, notification-area balloons
  linux/        D-Bus tray icon and notifications, desktop entries, GTK, WebKitGTK, GStreamer
src/module.zig  the ziggui barrel, the one module apps import
build/          the SDL3 C build
gallery/        the component gallery
fixtures/       fixed files the gallery shows
tools/icon/     icon generation for app icons
```

How it works, in brief:

- **Views are values, rebuilt each frame** from the app's state: built into a layout tree, painted into a renderer-agnostic display list, and drawn by the GPU or the software rasterizer. What a frame builds lives in that frame's arena, so a view constructor never fails and never needs freeing.
- **The app owns its state.** Players, selections, scroll positions, drawers and prompts are values the app keeps; ziggui reads them as it builds, and what happens to them comes as streams, which `.onReceive` hears on the UI thread.
- **Platform services are pluggable.** Clipboard, file dialogs, keychain, notifications, Touch ID, audio, video and web pages go through backends the runtime installs. Headless and in tests they do nothing, or a test fake stands in, so no test touches the real system.
- **Layered modules.** The renderer knows nothing of views; the views know nothing of SDL; only the runtime links C.

[`AGENTS.md`](AGENTS.md) documents the implementation: the module map, the conventions every change follows, and how a change is verified.

## License

MIT (see [`LICENSE`](LICENSE)).
