# x2cui: CUI components from x2c

This package provides an x2c interface to [CUI](https://github.com/yappologistic/CUI)
1.6.0, an immediate-mode UI library that draws its own components. A program
describes the screen with calls on every frame. CUI lays it out, handles the
mouse and keyboard, and draws it in a window or into pixels. `PROFILE.md`
records the build. The book's
[Building Interfaces with x2cui](../../docs/src/guide/x2cui.md) chapter
teaches the package from a first program.

The [project planner](examples/planner/README.md) combines a board,
grouped table, details panel and undo history. Run `make planner` and
`make check-planner` in this directory to build it and test its controls.

It is an importable package: `src/x2cui.x` is its entry unit and every
public name compiles to `x2cui__*`.

```x2c
import "x2cui" with App, Ui;

int main(void) {
  App app = auto App.open(title: "Hello", width: 420, height: 300);
  bool notify = true;
  int clicks = 0;
  while (app.frame()) {
    Ui ui = app.ui();
    ui.column (pad: 24, gap: 12) {
      ui.heading("Hello, CUI", 2);
      ui.switch("Notifications", notify);
      if (ui.button("Click me", variant: primary)) clicks++;
      ui.text(%"Clicked $clicks times.");
    }
  }
  return 0;
}
```

## Focused components and input

A custom component can own its keyboard behavior without using a text field.
Submit it with `ui.canvas_input`, retain its scoped `ui.make_id`, and use
`ui.component_has_input(id)` to decide whether it receives input. Its key map,
commands, and host requests belong to the application, not to CUI.

`ui.set_input_hook` captures ordered input before legacy aggregation. The hook
borrows events and text; copy anything retained in an application-owned queue.
Unregister the hook while replaying and before freeing its user data. The raw
hook is a C callback: catch and retain any x2c Error there, then raise it after
returning from native event collection.

For each queued key, committed-text, or window-focus event, call
`ui.dispatch_input(&event, route, user)` after beginning the frame and before
submitting components. The synchronous route callback receives
`(Ui, void *user, const cui_input_event *)`. Route to the focused component first,
then the active host scope and permitted application shortcuts. Return true to
consume the action, or false for CUI defaults, including Tab traversal.
The x2c method catches callback Errors and raises them after CUI returns.
Do not construct UI or recursively inject input inside the callback.

`ui.input_repeated()` identifies a repeated down inside the callback.
`ui.key_down(key)` always reports physical held state;
`ui.key_action_down(key)` reports held state allowed to drive default controls.
Consuming an event never prevents modifier/release bookkeeping. Inactive downs
cannot activate default controls, including after reactivation until release.
Keys and committed text remain separate; consuming a key does not cancel a
later text event or implement IME composition.

`ui.request_component_focus(id)` resolves against the next completed submission
and only accepts a participating component. Missing or disabled targets do not
acquire focus. Keyboard eligibility queries are valid after a completed frame
or before component submission in the next one. Notify components when ownership
changes after every completed submission, including frames with no input, so
local held-key and chord state can be cancelled. Selection can remain.

A dialog closed after it was submitted may require a reconciliation submission
before routing the next event. The host owns that scheduling; the package adds
no input queue or unconditional second pass. Existing built-in controls retain
their ordinary input path; this is not universal widget event bubbling.

The focused-component tests use a counter with no text buffer. The md-edit
application uses the same contract for formatting commands, Markdown prefix
conversion, typed dialog requests, and unhandled application shortcuts.

## Status

The package is experimental. The default native builds use Cocoa on macOS
and X11 on Linux. `make check-menu check-exit` exercises hidden windows
on Cocoa or X11, including Xvfb. The browser uses SDL2 and needs Memory64,
JavaScript Promise Integration, and WebGL 2. Native Wayland, SDL3, Vulkan,
Metal and text shaping are opt-in builds described in [PROFILE.md](PROFILE.md).
Keep all UI calls on the window thread except for the documented worker wake.
CUI has no accessibility tree or inline input-method composition.

CUI's records, enums, constants, and icons, such as `cui_box`,
`CUI_BUTTON_PRIMARY`, `CUI_FILL`, and `CUI_ICON_PLUS`, arrive under their
own names through the published `src/cui-1.6.h`, the raw API. The
package's own types, such as `Ui`, `App`, `Offscreen`, `TextField`, and
the collections below, are `x2cui__*` names and need `with` or the alias.

## Build from a checkout

x2cui has no release bundle. Build it from a checkout, then compile a
program that imports it, such as the example above saved as `hello.x`:

```sh
make -C packages/x2cui build
./x2c build --package-dir packages --output hello hello.x
./hello
```

Platforms: source only; see [Status](#status). The gallery also runs in a
browser; see [In a browser](#in-a-browser). The default Linux build needs the X11
development headers; see `PROFILE.md`.

The driver adds the package's `builds` and `src` directories and links
`builds/libx2cui.a` with CUI and the system frameworks. The package response file supplies CUI's header paths.

## Writing a component

Each CUI component keeps its name. The C calling conventions change:

| C | x2c |
| --- | --- |
| `cui_button(ui, "Add", .variant = CUI_BUTTON_PRIMARY)` | `ui.button("Add", variant: primary)` |
| `cui_checkbox(ui, "Done", &task->done)` | `ui.checkbox("Done", task.done)` |
| `cui_input(ui, "name", buf, sizeof buf, .width = CUI_FILL)` | `ui.input("name", field, width: fill)` |
| `cui_segmented(ui, "view", items, 3, &index)` | `ui.segmented("view", %("All" "Open" "Done"), index)` |
| `cui_icon_button(ui, CUI_ICON_X, .size = CUI_SIZE_SM)` | `ui.icon_button(x, size: sm)` |
| `cui_row(ui, .gap = 8) { ... }` | `ui.row (gap: 8) { ... }` |

- **Options** follow the other arguments as `name: value`, with the names
  of the fields of CUI's option record, and may be left out. A call builds
  no Map: each becomes a field of the record in a C designated
  initializer, and a misspelled name is a C error that names the field.
  Values may be short names; see [Short values](#short-values).
- **Labels and ids** are Strings: a literal, a variable, or an
  interpolation such as `%"Row $i"`.
- **State** that a component changes is passed by reference, with no `&`:
  a `bool`, an `int`, a `float`, a `cui_date`.
- **Text** that a component edits is a `TextField`, which holds a buffer of
  fixed capacity. `TextField.new(capacity)` makes an empty one and
  `TextField.of(text, capacity)` one that starts with text. The capacity
  includes the terminating byte and must be positive. On overflow, `of`
  and `set` keep the longest prefix that fits without splitting a UTF-8
  character.
  `field.text()` returns its text as a String, `field.set`
  replaces it, `field.take()` returns the text and clears the field, and
  `field.empty()` tests it.
- **A list of strings** is a `List`.
- **A text result** is a String, or NULL where CUI returns none.
- **A block component** is written as a method with a block,
  `ui.row (gap: 8) { ... }`, with a space before its arguments by
  convention. Its end call is deferred, so it also runs when the block
  leaves through `return`, `break`, or `continue`. CUI's own C macros skip
  the end call there. A component that reports whether it is open, such as
  `ui.dialog` or `ui.menu`, runs its block only while open. Blocks stack:

  ```x2c
  ui.id (i) ui.row (gap: 8, align: center) {
    ui.checkbox(task.title, task.done);
  }
  ```

  `ui.id (key)` keeps the components drawn for different keys apart, with
  a text or an integer key, and `ui.disabled (condition)` disables the
  components in its block.
- **A block that reports a result** declares the name it is given, and
  the statements after the block read it: `ui.card_stack (swiped,
  "deck", 3) { ... }`, `ui.swipe_item (action, "row", left, right)
  { ... }`, and `ui.reorder (changed, "tasks", order) { ... }` store what
  their end reports; `ui.kanban_column (added, title, count) { ... }` and
  `ui.kanban_card (clicked, id) { ... }` store what their begin reports,
  before the block runs; `ui.kanban (moved, move, "board") { ... }`
  declares `moved` and the `cui_kanban_move` `move`, set when a card was
  dropped. Because the form declares a name, it is a block of its own: an
  unbraced loop or `if` cannot take it as its one statement.

These forms are built at compile time from CUI's C signatures by
`src/x2cui-generate.x`.

### Short values

A value, or an ordinary argument, that is a lower-case name with no
declaration of its own is a short name for a CUI constant. The C type of
its field or parameter decides the constant:

| Type | Short name | Constant |
| --- | --- | --- |
| an enum, such as `cui_align` or `cui_button_variant` | `center`, `primary` | the member with the enum's prefix: `CUI_ALIGN_CENTER`, `CUI_BUTTON_PRIMARY` |
| `cui_size` | `fill`, `fit` | `CUI_FILL`, `CUI_FIT` |
| another `cui_T`, such as `cui_color` or `cui_font` | `accent`, `medium` | `CUI_COLOR_ACCENT`, `CUI_FONT_MEDIUM` |
| an icon: an option named `icon`, `icon_*`, or `*_icon`, or a parameter CUI names `icon` | `plus` | `CUI_ICON_PLUS` |

A number for a `cui_color` is `0xRRGGBB`: `color: 0x3b82f6` is
`CUI_RGB(0x3b82f6)`. A number for a `cui_size` is pixels: `width: 26` is
`CUI_PX(26)`, and `grow(1.5)` is `CUI_GROW(1.5)`. In `font: m.unread ? medium : body`, each
arm is lowered. A declared name keeps its own value, and so does a C
macro such as `CUI_FILL` or `NULL`.

### Lists and tables

`ui.each (T x in items, key: expression)` runs its block once for each
element, with `x` declared as `foreach` declares it. Each pass pushes an
id made from `key:`, or from the element's position when there is none,
so a row keeps its state when the list is filtered or reordered.
`ui.item (row, selected: ...) { ... }` is an interactive row: it draws a
quiet fill when selected or hovered, and inside `ui.each` a hairline
along its top edge unless it is the first item or it or the item before
it is selected. Tab reaches each item in order, and Enter or Space clicks
the focused item, as they click a button; the focused item draws CUI's
focus ring. `row` is a `RowState` with `hovered`, `pressed`, and
`clicked` for this frame. An item stacks its children on top of one
another, so an item with several components puts them in one `ui.column`
or `ui.row`:

```x2c
ui.each (Message m in shown, key: m.id)
ui.item (row, selected: a.selected == m) {
  if (row.clicked) a.selected = m;
  ui.text(m.subject, font: medium);
}
```

`ui.table` takes its columns as a Map literal of titles and widths, which
it lowers at compile time to a static `cui_table_column` array. A width is
pixels, `fill`, `fit`, or `grow(w)`; `right(w)` and `center(w)` align the
column, and `unsorted(w)` keeps it from sorting. `ui.table_row (row,
selected: ...)` begins a row, and `ui.cell () { ... }` and
`ui.cell_text(text)` are its cells:

```x2c
ui.table ("orders", sort: &s.sort, selectable: true,
          columns: {"Order": 90, "Customer": fill, "Amount": right(110)})
ui.each (Order o in shown, key: o.id)
ui.table_row (row, selected: s.selected == o) {
  if (row.clicked) s.selected = o;
  ui.cell_text(o.id);
  ui.cell () ui.avatar(o.customer, size: 28);
  ui.cell_text(o.price);
}
```

Use `descending_first(right(110))` to sort a numeric column high to low
on the first click. Inside a table, call `ui.table_group_row(open)`, add
its label and totals with `ui.cell_text`, then draw the data rows only
while `open` is true. `ui.table_reveal_row(index)` counts data rows only.

A tree table can write its complete result to a `cui_tree_table_events`
variable using `events: events`. With `draggable: true`, check
`events.drop_count` after the block and use `root = nodes.move(root, events)`
to apply the move. Consume the borrowed drop data before building another
tree. Draw `ui.tree_table_menu ("files", node) { ... }` after the matching
tree. See [grid.x](examples/gallery/grid.x) for a working example.

A table row's `hovered` and `pressed` come from `cui_table_row_hovered` and
`cui_table_row_pressed`, two functions this package's build adds to CUI;
see `PROFILE.md`.

A CUI function that takes a `printf` format and C variadic arguments is a
method that takes the format and x2c values, as `String.format` does:

```x2c
ui.textf("Ln %d, Col %d", result.line, result.column);
ui.table_cell_textf("%.1f", score);
terminal.printf("%s: command not found\n", command);
log.append(CUI_LOG_WARN, "step took %.1f ms", elapsed);
```

`terminal` is a `cui_terminal_buffer` and `log` is a `cui_log_buffer`.
Each formatted text is a String, as an interpolated label is.

## Boards

The [Board page](examples/gallery/board.x) stores a `cui_node_view`, one
`cui_rect` per item and an application-owned list of links across frames.
Use stable integer IDs. An item block runs only when CUI needs its contents.

```x2c
ui.board ("plan", view, height: 420, snap: 8, minimap: true) {
  ui.board_item (1, draft, tone: info) { ui.text("Draft"); }
  ui.board_item (2, review, tone: success) { ui.text("Review"); }
  ui.board_link(1, 1, 2, label_edit: label, path: elbow,
                dash: dashed, end_cap: arrow);
}
```

Use a `TextField` for `label_edit` or a String for `label`. At the start of
the board, drain `board_item_deleted`, `board_link_removed`,
`board_link_created`, `board_link_dropped`, `board_activated` and
`board_label_changed` before drawing the current model. Remove incident
links along with an item. A following `ui.board_menu ("plan", target)`
block receives a `cui_board_target` for the item, link or empty position.

## Windows and frames

`App.open` opens a window and raises `<init-fail>` when it cannot. Its
`name: value` rows set the fields of CUI's `cui_app_desc`, as in
`App.open(title: "Mail", width: 420, height: 600, min_width: 320)`.
`app.frame()` presents the last frame, waits for input or animation, and
begins the next; it returns false once the window has closed. On macOS it
also gives the window's title bar the background color of the current
theme, so the title bar follows `ui.set_theme` and fades with it. `app.ui()`
is the window's borrowed `Ui`. `App` adopts `Cleanup`, so
`App app = auto App.open(...)` closes the window when the scope ends.

`App.open(app_id: "org.example.Notes", ...)` sets the Linux desktop
identity. Name the app's `.desktop` file after that ID. CUI's
raw window operations remain available; inside a `cui_app_run` callback,
`cui_app_quit(NULL)` and `cui_app_set_title(NULL, "Notes")` address the
running app.

Draw each frame with an ordinary call:

```x2c
while (app.frame()) draw(app.ui(), state);
```

Do not wrap the frame in an `auto` region. Drawing is where a program
changes its state: a click adds a task or replaces a list. A region would
free those objects when the frame ends. In an off-screen run of the to-do example with
three tasks, resident memory measured 11.8 MiB at both 500 and 16,000
frames.

Draw on one thread. CUI allows several windows each on their own thread,
but this package keeps one unlocked table of the arrays it builds for
Lists of Strings, shared by every `Ui` in the process, so it supports
drawing on one thread only.


Open fullscreen with `fullscreen: true` or call `app.fullscreen()` and
`app.restore()`. Window managers can report `CUI_WINDOW_FULLSCREEN`
asynchronously. `app.native_display()` borrows the X11 or Wayland connection.
Use `app.set_sw_threads(n)` to tune software drawing. A worker can call
`app.wake()` after publishing data. Join it before closing the window.

`app.frame_live(draw, user)` runs the normal frame step and registers
`void draw(Ui ui, void *user)` for native live resizing during that call.
Draw the ordinary frame yourself. A callback error is raised after CUI
returns. Keep the app and the borrowed data alive throughout the call.

`App.open_with_backdrop(desc, role, opacity)` takes a `cui_app_desc` and
a `CUI_BACKDROP_*` role. Query `app.backdrop()` after a request or a
runtime `app.set_backdrop(role)`. `app.set_backdrop_opacity(byte)` sets
the translucent role's opacity. On the default builds expect
`CUI_BACKDROP_NONE`. Use `app.custom_title_bar()` to check whether
`custom_title_bar: true` or `app.set_custom_title_bar(true)` took effect.
The `ui.title_bar` block works as an in-window bar on other platforms.

## Standard application menus

An application can install About, Settings and standard Edit commands independently
of its packaging and storage. Cocoa uses the system menu bar. Linux and browser
hosts draw the menu in the application layout. Use the application's display name
and release version for About. Pass false when the app has no settings screen.

Use `menu.set_about(build, author, homepage, built_with)` to supply the release
build, authorship, homepage link and build-time tool versions. The fourth string
lists the components and versions. The dialog adds the words "Built with".
macOS presents its standard About panel. X11 presents a GTK About dialog when
GTK 3 and its display are available. Other hosts display About in the app window.

```x2c
import "x2cui" with App, AppMenu, Ui, TextField;

int main(void) {
  App app = auto App.open(title: "Notes", width: 640, height: 420);
  auto AppMenu menu = AppMenu.open(app, "Notes", "1.0", true);
  auto TextField text = TextField.new(2048);
  bool settings = false;
  while (menu.frame()) {
    Ui ui = app.ui();
    if (menu.draw()) settings = true;
    ui.input("note", text, width: fill);
    ui.dialog ("Settings", settings, width: 320)
      if (ui.button("Done")) settings = false;
  }
  return 0;
}
```

Use `AppMenu.open_with_updates(app, name, version, settings)` to include
Check for Updates in the application menu. After `menu.draw()`, call
`menu.take_update_request()`. It returns true once for a pending request so
the app can start its update check.

CUI text fields supply the enabled commands from their selection, edit history
and writable state. A custom component identifies itself with
`menu.target(component_id)` and sets the commands its current selection supports
with `menu.enable(<copy>, selection_exists)`. The other Edit actions are
`<cut>`, `<paste>`, `<undo>`, `<redo>` and `<select-all>`. Their delivery uses
the same primary-modifier key events as the focused control's keyboard shortcuts.
Use `menu.context("edit")` immediately after a field or canvas to present
the same six actions on a secondary click. A custom control with a distinct
command modifier can set `menu.custom_modifier(CUI_MOD_SUPER)` once.
A custom pointer handler can yield to CUI while `menu.presenting()` is true.
An application that tracks focused components refreshes the target and its
availability after submitting the components in a frame.

The browser bridge handles the canvas's copy, cut and paste events.
Paste uses the event's plain text. In-window Paste can also request clipboard
access from the browser. A denied request leaves the document unchanged.
Custom editors should use `cui_cut_clipboard_text(ui, selected_text)` for
Cut and remove their selection only if it returns true. A browser that denies
the transfer retains both the text and the selection.
`App.open` connects the browser clipboard even without an AppMenu.
Call `ui.set_clipboard_text(text)` to copy. The browser decides whether
the write needs a user action or focus.
An embedded page needs the browser's `clipboard-write` permission. If Copy
fails the canvas emits `x2cui-copy-error` with a reason in `detail` and
the page displays a brief explanation. Installing these handlers does not
grant background access to the clipboard.

To check browser Cut, set `X2C_HOME` to an installation with the Wasm x2cui
bundle and run `packages/x2cui/tests/browser-cut/check.sh` from the checkout.
The check uses Emscripten, Chrome and the site's Playwright dependency. It runs
keyboard and menu Cut against a real text field with clipboard writes allowed
and denied.

On a resizable Cocoa window, `app.set_frameless(true)` removes the title bar.
The upper six points drag the window. The window edges resize it and Window >
Close or Command-W closes it through the existing close delegate. Pass false to
restore the native style. An X11 window, browser canvas or fixed-size Cocoa
window keeps its frame and returns false for a frameless request.

## Live parameters

`ui.parameters("controls", p, ...)` draws an inspector row for each field of
the writable struct `p` and returns true when a visible row changed it. The
book's [live parameter editor](../../docs/src/guide/x2cui.md#live-parameter-editor)
lists the field types and options. `examples/particle-studio.x` uses it.

## Drawing without a window

`Offscreen` draws frames with CUI's software renderer into pixels:

```x2c
Offscreen screen = auto Offscreen.open(520, 640);
for (int frame = 0; frame < 3; frame++) {
  screen.begin();
  draw(screen.ui(), state);
  screen.end();
}
screen.write_png("todo.png");
```

The first frame measures, and later frames settle layout and animations,
so draw a few before writing. `screen.commands()` is the number of draw
commands in the last frame. `write_png` raises `<io-fail>` when it cannot
write. The package's tests drive components this way, with CUI's own
`ui.input_mouse_move`, `ui.input_mouse_button`, and `ui.input_text`.

`screen.set_threads(n)` counts the calling thread. With
`screen.set_incremental(true)` the surface keeps its pixels between frames.
After `screen.end()`, `screen.last_damage(x, y, width, height)` reports
the changed area in pixels and returns false for an unchanged frame.
Custom renderers should premultiply the clear color by its alpha.

## Arrays of records

A component such as a chart or a calendar reads an array of CUI's own
records. Constant data is an Array literal, written where the component
takes the array. Each element is a Map literal of the record's fields,
lowered by the type of each field as options are, and the form passes
the count:

```x2c
ui.tab_bar("tabs", [{icon: house, label: "Home"},
                    {icon: search, label: "Search"}], selected);
ui.radial_gauge("cpu", 64, 0, 100, bands: [
  {to: 60, tone: success}, {to: 85, tone: warning}, {to: 100, tone: danger}]);
```

An element that is not a Map literal is one value: `["Mon", "Tue"]` for
labels, and in an option named `icons` or `*_icons`, `[bold, italic]` is
an array of icons. An Array literal inside a record is an array too, as
in `{name: "1.0", values: [82, 64, 90]}`, and a record field is a Map
literal, as in `{combo: {mods: 0, key: f5}}`. A count field after the
array, as `band_count` follows `bands` and `count` follows `values`, is
filled. `[]` is NULL with a count of 0.

The literal is constant. It lowers to a `static const` C array that is
initialized once, so it costs nothing per frame, and every element must
be a constant: a literal, a short name, an enum constant, the name of a
static array, or a C macro such as `CUI_RGBA(...)` on constants. The form
refuses a variable or a function call in an element, because the static
array would keep its first value. CUI reads some arrays until the frame
ends, so the form does not build an array on the stack instead.

A record a program builds is written `T.of(name: value ...)`, with the
same short names: `cui_reaction.of(icon: heart, count: 4)` is a
`cui_reaction`. Every CUI record type has one, except `cui_series`, whose
`cui_series.of(name, values)` takes an `ArrayFloat`.

Data a program keeps, and every array a component writes into, is a
**collection**: CUI's records packed in one block that the component
reads and writes in place, with no copy. A collection is written with
an Array literal of `name: value` rows, copied once, or built with
`push`:

```x2c
static Reactions reactions = Reactions.of([
  {icon: thumbs_up, count: 12, active: true}, {icon: heart, count: 4}]);
...
ui.reactions("reactions", reactions);
reactions[1].count += 1;
reactions.push(cui_reaction.of(icon: rocket, count: 7));
foreach (cui_reaction *r in reactions) total += r.count;
```

A form takes a collection where its component takes an array, and passes
its records and length. An editor that grows its array, the key-value
editor, the query builder, and the curve and gradient editors, takes the
collection alone: the form keeps one record to spare past the end, which
CUI types a new record into, and stores CUI's count back as the length.

| Operation | What it does |
| --- | --- |
| `T.of([...])` | a collection of the rows of an Array literal |
| `c[i]` | a pointer to record `i`, so `c[i].field = v` changes it |
| `c.len()` | how many records it holds |
| `c.push(r)`, `c.insert(i, r)`, `c.remove(i)` | grow or shrink it |
| `foreach (T *r in c)` | a pointer to each record |
| `c.data()` | the records, for a raw CUI call such as `cui_trace_sort` |

The collections:

| Collection | Record |
| --- | --- |
| `Aspects` | `cui_aspect` |
| `CalEvents` | `cui_cal_event` |
| `Candles` | `cui_candle` |
| `CanvasToggles` | `cui_canvas_toggle` |
| `ChartAnnotations` | `cui_chart_annotation` |
| `CheckSteps` | `cui_check_step` |
| `Colors` | `cui_color` |
| `CurveKeys` | `cui_curve_key` |
| `DocTabs` | `cui_doc_tab` |
| `DotSeries` | `cui_dot_series` |
| `FeatureFlags` | `cui_feature_flag` |
| `FlameSpans` | `cui_flame_span` |
| `GanttTasks` | `cui_gantt_task` |
| `GradientStops` | `cui_gradient_stop` |
| `KvPairs` | `cui_kv_pair` |
| `LiveUsers` | `cui_live_user` |
| `MeterParts` | `cui_meter_part` |
| `MonthEvents` | `cui_month_event` |
| `PlanSteps` | `cui_plan_step` |
| `PromptSuggestions` | `cui_prompt_suggestion` |
| `QueryFields` | `cui_query_field` |
| `QueryNodes` | `cui_query_node` |
| `Reactions` | `cui_reaction` |
| `ScatterSeries` | `cui_scatter_series` |
| `SelectionActions` | `cui_selection_action` |
| `Series` | `cui_series` |
| `Sources` | `cui_source` |
| `SpeedActions` | `cui_speed_action` |
| `TimelineTracks` | `cui_timeline_track` |
| `TocItems` | `cui_toc_item` |
| `TourSteps` | `cui_tour_step` |
| `TraceLinks` | `cui_trace_link` |
| `TraceSpans` | `cui_trace_span` |
| `TraceTracks` | `cui_trace_track` |
| `TreeNodes` | `cui_tree_node` |
| `Vec2s` | `cui_vec2` |
| `VizItems` | `cui_viz_item` |

A program declares a collection of its own record with two lines.
`$x2cui.collection(People, Person)` declares the type `People` and
`People.of`. `$x2cui.records(Person, People)` declares the operations
above. `$x2cui.record(Person)` adds `Person.of(name: value ...)`. A field
of a CUI type takes the same short values as a component's option:

```x2c
typedef struct Person {
  const char *name, *role;
  cui_tone tone;
} Person;

$x2cui.collection(People, Person);
$x2cui.records(Person, People);
$x2cui.record(Person);

static People people = People.of([
  {name: "Jonas Berg", role: "Owner", tone: success},
  {name: "Priya Nair", role: "Admin", tone: warning}]);
...
people.push(Person.of(name: "Aiko Tanaka", role: "Editor", tone: danger));
people[0].role = "Founder";
foreach (Person *p in people) printf("%s %s\n", p.name, p.role);
```

The gallery's Data display page keeps its table rows this way.

A form refuses a C array of CUI's records, and an Array literal where
CUI writes through the array, with a message that names a collection.
Change a collection between frames, or after the call that passes it:
`c[i]` and `data` are valid until the collection grows. CUI copies what it
paints during the call, as `ui.line_chart` and `ui.bar_list` do, and an
editor writes only during its call.

`KvPairs.of_url(url)` reads a URL's query parameters,
`field.set_url_params(pairs)` writes them back into a `TextField`, and
`fields.text(nodes)` is the sentence a query builder's nodes say.

A tone or a log level kept in quoted data is a Symbol:
`cui_tone.named(<violet>)` is the tone it names, and
`cui_log_level.named(<warn>)` the log level. A list of labels is a
`List`, as `attachments: files` takes one, and an array of numbers is an
`ArrayFloat` or an `ArrayInt`, which a form passes as it passes a
collection.

The table and the data grid take their columns as a Map literal; see
[Lists and tables](#lists-and-tables). The data grid draws only the
rows on screen: its block builds rows `first` up to `last`, two `int`
variables the form declares, and its widths are points. A grid's cells are
`ui.grid_cell () { ... }` and `ui.grid_cell_text(text)`, as a table's are
`ui.cell` and `ui.cell_text`; which a cell is in is known only while the
frame runs, so the two kinds have their own names:

```x2c
ui.data_grid ("people", people.len(), first, last,
              columns: {"Name": 240, "Commits": right(100)},
              height: 300, selected: selected, sort: &sort)
  for (int row = first; row < last; row++) {
    ui.data_grid_row(row);
    ui.grid_cell_text(names[row]);
    ui.grid_cell_text(%"$(commits[row])");
  }
```

Chart numbers may also be a packed `ArrayFloat`:
`cui_series.of(name, values)` builds a series over one, and
`ui.donut_chart` and `ui.sparkline` take one. A chart's x axis labels are
a `List` parameter.

`tools/gen-arrays.py` writes the methods of these components from the
pinned header, with CUI's parameter names.

An option keeps its C field type. A field that is a pointer to caller
state takes an address, as in `toggle: &bold`, and a field that is an
array takes a C array.

A tree leaf has no open flag and never opens, so its block is empty:
`ui.tree (name, NULL, leaf: true) {}`.

A callback that CUI calls, such as a canvas paint function, is an ordinary
function. Where its type names `cui_ctx *`, declare that parameter as
`cui_ctx *` and assign it to a `Ui` to call methods.

## Instruments

CUI includes `ui.dot_chart`, `ui.event_track`, `ui.readout`, and
`ui.dot_display`. `examples/gallery/instruments.x` shows them together.

```x2c
ArrayFloat samples = [10, 20, 40, 30];
DotSeries series = DotSeries.of([]);
series.push(cui_dot_series.of(values: samples, name: "Load", accent: true));
ui.dot_chart("load", series, samples.len(), height: 160,
  annotations: [{kind: y, y: 35, label: "Limit"}]);
ui.readout("PEAK", "40", unit: "REQ/S", detail: "Last hour");
ui.dot_display("READY", accent: true);
```

Import `DotSeries` with the other x2cui names. Each series borrows its
sample array; keep those arrays alive while drawing. The sample count is
separate from the number of series. `ChartAnnotations` holds annotations
that change; constant annotations can be option literals, as above.
Line and bar charts accept the same `annotations` option. Annotation
kinds are `x` for a vertical line, `y` for a threshold, and `point` for
a labelled point.

An event track edits an `ArrayDbl` in place. Its method supplies the live
count and reserves room for additions, then updates the array's length:

```x2c
ArrayDbl times = [8, 11, 12.25];
int selected = -1;
cui_event_track_result change = ui.event_track("jobs", times, 6, 30,
  step: 0.25, units: hours, selected: &selected);
```

The result reports `changed`, `added`, `removed`, `selected`, and
`dragging`. Times stay sorted. Use `no_add` or `no_remove` to restrict
editing. The `hours` axis unit also works as `x_units: hours` on a dot
chart; 30 means 06:00 the next day.

## What has no x2c form

Functions that fill caller buffers without a `cui_ctx`, such as
`cui_terminal_init`, `cui_log_init`, and `cui_fs_list`, are called as C.

Short names apply only where a component's parameter or field gives the
C type, so a comparison, a flag test, or an assignment on a variable of a
CUI enum type spells the constant: `status == CUI_STATUS_BUSY`.

## A UI held as a List

A `View` draws a tree that a Lisp session holds in one global, so Lisp
code changes a running window by changing a value:

```x2c
Lisp lisp = auto Lisp.new();
ViewLisp.install(lisp);
lisp.eval_string(source);
View view = View.new(lisp, "ui");
while (app.frame()) view.draw(app.ui());
```

```lisp
(def clicks 0)
(def bump (lambda () (def clicks (+ clicks 1))))
(def ui
  '(column ((pad 24) (gap 12))
     (heading ((id title)) "A tiny counter" 2)
     (button ((variant primary) (on-click bump)) "Add one")
     (text () (eval (ui-text "Clicked " clicks " times.")))))
```

Every node is `(component (options) arguments-and-children)`. An option
row `(name value)` sets the field `name` of the component's option
record, converted by the C type of the field: a name selects an enum
member, a size is a number of pixels, `fill`, `fit`, or `(grow w)`, and
a color is a number 0xRRGGBB. The arguments follow in the order the C
function takes them, and the remaining elements of a block are its
children. A name is spelled with `-` or `_`.

- `(eval form)` as an argument or an option value is evaluated in the
  session on every frame.
- `(bind name)` keeps the value a component edits in the global `name`: a
  number for a checkbox, switch, radio, slider, number field, select,
  segmented control, tabs, or chip, and text for an input or a text area.
  The session reads and sets the global like any other. The view grows
  its own editing buffer to fit the global before each draw, so drawing
  or refocusing a field preserves long text.
- `(on-click form)`, also spelled `on-change`, is evaluated to a
  procedure. It runs after the frame's tree is drawn, when the component
  reports its event.
- `(id name)` names a node. `(ui-replace tree id node)` returns the tree
  with that node replaced, and `(ui-find tree id)` returns the node.
- `(cards ((show name)) child ...)` draws only the child whose `id` is
  `name`, or the first child without the option.

A handler written `(send name argument ...)` sends a message instead of
calling a procedure. The component and then each block around it is
offered the message, innermost first, and the first with an `(on name
form)` option handles it: `form` is evaluated to a procedure and applied
to the arguments. Inside a handler, `(ui-pass)` and its alias `(pass)`
continue delivery to the next enclosing block. Both `(ui-send 'name value ...)`
and its alias `(send 'name value ...)` queue a message from the same node.
The view delivers queued messages in order after drawing the frame.
A host can register a final handler with `view.on_message(name, handler)`.
The view drops a message if no handler accepts it. `(go 'name)` selects the named child of its enclosing
`cards` block. A `grid` uses CUI's grid direction and `columns` option.
A `stack` overlays its children in drawing order.

```lisp
(column ((on save (lambda (what) (def saved what))))
  (row ()
    (button ((on-click (send save "draft"))) "Save draft")))
```

A tool that edits a tree asks the view about it. `View.components()`
returns one immutable `ViewComponentInfo` List for each component. Lisp can
read the same rows with `(ui-components)`. Each row has the shape
`(name block arguments options reports)`, with the kind of every
argument and option and the members of every enum; `reports` is 1 for a
component that runs an `on-click` or `on-change` handler.
`view.trace(tracer, user)` calls `tracer(user, node, event, result)`
after each handler runs, with the event or message name, and with a
NULL node for a message no block handles. `view.on_draw(hook, user)` calls `hook(user, node, parent, id)` for each node
as it is drawn; `ui.get_rect(id)` then returns the node's rectangle. CUI
gives a box and plain text no id, so while a hook is installed the view
gives each block one and draws each id-less component inside a box that
has one.

The layout blocks are `box`, `row`, `column`, `card`, `scroll`, `grid`,
`stack`, and `cards`. The other components are `text`,
`heading`, `label`, `muted`, `code`, `kbd`, `link`, `separator`,
`spacer`, `button`, `checkbox`, `switch`, `radio`, `slider`, `number`,
`input`, `textarea`, `select`, `segmented`, `tabs`, `chip`, `badge`,
`progress`, `alert`, `spinner`, and `avatar`. Each of these components is drawn by a function
the package generates from the type of its C function, so its options are
the fields of CUI's record. A component, an option, or an enum member the
tree misspells raises `<bad-arg>` from `view.draw` after the blocks it
opened are closed.

A tree takes no icon names, arrays of records, or callbacks, and has no
form for `ui.each`, tables, dialogs, or menus; write those in x2c. The
session, the tree, and the view belong to the thread that draws. The view
is a unit of its own in the package archive, so a program that uses no
`View` links neither it nor the Lisp runtime. We measured 1,251 components
off screen on an Apple M4 Max. One column held 250 rows of four text
labels each. Drawing the tree took 0.48 ms per frame and direct x2c calls
took 0.28 ms. These are medians of seven 200-frame runs on a 520x640
surface. Both paths produced identical final images.

## Examples

`examples/todo.x` is the short application (`make short-example`). It
keeps tasks in an `Array`, adds one from a text field, filters the list,
removes a task, confirms before clearing the finished ones, and saves the
list to a file after each change. `make run-interactive` opens it.
`todo --shot IMAGE.png` draws three sample tasks off screen.

`examples/mail.x` is a mail message list: `ui.each` over the messages of
one folder that match a search, one `ui.item` row each, with a context
menu. `examples/orders.x` is a table of recent orders with a Map of
columns, sorted by the header clicked. `mail --shot IMAGE.png` and
`orders --shot IMAGE.png` draw them off screen.

`examples/live.x` draws a counter from a List in a Lisp session. Run
`make run-lisp` in `packages/x2cui` to click **Add one** twice off screen.
The program prints `Clicked 2 times.` and writes `builds/live.png`.

Run `./builds/live` to open a window. Enter these forms in the terminal,
one per line, to edit the heading and the count while the window is open.

```lisp
(def ui (ui-replace ui 'title '(heading ((id title)) "Renamed" 2)))
(def clicks 40)
```

<details>
<summary>For maintainers with access to the private View builder</summary>

The optional visual editor lives in a separate, private repository.
The public examples work without it.
In `x2c-ux`, open the editor with `make -C builder run`.
Its entry, `builder.x`, splices the other files of the directory into one
unit with a module block. Given no file, it opens a notes window laid out
after md-edit (`notebook.x`), with a textarea in place of md-edit's own
editor, so there is a finished layout to adjust.
The window draws the tree between a palette and an inspector, with an
outline of every node under the palette. In edit
mode a click selects the component under the pointer and does not press
it. The palette lists the components in groups (Layout, Text, Input,
Display, Container) under a search field; a click adds a component after
the selection or inside a selected block, Return in the search adds the
first name found, and a drag from the palette puts a new component at
the line shown. A new component shows text that says what it is, and a
new block spaces its children 8 points apart. The toolbar selects the
parent, moves the selection
among its siblings, deletes it, undoes, redoes, and saves. The
inspector groups the selection's options as Content, Events, Layout,
Size, Style, and Behavior. Events gives a component's `on-click` or
`on-change` as None, Send a message, or Call a procedure, each with its
name; a new name is taken from the component's text. A block's Events
lists the messages it handles, each with its handler's body as Lisp,
and offers Handle for each message sent inside it that it does not
handle yet. A block's Layout group sets its direction, gap,
and padding, and where its children sit on a 3 by 3 grid, with space
between them or stretched across. "In row" or "In column" shows the
same controls for the block around the selection. Width and height are
Auto, Fit, Fill, or Fixed in points or percent. Numbers are dragged or typed, and a set
option has a button that returns it to the default. Only common and
set options show until "All options" is on, which adds a search field.
The edits made in one field while it keeps the keyboard or the pointer
are one step of undo. Edit mode outlines every
block and draws a block with no children 72 by 32 points. Dragging a
component moves it to the line shown, in the block outlined: the block
under the pointer, or the block around that one when the pointer is
within 6 points of its edge. Dragging the square at the selection's
corner sets a fixed width and height where the component has those
options. A selected block shows a bar in the middle of each side's
padding and in each gap between its children; dragging one sets `pad`
(or the side's own `pad-top` and so on, when set) or `gap`, as one step
of undo, and the toolbar shows the value. A click on a line of the outline selects its node, which is how
a spacer or a block hidden by its children is reached. A right click on
the tree or the outline opens a menu, and each of its commands has a
key: wrap in a row (Shift R) or a column (Shift C), unwrap a block
(Shift U), duplicate (Cmd or Ctrl D), move earlier or later (Alt Up,
Alt Down), select the parent (Left) or first child (Right), and delete.
Up and Down select the previous and next sibling, and Shift with Cmd or
Ctrl Z redoes. Run mode makes the tree behave as it will in a program;
the inspector's place lists each handler run, with its node and result,
and a box evaluates Lisp in the session on Return.
`builder FILE` edits a tree saved as one
datum with optional Lisp definitions before or after it in the same file. A procedure the
tree calls and the session lacks gets a definition that returns
its own name. Run adds it and Save writes the file. An application passes
the saved text to `view.load(text)`. The builder uses
CUI's layout: a component's place is its position among its siblings,
and spacing comes from padding, gap, alignment, and sizes. It has no
placement by coordinates, no copy and paste, and no dragging in the
outline.
In the x2c-ux `builder/` directory, `make check` runs those operations off
screen. Use `builder --check IMAGE.png` to name the output image.

For native event handlers, run `make builds/builder-native` in the same
directory. Start `builds/builder-native --handlers handlers.x FILE`.
The builder compiles the supplied source with `NativeModule.build` and binds
its public functions by name after loading the document's Lisp definitions.
An `(on-click bump)` option then calls the native `bump` if the source
defines it. Run `make check-native` to click that button off screen.

</details>

`examples/gallery.x` is the broader application (`make example`). It is
a 28-page adaptation of CUI's gallery, `examples/gallery_ui.c` and
`examples/gallery_more.c` in CUI's source, with each page in a file under
`examples/gallery/`. Each page keeps its own state in its file. The
Instruments page adds dot charts, event tracks, readouts, and dot
displays. Further pages cover creative controls, voice displays, and
loading patterns. `make run-gallery` opens it, `gallery --page NAME`
shows the page NAME (`buttons`, `data-grid`) without the sidebar, and
`gallery --shots DIR` draws every page off screen. `--page NAME --dark`
starts the page dark. A page shown alone prints `height N` whenever its
height changes, and `wheel N` for the wheel no component uses.

`examples/stress.x` is an animation load with a displayed frame rate
(`make run-stress`). It redraws on every frame and animates as many items
as its slider asks for: moving circles on a canvas, or cards that each
hold a spinner, a badge, and a moving progress bar. The header shows
frames per second, the time between frames, the time the program spent
describing the frame, and the frame's vertices and triangles. A
window waits for the display, so the rate stops at the display's rate;
`stress --no-vsync` lifts that to CUI's limit of 120 frames per second.
`stress --frames N [shapes|components [ITEMS]]` times N frames off screen
with the software renderer and prints the means.

`examples/scenes.x` is a check, not an application. It has one small
scene for each of CUI's 241 component entries, named for the component and
grouped into families under `examples/scenes/`. `scenes --shots DIR`
draws every scene off screen to `DIR/NAME.png`, and `scenes --list` prints
the names. `scenes --check HEADER` compares the names with the
`#define cui_NAME(` lines of CUI's `cui.h` and fails when a component has
no scene. A menu that opens only on a click is drawn closed.

## In a browser

The gallery also runs in a browser, from the same x2c source:

```sh
make wasm-runtime                 # at the repository root, once
make -C packages/x2cui web-serve  # then open http://127.0.0.1:4399/
```

`make web` writes `builds/web/gallery.js`, `gallery.wasm`, `stress.js`,
`stress.wasm`, and `index.html`. `http://127.0.0.1:4399/?stress` opens the
stress test in place of the gallery, and `?page=buttons` shows one gallery
page, as the site's component pages do; `&theme=dark` draws it dark. In a
frame, that page sends its height to the parent page as a message, and
scrolls the parent by the wheel no component uses. It needs Emscripten. The program is 64-bit WebAssembly and
draws with WebGL 2 through CUI's SDL2 window layer. The browser must
support 64-bit WebAssembly memory and JavaScript Promise Integration;
`web/index.html` says so where one is missing.

`make web-check` draws every gallery page off screen under Node. Images
can differ from the native build where the platform differs: table rows
with equal sort keys can change places, the keymap shows Ctrl for Cmd,
and the file pages list another directory.

`web-check` and `web` are not part of `make check`, which needs no
Emscripten. `PROFILE.md` records the browser build.

A program of your own builds the same way as the gallery does in the
`Makefile`: `x2c build -c --cc tools/wasm-cc` compiles its units, and
`tools/wasm-cc` links them with the package's browser archive, x2c's
browser runtime, and CUI's browser archive.

### Browser cameras, photos and sensors

The browser decides whether a request needs a user gesture or permission.
For example, open the photo picker from a button. Poll while pending and
stop when leaving the view. The SDK releases live sensors and camera tracks
when the page becomes hidden. Native builds report `<unavail>`.
Browser embedding policy still applies.
An app can request the camera at startup. The browser controls permission.
The player owns the video stream.
The app can call `App.camera_stop()` and request another lens. The player's
Stop camera button revokes access for the rest of the visit. Embedded
players cannot request the camera.

Import `App`, `LocationFix`, `MotionSample` and `DeviceImage` as needed.
Each application owns one session of each kind.

```x2c
if (ui.button("Locate")) App.location_start(false);
LocationFix fix;
Symbol state = App.location_read(fix);
if (state == <pending>) ui.request_wakeup(0.1);
if (state == <active>)
  ui.text(String.format("%.5f°, %.5f° ±%.0f m", fix.latitude, fix.longitude, fix.accuracy));
if (ui.button("Clear")) App.location_stop();
```

- Pass true to `location_start` for continuous readings. Course follows travel.
- Call `App.motion_start()` and poll `App.motion_read(sample)`. Check each
  field for NaN. Use roll and pitch for a level. Show a compass only when
  reference is nonzero and heading is finite. Call `App.motion_stop()` on exit.
- Keep a `static DeviceImage image` outside the stack. Call
  `App.camera_start(true)` to prefer the rear lens or pass false for front.
  Check `App.camera_facing()`. While `App.camera_status()` is active,
  `App.camera_frame(image)` copies each new frame once. Call `App.camera_stop()`
  to release the camera. The last copy remains in the caller's buffer.
- `App.photo_start()` requests one JPEG or PNG up to 16 MiB, 8192 pixels per
  edge and 16,777,216 pixels total. When `App.photo_status()` is active,
  call `App.photo_read(image)` and then `App.photo_stop()`. The original
  dimensions account for image orientation. DevicePicker remains metadata-only.
- Both paths produce packed RGBA8 previews that fit 640 × 640. Create a
  texture with `ui.image_create(image.width, image.height, image.rgba)`.
  Reuse it with `ui.image_update` at matching dimensions and a stride of
  `image.width * 4`. Release it with `ui.image_destroy`.

Handle `<denied>`, `<interrupt>`, `<timeout>`, `<unavail>` and `<invalid>`
before displaying data. Photos can also return `<cancelled>`, `<format>`
or `<too-large>`. Clear any private data retained in the application on exit.

### File and folder metadata in the browser SDK

Open [file-sizes.x](examples/file-sizes.x) in a graphical project built
with the [browser SDK](../../wasm/ui/README.md#selected-file-metadata).
Choose files or a folder to chart file counts by size. Let the system
picker handle confirmation. The app receives paths and logical sizes in bytes.
It has no access to file contents or to files outside the selection.

Import `DevicePicker` and `DeviceFile` from `x2cui`. Create one picker with
`DevicePicker.new()` before the frame loop. It belongs to the current
scope. From a button, call `picker.pick_files()` or `picker.pick_folder()`.
Both return `<pending>` when the request starts, `<busy>` if another request
is active and `<unavail>` on native builds. If the browser returns
`<no-folder>`, offer the files button instead. Standalone Emscripten
hosts need to provide the SDK's two file picker imports.

While a selection is active, call `picker.poll()` once per frame.

| Result | What to do |
| --- | --- |
| `<pending>` | Wait for the visitor. Use `ui.request_wakeup(0.1)` in an idle app. |
| `<batch>` | Read this batch before the next poll and request a redraw. |
| `<done>` | Publish the newly collected results. |
| `<cancelled>` or `<rejected>` | Discard the partial results and keep the previous selection. |
| `<idle>` | No request is active. |

```x2c
foreach (DeviceFile file in picker) {
  String kind = file.name_only ? "Name" : "Relative path";
  ui.text(%"$kind $(file.path) ($(file.size) bytes)");
}
```

The `path` String is copied into the current pool. The `size` is a
`uint64_t`. Empty directories have no entries. A batch holds up to 256
files, so a large folder can take several frames.

### Microphone capture in the browser SDK

Check that `SDL_OpenAudioDevice` returned a nonzero capture device.
Then poll `App.microphone_status()` in the frame loop. The browser may
still be asking for permission. Even after a refusal, SDL can supply
silent buffers to `SDL_DequeueAudio`.

```x2c
Symbol status = App.microphone_status();
ui.label(status.str());
if (status == <pending> || status == <active> || status == <interrupt>)
  ui.request_wakeup(0.1);
```

An `<active>` microphone can be quiet. A muted or ended track or an
interruption of the browser's audio context reports `<interrupt>`.
Capture can resume after a temporary interruption. Permission refusal
reports `<denied>`. Other failures such as a missing input report
`<unavail>`, as do native builds.

Close the device with `SDL_CloseAudioDevice` before retrying. Closing
returns the status to `<stopped>` even during a prompt. The status
applies to both default and [configured inputs](../../wasm/ui/README.md#microphone-input).

## Native API

`src/cui-1.6.h` includes the real upstream headers and rejects a different
minor version. Importing the package is enough to reach them:
`tests/test-raw-api.x` uses only `import "x2cui"` and then calls
`cui_create`, `cui_textf`, `cui_button_ex`, and `cui_get_draw_data`
directly. `Ui` is CUI's `cui_ctx *` and `App` is its `cui_app *`, so raw
calls and methods mix on the same object.

Use the raw API for the functions in
[What has no x2c form](#what-has-no-x2c-form), for the custom renderer
interface (`cui_renderer_iface`), and for a custom platform layer.

## Build and test

`make prepare` downloads, verifies, and builds CUI in the shared dependency
cache. `make run` and `make test` prepare it automatically when absent and
reuse it when present. Set `X2C_DEPS_DIR` to move the shared cache, or
`CUI_PREFIX` to diagnose another compatible installation.

```sh
make verify-pins
make test
make run
make check
```

`make run` draws the to-do application and every scene off screen, then
checks that every component of the pinned header has a scene.
No check opens a window, because a window needs a display.

The client, tests, and examples are licensed under
[Apache-2.0](../../LICENSE). CUI and the fonts, icons, and SDL2 code it
builds in retain the MIT, SIL Open Font License 1.1, ISC, zlib, and Unicode
License V3 terms reproduced under `LICENSES/`. `PROFILE.md` lists each
component and its notice. See `../LICENSE-POLICY.md` for the project intake
policy.

## Experimental APIs

The package pins CUI 1.6.0 at `29d34e4ba6194511325eec8626993536b2118cc8`.
Rebuild clients, libraries and generated bindings together. CUI added
fields to option, result and platform records. Zero-initialize raw records.
Use key events for Enter, Tab, Backspace, Escape and Delete. Text events
exclude ASCII control characters.

Use `ui.click_on_press (true) { ... }` to change activation within a block,
or `ui.set_click_on_press(true)` to change the default. Drag controls retain
release behavior. `ui.focus_id(id)` requests keyboard focus and zero clears it.
`ui.command_palette_query()` reads the current search. With
`ui.json_view_selection(id, path, value)`, a true result copies both Strings,
including an empty path for the root. Use `max_nodes` for large documents.
`ui.image_load_memory(bytes, width, height)` decodes PNG or JPEG bytes.
Free a nonzero texture with `ui.image_destroy(texture)`.

Tabs accept size, badges and icons, including in Lisp `View`. Pass one
string per label. `View` also supports `title-bar` and `metric`. Set the
metric value's `color`, use `plain` to omit supported component backgrounds
and style dependency edges with labels, weights, tones and line styles.
Time charts accept `clock_epoch`, `utc` and a palette. Read `hover_time`
only when `has_hover_time` is true. Over tall charts the wheel scrolls
rows. Use the ruler or Ctrl/Cmd with the wheel to zoom.

Set `load_system_cjk: true` at startup or call `ui.font_add_system_fallback()`
to try a system CJK font. `cui_strings.day_first` controls date order.
The optional shaping build adds mixed-direction single-line editing.

CUI includes configurable spinners, creative controls, canvas toolbars and
selection tools, presence indicators, voice displays, and loading patterns.
The complete raw API remains available through the package import.

`ui.spinner(24)` keeps its default ring. Options select other styles, for
example `ui.spinner(32, style: radar)`. `ui.skeleton_group`, `ui.veil`, and
`ui.toolbar_group` have scoped block forms. New record arrays include
`Colors`, `Aspects`, `CanvasToggles`, `LiveUsers`, `MeterParts`, `SelectionActions`, and
`TraceLinks`. `voice_resample(levels, columns)` returns owned peak levels.

`ui.set_clipboard_text(text)` and `ui.get_clipboard_text()` use platform
clipboard hooks. The method returns an owned String; without hooks it returns an empty String.
The raw C getter instead borrows text until the next getter call. Custom canvases register
`ui.wheel_region(id, rect)` while painting and consume `ui.wheel_take(id, delta)`
before copying paint data. Use a separate stable ID; routing uses the previous
frame's regions. A region captures both axes, and content-edge handoff is
not automatic.

Native windows expose `app.maximize()`, `app.minimize()`, `app.restore()`,
`app.window_state()`, `app.placement(placement)`, `app.set_position(x, y)`,
and `app.follow_system_theme(follow)`. Their platform behavior follows CUI.

These additions do not provide custom-editor IME composition.
md-edit input reconciliation remains application-owned.

## Deferred close and quit

`AppExit` lets one window keep drawing while its host decides whether to close.
The host uses `<close>` and `<quit>` requests and responds with `<accept>` or
`<cancel>`. Repeated requests coalesce. Quit replaces a pending close with a
new token. A response to an old token returns false.

The compiler reports a `region` warning where `AppExit.new` keeps the `auto`
`app` below. The program is correct, because `exit` is released before `app`.
See [Warnings about correct
code](../../docs/src/guide/regions.md#warnings-about-correct-code).

```c
import "x2cui" with App, Ui, AppExit, AppExitRequest;

int main(void) {
  App app = auto App.open(title: "Document", width: 640, height: 480);
  AppExit exit = auto AppExit.new(app);
  while (app.frame()) {
    Ui ui = app.ui();
    if (ui.button("Close")) exit.request(<close>);
    AppExitRequest request;
    if (exit.pending(&request)) {
      ui.text("Close the document?");
      if (ui.button("Keep editing")) exit.respond(request.id, <cancel>);
      if (ui.button("Close document")) exit.respond(request.id, <accept>);
    }
  }
  return 0;
}
```

Attach before the first frame on the UI thread. The attachment must end before
its App. The declarations above clean up in that order. Use declaration `auto`
when explicitly closing and clearing a mutable handle within its scope.
`AppExit.free` also releases the attachment. `app.set_title(text)` updates the
title through the existing CUI operation.

On Linux, AppExit uses CUI's native close interception. Reading `pending`
keeps a close request until the application answers the token. A loop
without AppExit can instead call `app.set_intercept_close(true)`, poll
`app.close_requested()` once per frame and call `app.quit()` to accept.
These two manual interception methods raise `<bad-state>` with AppExit
attached. Keep one owner for the close decision.

On macOS, a forwarding delegate intercepts the window's close action and AppKit
quit before CUI stops the frame loop. It retains the previous delegate and
restores a delegate slot only while it still owns that slot. Lost ownership
raises `<bad-state>` during the next frame or AppExit operation. Close AppExit
to detach before destroying the window, including through raw CUI destruction. An attached app refuses a second
`App.open`. The supported host has one window and CUI owning both delegates.
A foreign termination policy or multiple windows needs a separate integration.
The equality/ownership checks cannot authenticate an arbitrary delegate's origin.

In a browser, application requests use the same tokens and responses.
`exit.set_unsaved(true)` installs a browser unload notification, and false
removes it. Detaching removes the notification. The browser controls the
confirmation and may require prior user interaction. Accepting an application
request ends its frame loop. It does not promise to close the browser tab.
Node has no window to attach.

`app.exit_support()` reports native-close, native-quit, and browser-unload
support for this App, including while its attachment is active. Unsupported construction raises `<init-fail>`.
Callers that omit AppExit retain the existing lifecycle. Raw `cui_app_quit`
remains immediate. Forced termination and system shutdown have no deferred-save
guarantee.

The host owns Save/Discard/Cancel and any asynchronous save. Keep the request
pending until Save succeeds or Discard is approved. If editing continued after
submission, resolve the remaining edits before accepting. While storage is
pending, existing `ui.request_wakeup(seconds)` can schedule completion checks.

On macOS, `make check-exit` runs optional hidden-window checks for request
state, real AppKit close/quit, idle wakeup, cleanup, and delegate ownership.
It needs a WindowServer connection and does not take desktop focus.

## Window titles and hover help

`app.set_title_visible(false)` hides only title text on macOS. The window
retains its title metadata, standard titlebar height, traffic lights, dragging,
and resizing. The method returns true on macOS and false without changing the
window on unsupported platforms, including WebAssembly. Existing title display
is unchanged until the application calls the method. AppExit remains attached.

`ui.set_tooltips_enabled(false)` immediately suppresses all CUI tooltip
bubbles, including passive hints on truncated labels and built-in component
help. The switch is idempotent and defaults to true. It does not affect other
popover or dialog components.

`ui.hover_hint()` returns a String containing immediate hovered help, or an
empty String after departure or during mouse interaction. The query works
independently of tooltip display and delay. An application can use the result
in a reserved footer area. Capture follows ordinary tooltip calls, including
`tooltip:` options. Active widget help takes priority over passive label help.
If a footer precedes a late widget, the query can use the previous completed
frame while the same anchor remains hovered. Changed help captured after the
query requests one further frame. If previously queried help disappears, frame
completion requests one further frame to clear it, then becomes idle.
CUI's raw returned pointer is borrowed until
another tooltip capture or context destruction; the x2cui method converts it
to a String through the ordinary C string return convention.

The optional public-API probe is `tests/hover-help.c`. Link it with the prepared
CUI archive for native or WebAssembly checks. `make check-exit` also checks
native title visibility without changing title metadata or AppExit delegates.
