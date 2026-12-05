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

The ones still to come are listed in CLAUDE.md (`ContextMenu` → `.contextMenu`, `RichTextSpaced`/`RichTextPreformatted` → `.lineSpacing`/`.preformatted`, `ScrollViewOffset` → `.scrollPosition`, `.onDrag` → `.gesture(DragGesture(…))`, the frame modifiers → `.frame(.{ … })`, `.truncated()` → `.lineLimit(1)`).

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

`SortHeader`: the header cell is the `Table`'s own.
