# Building Interfaces with x2cui

For the full component forms, collections, and build profile, see the
[x2cui package README](https://github.com/gwf/x2c/blob/main/packages/x2cui/README.md).
This chapter belongs to [Advanced Topics](../library/advanced-topics.md).

The `x2cui` package draws windows and user interfaces from x2c. It is an
interface to [CUI](https://github.com/yappologistic/CUI) revision
`532c9c23fcbc` (after 1.4.0), a C99
immediate-mode UI library that draws its own components. A program
describes the whole screen with calls on every frame. CUI lays the screen
out, handles the mouse and keyboard, and draws it in a window or into
pixels. The entry unit is `packages/x2cui/src/x2cui.x`, and every public
name compiles to `x2cui__*`.

The package is experimental. The pinned revision builds and draws off screen
on macOS arm64 and Ubuntu 24.04 arm64, and under Node with WebAssembly. The Linux
windowed path remains untested.
The package has
no release bundle, so a program builds it from a checkout. A browser build
of the gallery also exists. CUI has no accessibility tree, no inline
input-method composition, and no bidirectional text, and a program draws
from one thread. [Limits](#limits) lists these with the other limits.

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

Do not wrap a frame in an `auto` region. A frame is where a program
changes its state, for example when a click adds a task. A region would
free those new objects when the frame ends. Drawing itself leaves nothing
to free.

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

Text that a component edits is a `TextField`, a buffer of fixed capacity
made by `TextField.new(96)`, or by `TextField.of("Maya", 96)` to start
with text. `field.text()` returns its text,
`field.take()` returns the text and clears the field, and `field.empty()`
tests it. `ui.input` returns flags. A flag test is not a component
option, so it spells the CUI constant:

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

`ui.each (T x in items, key: expression)` runs its block once for each
element and declares `x` as `foreach` does. Each pass pushes an id made
from `key:`, so a row keeps its state when the list is filtered or
reordered. `ui.item (row, selected: ...)` is an interactive row. It draws
a quiet fill when selected or hovered, Tab reaches it, and Enter or Space
clicks it. `row` is a `RowState` with `hovered`, `pressed`, and `clicked`
for this frame:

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

`ui.table` takes its columns as a Map literal of titles and widths. A width
is pixels, `fill`, `fit`, or `grow(w)`; `right(w)` and `center(w)` align
a column, and `unsorted(w)` keeps a column from sorting. `ui.table_row`
begins a row, and `ui.cell () { ... }` and `ui.cell_text(text)` are its
cells. Clicking a header writes the column and direction into the
`cui_table_sort` that `sort:` points to; the program sorts its own rows:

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

CUI 1.4 supplies `ui.dot_chart`, `ui.event_track`, `ui.readout`, and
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

## Window titles and footer help

On macOS, `app.set_title_visible(false)` hides title text while keeping native
window controls, dragging, resizing, and title metadata. It returns true there
and false on unsupported platforms, including WebAssembly. The standard
native titlebar height remains unchanged. Existing applications keep their
default title display.

To show toolbar help in a footer, call `ui.set_tooltips_enabled(false)` and
render `ui.hover_hint()` in a reserved status area. The display switch is
idempotent and suppresses both standard and passive tooltip bubbles. Help is
immediate and clears when the pointer leaves or starts an interaction. The
query can precede late widgets: previous-frame help remains valid only while
its anchor stays hovered. Newly captured help and disappearance of previously
queried help request a bounded follow-up frame, then return to idle.
The default display and tooltip timing remain unchanged for other applications.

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
- `gallery.x` has 27 pages, with each page and its state in a file under
  `examples/gallery/`. It ports CUI's gallery and adds an Instruments
  page for dot charts, event tracks, readouts, and dot displays. Further pages
  cover creative controls, voice displays, and loading patterns.
  `make -C packages/x2cui run-gallery` opens it,
  `builds/gallery --page buttons` shows one page without the sidebar, and
  `builds/gallery --shots DIR` draws every page.
- `stress.x` animates as many moving circles or cards as its slider asks
  for and shows the frame rate. `make -C packages/x2cui run-stress` opens
  it. `builds/stress --frames N` times N frames off screen and prints the
  means.
- `scenes.x` is a check, not an application. It draws one small scene for
  each of CUI's 232 component entries, and `--check` fails when a component in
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

The experimental revision adds creative sliders and palette tools, grouped
and floating toolbars, text formatting, canvas controls, selection actions,
voice waveforms and notes, and loading patterns. `ui.spinner` accepts style
options while preserving the default ring. `ui.skeleton_group`, `ui.veil`,
and `ui.toolbar_group` are block forms.

`ui.get_clipboard_text()` copies platform clipboard text into an owned
String; `ui.set_clipboard_text(text)` writes through the platform hook.
Without hooks, the getter returns an empty String and the setter does nothing.
`voice_resample(levels, columns)` returns an owned ArrayFloat of peak levels.

A custom canvas registers `ui.wheel_region(id, rect)` while painting and
consumes `ui.wheel_take(id, delta)` before it copies paint data. The region
uses a separate stable ID and previous-frame geometry. It captures both
axes; content-edge handoff to a parent is the custom component's decision.
Focused-component keyboard handling is described below. IME composition
remains outside that contract.

The native App methods include maximize, minimize, restore, window_state,
placement, set_position, and follow_system_theme. They retain CUI's platform
contracts; see the pinned raw header for placement support on each backend.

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

`ui.input_repeated()` describes repeated downs during routing. Physical held
state from `ui.key_down(key)` is distinct from default-action eligibility from
`ui.key_action_down(key)`. Consuming input never suppresses key-release or
modifier bookkeeping. Consumed and inactive downs cannot activate default held
behavior until release. Committed text remains separate from physical keys.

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

An optional `AppExit` class keeps one application's frame loop running while
its host decides whether to close. Construct it after `App.open` and release
it before the App. Use `request(<close>)` or `request(<quit>)` for host commands.
`pending(&request)` reads the request's symbol and token without consuming it.
Respond to that token with `<accept>` or `<cancel>`. Repeated requests coalesce,
and quit supersedes a pending close with a fresh token. Stale responses return
false.

The macOS implementation forwards the existing native delegate and intercepts
ordinary close and AppKit quit. It supports one window per process with
CUI-owned delegates. A browser supports the same in-application decisions and
`set_unsaved(bool)` for its standard unload notification. The browser controls
that notification and does not permit an asynchronous custom save dialog on
unload. Other native platforms and Node cannot attach AppExit in this version.

The host owns document state, the decision dialog, and saving. It can keep a
request pending across asynchronous saves and use `Ui.request_wakeup` while
completion is pending. Existing applications keep their lifecycle behavior
unless they attach AppExit. Raw CUI quit still ends the loop immediately.
The [package example](https://github.com/gwf/x2c/blob/main/packages/x2cui/README.md#deferred-close-and-quit)
shows construction, request handling, cleanup, and support reporting.

## The native API

Importing the package also makes CUI's C API available under its own
names, through the published header `src/cui-1.4.h`. `Ui` is CUI's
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
`packages/x2cui/examples/live.x` reads Lisp forms from the terminal while
its window runs.

### Messages and cards

Use `(on-click (send save "draft"))` to send a message after the frame.
The View checks the component, then its enclosing blocks, for an
`(on save procedure)` handler. The nearest handler receives `"draft"`.
Inside the handler, `(ui-pass)` continues delivery outward and
`(ui-send 'done value)` queues a new message from the same node.
Use `(cards ((show details)) ...)` to draw the child with `(id details)`.
An event handler can select another child with `(go 'name)`.

### Edit a live View

The [builder in x2c-ux](https://github.com/gwf/x2c-ux/tree/main/builder) edits the same Lisp tree
that a View loads. Select a component on the canvas, drag to reorder it
within the flow layout, or use the inspector to edit its options. Switch
to Run mode to exercise its handlers. Save the document and load it in
your application with `view.load(text)`.

In the x2c-ux `builder/` directory, run `make check` to exercise the editor off
screen. To use native handlers, build `make builds/builder-native`, then
run `builds/builder-native --handlers handlers.x FILE`. Public functions
in the loaded module are available by name to the document.

## Limits

- The package is experimental. Native builds are supported on macOS arm64
  and Linux arm64 and x86_64. On Linux the package passes its off-screen
  checks; the windowed path has not been tested there.
- There is no release bundle; build the package from a checkout.
- The browser build needs Memory64, JavaScript Promise Integration, and
  WebGL 2.
- CUI has no accessibility tree, no inline input-method composition, and
  no bidirectional text.
- A program draws from one thread. The package keeps one unlocked table,
  shared by every `Ui`, of the arrays it builds for Lists of Strings.
- The package applies nine CUI patches: `table-row-state`, `slanted-text`,
  `hover-help`, `edit-commands`, `cut-transfer`, `frameless-cocoa`,
  `web-clipboard`, `external-present`, and `web-opengl-es`.
  An upstream upgrade must revalidate them; `PROFILE.md` records the profile.

`AppMenu` adds native About and Edit menus, browser clipboard actions, and
context menus. Call `menu.presenting()` before handling a custom pointer
event under an open menu. See the
[package example](https://github.com/gwf/x2c/blob/main/packages/x2cui/README.md#standard-application-menus).
On supported resizable Cocoa windows, `app.set_frameless(true)` removes the
title bar and returns whether the change succeeded. The experimental
[gpu/cui presenter](https://github.com/gwf/x2c/blob/main/packages/gpu/cui/README.md)
draws CUI over a WebGPU scene from the same checkout.

## Where to go next

- [Packages](packages.md) covers building, installing, and importing
  packages.
