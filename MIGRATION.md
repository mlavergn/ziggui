# Streams and zigtask (7.0.0)

ziggui now depends on zigrx (`../zigrx`, ReactiveX streams between threads) and runs it as `ziggui.rx`, on one shared runtime, `ziggui.Rx`, whose default scheduler is the main run loop's (`RunLoop.main.scheduler()`, over zigtask's main queue, on the frame's clock) and whose subjects deliver synchronously. What a service or the loop used to hand over through a polled mailbox or a handler setter is now a publisher (Combine's naming, `…Publisher()`), sent on the thread that made it; `.onReceive(publisher, callback)` (SwiftUI's) hears one on the UI thread while a view is drawn.

| Before | After |
|---|---|
| `App.shared().run(allocator, AppState, state, config, body, popover)` | `App.shared().run(allocator, io, AppState, state, config, body, popover)`: `io` the app's `std.Io` (`std.Io.Threaded`), which the shared zigrx runtime and ziggui's own tasks run on; the allocator must be thread-safe |
| `app.setKeyHandler(fn (keycode, modifiers) bool)` | `(try app.keyPublisher()).forEach(fn (event: KeyDownEvent) void)`, calling `event.reply.handle()` to consume the key (reply on the UI thread, with no `observeOn`); keep the `Subscription` and `unsubscribe` it after `run` |
| `app.setKeyUpHandler(fn (keycode, modifiers) void)` | `app.keyUpPublisher()`, each a `KeyUpEvent` |
| `app.setQuitHandler(fn () bool)` (false keeps running) | `app.quitPublisher()`: `request.cancel()` keeps running; subscribe before SDL starts, as before |
| `app.setTextHandler(fn (typed) bool)` | `app.textPublisher()`, `TextInputEvent` (`text`, `reply`) |
| `app.setMouseHandler(fn (MouseEvent) bool)` | `app.mousePublisher()`, `MouseInputEvent` (`mouse`, `reply`) |
| `app.setFocusHandler(fn (gained) void)` | `app.focusPublisher()`, a `bool` |
| `app.setDisplayHandler(fn () void)` | `app.displaysPublisher()`, a `void` tick |
| `app.setDropHandler(fn (path) void)` | `app.dropsPublisher()`, the path borrowed for the delivery (documents macOS opens come this way too) |
| `app.setFrameHook(fn () void)` | `app.framePublisher()`, a `void` tick each pass |
| subscribing before `App.run` | start the runtime first, on the loop's thread: `try ziggui.Rx.shared().start(allocator, io)`, `defer ziggui.Rx.shared().stop()` after `run` (the loop leaves a runtime it did not start running) |
| `AppHooks` | gone: the quit question and key-ups are `quitPublisher` and `keyUpPublisher` |
| `App.nextEvent().contains(.app)`, `.isEmpty()` | `App.nextEvent()` is a `bool`: whether anything woke the loop |
| `RunLoop.main.wake(.source)`, `RunLoopSource`, `RunLoopSources` | `RunLoop.main.wake()` (exported as `ziggui.RunLoop`); `wakeForWork()` is zigtask's, a pass that draws only when its drain ran something |
| `FileDialog.shared().takeResult(allocator)` each frame | `.onReceive(FileDialog.shared().resultsPublisher(), callback)` (or a subscription): each outcome on the UI thread at the pass after the panel closes; `FileDialogResult` has no `.none`, and `.picked` is a path borrowed for the delivery (copy it to keep it) |
| `UserNotifications.takeResponse()` each frame | `UserNotifications.responsesPublisher()` (a click no one heard, the one that launched the app, is sent at the pass after the first call); the authorization's changes are `authorizationPublisher()` (a backend calls `authorizationChanged()`) |
| `AuthenticationContext.poll()` each frame | `context.resultsPublisher()` (each answer, on the UI thread), or `context.status()`; a backend's reply calls `AuthenticationContext.noteReply()` |
| `FileBrowserState.poll()` | gone: a listing lands by itself (zigtask), at the next pass, or at once for an `Io` without concurrency; `wait()` drains zigtask's queue |
| a platform player's backend waking `.player` | `Player.noteChanged()`; `Player.statePublisher()` sends `PlayerState` (`status`, `time_control`) as it changes |
| `StatusItem.takeLinuxClick()` from a loop | gone: the click is handed to the UI thread by zigtask |
| `App.takeQuitSignal`, `takeActivationRequest` polled each pass | the loop no longer polls them: `App.noteSystemRequest()` queues `handleSystemRequests` on zigtask |
| `FrameClock.beginFrame(ms)` (an internal call) | returns whether it met a frame a view asked for |
| `App.beforeSdlInit()` on a `*const App` | on a `*App` |

New: `ziggui.rx` (zigrx), `ziggui.Rx`, `ziggui.RunLoop` (`RunLoop.main.scheduler()`, Combine's `.receive(on: RunLoop.main)`), `PassthroughSubject(T)`, `CurrentValueSubject(T)`, `ReplySubject(Event)` with `EventReply`, `View.onReceive` with `ReceiveTable`/`ReceiveCall` (`ReceiveTable.shared().forget(self)` in an owner's `deinit` ends its subscriptions), `FollowedList`/`FollowedLink`, `FrameClock.frameWaitAt`, `PassthroughSubject.deinit`/`CurrentValueSubject.deinit`/`ReplySubject.deinit` (an app's own per-object subject lets its zigrx subject go), `Observable(T).publisher()` (a plain value: the value then each change; a pointer: a `void` tick), `App.reduceMotionPublisher()`, `WebPage.messagesPublisher()`, `.openRequestsPublisher()` (a listener keeps an address from loading in the page) and `.downloadsPublisher()`, `CaptureSession.statePublisher()`, `AudioOutputs.changesPublisher()`.

# Sidebars are `List`s (the release after 6.2.0)

`Sidebar`, `SidebarStyled`, `SidebarItem` and `SidebarStyle` are gone: a window's source list is a `List` in the `.sidebar` style, as SwiftUI's is `List(selection:) { … }.listStyle(.sidebar)`. Its rows are at least a `SelectableRow` tall (`SelectableRowStyle.height()`, 28 at the default size, grown with the interface size; `Sidebar`'s were a fixed 32) and grow for two lines; it insets itself 10 points from its pane, scrolls itself, and takes the keyboard on a press or Tab, its keys those of every list (↑↓, Page Up/Down, Home/End, Return).

| Before | After |
|---|---|
| `Sidebar(items, selection)` over `[]const SidebarItem` and a `Binding(i64)` row index | `List(.{ .selection = selection, .style = .sidebar }, rows)` over a `Binding(?u64)`: a row is named by its `.id(…)`, else by its position, so a `State(i64)` index becomes a `State(?u64)` (`null` for none); read it with `get() orelse 0` where a row is always shown |
| `SidebarItem{ .label, .icon, .detail }` | a row view of your own: `HStack(.{ Icon(icon, SelectableRowStyle.iconSize(), null), Text(label).truncated() }).spacing(8)`, the detail under the title in a `VStack(…).spacing(2).alignment(.leading)` as `Text(detail).font(.subheadline).foregroundStyle(SelectableRowStyle.secondaryText(selected, focused)).truncated()`, `focused` being `Focus.shared().holdsView(scroll)` with `.scroll` set, else `holdsView(selection.context)` |
| `SidebarStyled(items, selection, .prominent)` | `List(.{ .selection = selection, .style = .sidebar }, rows)`: the selected row is on the accent while the list has the keyboard, grey otherwise, as macOS draws a source list; no style keeps it on the accent |
| `SidebarStyled(items, selection, .automatic)`, `SidebarStyle` | `List(.{ …, .style = .sidebar }, rows)` |
| `Sidebar(…).padding(8)` or a `VStack` of it over a `Spacer()` | the `List` alone: it insets its rows and fills the height it is given, scrolling past it |
| keys an app routed to its sidebar (`↑`/`↓` stepping a `State(i64)`) | the list's own; drop them, or keep app-wide ones for when the list has no focus |
| `ScrollViewState(&scroll, Sidebar(…))` | `List(.{ …, .scroll = &scroll }, rows)`: the list scrolls in the app's `ScrollState`, its focus identity that state's address (`Focus.holdsView(&scroll)`), and `ScrollTarget.shared().request(@intFromPtr(&scroll), row_id)` brings a row into sight as it builds next |

New: `ListStyle` (`.plain`, `.sidebar`) as `ListOptions.style`; `ListSection(header, rows)`, SwiftUI's `Section(header:)`, a heading the selection and keys pass over; `.selectionDisabled()` on a row its list's selection passes over (a control's row); `ListOptions.scroll`, an app-owned scroll position that is also the list's focus identity, so two lists over one selection are told apart; `ScrollTarget` exported.

New: `VirtualListOptions.selectable_fn`, what `.selectionDisabled()` says of a `List`'s row for rows a `VirtualList` never builds: its keys, ⇧ runs, ⌘A and taps pass over the rows it refuses; a `VirtualList` row built as `ListSection(header, .{})` is a section's header row.

# Lifelike scenes on Metal (the release after 6.1.0)

| Before | After |
|---|---|
| an exhaustive `switch` over `SceneToneMapping` (`.none`, `.filmic`) | add a `.natural` arm: the film's curve on a color's brightest channel, its hue kept, paling toward white past it, as the eye sees (Metal; elsewhere clamped, as every curve is) |
| a shader modifier's surface body declaring a variable named `roughness`, `reflectivity`, `specular`, `emitted`, `key_to_light`, `key_light` or `pixel` | rename it: the body now has these in scope, to set its pixel's roughness, reflectivity and specular, add light of its own, and read the scene's key light and the pixel drawn; bodies that don't use the names compile unchanged |

New, each a field of `Scene` and drawn on Metal only (elsewhere the scene draws as before): `bloom` (`SceneBloom`: light brighter than white glows, its reach kept in points on any display), `eye_adaptation` (`SceneEyeAdaptation`: the exposure follows the view), `sky_light` (`SceneSkyLight`, from an environment with `fromEnvironment`, samples with `SceneSkyLightBuilder`, or `uniform`: the sky's light by the way a surface faces, in place of `ambient`), `ambient_occlusion` (`SceneAmbientOcclusion`, ray traced: nooks keep out the sky's light) and `atmosphere` (`SceneAtmosphere`: distant surfaces pale into the horizon's haze, reflected ones too).

New: `SceneMaterial.roughness` lights a surface as microfacets (GGX) in place of Blinn-Phong, a light's size widening its highlight (a directional light's `angular_diameter`, a point light's `radius`), on Metal.

# A live microphone feed (the release after 6.0.1)

| Before | After |
|---|---|
| an `AudioDeviceBackend` of an app's own, without `open_tap` | it must fill `open_tap(device, sample_rate, tap)`: open a recording stream, running, that hands what it captures to the `AudioInputTap` as it arrives, and never calls it once `close` returns (`TestAudioDevices` and SDL's backend do) |

New: `AudioInput`, a live microphone feed for talk-back and calls: `installTap(.{ .context, .function })` hands each block of samples to the app on the audio thread, costing the window no frames; `start` and `read` once a frame take them from a backlog that keeps only the newest 250 ms.

New: `Player.setLiveOptions(PlayerLiveOptions{})` plays a live stream for latency (AVFoundation: no waiting to minimize stalling, 1 s buffered ahead, for the current item and later ones); `setLiveOptions(null)` puts the platform's own way back.

# Text sizes from the theme (the release after 5.6.0)

ziggui's own views no longer hardcode text sizes: each draws in a text style of the theme's type scale (`Typography`, which every theme family defines), so its text follows the family and, under `.appFonts()`, the interface size the app published.

| Before | After |
|---|---|
| `ControlMetrics.key_cap_text_size` (11) | gone: a key cap (`KeyCap`, a `ButtonKeyed`'s shortcut) draws in the theme's `.subheadline` (`theme.typography.subheadline.size`) |
| `CanvasMarkers.label_size` (13) | gone: a pill, a chip and a callout's detail draw in the theme's `.body` (`theme.typography.body.size`); a callout's title shrinks from `.title` to `.body` (it was 20 to 13) |
| `Badge`, `KeyCap`, `TokenField`'s tokens, `SettingRow`, `LabeledField`, `HelpTip`, `ConfirmAlert`, `PaneHeader`, `PaneTitle`, `SegmentedControl`, `FileBrowser`, `LineChart`/`BarChart` labels drawn at fixed sizes | each in a text style: in the macOS family the same sizes as before; in the other families their scale's (Windows 2000's `.body` is 12, Material's 14), and under `.appFonts()` scaled with the interface size |
| `ReorderState`'s `pressed`, `dragging` and `offset` | its `drag`, a `DragTracker` (`drag.pressed`, `drag.dragging`, `drag.travel.y`); a frozen state is `.{ .drag = .{ .vertical = true, .pressed = 1, .dragging = 1, .travel = .{ .y = 50 } }, … }` |
| `SwapState`'s `pressed`, `dragging` and `travel` (`Transferable`s) | its `drag`, a `DragTracker` holding the cells' tags (`Transferable.tag()`, `Transferable.fromTag`); `SwapState.dragged()` is the cell dragged |
| a dragged `ReorderableRow` drawn at half opacity | under the drag veil (`BuildTokens.drag_veil`), as a `.draggable` view is, so a picture in it fades too |
| `FileBrowserState.row_height`, a constant 28 | a field `FileBrowser` sets as it builds (`SelectableRowStyle.height()`), so read it from the state |
| `SelectableRow` 28 points high, `SelectableCompactRow` 22, `SelectableLabeledRow`'s icon 13 | the theme's `Metrics.row_height`, `compact_row_height` and `row_icon_size` (28, 22, 14), grown with the interface size the app published, as macOS's lists follow its text size: `SelectableRowStyle.height()`, `compactHeight()`, `iconSize()`. A list's pitch (`VirtualList`, `ReorderableRow`) is `SelectableRowStyle.height()` plus its spacing, not 28; a list whose rows the app draws itself scales its own pitch with `SelectableRowStyle.scaled(points)`. Controls, menus and the window's chrome keep their fixed sizes |

New: live capture, as AVFoundation's: `CaptureSource.list(allocator, .{ .screens = true })` lists the cameras and, on macOS, the iPhone and iPad screens on USB (turned on as QuickTime does; one appears a moment after the first listing, named as the device; `named` finds one by kind and name); `CaptureSession` (`init`, `start(id, .{ .audio = true })`, `observe` (`CaptureObservation`: a `CaptureState`, the picture's size, a failure), `setMuted`, `stop`) runs one, and `CapturePreview(&session)` shows it live, a `NativeView` over the platform's preview layer that samples the session every 500 ms. Capture needs `NSCameraUsageDescription` in the app's `Info.plist` (zigbuildx `AppBundle.plist_extra`), or macOS ends the app as it starts one. `CaptureBackend` is the platform seam (AVFoundation on macOS; none elsewhere yet, where sessions report `.unsupported`); tests install a fake with `CaptureSession.setBackend`. The gallery's Media Video section shows it.

New: `ReorderState`, `SwapState`, `SplitState` and `DrawerState` have a `deinit` that lets go of a drag the pointer still holds on them (`PointerInput.forgetDrag`); call it before such a state's memory goes, so a drag under way never calls into it.

New: a drag preview (`.draggable`) is for show only: it takes no taps, hover, focus or accessibility, keeps the preview's own `.offset`, and is drawn while its cell is scrolled out of sight.

# Keys that scroll a document, and Markdown's images (the release after 5.3.0)

| Before | After |
|---|---|
| a Markdown paragraph of images alone was a `.paragraph` of `[image: description]` runs | it is an `.images` block of `MarkdownImage`s (`url`, `alt`, `link`): an exhaustive `switch` over `MarkdownBlock` needs an `.images` arm; `MarkdownView` draws it as the descriptions, as before |
| `App.setMenuShown(title, shown)`, called by the app on macOS whenever its `MenuTable.menu_shown` answer changed | gone: the native bar follows `menu_shown` itself (`CommandMenu.shown_when`, asked as the bar is built and at each pass), so delete the call and the bookkeeping around it; a hidden menu's shortcuts now do nothing in the drawn bar too (`chooseKey`) |
| `.scaledToFit()` on an `Image` framed in one direction only kept its pixels' height (or width), letterboxed | it takes what it is offered with its aspect kept: a width offered sets its height; framed both ways (`.frame(w, h)`) it draws as before |

New: `MarkdownViewWith(&document, .{ .images = source, .image_max_width = 640 })` draws a paragraph of images alone (a logo, a row of badges, each perhaps a link's whole text) from the app's `MarkdownImageSource` (`init(T, context, method)`: an address as the Markdown gives it to a `MarkdownImagePixels`, the pixels and their `scale`, pixels per point, 2 for a @2x image, or null while loading), in a `FlowStack`, each at its size in points (its pixels over its scale; the Markdown says nothing of scale, so an image drawn a pixel a point, as a browser does, unless the app says otherwise) scaled down with its aspect kept to `image_max_width` and to the width the view is given, a linked one opening its link on a tap; with no pixels, `[image: description]`. The fetching and caching are the app's (an `ImageLoader` over its own fetch). `MarkdownView(&document)` is `MarkdownViewWith(&document, .{})`. An image inside prose still reads as `[image: description]`.

New: `MenuTable.menu_shown` hides a menu while the app says so (a Deck menu only while a pad is connected), in both bars and with its shortcuts; the drawn bar's open menu follows its title as the menus around it come and go (`MenuBarState.follow`), and closes when it goes.

New: `ScrollState.scrollForKey(key)`, a document scroll view's keys as AppKit's `NSScrollView` takes them: ↑ ↓ by `ScrollState.key_line_step` (40 points), Page Up, Page Down, Space and ⇧Space by the viewport less one step, Home and End (⌘↑ ⌘↓, Ctrl elsewhere) to the top and the bottom. It returns whether the key scrolls (true even at an edge), so a handler answers `.handled` or `.ignored`; Option, Control and any other key are not its. Hand it the keys a focusable `ScrollViewState` hears (`.focusable(true).onKeyPress(…)`, as the gallery's Markdown card's view pane does), or an app's own key handler's. The scrollbar does not flash for a key, as for `scrollBy`.

# Views, components and the window (the release after 5.2.0)

`src/` is now split by the level of a UI construct, and every name stays flat in `ziggui`, so apart from the renames below nothing changes for an app.
- **`views`:** a single piece of content, Apple or not. `StatusMark`, `StatusMarkState`, `Chip` and `Bubble` are back in it (`controls/`), and `views/window/` is renamed `views/platform/`.
- **`components`** (`src/components/<group>`): several views assembled into a reusable piece of content.
  - `diff`: `DiffView` and its variants, `DiffLine`, `DiffLayout`, `DiffMetrics`, `DiffSelection`, `DiffFindState`, `HunkAction`.
  - `timegrid`: `TimeGrid` and its state, options, metrics and span.
  - `settings`: the panes below, their rows, `ThemePicker` and `SettingsPaneShape`.
  - `keyvalue`: `KeyValueEditor`, `KeyValueState`, `KeyValueRow`.
  - `systeminfo`: `SystemInfoView`, `VideoInfoView`, `AudioInfoView`.
  - `chat`: the new `ChatTranscript`.
- **`window`** (`src/window/`): the frame around content and what belongs to the window: `TitleBar`, `title_bar_height`, `WindowButtons`, `WindowButtonStyle`, `TabBar`, `TabBarState`, `TabBarItem`, `NoticeBar`, `StatusLine`, `status_line_height`, `KeyHint`, `WindowChrome`, `TopBarOptions`, `SettingsWindow`, `SettingsSheet`, `SettingsWindowState`.
- **Namespaces:** `ziggui.components` and `ziggui.window` are exported only for tooling (the gallery's coverage test walks them). Apps write the flat names.

The Settings panes were renamed for what they are and given one shape: `settings`, `on_change`, `defaults`, and `section()`, `page()`, `tab()`, `restoreDefaults()` (`SettingsPaneShape.check` asserts it at compile time). Their fields, bindings, rows and behavior are unchanged.

| Before | After |
|---|---|
| `ziggui.AppearanceControls` | `ziggui.AppearancePane` |
| `ziggui.FontControls` | `ziggui.FontsPane` (now with `section()`: the Interface and Monospaced rows) |
| `ziggui.PowerControls` | `ziggui.PowerPane` |
| `FontControls.preview_text` | gone; the preview line is `SettingsFontRow`'s own |
| `PowerControls.row()`'s note under the toggles was cut at the row's end | it wraps (`SettingsNote`), as the other panes' notes do |
| `ziggui.KeyHintBar(hints)` and `ziggui.key_hint_bar_limit` | gone; a window's keys are its `StatusLine(hints)` (the same `KeyHint` pairs) |
| `ziggui.WindowChrome.keyText(allocator, hint, shortcut)` (how a drawn menu bar spells an entry's key) | gone: `MenuTable` spells its entries' keys itself (a private helper beside it), as `barMenus` always did; no app called it |

New: `EditingPane` (`.{ .settings = &text_editor_settings, .on_change = save }`) over a `TextEditorSettings`: the proportional and monospaced faces and sizes and Draw in the monospaced face, indentation (Spaces or Tabs and the width), a new document's line ending, Line numbers and Wrap long lines (`section()`), and the text's, the ground's and the editor's seven `TextEditorColors` (behind a disclosure, `colors_expanded`), each with Use Theme Color; `EditingColor` names each. Its color rows want about 580 points of window. `SettingsWindowState` (`selection`, `presented`, `width`, default 500) with `SettingsWindow(&state, tabs)` (`Settings` over any panes' `tab()` and the app's own `Tab`s, framed to the width) and `SettingsSheet(trigger, &state, tabs)` (`trigger` presenting it in a sheet with Done; as `.sheet`, it replaces a sheet `trigger` already had). The rows the panes share are public for an app's own panes: `SettingsNote(text)`, `SettingsRestoreRow(action, at_defaults, help)` and `SettingsFontRow(SettingsFontRowOptions)`, with `SettingsFontFamily` (`.any` or `.monospaced`: `names(allocator)` for the pop-up, `indexOf(family)`, `nameAt(index)`) for a family's binding. `EditingColor.titles` and `EditingColor.at(index)` serve a menu choosing one color.

New: `ChatTranscript(&state, messages, options)` over `ChatMessage`s, each a `ChatRole` and `ChatBlock`s of text, code or a quote (the app's, borrowed for the frame).
- The person's bubbles sit at the trailing edge, the assistant's at the leading edge, and a system note is a centred caption.
- `ChatTranscriptOptions.busy` puts a busy mark beside the newest reply.
- It scrolls itself over an app-owned `ChatTranscriptState` (`init(allocator)`, `deinit`) and keeps the newest message in sight until the reader scrolls up (`following`, `followNewest`).
- It measures a message (`ChatMeasure`) as it comes near the viewport, again when the width changes or its key (`ChatMessage.contentKey`: role and the blocks' addresses and lengths, not their bytes) changes, estimates the rest, holds the reader's place by the message at the viewport's top, and builds only the messages in view. A message changed in place at the same address and length is not seen: give it a new slice.

New: `BuildScope.measure(view, proposal)` measures a view as layout would, while a `GeometryReader` builds its content.

New: `WindowButtonStyle.macos`, macOS's traffic lights (close, minimize, zoom as red, yellow and green discs, their glyphs under the pointer), which lead a title bar rather than end it (`style.leads()`); and `WindowButtonStyle.forFamily(family)`, a theme family's buttons (macOS's lights; Windows' for Windows 10 and 2000; GNOME's for KDE and Material). An exhaustive `switch` over `WindowButtonStyle` needs a `.macos` arm. The gallery's title bars now follow the theme family. `style.arrange(buttons, leading, trailing)` places the buttons and a title bar's content on the side the style puts them, and `TopBarOptions.button_style` gives `WindowChrome.titleBarWith` the style (`WindowChrome.titleBar` keeps Windows' buttons trailing).

# The screensaver and sleep left to the system (the release after 5.1.2)

| Before | After |
|---|---|
| an app held the screensaver off (and the display's sleep, and on Windows and macOS the computer's) for as long as it ran: SDL disables the screensaver as its video starts | the screensaver and sleep come as the system's settings say (`App.beforeSdlInit` sets `SDL_HINT_VIDEO_ALLOW_SCREENSAVER`); an app that wants them kept away asks with `PowerAssertions.apply(.{ .allow_screensaver = false })` (a player on Linux or Windows while a video plays; AVFoundation's keeps the display awake itself on macOS and tvOS) |

New: `PowerSettings` (`allow_screensaver`, `allow_sleep`, both true by default), the value an app saves with its settings, and `PowerControls` (`.{ .settings = &settings, .on_change = save }`), its Settings toggles: Allow screensaver and Allow sleep under "While open:", both on by default, the person turning either off to keep it away (`row()`, or `section()` for a `Form`), or a whole Power page with Restore Defaults (`page()`, and `tab()` for a `Settings` sheet's toolbar), sleep's toggle off and disabled while the screensaver's is off, each change applied at once. `PowerAssertions.apply(settings)` keeps away what they do not allow (call it as the app starts with what it saved; before `App.run` the settings wait for the runtime), `current()` reads what was asked, `isAvailable()` says whether anything can be held (false headless). No screensaver keeps the display on and the computer awake (IOKit's display assertion and `NSActivityIdleSystemSleepDisabled`, `ES_DISPLAY_REQUIRED | ES_SYSTEM_REQUIRED`, the freedesktop screensaver service with GNOME's session manager's or else the inhibit portal's Suspend); no sleep alone lets the display sleep, but on tvOS, whose one idle timer starts both, it keeps the screensaver away too. Everything is let go as the loop ends.

# Placed presentations (the release after 5.1.0)

Nothing to change: this release only adds.

New: `PresentationPlacement` (`.center`, the default, and `.top`) and `.presentationPlacement(placement)`, set on a sheet's or alert's content as SwiftUI's `presentation` modifiers are. `.top` holds the panel's top `PresentationPlacement.top_fraction` (0.2) of the window down, so a panel whose height changes while it shows (a progress card's rows coming and going) grows and shrinks at its bottom alone instead of moving both edges as a centred one does; it is raised only as far as keeps its bottom 8 points inside the window. The gallery's Modal presentations card shows one ("Show alert at top", "Add a line").

# Grid, inline Markdown, Reduce Motion, and a second launch on Windows (5.1.0)

| Before | After |
|---|---|
| `MarkdownTable.rows: []const []const []const u8` (each cell its plain text) | `MarkdownTable.rows: []const []const []const MarkdownInline` (each cell its styled runs; a missing cell has none) |
| `MarkdownTable` had no alignments | `MarkdownTable.alignments: []const HorizontalAlignment`, one per column from the delimiter row (`---`/`:--` leading, `:-:` centre, `--:` trailing); `MarkdownTable.alignmentOf(mark)` maps zigmarkgfm's marks |
| `RichText` dropped the spaces starting every line | it drops them only where a line wrapped, keeping those starting the paragraph or a line after a newline (an indented line keeps its indent), as Core Text and SwiftUI's `Text` do; `RichTextPreformatted` unchanged |
| `RichText` gave a trailing newline no line (`a\n` one line tall) | it lays the empty line after it out, as Core Text and SwiftUI's `Text` do (`a\n` two lines tall) |
| a `Span` with a `link` was always underlined | `Span.link_underline` (default true); false draws the link in its colour alone, as SwiftUI's `Text` draws an `AttributedString`'s link (`MarkdownInlineSpans.asText` sets it) |
| `MarkdownView` drew a table as equal columns with a striped, bordered header | a `Grid` as Inferise Code draws one: columns as wide as their widest cell, semibold header cells aligned as marked, a `Divider`, the rows, every cell a selectable `MarkdownInlineText`, inside 8 points on a rounded ground as wide as the view (`BuildTokens.system.fill`, which is what Code's `.quaternary` measures as: 230 over white, 25 over black) |
| `ziggui.AppInstance.activate(pid)` on `.running` (did nothing on Windows, where `claim` finds no id) | `instance.activateRunning(pid)`: by the id on POSIX (as `activate`, which stays), by the running copy's activation event on Windows, which needs none |
| a Markdown link went wherever its address said | a `javascript:`, `vbscript:` or `file:` address, or a `data:` one other than a PNG, GIF, JPEG or WebP picture (zigmarkgfm's `scanDangerousUrl`, cmark-gfm's rule) keeps the link's text and opens nothing, in `MarkdownDocument` and `MarkdownInlineParser` alike |
| `MarkdownDocument` nested blocks as deep as the text did | blocks nested past `MarkdownDocument.max_depth` (32) are one paragraph of their text; inlines are walked without recursion at any depth |

New: `MarkdownInlineParser.runs(allocator, text)` (with `-Dmarkdown`, like every Markdown name) reads inline-only Markdown as Apple's `AttributedString(markdown:)` with `.inlineOnlyPreservingWhitespace`: no block syntax, every space and newline kept (two trailing spaces stay text; a backslash ending a line breaks it), bold, italics, code, links, strikethrough with `~` and `~~`, GitHub's autolinks (`www.` as `http://`, e-mail addresses as `mailto:`), escapes and entities resolved, inline HTML as text, an image as its description; each line alone, so emphasis does not cross lines; all memory in `allocator` (an arena). `MarkdownInlineText(runs)` draws runs as one `RichText` paragraph as SwiftUI's `Text` draws Markdown: inline code monospaced at the text's size on no fill, its lines a `Text`'s height apart (`MarkdownInlineSpans.asText(runs)`; `MarkdownInlineSpans.of(runs, scale)` gives `MarkdownView`'s prose spans, code smaller on the quaternary fill). `MarkdownInline` moved to its own file (`src/markdown/markdown_inline.zig`), unchanged, with `sameStyle`.

New: `Grid` and `GridRow`, SwiftUI's. `Grid(.{ GridRow(.{ a, b }), Divider(), GridRow(.{ c, d }) })` lays each `GridRow`'s cells in columns shared down the grid, each column as wide as its widest cell's ideal width, each row as tall as its tallest cell; any other child (a `Divider`) is a row of its own across every column. Centred, 8 points between columns and rows by default; `GridBuilder.make(options, children)` and `GridBuilder.fromSlice(options, rows)` take a `GridOptions` (`.alignment`, `.horizontal_spacing`, `.vertical_spacing`, SwiftUI's `Grid(alignment:horizontalSpacing:verticalSpacing:)`), `GridRowBuilder.fromSlice(cells)` a row built at run time (both keep their slice; a `ForEach` among them is spliced in). `.gridColumnAlignment(.leading | .center | .trailing)` on any cell aligns its column. Each column is offered its share of the width as an `HStack`'s child is: offered less than the columns' ideals, a column of wrapping text narrows and wraps while rigid columns keep their width; offered more, a filler cell (a field framed to the maximum, a `Spacer`) widens its column; laid out in the width it measured at, a grid gives the same columns. A `GridRow` takes no layout modifiers: padded, framed or `.fixedSize()` it is a row of its own across the grid and aligns no column; a flexible spanning row (a `Divider`) offered more makes the grid fill it, the extra shared equally by the columns, as SwiftUI does; without one the rest of the width is left empty. A row with fewer cells leaves the rest empty. The layout is `GridLayout` (renderer), a stack running the new `Direction.grid` of rows running `Direction.gridRow`; `StackData`/`StackNode` gain `column_spacing`, `StackNode` `column_alignments`, `Modifiers` `grid_column_alignment`.

New: `App.accessibilityReduceMotion()`, SwiftUI's `accessibilityReduceMotion`, in both builds: true while the person asked the system to reduce motion (macOS: NSWorkspace's `accessibilityDisplayShouldReduceMotion`; Windows: Animation effects off, `SPI_GETCLIENTAREAANIMATION`; Linux: GNOME's `enable-animations` off, through the XDG settings portal). The SDL runtime reads it as the loop starts and keeps it current from the system's own change notice (`NSWorkspaceAccessibilityDisplayOptionsDidChangeNotification`, `WM_SETTINGCHANGE`, the portal's `SettingChanged`), waking the loop (`RunLoopSource.accessibility`) so views build again; a read is an atomic load, cheap every frame. The core build answers false until a test calls `App.setAccessibilityReduceMotion(true)`.

New: on Windows, a second launch brings the running copy forward. The copy that claims an `AppInstance` creates a named, auto-reset event (`Local\ziggui-activation-` with the lock's name and a hash of its path) and a mapping holding its pid (the event's name and `-process`), both only the owner's and SYSTEM's, either found already made refused (activation is then off, logged), and a thread waiting on the event, at most one activation every 250 ms; `activateRunning` lets that pid alone take the foreground (`AllowSetForegroundWindow`) and sets the event, which sets `App.activation_requested` and wakes the loop. `release`/`deinit` end the thread and close the event. On every OS the activation now restores a minimized main window before raising it.

# App after NSApplication, windows after NSWindow (the release after 4.6.0)

`App` is named after AppKit's `NSApplication` (`App.shared()` is NSApp), and each window is a `Window`, after `NSWindow`. Apps reach the running loop and its clock only through `ziggui.App`'s statics, in both builds: the core build's `App` is a struct holding just them (`AppRuntime`), and the SDL `App` forwards the same calls beside `App.shared()`. `FrameClock` and `RunLoop` (formerly `LoopSignal`) are ziggui's own and no longer exported. Most code needs none of these: `Task.main` hands work to the UI thread, `Observable` holds values any thread sets, `TimelineView` redraws a display on a schedule.

| Before | After |
|---|---|
| `ziggui.FrameClock.shared().time()` | `ziggui.App.timestamp()` |
| `ziggui.FrameClock.shared().setTime(ms)` (tests) | `ziggui.App.setTimestamp(ms)` |
| `ziggui.FrameClock.shared().requestFrameAt(ms)` | `ziggui.App.setWindowsNeedUpdate(ms)` |
| `ziggui.FrameClock.shared().frameDueIn(now)` (tests checking a frame was asked for) | `ziggui.App.frameDueIn(now)` |
| `ziggui.FrameClock.shared().setFrameRateLimit(n)`, `.frame_rate_limit` | `ziggui.App.setFrameRateLimit(n)`, `ziggui.App.frameRateLimit()` |
| `ziggui.LoopSignal.shared().post(.app)`, `ziggui.App.shared().wake()`, `ziggui.FrameClock.shared().wake()` | `ziggui.App.postEvent()` |
| `ziggui.LoopSignal.waker(Hook)` (a library's `{ context, function }` hook) | `ziggui.App.waker(Hook)` |
| `ziggui.LoopSignal.shared().take()` (tests checking what woke the loop) | `ziggui.App.nextEvent()` |
| `App.shared().quit()` | `App.shared().terminate()` |
| `App.shared().colorScheme()` | `App.shared().effectiveAppearance()` |
| `App.shared().focusedWindow()` (`?WindowId`) | `App.shared().keyWindow()` (`?Window`; `.id` is the `WindowId`) |
| `App.shared().openWindows(buffer)` (opened windows, `[]WindowId`) | `App.shared().windows(buffer)` (`[]Window`, the main window first while it shows) |
| `App.shared().openWindow(...)` returned a `WindowId` | returns a `Window` (`.id` is the `WindowId`) |
| `showWindow()`, `hideWindow()` | `App.shared().mainWindow().makeKeyAndOrderFront()`, `.orderOut()` |
| `minimizeWindow()`, `toggleMaximized()`, `isMaximized()` | `mainWindow().miniaturize()`, `.zoom()`, `.isZoomed()` |
| `toggleFullScreen()`, `setFullScreen(on)`, `isFullScreen()` | `mainWindow().toggleFullScreen()`, `.setFullScreen(on)`, `.isFullScreen()` |
| `windowFrame()`, `windowPlace()`, `requestClose()` | `mainWindow().frame()`, `.place()`, `.performClose()` |
| `focusWindow(id)`, `setWindowTitle(id, t)`, `dismissWindow(id)`, `requestWindowClose(id)` | `ziggui.Window.init(id).makeKeyAndOrderFront()`, `.setTitle(t)`, `.close()`, `.performClose()` |
| `windowPlaceOf(id)`, `isWindowOpen(id)`, `setWindowFrameOf(id, f)` | `Window.init(id).place()`, `.isVisible()`, `.setFrame(f)` |
| `minimizeWindowOf(id)`, `toggleMaximizedOf(id)`, `isMaximizedOf(id)` | `Window.init(id).miniaturize()`, `.zoom()`, `.isZoomed()` |
| `ziggui.FrameClock`, `ziggui.LoopSignal`, `ziggui.LoopSignalSource`, `ziggui.LoopSignalSources` | Not exported |
| `ziggui.EventLoop` | Not exported: the SDL loop behind `App.run` is internal (`ziggui.sdl.EventLoop` remains) |
| `ziggui.App.shared().running` (a `?*bool`: null with no loop, false once a quit was asked) | `ziggui.App.isRunning()` (false with no loop, and in the core build); the field is now the loop's atomic flag, ziggui's own |

New: `App.shared().terminate()` is safe from any thread (it stores into the atomic flag `isRunning` reads), and takes `*App`, which `App.shared()` gives. `Task.time()`, the clock timers are due by. `AppPoller` now moves it on by its `interval` each wait, so work given `Task.main` with `.after_ms` comes due in tests and `--screenshot` without moving the frame's clock (`App.timestamp()`): a headless run that waited out its settle limit on such a timer now settles.

# Background work through Task (the release after 4.6.0)

Apps no longer poll the loop on a timer while work runs. Background work goes through `ziggui.Task`, the UI's end of a thread pipeline over the app's `std.Io` (not a scheduler: ziggui owns no threads):

- `Task.init(io, self, function, args)` runs `function` on a background thread, canceled when `self` dies (`Task.forget(self)` in its `deinit`);
- `Task.detached(io, function, args)` keeps it running;
- `Task.main(work)` schedules work on the UI thread at the next pass: a `Callback`, or `.{ .payload = result, .function = App.adopt }` handing over a `*T` whose `T` has a `pub fn deinit`;
- `task.cancel()` asks it to stop and returns at once;
- `task.wait()` blocks until it returns, only off the loop (a `deinit` after `App.run`): a job's `deinit` that joined its thread waits for its task instead.

A task holds only what it is given, never a pointer it dereferences into app state, and ends with `Task.main` to hand its result over.

| Before | After |
|---|---|
| `busy_wake_ms`, `wakeMs()`, `wakeAt(now)`, and the frame hook's `FrameClock.requestFrameAt(time + interval)` while busy | Removed: work finishing schedules its result with `Task.main`, which wakes the loop |
| A `Thread.spawn` `Job` with `busy()`/`take()` polled from the frame hook | `Task.init(io, self, Job.run, .{request})`; `run` ends with `Task.main(.{ .payload = result, .function = App.adopt })`; `deinit` waits with `task.wait()` where it joined, then `Task.forget(self)` (zigcode's `app/job.zig` is the assembly) |
| Polling while a file panel is open (`dialog != null` in `busy()`) | Nothing: `FileDialog.finish` wakes the loop |
| `WindowMemory.dueAt()` asked for a frame by the app; `WindowMemory.settling()` | Removed: `noteWindow`/`notePanes` ask for the frame a change falls due in themselves |
| `memory.noteWindow(&saved, place, FrameClock.shared().time())`, `memory.notePanes(&panes, splits, now)`, `memory.due(now)` | `memory.noteWindow(&saved, place)`, `memory.notePanes(&panes, splits)`, `memory.due()`: `WindowMemory` reads the frame's time itself |
| `memory.due(null)` (and notes with `now` null) as the loop ends | `memory.flush()`: true once when anything moved that has not been saved; note the panes first if the last drag counts (zigcode's `App.flushLayout` is the assembly) |
| Library work read through the app's `busy()` | The library takes an `on_change` callback the app fills with `App.waker(Hook)` (or wires to `Task.main`) |
| An owner's `deinit` | Calls `Task.forget(self)`: its tasks are canceled and their queued work dropped |

`Spinner` and `LoadingDots` read the frame's time from `FrameClock` themselves and ask for their own next frame as they build, so an app neither passes them a clock nor keeps frames coming for them:

| Before | After |
|---|---|
| `ziggui.Spinner(ziggui.FrameClock.shared().time(), size, color)` | `ziggui.Spinner(size, color)` |
| `ziggui.LoadingDots(ziggui.FrameClock.shared().time(), color)` | `ziggui.LoadingDots(color)` |

A test that drew one at a time sets `App.setTimestamp(ms)` first. A live value read from a worker (a progress count) is drawn in a `TimelineView` while it shows, or kept in an `Observable` the worker sets.

`AppPoller.settle` and `until` run `Task.drain` each poll; `settle` waits for `Task.pending()` to clear, and an app's `poll()` and `busy()` are optional. `TestWindow.begin` and `ScreenshotFrame` drain before each frame.

Fixed: a frame the frame hook asks for (`App.setWindowsNeedUpdate(App.timestamp() + interval)`, an animation's next) now comes. The loop began the frame clock after the hook, so the hook read the last pass's time and its request was cleared as already met: an animation moved only while the mouse moved. Nothing to change in apps.

New: `Observable(T)` (`ziggui.Observable`, the `observable` build module, which `linkApp` wires): a value any thread sets and the UI reads, the latest kept, a change waking the loop. A plain `T` is copied (`init`, `set`, `get`, `update`); a `*P` (data that owns memory, `P` with a `pub fn deinit`) is handed over (`set`) and read or changed in place (`borrow`, its function returning whether it changed it). An app that kept a value in its own atomics or behind its own lock and called `App.postEvent()` after each write keeps an `Observable` instead. A task writing an owner's `Observable` is waited for in the owner's `deinit` (`task.cancel()`, `task.wait()`).

New: `App.waker(Hook)`: a library's `{ context, function }` change hook filled with a wake, in place of an app's own `fn workChanged(...) { App.postEvent(); }`.

New: `Task.main(.{ .callback = cb, .after_ms = N })` and `Task.main(.{ .payload = p, .function = f, .after_ms = N })`: work on the UI thread N ms from now (Swift's main-actor `Task` that sleeps first), returning a `Task` handle whose `cancel()` drops it. An app that kept a deadline itself (a `*_at_ms` field checked in the frame hook each pass, with `FrameClock.requestFrameAt(deadline)`) schedules the work once instead. UI thread only; a worker sleeps on its `Io`, then calls `Task.main`.

New: `App.quitOnSignals()`, for an app with a quit handler (which turns SDL's signal handling off): SIGINT and SIGTERM wake the loop at once, the quit handler is told, and the app quits. An app that caught them itself (`std.posix.sigaction`, a flag polled each frame) drops that code; `SignalPipe` is the shared pipe it and `AppInstance` wake the loop through.

New: `TimelineView(schedule, T, context, content)` (SwiftUI's), `TimelineSchedule` (`.{ .periodic = .{ .by_ms = … } }`, `.everyMinute`, `.{ .animation = .{} }`, `.{ .explicit = &times }`), `TimelinePeriod`, `TimelineAnimation`, `TimelineContext` (`time_ms`). A view that asked `FrameClock.requestFrameAt(time() + interval)` while it showed a live value, and read `FrameClock.time()`, becomes a `TimelineView` whose content reads `timeline.time_ms`.

New: `Task`, the `task` build module (`linkApp` wires it), the gallery's 24 Concurrency section.

# The sdl barrel by directory, and ButtonRole (the release after 4.6.0)

`ziggui.sdl` re-exports its subdirectories' barrels as namespaces instead of every name flat: `ziggui.sdl.<directory>.<Name>`. The flat `ziggui` names (`ziggui.App`, `ziggui.Gpu`, `ziggui.SystemKeychainBackend`, `ziggui.WindowIcon`, …) are unchanged; only names reached through `ziggui.sdl.` move. `ziggui.sdl.App`, `AppConfig`, `AppError`, `AppInstance`, `AppInstanceClaim`, `EventLoop`, `FrameStatistics`, `MouseEvent`, `MouseEventKind`, `ScreenKeyboard`, `SceneRayTracer`, `sdl_c`, `os_tag`, `cpu_arch` and the `has_*` flags stay where they are.

| Before | After |
|---|---|
| `ziggui.sdl.Gpu`, `SceneRenderer`, `SceneShaders`, `VulkanInterop`, `VulkanFunctions`, `VulkanBuffer`, `VulkanMemory`, `VulkanSceneRayTracer`, `SceneRayTracerStub`, `SceneRayShape`, `SceneRayCookie`, `SceneRayPlane`, `SceneRayEnvironment` | `ziggui.sdl.gpu.<Name>` |
| `ziggui.sdl.ObjectiveC`, `Id`, `ObjectiveCMethod`, `CGPoint`, `CGSize`, `CGRect`, `CMTime`, `CMTimeRange`, `ObjectiveCBlock`, `ObjectiveCBlockDescriptor`, `Cocoa`, `AvFoundationPlayer`, `CoreAudioOutputs`, `AppKitNativeHost`, `WkWebViewBackend`, `MetalInterop`, `MetalSceneRayTracer`, `LaContextBackend`, `MacosVersion`, `NsOpenPanel`, `SecItemKeychainBackend`, `UnUserNotificationBackend`, `OpenDocuments` | `ziggui.sdl.macos.<Name>` |
| `ziggui.sdl.Win32`, `Com`, `D3d12Interop`, `Win32NativeHost`, `MediaFoundationPlayer`, `MmDeviceAudioOutputs`, `ShellNotificationBackend`, `WebView2Backend` | `ziggui.sdl.windows.<Name>` |
| `ziggui.sdl.StatusNotifier`, `DesktopInstall`, `Gtk`, `GlibPump`, `DescriptorWatcher`, `DescriptorSet`, `WatchedSource`, `DbusSource`, `Gstreamer`, `GstreamerPlayer`, `GstreamerAudioOutputs`, `FreedesktopNotificationBackend`, `WebKitGtkBackend`, `GtkNativeHost` | `ziggui.sdl.linux.<Name>` |
| `ziggui.sdl.SystemTheme`, `SdlClipboard`, `FileManager`, `SdlFileDialog`, `VideoBackend`, `AudioBackend`, `SdlAudioDevices`, `VideoUnderlay`, `NativeBackend`, `WebBackend`, `LocalAuthenticationBackend`, `SystemKeychainBackend`, `SystemNotificationBackend`, `WebOrigin`, `NativeHostStub` | `ziggui.sdl.backends.<Name>` |
| `ziggui.sdl.WindowIcon`, `WindowFrame`, `WindowPainter`, `WindowSpecification`, `AppWindow`, `AppWindowBinding`, `AppWindowVtable`, `AppWindowShape`, `WindowResources`, `PopoverWindow`, `PopoverWindowSpecification`, `MenuBarExtra`, `MenuBarExtraMenu`, `MenuBarExtraEntry`, `StatusItem`, `WindowHitTest`, `WindowPlacement`, `ResizeSettle` | `ziggui.sdl.window.<Name>` |
| `ziggui.sdl.Clipboard`, `FileDialog`, `FileDialogResult`, `FileFilter`, `CommandMenu`, `CommandItem`, `DesktopEntryState` | Removed (they were the core's): `ziggui.Clipboard`, `ziggui.FileDialog`, … |

`ziggui.Role` → `ziggui.ButtonRole` (SwiftUI's name; both named the same type, and `Role` is removed). In the `renderer` module, `Role` → `ButtonRole` and `Icon` → `IconName` (the names `ziggui` already exported them under); `ziggui.IconName` and `ziggui.ButtonRole` are unchanged.

New in the namespaces (never flat before): `ziggui.sdl.macos.WkDownloadDelegate`, `ziggui.sdl.windows.HRESULT` and the other Win32 and COM types, `ziggui.sdl.linux.Dbus`, `Libdbus`, `DynamicApi` and the GTK and GStreamer types.

# An event-driven loop (the release after 4.5.0)

The loop no longer wakes on a timer: it sleeps until input, a signal or a frame a view asked for. The frame hook runs only on those passes, no longer at least once a second.

| Before | After |
|---|---|
| `App.setBusyCheck(check)` | Removed. Work finished off the UI thread: `ziggui.LoopSignal.shared().post(.app)` (or `FrameClock.shared().wake()`, which does the same). Something to redraw continuously while it runs (a spinner): the view asks `FrameClock.shared().requestFrameAt(time + interval)` as it builds. |
| `App.setBusyInterval(interval)` | Removed, likewise: post when work finishes, or ask for frames at the interval while it runs. |
| `App.busyIntervalMs()` | Removed. |
| `App.idle_wake_ms` | Removed: there is no idle wake. A duty every few minutes asks `FrameClock.requestFrameAt(deadline)` from the frame hook. |
| `FrameClock.setWakeHandler(handler)` | Removed: the runtime installs `LoopSignal.setPoster`. `FrameClock.wake()` stays and posts `.app`. |
| Waking the loop while a `HoverPopover` waits out its delay | Nothing: `HoverPopover` asks for the frame that opens it. |
| Waking the loop until `WindowMemory.due` | `WindowMemory.dueAt()`: ask `FrameClock.requestFrameAt` for that time. |

An app whose tray status changes from its own work posts `.app` when it changes; a tray entry's callback and `App.quit` signal the loop themselves.

New: `LoopSignal` (`shared`, `post`, `take`, `isPending`, `setPoster`), `LoopSignalSource`, `LoopSignalSources`, `WindowMemory.dueAt`, `App.postWakeEvent` (the poster `run` installs).

Linux: `GlibPump.beforeWait`, `afterWait` and `isWake` → `DescriptorWatcher.shared()`'s (the one thread waiting on descriptors: GLib's, the D-Bus connections', the activation pipe); `GlibPump` is a source of it. New: `DescriptorWatcher`, `DescriptorSet`, `WatchedSource`, `DbusSource` (a libdbus connection on the watcher), `Libdbus` and `LibdbusApi` (libdbus loaded once for every D-Bus client), `CoreAudioOutputs.watch` (macOS: the sound devices or the default output changing posts `.sound`).

# Control groups and AppPoller (the release after 4.4.0)

Nothing to change: this release only adds. An app's own poll-until-idle loop (its `TestApp.settle`, its `--screenshot` settle) moves onto `AppPoller` when it is next worked on: `AppPoller.settle(io, app, .{ .max_polls = …, .interval = … })`, or `AppPoller.until(io, app, options, done)` for a condition other than `busy()`; a `--screenshot` that drew whatever had loaded catches `error.Timeout`.

New: `AppPoller` (`settle`, `until`) and `AppPollerOptions` (`max_polls`, `interval`, `final_poll`).

New: `ControlGroup(options, content)` (SwiftUI's `ControlGroup`: related controls in one pill on `.glassEffect()`, as a toolbar or TextEdit's format bar clusters them), its items `ControlButton(icon, title, action)`, `ControlToggle(icon, title, binding)` (on, it sits on the accent) and `ControlChoice(icon, title, binding, value)` (one of several), `ControlGroupOptions` (`dividers`), `Metrics.control_group_corner_radius` (null draws the pill as a capsule, Liquid Glass's, its items inset; a radius draws the family's rounded rectangle, its cells square, reaching its edges and a chosen one filling its cell, as TextEdit's format bar draws them), `Metrics.control_group_height` (36; macOS's flat look 22, TextEdit's) and `ControlMetrics.control_item_width`, `control_item_height`, `control_item_icon`, `control_group_inset`, `control_group_spacing`, `control_divider_height`. A menu `Picker` or a `Stepper` goes in a group as is. `.glassEffect()` squares off in a chiseled theme (Windows 2000), as a view's background does. The gallery's text editor draws its toolbar and format bar as control groups, its size a menu of TextEdit's sizes.

# Xcode's find bar (the release after 4.3.0)

`FindBar` is laid out as Xcode's: one field holding a Find/Replace menu, the query with its count and clear button, Aa (match case) and a match menu (Contains, Matches Word, Starts With, Ends With); then ‹ | › and Done; in replace mode a With row and Replace | All. ‹ | › and Replace | All fade and take no tap while nothing matches. `TextFindState` and `DiffFindState` need nothing from apps; an app that builds its own `FindActions` follows the table.

| Before | After |
|---|---|
| `TextSearchOptions.whole_word = true` | `TextSearchOptions.match = .matchesWord` (`TextMatch`: `.contains`, `.matchesWord`, `.startsWith`, `.endsWith`) |
| `FindActions.replace` set only while the replace row shows | `FindActions.replace` set whenever the find can replace, with `.shown = &flag`: the bar's Find/Replace menu sets the flag, and the row shows while it is true |
| The ab\| (whole word) toggle | the match menu's Matches Word |
| `FindCount.textAlloc` "No matches" | "0 matches" |
| `TextFindState.open(false)` kept the replace row up | `open(false)` is find mode, `open(true)` replace mode, as Xcode's ⌘F and ⌥⌘F |

New: `TextMatch` (with `TextMatch.titles`). A `.pickerStyle(.menu)` `Picker` under `.buttonStyle(.borderless)` draws no ground: its title and its family's mark alone, lit under the pointer (macOS's flat look included, which drew its disc), and is as wide as its chosen title and mark, its title from its leading edge, so the row around it places it.

# Build tokens by reference (the release after 4.2.0)

`BuildScope.tokens()` hands back the scope's tokens instead of a copy of them (about 0.8 KB, once per row per frame). `const t = BuildScope.shared().tokens();` then `t.accent` reads as before; a function that took the tokens by value takes a pointer.

| Before | After |
|---|---|
| `BuildScope.tokens() BuildTokens` | `BuildScope.tokens() *const BuildTokens`; copy with `.*` to keep or change them (`var mine = scope.tokens().*;`) |
| `BadgeTone.ground(tokens: BuildTokens)`, `BadgeTone.text(tokens: BuildTokens)` | `BadgeTone.ground(tokens: *const BuildTokens)`, `BadgeTone.text(tokens: *const BuildTokens)` |
| An app's `fn tint(t: ziggui.BuildTokens)` | `fn tint(t: *const ziggui.BuildTokens)` |

New: `DisplayText.cleanInto(buffer, text)` (text cleaned into a fixed buffer, cut on a character), `ControlMetrics.text_field_vertical_padding` (a text field set in a larger font grows past the control height to hold its line). A `TextField` draws in the font around it, as SwiftUI's takes the environment's: its own `.font`, else the one inherited (a row's `.font(.footnote)`, `.appFonts()`), where it drew at the body size before; give the field `.font(.body)` to keep the old size. A `.buttonStyle(.link)` button draws its glyph (`ButtonIcon`) before its title.

# Disabled controls (the release after 4.2.0)

A disabled control draws as its family draws one, as SwiftUI's `.disabled` does: switches, segmented pickers, steppers, sliders, text fields and editors, and Windows 10's and KDE's buttons now grey or fade (before, only buttons, checkboxes and menu pickers did). Apps need do nothing unless they implement a `Painter`.

| Before | After |
|---|---|
| `segmented_track: fn (surface, rect)` | `segmented_track: fn (surface, rect, state: ControlState)` |
| `segmented_selection: fn (surface, segment) Color` | `segmented_selection: fn (surface, segment, state: ControlState) Color` |
| `switch_track: fn (surface, rect, on)` | `switch_track: fn (surface, rect, on, state: ControlState)` |
| `switch_knob: fn (surface, knob, on)` | `switch_knob: fn (surface, knob, on, state: ControlState)` |

A `Painter` of an app's own draws each control disabled when `state.disabled`: nothing in the full accent, its greys from `Palette.disabledLabel()`, a label color it returns greyed. Its `field` now receives `.disabled` from text fields and editors too. A text field or editor drawn disabled while focused gives the keyboard up.

New: `Palette.disabledLabel()` (`disabled_label`, else `tertiary_label`), `ControlState.disabledOpacity(opacity)`, `Context.disabledOpacity()` and `ControlMetrics.disabled_opacity` (0.4, what the view layer fades a disabled control's label, glyphs and text to).

# Drawers (4.1)

A `NavigationSplitView`'s sidebar is a drawer that shows, hides, slides and drags, and a view can carry an inspector, after SwiftUI. Apps that built their own slide-out panes move onto these.

| Before | After |
|---|---|
| `NavigationSplitView(sidebar, detail, fill)` | `NavigationSplitView(.{ .sidebar_fill = fill }, sidebar, detail)`; leave `.sidebar_fill` out for the theme's sidebar background (`sidebar_background orelse secondary_background`) |
| `NavigationSplitViewInset(sidebar, detail)` | `NavigationSplitView(.{ .style = .inset }, sidebar, detail)` |
| A hidden-sidebar flag and an `if` around the split, or an `HSplitView` holding the sidebar | `NavigationSplitView(.{ .column_visibility = drawer.visibilityBinding() }, …)` over an app-owned `DrawerState`: it slides in and out and its edge drags; `drawer.size` is what `WindowMemory.notePanes`/`restore` keep, as a `SplitState`'s |
| A right-hand pane laid out by hand | `content.inspector(drawer.binding(), pane)`, its widths `pane.inspectorColumnWidth(.{ .min, .ideal, .max })` |
| A hand-made sidebar or inspector button | `DrawerToggle(.leading or .trailing, binding)`, or let the top bar place it: `WindowChrome.topBarWith(.{ .sidebar = …, .inspector = … }, title, mac)` |
| `WindowChrome.titleBarWith(icon, menus, title, trailing, buttons)` | `WindowChrome.titleBarWith(icon, menus, title, .{ .trailing = trailing }, buttons)`; `.sidebar` and `.inspector` add their toggles |

New: `NavigationSplitViewOptions` (`column_visibility`, `style`, `sidebar_fill`, `divider`, `detail_min_width`), `.inspectorDivider(false)` (no hairline before an inspector), `NavigationSplitViewVisibility` (`.automatic`, `.all`, `.detailOnly`; `shown(binding)` for a toggle), `NavigationSplitViewStyle` (`.automatic`, `.inset`), `.navigationSplitViewColumnWidth(ColumnWidth)`, `HorizontalEdge`, `TopBarOptions`, `BuildScope.requestWindowWidth`.

What changes for every app:

- A drawer's content keeps a soft minimum width (`detail_min_width`, 320pt; an inspector's view's `.frameMinWidth`): the window's minimum width counts it with each shown drawer's, and a drawer opened in a window too narrow widens the window where it can. Layout never enforces it.
- A `NavigationSplitView` is laid out through a `GeometryReader`: in a vertical scroll view, give it a height.

# Keyboard focus (4.1)

Lists, tables, outlines, sidebars and controls take the keyboard themselves, after SwiftUI's focus model. Remove the key routing an app did for them.

| Before | After |
|---|---|
| `List(rows)` | `List(.{}, rows)`; `List(.{ .selection = binding }, rows)` selects a row by its `.id(…)` (else its position), takes the keyboard on a press or Tab, ↑↓ Home End Page Up/Down move it, Return calls `.on_activate`; `.selections = &list_selection` (a `ListSelection`, SwiftUI's selection over a `Set`) selects several, ⇧ with a tap or an arrow extending the run, ⌘-tap toggling a row, ⌘A selecting all; `.outline = .{ .state, .nodes }` folds with ← → |
| `VirtualList(T, context, count, row_height, scroll, rowFn)` | the same with `, .{}` last; `.{ .selection = binding, .id_fn = …, .on_activate = … }` makes it select and take the keys (its identity: `scroll`'s address); `.selections = &list_selection` selects several, the list tapping its rows itself |
| `VirtualListBoth(…, widest)` | the same with `, .{}` last |
| `FileBrowser(&state, focused)` | `FileBrowser(&state)`; it draws focused from `Focus.shared().holdsView(&state)` and takes its own keys |
| `table_state.focused = …` and `table_state.handleKey(key)` from the app's key handler | nothing: a press on a `Table` with a state, or Tab, gives it the keyboard; `focused` is read-only, mirrored from `Focus` |
| `SelectableRow(content, selected, true, tap)` in a list that tracked its own focus | pass `ziggui.Focus.shared().holdsView(&list_state)` |
| A `SelectableDiffView` driven by the app's keys | nothing: a press or Tab gives it the keyboard; ↑↓ select a line, ⇧↑⇧↓ extend the run, Esc ends it (`DiffSelection.handleKey`) |
| An app's own ↑/↓ over a list (`ListMotion`, `isNamed(.up)`) | `List`/`VirtualList` with a selection, or `.focusable(true).id(…).onMoveCommand(…)` on a custom view |

New modifiers, SwiftUI's: `.focusable(bool)`, `.focused(Binding(bool))`, `.focusInteractions(.activate)`, `.focusEffectDisabled(bool)`, `.onKeyPress(KeyPressCallback)` (`.handled` / `.ignored`), `.onMoveCommand(MoveCommandCallback)` (`MoveCommandDirection`), `.onExitCommand(Callback)`.

What changes for every app:

- A key without ⌘ (Ctrl elsewhere) goes to the focused view and up its chain before the app's key handler; a ⌘ key goes to the app first, then to the chain. An app handler that took plain arrows, Return or Esc globally no longer hears them while a list or control has the focus.
- Tab and ⇧Tab move through fields, lists, tables, sidebars, outlines and controls (it reached one-line secure fields only). A press focuses a list, table, sidebar, outline, file browser or `.focusable(true)` view; a control takes the focus by Tab only and rings only then.
- Space presses a focused button and flips a toggle; the arrows step a slider, a stepper and a segmented or radio picker; ↓, ↑ or Space opens a pop-up picker.
- A focused view no longer drawn loses the focus; one under a sheet's or alert's scrim keeps it but hears nothing until the overlay goes.

# Text editing changes (the release after 3.6.0)

Most code builds as it is. What changes:

- `ziggui.Font` is now the font a view draws in, SwiftUI's `Font`; the font file loader it named before is `ziggui.FontFile` (`FontFile.default()`, `.fromBytes`, …). `.font()` takes a `ziggui.Font`, not a `FontToken`. `.font(.body)` and every other literal read as before; a token held in a variable needs `.font(.of(token))`. `.font(.custom("Noto Serif", 15))` names a family registered with `ziggui.FontRegistry.shared().register`.
- `TextFieldState.revision` names the text's content: each edit still gives it a new value, but undo and redo give back an older one. Compare it for equality (`!=` a saved value), never order it.
- In a `TextEditor`, Tab inserts spaces up to the next stop (it inserted four spaces) or a tab (`indentation.style = .tabs`), ⇧Tab outdents, and Backspace in leading spaces goes back to the previous stop. A one-line field's Tab still moves the focus.
- ⌘Z and ⇧⌘Z (Ctrl+Z, Ctrl+Shift+Z and Ctrl+Y off macOS) undo and redo in the focused field, after the app's key handler declines them. Every field records its edits (at most 1,000 steps, zeroed as they are freed; none for a secure field).
- Pasting into a `TextEditor` turns `\r\n` and a lone `\r` into `\n`; a one-line field takes the bytes as they are.
- The text field context menu adds Undo and Redo rows.

# SwiftUI names (the release after 3.6.0)

These modifiers and views take SwiftUI's names. Each is a rename: the old name is gone, and the new one draws the same (but for `.font(token)` followed by `.size(n)` on one view, noted below).

| Before | After | Notes |
|---|---|---|
| `.foreground(color)` | `.foregroundStyle(color)` | |
| `.weight(w)` | `.fontWeight(w)` | |
| `.mono()` | `.monospaced()` | |
| `.size(n)` | `.font(.system(n))` | `Font.system(size)`. Like `.size`, it keeps the weight, italic, monospace and family around it, and sets no semantic size of its own: `.font(.headline).font(.system(20))` is 20 points regular, since the second `.font` replaces the first (write `.font(.system(20)).fontWeight(.semibold)`). |
| `.onTap(callback)` | `.onTapGesture(callback)` | |
| `.selectable()` | `.textSelection(.enabled)` | `ziggui.TextSelectability`: `.enabled`, `.disabled`. |
| `TextField(placeholder, &state).secure()` | `SecureField(placeholder, &state)` | The `.secure()` modifier is gone. |
| `ziggui.Font` (the font file loader) | `ziggui.FontFile` | `ziggui.Font` is now the view font `.font()` takes. |
| `.chromeless(p)` on a `TextField` | `.textFieldStyle(.plain)` | `ziggui.TextFieldStyle`: `.automatic`, `.plain`. Inherited: set on a container, every field in it is plain. A field ignored `p`. |
| `.chromeless(p)` on a `TextEditor` | `.textEditorStyle(.plain).contentMargins(p)` | `ziggui.TextEditorStyle`, inherited the same way. `.contentMargins(p)` sets the editor's inner margin (8pt without it) with or without chrome. |

Most call sites change with a text replacement, in this order:

```sh
sed -E -i '' \
  -e 's/\.foreground\(/.foregroundStyle(/g' \
  -e 's/\.weight\(/.fontWeight(/g' \
  -e 's/\.mono\(\)/.monospaced()/g' \
  -e 's/\.onTap\(/.onTapGesture(/g' \
  -e 's/\.selectable\(\)/.textSelection(.enabled)/g' \
  -e 's/TextField\(([^()]*)\)\.secure\(\)/SecureField(\1)/g' \
  app/*.zig
```

Check each match before running it: a method of your own named `weight`, `onTap` or `selectable` (a `MenuBarMenu` item's `selectable()` is one) must keep its name. Change `.size(n)` by hand, since `Rect.size()` and other `size` methods share the name.

The ones still to come are listed in AGENTS.md (`ContextMenu` → `.contextMenu`, `RichTextSpaced`/`RichTextPreformatted` → `.lineSpacing`/`.preformatted`, `ScrollViewOffset` → `.scrollPosition`, `.onDrag` → `.gesture(DragGesture(…))`, the frame modifiers → `.frame(.{ … })`, `.truncated()` → `.lineLimit(1)`).

# Migrating to the one `Table` (ziggui 3.3.0)

`Table`, `TableResizable`, `DataTable`, `LazyTable`, `TableHeader` and `TableRow` are now one `Table`:

```zig
ziggui.Table(T, context, columns, count, cellFn, idFn, state, options)
```

- `cellFn(context, row, column)` makes a cell; `idFn(context, row)` gives a row's ID, or `null` (one row selects, by position).
- `state: ?*ziggui.TableState`: app-owned at a stable address, or `null` for a table that keeps nothing (fitted, selecting, sorting and resizing nothing).
- `options: ziggui.TableOptions(T)`: `layout` (`.scrolling`, `.fitted`), `column_headers` (`.automatic`, `.visible`, `.hidden`), `row_height`, `header_height`, `selection_mode`, `multiple_selection`, `on_activate`, `on_sort`, `on_selection`, `highlighted`, `header_accessory`, `empty`, `resizable`.
- Rows of text: `ziggui.TableRows.table(rows, columns, state, options)`, or `ziggui.TableRows.of(rows)` as the context and `ziggui.TableRows.cell` as `cellFn`.
- The context must last the frame: `TableRows.of` puts it in the build arena; an app's own context is usually its state.

## `LazyTable`

Renamed; nothing else changes.

| Before | After |
|---|---|
| `LazyTable` | `Table` |
| `LazyTableState` | `TableState` |
| `LazyTableColumn` | `TableColumn` |
| `LazyTableOptions` | `TableOptions` |
| `LazyTableSelectionMode` | `TableSelectionMode` |
| `LazyTableCell` | `TableCell` |
| `LazyTableIdSource` | `TableIdSource` |
| `LazyTableSpan` | `TableSpan` |
| `LazyTableState.cell_spacing` | `TableState.side_inset` (columns abut now) |

## `Table` (text rows)

```zig
// Before
ziggui.Table(&columns, rows, selection_binding)            // columns: []const ziggui.TableColumn

// After: a table that selects
ziggui.TableRows.table(rows, &columns, &self.table_state, .{})
// After: a static table (no selection)
ziggui.TableRows.table(rows, &columns, null, .{})
```

- `TableColumn` keeps `title`, `width`, `min_width`.
- The selected row: `TableState.cursor.?.row` (no ID source) instead of a `Binding(i64)`; `on_selection` reports changes.
- A short table inside a larger pane: `.layout = .fitted` (every row built, height fitted to them).

## `TableResizable`

```zig
// Before
ziggui.TableResizable(&columns, rows, selection_binding, &self.customization)

// After
ziggui.TableRows.table(rows, &columns, &self.table_state, .{})
```

- `TableColumnCustomization` is gone; `TableState` keeps the dragged widths (`columnWidth`, `resetWidths`).
- A drag now widens only its column; the table grows and scrolls sideways (Finder's), instead of trading width with the next column. A fitted table does not resize.

## `DataTable`

```zig
// Before
ziggui.DataTable(&data_columns, view_rows, sort_binding, &self.scroll)

// After
ziggui.Table(App, self, &columns, count, App.cell, App.id, &self.table_state, .{ .on_sort = ziggui.Callback.init(App, self, App.sorted) })
```

- `DataColumn` → `TableColumn`: same `title`, `width`, `sortable`, `trailing`.
- Rows: a `cellFn` instead of a slice of view rows.
- Sort: `TableState.sort` (a `SortColumn`) instead of a `Binding(SortColumn)`; re-sort in `on_sort`.
- Scroll: `TableState.scroll` instead of the `ScrollState` argument.

## `TableHeader` + `TableRow`

```zig
// Before: a header over rows the app stacked or put in a `VirtualList`
sections.append(ziggui.TableHeader(&columns));
for (items, 0..) |item, index| rows[index] = ziggui.TableRow(&columns, cells, index, selected);

// After
ziggui.Table(App, self, &columns, items.len, App.cell, null, null, .{ .layout = .fitted })
```

- `DataColumn` → `TableColumn`.
- Several static tables in one pane (a schema's columns and its indexes): one fitted `Table` each, given no state.
- A long, selectable list of rows: `.layout = .scrolling` with a `TableState` (rows built only while in view, as `VirtualList` built them).
- Selection: `TableState` (`select`, `isRowSelected`) instead of each row's `selected` flag.

## Look

Every table draws as the old `Table` did: rows a body line and 5 points above and below, the header a subheadline line and the same, columns abutting with 8 points at each end, header titles in the label color, a selected row filled in the selection color with its text on the accent. A press anywhere on a row lands on it, and the cell cursor fills its cell.

## Removed with no replacement

`SortHeader`: the header cell is the `Table`'s own.New: `MarkdownView(&document)` over `MarkdownDocument.init(allocator, text)` (`deinit` frees it): GitHub Flavored Markdown drawn as views, built with `-Dmarkdown` (or `.markdown = true` on the ziggui dependency) over the lazy `zigmarkgfm` path dependency. An app with its own Markdown view (zigagent's `MarkdownDoc`) can switch to it.

Changed: `Task` is zigtask's (`../zigtask`, a path dependency of ziggui, cloned when missing): the same API (`ziggui.Task`), one implementation for ziggui and zigtui. Nothing changes in app code; a fresh clone needs zigtask pushed.

New: `Task.discardQueued()`, which the runtime calls as its loop ends: work still queued for the UI thread (a payload, a timer not yet due) is freed, its payload's `deinit` called, rather than left at exit.

Changed: `.everyMinute` turns on the wall clock's minutes, as SwiftUI's does (headless, where no wall clock is read, on the frame clock's as before).


