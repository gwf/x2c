# Building Interfaces with x2cui

For the full component forms, collections, and build profile, see the
[x2cui package README](https://github.com/gwf/x2c/blob/main/packages/x2cui/README.md).
This chapter belongs to [Advanced Topics](../library/advanced-topics.md).

The `x2cui` package draws windows and user interfaces from x2c. It is an
interface to [CUI](https://github.com/yappologistic/CUI) 1.6.0, a C99
immediate-mode UI library that draws its own components. A program
describes the whole screen with calls on every frame. CUI lays the screen
out, handles the mouse and keyboard, and draws it in a window or into
pixels. The entry unit is `packages/x2cui/src/x2cui.x`, and every public
name compiles to `x2cui__*`.

The package is experimental and has no release bundle. Build it from a
checkout. Native windows use Cocoa on macOS and X11 on Linux by default.
You can also run the gallery in a browser. The package's `PROFILE.md`
covers the optional Wayland, SDL3, Vulkan, Metal and text shaping builds.

The [planner](https://github.com/gwf/x2c/tree/main/packages/x2cui/examples/planner)
shares one model between a board and a grouped table. In a browser,
the [file size chart](https://github.com/gwf/x2c/blob/main/packages/x2cui/examples/file-sizes.x)
uses `DevicePicker` to request file metadata. Iterate over each batch of
`DeviceFile` records before the next poll. Commit the chart on `<done>`
so cancelling a selection leaves the previous chart intact.

Build the UI on one thread. A worker can call `app.wake()` after publishing
a result. Join the worker before closing the window. See [Limits](#limits)
for the remaining restrictions.

## A first program

This program opens a window with a heading, a switch, a button, and a
line of text that counts the clicks:

<!-- ignore: an import needs the built x2cui package archive. -->
```x2c,ignore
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

`App.open` opens the window and raises `<init-fail>` when it cannot. Its
`name: value` arguments set the fields of CUI's `cui_app_desc`. `App`
adopts `Cleanup`, so `auto` closes the window when `main` returns.
`app.frame()` presents the last frame, waits for input or animation, and
begins the next frame. It returns false once the window has closed.
`app.ui()` is the window's `Ui`, which every component call acts on.

The loop draws every frame again from the program's state. The switch
writes `notify`, and the button returns true on the frame it is clicked.
The program keeps no handle to either component.

Save the program as `hello.x`. Then, at the top of a checkout, build the
package and the program:

```sh
make -C packages/x2cui build
./x2c build --package-dir packages --output hello hello.x
./hello
```

The first `make` downloads, verifies, and builds CUI in the shared
dependency cache. The driver links `builds/libx2cui.a` with CUI and the
system frameworks. The package response file supplies CUI's header paths.
Linux also needs the X11 development headers; the package's `PROFILE.md`
names them. `make -C packages/x2cui bundle` builds a movable bundle, as
[Packages](packages.md#movable-native-bundles) describes. Its response file resolves the headers inside the bundle.

Keep the frame loop body outside an `auto` region. Suppose a click adds a
task to your list. A region around that frame would free the new task as
soon as the frame ended. Drawing alone leaves nothing to free.

## One form for every component

Every CUI component is a method form on `ui` and keeps CUI's name. A
component that draws one thing is a call, and a component that holds
other components takes a block:

<!-- ignore: an import needs the built x2cui package archive. -->
```x2c,ignore
ui.button("Add", variant: primary, icon: plus);
ui.text("Saved", size: 12, color: text_muted);
ui.badge("Paid", tone: success, dot: true);
ui.box (width: fill) ui.heading("Inbox", 4);
ui.box (width: 7, height: 7, radius: 4, bg: accent) {}
```

[Method-form macros](../reference/language.md#method-form-macros) in the
language reference define how `ui.button(...)` and `ui.row (...) { ... }`
resolve. The package generates these forms at compile time from CUI's C
signatures.

The arguments follow a few rules:

- **Options** come after the other arguments as `name: value`, and each may
  be left out. The names are the fields of CUI's option record for that
  component. A misspelled name is a C error that names the field.
- **Short values** are lower-case names such as `primary`, `plus`,
  `success`, `fill`, and `text_muted`. The type of the option selects the
  CUI constant, so `variant: primary` and `tone: success` need no prefix.
  A plain number for a size is pixels, as in `width: 26`; a number for a
  color is `0xRRGGBB`.
- **Labels and ids** are Strings: a literal, a variable, or an
  interpolation such as `%"Row $i"`.
- **State** that a component changes is passed by reference with no `&`,
  as `ui.switch("Notifications", notify)` passes a `bool`.
- **A list of labels** is a `List`, as in
  `ui.segmented("filter", %("All" "Open" "Done"), filter)`.

Blocks nest, and a block form applies to the statement after it, as an
`if` does. `ui.id (key)` keeps the components drawn for different keys
apart. In this loop from `examples/todo.x`, two tasks with the same title
keep separate checkboxes:

<!-- ignore: an import needs the built x2cui package archive. -->
```x2c,ignore
for (int i = 0; i < (int) s.tasks.len(); i++) {
  Task task = s.tasks[i];
  ui.id (i)
  ui.row (gap: 8, align: center, width: fill) {
    ui.checkbox(task.title, task.done);
    ui.spacer();
    if (ui.icon_button(x, tooltip: "Delete", variant: ghost, size: sm))
      s.removed = i;
  }
}
```

A block's end call is deferred, so it also runs when the block leaves
through `return`, `break`, or `continue`. A component that reports whether
it is open, such as `ui.dialog` or `ui.menu`, runs its block only while it
is open:

<!-- ignore: an import needs the built x2cui package archive. -->
```x2c,ignore
ui.dialog ("Clear finished tasks?", s.confirm_clear, width: 380)
ui.dialog_footer () {
  if (ui.button("Cancel")) s.confirm_clear = false;
  if (ui.button("Clear", variant: danger)) {
    s.tasks = s.tasks.list().filter(%!(Task task) => !task.done);
    s.confirm_clear = false;
  }
}
```

For editable text, create a fixed-capacity `TextField`. Use
`TextField.new(96)` for an empty field or `TextField.of("Maya", 96)` to
supply initial text. Read the contents with `field.text()`, or use
`field.take()` to read and clear the field in one call. To check whether the
field is empty, call `field.empty()`.

The result of `ui.input` is a set of flags. Short option names apply only to
component arguments, so use the CUI constant to test a flag.

<!-- ignore: an import needs the built x2cui package archive. -->
```x2c,ignore
ui.row (gap: 8) {
  int typed = ui.input("new-task", s.draft,
                       placeholder: "Add a task", width: fill);
  bool add = ui.button("Add", variant: primary, icon: plus,
                       disabled: s.draft.empty());
  if ((add || typed & CUI_SUBMITTED) && !s.draft.empty())
    s.tasks.push(Task.new(s.draft.take(), false));
}
```

## Lists and tables

`ui.each (T x in items, key: expression)` declares `x` as `foreach` does and
runs the block once per element. Each iteration pushes an ID derived from
`key:`. This lets a row keep its state when you filter or reorder the list.

Use `ui.item (row, selected: ...)` for an interactive row. The row has a
subtle background when selected or under the pointer. Press Tab to focus it
and Enter or Space to click it. The `RowState` variable `row` records
`hovered`, `pressed`, and `clicked` for the current frame.

<!-- ignore: an import needs the built x2cui package archive. -->
```x2c,ignore
ui.each (Message m in s.messages, key: m.id)
ui.item (row, selected: s.selected == m) {
  if (row.clicked) {
    s.selected = m;
    m.unread = false;
  }
  ui.column (gap: 3, width: fill, pad_y: 8) {
    ui.text(m.from, font: m.unread ? medium : body);
    ui.text(m.subject, size: 12, color: text_secondary);
  }
}
```

An item stacks its children on top of one another, so a row of several
components puts them in one `ui.column` or `ui.row`. Each arm of
`m.unread ? medium : body` is a short value for the `font` option.

Pass `ui.table` a Map literal of column titles and widths. Specify a width
in pixels or use `fill`, `fit`, or `grow(w)`. Use `right(w)` or `center(w)`
to align a column and `unsorted(w)` to disable sorting for it.
Use `descending_first(right(100))` to start a numeric column high to low.
To group rows, call `ui.table_group_row(open)`, draw the header cells and
show that group's data rows while `open` is true. `ui.table_reveal_row(i)`
keeps data row `i` visible in a scrolling table. Group headers do not count.

Pass `draggable: true` and `events: events` to `ui.tree_table` to capture
a drop in a `cui_tree_table_events` variable. When `events.drop_count` is
nonzero, `root = nodes.move(root, events)` applies it. Use the result before
building another tree. Place a `ui.tree_table_menu` after the tree block.

Start a row with `ui.table_row` and add cells with `ui.cell () { ... }` or
`ui.cell_text(text)`. When you click a sortable header, CUI writes the
column and direction into the `cui_table_sort` record you pass by pointer to
`sort:`. Your program sorts the rows.

<!-- ignore: an import needs the built x2cui package archive. -->
```x2c,ignore
ui.table ("orders", sort: &s.sort, selectable: true,
          columns: {"Order": 90, "Customer": fill, "Amount": right(110)})
ui.each (Order o in s.orders, key: o.id)
ui.table_row (row, selected: s.chosen == o) {
  if (row.clicked) s.chosen = o;
  ui.cell_text(o.id);
  ui.cell () ui.avatar(o.customer, size: 28);
  ui.cell_text(o.price);
}
```

`examples/orders.x` sorts by `s.sort.column` before drawing. The README
also describes the data grid, which draws only the rows on screen.

## Instruments

CUI supplies `ui.dot_chart`, `ui.event_track`, `ui.readout`, and
`ui.dot_display`. The Instruments gallery page shows all four. A dot
chart takes `DotSeries` records and a separate sample count; each record
borrows its sample array. Dot, line, and bar charts accept `annotations`
for vertical lines, thresholds, and labelled points. Use an option
literal for constant annotations or `ChartAnnotations` for changing data.

An event track edits a sorted `ArrayDbl` of times. The method reserves
room for additions and updates the array's length after CUI edits it.
Its result reports additions, removals, selection, and dragging. The
`hours` axis unit displays times of day, including values beyond 24.
See the package README for calls and ownership details.

## Live parameter editor

Call `ui.parameters` with an ID and a writable struct. The compiler generates
an inspector row for each field in declaration order. An edit updates the
struct in place. The call returns true if any visible row changed this frame.

<!-- ignore: an import needs the built x2cui package archive. -->
```x2c,ignore
typedef struct Controls { float speed; int shape; bool glow; cui_color tint; } Controls;

// Initialize once before the frame loop.
Controls p = {2, 0, true, {12, 180, 225, 255}};

// Inside the loop, after obtaining ui.
bool changed = ui.parameters("controls", p,
  speed: {label: "Speed", min: 0, max: 10, step: 0.1f, suffix: "px"},
  shape: {items: %("Ring" "Disk")}, tint: {visible: p.glow});
```

A plain `ui.parameters("controls", p)` uses the field names as labels.
Use distinct labels within an inspector. Drag a number or its label to
adjust it. Click a number to type. Use `items` on an `int` for a zero-based
choice. Other fields can be `int`, `float`, `bool` or `cui_color`.
The remaining options go to the corresponding property control.

Pass nested records separately with different IDs. Surround a call with a
conditional to hide a group. Keep a copy of the struct to restore a preset.
The application owns history and decides which changes restart a simulation.
For a narrow inspector, allow space or scrolling for labels above controls.

## Data the UI changes

Some components read an array of CUI's own records, such as a tab bar's
tabs or a chart's bands. Constant data is an Array literal of Map literals,
written where the component takes the array. The form lowers each field
as it lowers options and passes the count:

<!-- ignore: an import needs the built x2cui package archive. -->
```x2c,ignore
ui.tab_bar("tabs", [{icon: house, label: "Home"},
                    {icon: search, label: "Search"}], selected);
```

The literal becomes a `static const` C array, so every element must be a
constant. The form refuses a variable or a function call in an element.

`T.of(name: value ...)` builds one record of a CUI type with the same
short values: `cui_reaction.of(icon: heart, count: 4)` is a
`cui_reaction`.

Data a program keeps, and every array a component writes into, is a
collection. A collection packs CUI's records in one block that the
component reads and writes in place. `Reactions` holds `cui_reaction`
records:

<!-- ignore: an import needs the built x2cui package archive. -->
```x2c,ignore
static Reactions reactions = Reactions.of([
  {icon: thumbs_up, count: 12, active: true}, {icon: heart, count: 4}]);

static int collection(Ui ui) {
  ui.reactions("reactions", reactions);
  reactions[1].count += 1;
  reactions.push(cui_reaction.of(icon: rocket, count: 7));
  reactions.remove(0);
  int total = 0;
  foreach (cui_reaction *r in reactions) total += r.count;
  return total;
}
```

`c[i]` is a pointer to record `i`, so `c[i].count += 1` changes it in
place. `c.len()` counts the records; `push`, `insert`, and `remove` grow
or shrink the collection; and `foreach` visits a pointer to each record.
`c[i]` stays valid until the collection grows. Change a collection
between frames, or after the call that passes it. The README lists all
37 collections, from `Aspects` to `VizItems`.

A program declares a collection of its own record with two lines.
`$x2cui.collection(People, Person)` declares the type `People` and
`People.of`, and `$x2cui.records(Person, People)` declares the
operations. `$x2cui.record(Person)` adds `Person.of(name: value ...)`. A
field of a CUI type, such as `tone` here, takes the same short values as
a component's option:

<div class="reading-wide">

<!-- ignore: an import needs the built x2cui package archive. -->
```x2c,ignore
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

static void promote(void) {
  people.push(Person.of(name: "Aiko Tanaka", role: "Editor", tone: danger));
  people[0].role = "Founder";
  foreach (Person *p in people) printf("%s %s\n", p.name, p.role);
}
```

</div>

## Boards and editable links

The Board gallery page keeps the pan and zoom in a `cui_node_view`. It
stores a rectangle for each step and a `TextField` for each link label.
Keep them alive across frames. The board writes new positions and sizes
into the rectangles. Items outside the view can skip their content block.

<!-- ignore: this excerpt uses the gallery's persistent board model. -->
```x2c,ignore
ui.board ("plan", view, height: 420, snap: 8) {
  ui.board_item (1, draft, tone: info) { ui.text("Draft"); }
  ui.board_item (2, review, tone: success) { ui.text("Review"); }
  ui.board_link(1, 1, 2, label_edit: label, path: elbow, end_cap: arrow);
}
```

At the start of the board block, read creation, activation, deletion and
label changes before drawing the model. Keep IDs stable and remove links
to deleted items. Use `ui.board_menu ("plan", target)` after the board
block to show actions for the item, link or empty spot under the pointer.
See [the complete example](https://github.com/gwf/x2c/blob/dev/packages/x2cui/examples/gallery/board.x).

## Window titles and footer help

On macOS, `app.set_title_visible(false)` hides title text while keeping native
window controls, dragging, resizing, and title metadata. It returns true there
and false on unsupported platforms, including WebAssembly. The standard
native titlebar height remains unchanged. Existing applications keep their
default title display.

To display toolbar help in a footer, call `ui.set_tooltips_enabled(false)`
and draw `ui.hover_hint()` in a reserved status area. Repeating the call has
no further effect. It suppresses both standard and passive tooltip bubbles.
Help appears immediately and clears when you move the pointer away or start
an interaction.

You can query the hint before drawing the relevant control. The previous
frame's hint is valid only while the pointer stays over its anchor. When CUI
captures a new hint or a previously queried hint disappears, it requests a
follow-up frame and then returns to idle. Other applications keep the
default display and tooltip timing.

## Drawing without a window

`Offscreen` draws frames with CUI's software renderer into pixels and
writes them as a PNG file. It needs no display, so the package's tests
and examples use it to check a screen:

<!-- ignore: an import needs the built x2cui package archive. -->
```x2c,ignore
Offscreen screen = auto Offscreen.open(520, 640);
for (int frame = 0; frame < 3; frame++) {
  screen.begin();
  draw(screen.ui(), state);
  screen.end();
}
screen.write_png(argv[2]);
printf("%s: %d draw commands\n", argv[2], screen.commands());
```

Write the drawing as one function that takes a `Ui`, and call it from
both the window loop and the off-screen loop. The first frame measures,
and later frames settle layout and animations, so draw a few frames
before writing. `screen.commands()` is the number of draw commands in the
last frame. `write_png` raises `<io-fail>` when it cannot write.

A test can also drive input with CUI's own `ui.input_mouse_move`,
`ui.input_mouse_button`, and `ui.input_text` between frames.

## Examples

The examples are in `packages/x2cui/examples`. The `builds/` paths below
are relative to `packages/x2cui`. `make -C packages/x2cui run` draws the
to-do list, the mail list, the orders table, and every scene off screen:

- `todo.x` is a to-do list. It adds a task from a text field, filters
  the list, removes a task, confirms before clearing the finished tasks,
  and saves the list to a file after each change.
  `make -C packages/x2cui run-interactive` opens it in a window, and
  `builds/todo --shot IMAGE.png` draws three sample tasks.
- `mail.x` is a mail message list: `ui.each` over the messages of one
  folder that match a search, one `ui.item` row each, with a context
  menu. `builds/mail --shot IMAGE.png` draws the inbox.
- `orders.x` is a table of recent orders with a Map of columns, sorted
  by the header clicked. `builds/orders --shot IMAGE.png` draws it.
- `gallery.x` has 28 pages, with each page and its state in a file under
  `examples/gallery/`. It ports CUI's gallery and adds an Instruments
  page for dot charts, event tracks, readouts, and dot displays. Further pages
  cover creative controls, voice displays, loading patterns and boards.
  `make -C packages/x2cui run-gallery` opens it,
  `builds/gallery --page buttons` shows one page without the sidebar, and
  `builds/gallery --shots DIR` draws every page.
- `stress.x` animates as many moving circles or cards as its slider asks
  for and shows the frame rate. `make -C packages/x2cui run-stress` opens
  it. `builds/stress --frames N` times N frames off screen and prints the
  means.
- `scenes.x` is a check, not an application. It draws one small scene for
  each of CUI's 241 component entries, and `--check` fails when a component in
  CUI's header has no scene.

Run the gallery and stress test in your browser at the
[public showcase](https://x2c-lang.dev/demos/). Both use the same x2c source
as the native examples. The
[component gallery](https://x2c-lang.dev/demos/gallery/) shows each page
beside its source. The browser build needs Emscripten and x2c's browser runtime:

```sh
make wasm-runtime                 # at the repository root, once
make -C packages/x2cui web-serve  # then open http://127.0.0.1:4399/
```

`http://127.0.0.1:4399/?stress` opens the stress test. The program is
64-bit WebAssembly drawn with WebGL 2. The browser must support 64-bit
WebAssembly memory and JavaScript Promise Integration. The pinned revision
has been tested off screen under Node and interactively in headless Chromium;
see the package's `PROFILE.md` for verification details.

## Additional controls and input services

Use `ui.click_on_press (true) { ... }` for controls that should act on
press. Drag controls still act on release. `ui.focus_id(id)` requests
focus. `ui.command_palette_query()` reads the search text. A successful
`ui.json_view_selection(id, path, value)` copies the two Strings. The
selected root has an empty path. Decode PNG or JPEG bytes with
`ui.image_load_memory(bytes, width, height)` and release a nonzero result
with `ui.image_destroy(texture)`.

CUI also supplies creative sliders and palette tools, grouped
and floating toolbars, text formatting, canvas controls, selection actions,
voice waveforms and notes, and loading patterns. `ui.spinner` accepts style
options while preserving the default ring. `ui.skeleton_group`, `ui.veil`,
and `ui.toolbar_group` are block forms.

`ui.get_clipboard_text()` copies platform clipboard text into an owned
String; `ui.set_clipboard_text(text)` writes through the platform hook.
Without hooks, the getter returns an empty String and the setter does nothing.
`voice_resample(levels, columns)` returns an owned ArrayFloat of peak levels.

In the browser SDK, poll `App.microphone_status()` after opening SDL
capture. A quiet microphone reports `<active>`. Silent buffers can also
arrive while permission is `<pending>` or `<denied>`. Other failures
report `<unavail>`, as do native builds. A muted or ended track or an
interrupted audio context reports `<interrupt>`. Closing the device
returns the status to `<stopped>`. Close before retrying.

A custom canvas registers `ui.wheel_region(id, rect)` while painting and
consumes `ui.wheel_take(id, delta)` before it copies paint data. The region
uses a separate stable ID and previous-frame geometry. It captures both
axes; content-edge handoff to a parent is the custom component's decision.
Focused-component keyboard handling is described below. IME composition
remains outside that contract.

`app.fullscreen()` enters fullscreen and `app.restore()` returns to the
previous placement. A window manager may report `CUI_WINDOW_FULLSCREEN`
a few frames later. `app.frame_live(draw, user)` also registers a resize
callback for the duration of a frame step. Keep the ordinary frame loop.
Native title-bar controls and translucent backdrops depend on the platform.
Check `app.custom_title_bar()` and `app.backdrop()` after requesting them.

Use `app.set_sw_threads(n)` or `screen.set_threads(n)` to set the software
renderer thread count. `Offscreen` can reuse pixels between frames with
`screen.set_incremental(true)`. After `screen.end()`, use
`screen.last_damage(x, y, width, height)` to get the changed area in pixels.

## Focused-component keyboard handling

`ui.canvas_input(id, width, height, paint, user, user_size)` submits a custom
component that can receive focus and interpret keys without a text buffer.
Its key map can execute component commands, emit typed host requests, or
decline an event for the host to handle.

Use `ui.set_input_hook` to capture ordered events in an application-owned
queue. Events and committed text are borrowed during capture. Copy retained
text, unregister during replay, and unregister before releasing callback data.
Catch x2c Errors inside the raw capture callback and report them after
native event collection returns.

After beginning a frame and before submitting components, call
`ui.dispatch_input(&event, route, user)` for a captured key, committed-text,
or window-focus event. The synchronous callback receives `(Ui, user, event)`.
Route to the eligible component first, then the active host scope and permitted
application shortcuts. Return true when handled, including an intentionally
blocked operation, or false for CUI defaults. Unhandled Tab traverses focus.
The x2c wrapper raises callback Errors after returning safely from CUI.

During routing, use `ui.input_repeated()` to identify repeated key-down
events. `ui.key_down(key)` tells you whether the key is physically down.
`ui.key_action_down(key)` tells you whether holding it can trigger the
default action.

If a key-down event was consumed or the component was inactive, the held key
cannot trigger that action until you release it and press it again. CUI
still tracks releases and modifiers for consumed events. It handles
committed text separately from physical keys.

Retain the scoped ID from `ui.make_id(id)`. `ui.request_component_focus(id)`
resolves against a completed submission and admits only a participating,
enabled component. `ui.component_has_input(id)` checks focus, membership,
window activation, and overlay ownership at completed-submission boundaries.
Notify components when ownership changes after every completed submission,
including empty frames, so they can cancel local held-key and chord state.

The host owns any reconciliation needed after changing an already-submitted
dialog. CUI adds no queue or unconditional second pass. Existing built-in
controls retain their input path; this API does not add general widget event
bubbling or IME composition. `ui.draw_text_slanted` exposes styled drawing for
custom components without access to CUI's private vertex storage.

## Deferred close and quit

Use the optional `AppExit` class to keep drawing frames while your
application decides whether to close. Create it after `App.open` and release
it before the App.

For a host command, call `request(<close>)` or `request(<quit>)`. Read the
request's symbol and token with `pending(&request)`. Reading leaves the
request pending. Answer with the token and either `<accept>` or `<cancel>`.

Repeated requests count as one. A quit request replaces a pending close and
gets a fresh token. A response with a stale token returns false.

On Linux, AppExit keeps an intercepted window close pending until answered.
A loop without AppExit can use `app.set_intercept_close(true)`, read each
request once with `app.close_requested()` and call `app.quit()` to accept.

The macOS implementation forwards the existing native delegate and intercepts
ordinary close and AppKit quit. It supports one window per process with
CUI-owned delegates. A browser supports the same in-application decisions and
`set_unsaved(bool)` for its standard unload notification. The browser controls
that notification and does not permit an asynchronous custom save dialog on
unload. Node has no browser window to attach.

The host owns document state, the decision dialog, and saving. It can keep a
request pending across asynchronous saves and use `Ui.request_wakeup` while
completion is pending. Existing applications keep their lifecycle behavior
unless they attach AppExit. Raw CUI quit still ends the loop immediately.
The [package example](https://github.com/gwf/x2c/blob/main/packages/x2cui/README.md#deferred-close-and-quit)
shows construction, request handling, cleanup, and support reporting.

## The native API

Importing the package also makes CUI's C API available under its own
names, through the published header `src/cui-1.6.h`. `Ui` is CUI's
`cui_ctx *` and `App` is its `cui_app *`, so a raw CUI call and a method
form can act on the same object. `tests/test-raw-api.x` calls CUI's C
functions directly after `import "x2cui"`.

Use the native API for what has no x2c form:

- functions that fill a caller's buffer without a `cui_ctx`, such as
  `cui_terminal_init`, `cui_log_init`, and `cui_fs_list`;
- a comparison, flag test, or assignment on a CUI enum, which spells the
  constant, as in `status == CUI_STATUS_BUSY`;
- a custom renderer through `cui_renderer_iface`, and a custom platform
  layer.

## A UI a Lisp session holds

A `View` draws a tree that a Lisp session holds in one global. Lisp code
changes the running window by giving the global a new value:

<!-- ignore: the sample needs the x2cui package and a window -->
```x2c,ignore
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
     (button ((variant primary) (on-click bump)) "Add one")
     (text () (eval (ui-text "Clicked " clicks " times.")))))
```

Every node is `(component (options) arguments-and-children)`. An option
sets a field of the component's CUI record and is converted by the field's
C type. `(eval form)` is evaluated on every frame, `(bind name)` keeps the
value a component edits in a global, and `(on-click form)` runs after the
frame when the component reports its event. The package README lists the
components and the functions `ViewLisp.install` binds.

### Messages and cards

Use `(on-click (send save "draft"))` to send a message after the frame.
The View checks the component, then its enclosing blocks, for an
`(on save procedure)` handler. The nearest handler receives `"draft"`.
Inside the handler, `(ui-pass)` continues delivery outward and
`(ui-send 'done value)` queues a new message from the same node.
Use `(cards ((show details)) ...)` to draw the child with `(id details)`.
An event handler can select another child with `(go 'name)`.

### Edit a live View

From the root of an x2c checkout, run `make -C packages/x2cui run-lisp`.
This builds `packages/x2cui/examples/live.x` and draws the counter off screen.
The program clicks **Add one** twice, prints `Clicked 2 times.`, and saves
`packages/x2cui/builds/live.png`.

Run `packages/x2cui/builds/live` to open the same counter in a window.
Enter these forms in the terminal, one per line, to change the heading
and set the count to 40 while the window is open.

```lisp
(def ui (ui-replace ui 'title '(heading ((id title)) "Renamed" 2)))
(def clicks 40)
```

## Limits

- The package is experimental. Native builds are supported on macOS arm64
  and Linux arm64 and x86_64. The X11 window checks can run under Xvfb.
- There is no release bundle; build the package from a checkout.
- The browser build needs Memory64, JavaScript Promise Integration, and
  WebGL 2.
- CUI has no accessibility tree, no inline input-method composition, and
  limited bidirectional text support in the optional shaping build.
- A program draws from one thread. The package keeps one unlocked table,
  shared by every `Ui`, of the arrays it builds for Lists of Strings.
- Recheck the [local patches](https://github.com/gwf/x2c/blob/dev/packages/x2cui/PROFILE.md)
  when upgrading CUI.

In the browser, `ui.touch_count()` reports the number of active fingers.
Scan slots from zero to `CUI_TOUCH_MAX - 1` and use `ui.touch_down(i)`
before reading `ui.touch_pos(i)` in window points. Each finger keeps
its slot until it lifts, so the slots can have gaps. Slot zero also
drives the left mouse button. The app cancels touches when the page
hides or the window loses focus.

`AppMenu` adds native About and Edit menus, browser clipboard actions, and
context menus. Call `menu.presenting()` before handling a custom pointer
event under an open menu. See the
[package example](https://github.com/gwf/x2c/blob/dev/packages/x2cui/README.md#standard-application-menus).
On supported resizable Cocoa windows, `app.set_frameless(true)` removes the
title bar and returns whether the change succeeded. The experimental
[gpu/cui presenter](https://github.com/gwf/x2c/blob/dev/packages/gpu/cui/README.md)
draws CUI over a WebGPU scene from the same checkout.

## Where to go next

- [Packages](packages.md) covers building, installing, and importing
  packages.
