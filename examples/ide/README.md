# x2c Playground

The [workspace](../ide.x) uses x2cui for the sidebar, source editor,
build log and output. Each file is a separate program. Filter by filename.
Enter selects the first match. Escape clears Filter. Back and Forward
revisit files even with the sidebar hidden. Switching files stops execution.

Use minus and plus beside Run to change the editor font size.
Click the number or press Cmd+0 or Ctrl+0 to restore 15 px.
The editor keeps the size across files until you reload the page.
The line and column appear at the right end of the bar below the editor.

Open the filename menu for Find, Replace, Go to line, line numbers, tab
width, layout reset and keyboard shortcuts. Find starts with a single-line
selection. Use Aa for case and ab for whole words. Enter and Shift+Enter
move through matches and keep Find active. Type to replace the query.
Go to line shows the valid range. Expand Find to replace one match at a time.
Undo reverses each replacement. Escape returns to the editor.

After Run translates the draft, the same menu lists the generated C and
header. These files are read-only. Opening them keeps the application
running. Run always uses the editable source. The IDE labels an older
translation when you change that source. In Problems, select a diagnostic
to jump to its matching source or generated file.

Drag a divider or click it and use the arrow keys to resize the panes.
Double-click the divider or press Home after selecting it to reset it.
Select Build to collapse or reopen the log. Hiding Output keeps the app
running. Run reveals Output again.

On narrow screens the sidebar opens as a file drawer. Portrait tablets
can stack Output below the editor. On phones, switch between Code, Output
and Build at the bottom of the screen. Run opens Output on success.
On phones an error in the current source returns to Code at the reported
position. Build shows the full diagnostics and generated C errors.
Short landscape windows start with Build collapsed.

Select a file and press Run. Run again without editing to reuse its module.
Cancel abandons the pending build or startup. Below 360 px, use the
cross in the Run position to cancel. The running app stays open.
Stop ends execution and any pending build. With the IDE focused, Cmd+Period
or Ctrl+Period also stops execution. Restore replaces the draft with its
original source. Drafts survive switching files until reload.

Run is always explicit. On a visible desktop the IDE can prepare the
translator for the initial graphical example after half a second. On
touch devices and browsers reporting at most 4 GB of memory it waits for
a graphical edit. Data saving and reported slow connections suppress
background preparation. The warm request contains no draft text.
Only Run starts the C toolchain. Restarting an unchanged executable
skips compilation.

Build shows the active phase. The log separates build time from guest
startup. If loading fails, use Retry after the connection recovers.

The browser [adapter](compiler.mjs) keeps the compiled module and compiler
workers outside the IDE's memory. A new launch clears the output. A failed
build leaves the previous output visible. Problems groups diagnostics by
file. Filter them by severity or text when space permits. Select Log to
read the compiler messages. Go to line jumps to the first diagnostic in
the current source. Generated C locations appear in both views and do
not move the source cursor.

## Graphical examples

With the optional [x2cui SDK](../../wasm/ui/README.md), the explorer opens
**The Computational Beauty of Nature** (CBN).
The [guide to all 39 programs](../cbn/README.md)
lists controls, model choices and the original C sources. Each example
is one editable program. Try any of these five first.

- [hp.x](../cbn/hp.x) shows the hodgepodge machine. Pause and step through
  generations, drag the speed slider or adjust the rule in Parameters.
  Use the lower-right button to expand or restore the app.
  With the canvas focused, press F6 to reach that button or Tab past
  Next palette. Enter and Space activate it. Escape closes a panel
  first. Press Escape again to restore the previous size.
- [lorenz.x](../cbn/lorenz.x) plots the Lorenz attractor. Drag to rotate
  the trajectory or select a plane or a time-delay plot.
- [mandel.x](../cbn/mandel.x) draws the Mandelbrot set. Tap or drag a box
  to zoom, use Back to retrace your steps or try Spiral for a close-up.
- [lsys.x](../cbn/lsys.x) draws twelve L-system presets. Open Parameters
  to edit the axiom and replacements. Reset restores the selected preset.
- [boids.x](../cbn/boids.x) shows a flock. Color indicates heading.
  Open Parameters to change the four steering weights as the birds fly.

The Graphics folder contains the x2cui samples. Without the SDK, the
explorer opens the console examples.

Use **Expand** to give the running program the workspace. **Restore size**
returns to the previous layout without restarting the program. Editing and
failed builds leave the app running. **Run changes** (Run on narrow screens)
replaces it only after the new program starts. Changes typed during the
build remain in the editor for the next run. Errors from an earlier draft
remain in the log without moving the caret.

When the source differs from the running app, Output offers **Stop** and
**Install running build** (Install previous on narrow screens). The transfer
always uses the displayed app. Undoing edits back to that version restores
the ordinary **Install** button. Graphical programs write text to the build log.

## Develop offline

Open the installed IDE online. The editor, compiler and examples download
automatically on first launch (about 50 MB). Wait for **Ready offline** in
that window. Safari and a Home Screen installation can have different
storage. The IDE only runs a program when you ask it to.

Select New app, tap the App name field and type or paste a name such as
`pocket`. Press Create or use the keyboard's Done key. Use
letters, digits and underscores starting with a letter. Run builds the
editable counter. The IDE autosaves named drafts on this device. Open
My apps in the sidebar to edit them. Run last build in the filename menu
opens the last successful build even if the draft has an error.

The IDE checks for updates when you open it online. Use **Offline** in
the sidebar or **Offline tools** in the filename menu to check again or
restore missing files. When you see **Update ready**, close all IDE
windows and reopen the IDE. Clearing or losing browser storage
can remove the tools, drafts and builds.

Run the optional Chromium check with
`node site/tests/ide-offline-browser.mjs http://127.0.0.1:8000/`. In a
phone-sized Home Screen window, it waits for **Ready offline**. Offline, it
creates and runs a new app, saves a broken edit and runs the last build.
It then fixes the draft, rebuilds it and checks the app's source link.

## Install from the Home Screen IDE

Run the app and tap **Install** while online. The IDE opens the player
directly. If your draft differs, check the warning and tap **Open app**.
If the browser blocks the window, use **Open app** or copy the link into
Safari. When offline, copy the link and open it in Safari once online.
Anyone with a source link can read the app's source or your example edits.

In Safari, tap **Share**, then **Add to Home Screen**. Leave **Open as
Web App** on and tap **Add**. Open the new icon online. Tap **Build and
open** only for source you trust. Wait for **Ready offline**. If you
started offline, reconnect and reopen the same icon.

Existing `/try/app/` links and icons retain the original player scope.
Both players load the same builds from `/try/app/` and tools from `/try/`.

## Embed Hodgepodge

Run the original Hodgepodge program. Use Install to copy its player URL
including the app and build parameters. Copy [expand.mjs](expand.mjs)
beside the embedding page. Give the slot at least 320 CSS pixels of
width and 240 CSS pixels of height. Replace the placeholder with the copied URL.

```html
<div id="hp" style="height: 520px"></div>
<script type="module">
  import {embedHodgepodge} from "./expand.mjs";
  embedHodgepodge(document.querySelector("#hp"), "PLAYER_URL");
</script>
```

The page owns the corner button. Expand fills the viewport within the
page. Restore returns the running frame to its original slot. The app
requires the browser features listed below. The page needs popover
support and permission to frame the player origin.

To serve a local copy, take the built site's matching `try/app/` directory
with its index, player, worker, bindings, host, icon, notices and
`hp.wasm.gz`. Preserve relative paths and the original build parameter.
Serve the gzip file as bytes without automatic decompression. Use HTTPS
or localhost. Check the original app before trying any source edits.
Edited links can require the full playground compiler.

## Build

Use a checkout with stage zero and the x2cui prerequisites. From the root,
build a native editing preview and render a frame without opening a window.

```sh
make -C packages/x2cui -f Makefile -f ../../examples/ide/build.mk builds/ide
packages/x2cui/builds/ide --shot /tmp/ide.png
```

Run the native preview from the repository root. Compilation and execution
are available in the browser. Build the [site](../../site/README.md) with
the Wasm runtime and `X2C_TRY_DIR` to install both editors. The IDE requires
Memory64, JSPI and WebGL 2. Use a current Chromium browser.

For a local site served at port 8000, run the optional checks with the site
Playwright dependency and Chromium installed.

```sh
node site/tests/ide-browser.mjs http://127.0.0.1:8000/
node site/tests/try-browser.mjs http://127.0.0.1:8000/
```

## Terminal input

Run **Terminal / hello.x**. When a console program reads stdin, type a
line below the output and press Enter or **Send**. An empty line sends
a newline. **EOF** closes stdin for the rest of the run. Stop also works
during a read. Run again for a fresh input stream.

Flush prompts before reading. The IDE sends UTF-8 lines and echoes them
locally. It does not support raw keyboard input or terminal control
operations such as termios and window-size queries.

## Install a running graphical app

Press **Install** in Output or open the filename menu in Code and choose
**Install**. Both use the running version. A failed or newer draft,
runtime memory and files do not travel with the link. On desktop you
can scan the QR code from a reachable HTTPS site. Follow the
[Home Screen steps](#install-from-the-home-screen-ide).

Unchanged examples use the published build. Named apps carry the full
source in the URL fragment. Edited examples carry a single replacement.
Neither sends source to an upload service. If the compressed payload
exceeds 900 bytes, continue running the app in the IDE. The player checks
the rebuilt Wasm against the running build's SHA-256 before launch.
This does not authenticate the author. Catalog or SDK changes can prevent
an old link from rebuilding. See the [internal file compatibility test](../../plans/try-install.md#previous-file-based-test-internal-only)
for older installations.

The player uses an isolated frame and a temporary filesystem. It caches
the verified program on this device. Wait for **Ready offline** on first
launch from the icon. If saving fails, tap **Retry** in the running app.
Clearing website data or browser eviction can remove the installation.
The SDK requires Memory64, JSPI and WebGL 2. Its generated bindings set
a Safari minimum of 27.3. Run the optional Chromium check with
`node site/tests/ide-host-browser.mjs http://127.0.0.1:8000/`. Check
installation on a physical iPhone separately.

## Limits

The editor uses C syntax colors. Each draft has room for 65,535 UTF-8
bytes. Graphical programs share the IDE browser thread. For IDE builds
only, Clang inserts checks in the application code. After about 50 ms of
continuous work, the program yields at a checkpoint so the browser can
process Stop, even inside a loop without `App.frame()`. The checks add
work to tight loops. They do not interrupt a call blocked inside a
prebuilt library or the browser. Long synchronous callbacks or startup
code where JSPI cannot suspend can fail with a suspension error.

Existing `/try/?example=...` URLs retain their original behavior.

## Agent collaboration with WebMCP

Open the IDE in a top-level secure context with a browser and client
that support WebMCP. On loopback, use the IDE's `/try/` URL. No x2c
agent server or credentials are required. The agent provider may receive
the source, output or screenshots you share.

### Set up once

1. For an MCP client that accepts `mcpServers`, merge the [x2c entry](mcp.json)
   into its configuration. Use Node with npx and Chrome 150 or later with
   WebMCP support. Restart the client if necessary. DevTools MCP can control
   the entire debugging browser. Use its dedicated persistent profile.
   Do not use `--isolated` for work you want to resume.
2. Give the agent this standing instruction. Replace `IDE_URL` with the
   full URL of your IDE build, including `/try/`.

   > For x2c apps, reuse the tab at IDE_URL or open it with Chrome DevTools MCP.
   > Discover the page tools with list_webmcp_tools and invoke them with
   > execute_webmcp_tool. If access is off, ask me to enable Agent access.
   > Never grant yourself access. Use the embedded language and UI guides.
   > Create a named app for new work or list and open an existing app to resume.
   > Use report_activity before extended work and when waiting or finished.
   > Use build_and_run with wait set to true. Check problems and outputCurrent.
   > Inspect and test the result. Leave the app open.

3. Ask for an app. In the Chrome window the agent opens, select **Agent
   access** then **Allow and remember**. This enables all 27 tools for
   connected agents on subsequent visits in this profile at this origin.
   Keep using the same scheme, host and port. Clearing site data can
   remove both the preference and local apps.

**Allow once** lasts for this visit. **Read only** exposes ten tools for
the selected source, diagnostics, output, status and help. **Stop sharing**
revokes the page tools and forgets saved access, including in other tabs
using the saved grant. Browser debugging access remains separate.
Unsupported browsers retain the ordinary IDE without the sharing control.

### Follow agent activity

The bottom bar shows the latest WebMCP action in both access modes.
The timer measures that action. Hover for the total sharing time.
Only active work pulses. The IDE tracks builds beyond the initial tool
call. Polling workspace_status keeps the existing message visible.

In collaboration mode an agent can send a short public update between
calls, for example `report_activity({text:"Checking savings totals", state:"working"})`.
Use `working`, `waiting`, `done` or `failed`. Keep text to 120 characters
and omit sensitive data. A report describes the agent's stated progress.
It does not establish that a test passed. After a minute without activity
the indicator becomes idle. Stop sharing clears the line.

### Start or resume an application

Use `list_apps` to get the loaded local names and current file and revision.
Pass that file and revision to `create_app` or `open_app` with a bare
`name`, for example `savings`. A new name starts with a letter and contains
up to 32 letters, digits or underscores. Names are stored in lowercase.
Creating a duplicate fails. Switching apps stops the previous run.
Reload to see apps created elsewhere after saving any pending work.
Always rediscover the tools and read the current revision after reopening.

Use `read_source` for a file and revision before `apply_edit`. Supply a
unique nonempty find string and its replacement. The IDE rejects stale
revisions. Reloading discards example edits. **My apps** autosaves local
drafts. The IDE checks the saved source before an agent edit and refuses
to proceed if the copy differs or recovery storage is unavailable.
**Restore draft** replaces the selected local source with its copy from
before the first applied agent edit in this tab. Rejected edits create
no recovery point. That copy survives reloads in
the tab and can predate subsequent manual edits. Review before restoring.

For a local draft, check both `applied` and `unsaved` in the edit result.
If both are true, the new source is in memory only. Ask the developer
to use **Retry** before reloading. Repeating the edit can apply it twice.

Only graphical builds requested through `build_and_run` include the
inspection bindings. Use that tool even if the developer already ran
the app. Stopping sharing leaves the running build in place. Use the
ordinary IDE Run command for a build without instrumentation, for
installation or to refresh the local last successful build.

### Repeat the two-session trial

Start with an empty dedicated profile and a closed browser. Give each
agent only the setup instruction above and its own request. Keep the
profile and IDE URL fixed. Do not pass the app name to the second agent.

1. Ask a fresh agent to build a compound interest calculator with an
   interactive savings chart. Grant **Allow and remember** once. Verify
   the calculated balance and chart after changing the interest rate.
2. Close the debugging browser and MCP client. Start a fresh agent.
   Ask it to open the compound interest calculator and compare two
   investment strategies. Check that it finds the saved source without
   another IDE grant, preserves the original calculation and tests both
   series. A second draft or a second grant fails the trial.

### Optional browser trial

Use an existing Playwright, Chromium, MCP JavaScript SDK and Chrome
DevTools MCP CLI with WebMCP support. Point `DEVTOOLS_MCP` at the CLI's
JavaScript entry point. Set `LAB_CHROMIUM` to override the Playwright
browser. From the repository root, with the built site served on loopback,
run the following commands. Set `TRY` to the absolute path of the built
site's `try` directory.

```sh
node site/tests/ide-frame.mjs
node site/tests/ide-bindings.mjs "$TRY"
node site/tests/ide-webmcp.mjs http://127.0.0.1:8000/ "$TRY/components.mjs"
```

The test uses a new headless profile and substitutes individual source
catalogs in the browser response. It checks permissions, builds a broken
console program, fixes it, and verifies output. It runs the component
tests and creates a temporary local app to exercise recovery. Append
one or more names such as `counter overlay local` for a focused run.
Use `activity` to check the live line, including a real minute of inactivity.
Use `offline` as the sole case to cache the full catalog, disconnect the
browser, reload through the service worker, build the initial graphical
example and test a local draft. This replaces the console and fixture
checks. Neither mode adds fixtures to the published catalog.

### Discover language and UI operations

Use `language_guide` and `ui_guide` first. Use `lookup` for short examples.
Call `list_components` with an empty query to browse the scene index or a
term such as `inspector` to narrow it. Pass a name to `describe_component`
or `component_example`. The IDE build extracts registered scenes from
`packages/x2cui/examples/scenes`. These are excerpts. Some use helpers
or data defined elsewhere in the scene file. The guides for `parameters`
and `canvas` include the declarations needed to get started.

For a compact API reference, call `describe_component` with a component
name such as `slider` or `Ui.line_chart`. Read `signature` for positional
arguments, `returns` for the result and `options` for the named fields.
Pass a writable variable directly for a reference (`&`). Append options
inside the parentheses, for example `ui.slider("Volume", volume, 0, 100,
step: 1)`. For supported collections the short signature infers the
element count. `explicitSignature` shows the pointer and count form.

The IDE packages the public method types and parameter names from its
Wasm compiler interfaces. Option fields, enum constants and documented
defaults come from the matching headers. This covers ordinary Ui, App
and TextField methods, common block forms and record collections. A
nested callback type or custom macro can lack a generated signature.
The reference describes available declarations, not platform support.

Use `lookup` with a type, method, record or topic. Try `Series`,
`TextField.empty`, `cui_series`, `cui_button_variant`, `struct`,
`lifetimes` or `save file persistence`. An empty query lists topics.
For an empty field, use `field.empty()` or `field.text().len() == 0`.

### Build and diagnose

Check `workspace_status.mode` before editing. The selected file determines
whether the IDE compiles a console or graphics program. If `waitingForInput`
is true, ask the developer to send a line, choose EOF or stop the program.

Pass `file` and `revision` to `build_and_run`. Add `wait: true` to receive
the status and problems when the build fails or the IDE launches the
program. The call does not wait for a running program to exit. The
default timeout is 30 seconds. Set `timeoutMs` from 1 through 45000 to
override it. A timeout leaves the build running. If `timedOut` is true
or you omit `wait`, poll `workspace_status` for the same attempt until
`building` is false. If the draft or attempt changes, read it again.

Use `diagnostics` for the current problems. A failed attempt reports
its stage. Errors without source locations can omit file, line and
column. Link errors can include `symbol`. For example, this Wasm SDK
cannot link a call to `mktime` requiring `_mktime_js`. Use `read_output`
for the full build log. An older app can keep running after a failed
build. Require `outputCurrent`
before using output and also check `running` before interacting with an app.
Pass its file and revision to the following tools.

| Tool | Result |
| --- | --- |
| `inspect_ui` | Nodes from the last completed frame, with parent IDs. Pass an optional `id` for a subtree. |
| `find_component` | Match an optional exact role, label or ID substring (`query`), action, or disabled state. |
| `read_component` | One unique ID and its immediate children. |
| `interact` | Send an advertised action with its typed value, if required. |
| `press_key` | Send one editing or navigation key to the focused guest canvas. |

Find the control again after a change in layout. Action IDs use CUI's scoped
identity or a parameter's inspector and member name. Structural nodes use
frame positions. A label change can change the ID of a label-based control.
Do not store these handles across rebuilds. Use distinct CUI identities
for repeated controls. The IDE rejects IDs that are ambiguous in the last
frame. If another control acquires the same ID during delivery, the first
control can already have acted. A delivered ambiguity error requires
inspection before any retry.

Use zero-based indexes for choices and pagination. Text replacement reports
a change to the app without submitting or emulating keystrokes. Password
inputs are omitted. A delivered press only confirms that the widget returned
activation. Check the next frame for the desired effect. A set reports the
observed node and whether the exact value survived. Numeric controls may
round it. A node can disappear after it is activated.

This experiment instruments selected component families in IDE builds.
Catalog discovery includes many components without a live adapter. Nodes
describe submitted controls, including rows outside scroll viewports.
They do not expose the contents of arbitrary painted canvases. The optional
[example checks](../../site/tests/ide-components.mjs) cover five existing
apps through an injected WebMCP client in disposable sessions.

### Edit, submit and scroll

- For `money_input`, pass a nonnegative number in currency units, such as
  `12.34`. Check `decimals`. While `focused` is true, CUI owns a separate
  draft. Move focus to another field and reread the amount before editing.
- For `input` and `search`, use `set_value` followed by `submit` without a
  value. The app receives `CUI_SUBMITTED` once. Check the app's response.
  Multiline text fields support editing without this submission action.
- To test keyboard handling, call `interact` with `focus` on a visible text
  field. The IDE checks the hover target, clicks and verifies focus.
  Use `press_key` for Enter, Tab, Escape, Backspace or an arrow key.
  The tool refuses to send keys when the IDE owns focus.
- Use `scroll_to` with a nonnegative vertical offset in logical points
  on a scroll area with an explicit ID. Zero returns to the top.
  CUI animates and clamps the movement. Check `app_screenshot` or a
  button's position in `inspect_app`. Delivery does not report the final
  offset. Offscreen rows can still appear in `inspect_ui`.
- `press_button` activates a unique enabled button by label or icon
  tooltip, even offscreen. To test pointer behavior, use `drag_app`
  with start and end coordinates in `app_screenshot` pixels.
  Equal endpoints click. Key and pointer dispatch only confirm that a
  frame advanced. Check the app before retrying.

The optional [input test](../../site/tests/ide-input.mjs) checks app
counters and submitted text, browser keyboard focus, rejected edits and
scroll movement. Run the WebMCP test with the case name `input`.

### Inspect and change live parameters

With agent editing enabled, call `build_and_run` on the current draft.
Pass the current file and revision to `inspect_parameters`. The result
contains the build attempt, frame number and visible inspector rows from
the last completed frame. Hidden controls are absent. Each row carries
its inspector ID, field key, display label, type, value and disabled state. Numeric rows
also report explicit limits, step and unit suffix when provided.

Use `set_parameter` with the same file and revision, the exact inspector
ID and field key, and a typed value. For example, to change Particle Studio's
particle count, pass `inspector: "settings"`, `field: "stars"` and
`value: 870`. Use numbers for floats and integers, a Boolean for a switch,
a zero-based integer index into `items` for choices and a `#RRGGBBAA`
string for color. Step describes the drag increment. Floats round to
the app's 32-bit representation.

Only a unique, enabled row can accept an edit. The IDE applies it during
the next matching property call. The editor reports a change to the app
when the value differs. For a changed value the tool waits for another
completed frame and returns the observed row and previous value. If the
app removes the row, overrides the edit or stops rendering, inspect the
state again before retrying. No guest address leaves the running app.

These tools cover the five property kinds emitted by `ui.parameters`.
For these rows, `field` is the exact struct member name and `keySource`
is `"struct"`. Changing a display label preserves the address. Renaming
a member or changing the inspector ID changes the address. After rebuilding,
use the new draft revision even when the address stays the same.

Hand-written inspector rows have no struct member metadata. Their `field`
defaults to the label and `keySource` is `"label"`.
They do not inspect arbitrary variables or emulate typing and dragging.

### Generated WebMCP component bindings

When packaging the IDE SDK, `packages/x2cui/tools/gen-webmcp.mjs` runs
a second pass over the normalized declarations in `builds/x2cui.c` of
the x2cui package. The file includes calls made inside non-inline methods.
The generator reads the block lists in `x2cui-generate.x` and option
fields from CUI. The SDK stamp includes the resulting wrappers. Only a
graphical agent build links them.

The signature determines how to read and write a value. The generated
wrapper passes the type with the role, so a new ordinary float slider
requires no role entry in the browser. Explicit rules distinguish clicks,
open blocks, change flags, page bounds and special rows. The host still
owns frame snapshots, permission checks, inspector state and field keys.
Review the generated modes when changing compiler output or CUI contracts.

An observed role may report only its presence. Use the returned actions
to decide what the agent can do. A custom canvas needs application
semantics to expose shapes. Editors, charts and multi-value controls
need adapters for selections, commands, constraints and event results.
A delivered press alone does not establish its effect.

Run `node site/tests/ide-bindings.mjs PATH_TO_TRY` after packaging.
For browser checks, use `site/tests/ide-components.mjs` with the five
examples. In a separate disposable example build the source returned by
`sceneSource(components)` in `site/tests/ide-scenes.mjs`. Pass the WebMCP
executor, current file and revision object, and initial `inspect_ui`
result to `checkScenes`.

### Shared component actions

Use the actions advertised by each live node. The shared adapters use
the same revision, authorization and frame checks as scalar controls.
Read the component again after a change. A widget can normalize a value
before the next frame, so delivery and exact retention are separate.

- Collections use `set_value` with a sorted array of unique zero-based
  indices into `items`. An exclusive toggle group requires one index.
- Structured values use one `set_value` for the entire value. Ranges take
  ordered endpoints. Vectors take the displayed number of components.
  Times take a 24-hour pair of hours and minutes aligned to `minuteStep`.
  Use YYYY-MM-DD for a date, an ordered pair of dates for a date range
  and #RRGGBBAA for a color. A zero date denotes an unset value on read.
- Text editors accept a complete UTF-8 string within `maxBytes`.
  The code editor also accepts `select` with [anchor, cursor] byte offsets
  and `replace_selection` with a string. Both offsets must be character
  boundaries. A composer edit changes only the draft.

Run `checkAdapters` in `site/tests/ide-adapters.mjs` against a fresh build
of `site/tests/ide-adapters.x` with the same arguments as `checkScenes`.
The fixture uses ordinary x2cui calls. It checks rendered control state,
including rejected edits and read-only text. It does not exercise
application-specific side effects or editor undo history.

### Trees and grids

Use `inspect_ui` to discover branches and the current grid window.
Use `read_component` to inspect immediate children. Only use the actions
on the current node. The app does not need to register WebMCP tools.

- Set a branch to true or false with `set_value`. Press a leaf to report
  a click through `tree_clicked`. The app owns the selected appearance.
- A `tree_row` has its model index and parent index. Loaded branches can
  expand and collapse. `set_selected` changes one selection flag. A press
  returns activation through the tree table's end event. When a parent
  is outside the emitted range, use `parentRow` for the model link.
- A `data_grid` reports column titles, row count and the submitted interval
  from `first` through `lastExclusive - 1`. Set the cursor index when the
  app supplies one. A sortable `grid_column` accepts true for descending
  and false for ascending. The app must apply the requested order.
- Press a `grid_row` to report a click. Set its Boolean value when a
  selection array exists. Row selection follows array positions.
- A `grid_edit` accepts a UTF-8 string up to `maxBytes`. Both direct
  editable cells and editors inside custom cells report a commit to the
  app. Plain text cells remain read-only.

Grid IDs identify locations in a view. A sort direction or column change
invalidates data row and cell IDs. Reinspect after any sort, filter,
scroll or data change. An app can replace a record at the same position
without exposing a unique record key. The bridge cannot detect all such
replacements. Only submitted rows can be inspected. Expansion of unloaded
tree-table branches and synthetic drag gestures are outside this adapter.
The IDE tracks up to 16 simultaneously nested grid scopes.

For a disposable test, run `checkGrid` in `site/tests/ide-grid.mjs`
against a fresh build of `site/tests/ide-grid.x`. Pass the WebMCP executor
and the current file and revision object. The fixture reports clicks,
activation, selection changes and edit commits through ordinary labels.

### Chart data and chart events

Open a disposable build of `site/tests/ide-charts.x`. Use `find_component`
with a chart role, then `read_component` with its ID. The node's `data`
contains input data for the current frame. It can include axis labels,
series, items, OHLC candles, scatter points, or Sankey nodes and links.
The bridge copies up to 16 series and 64 samples per series, or 64
individual items. Check `data.truncated` and the reported counts. There
is no paging. A preview describes input data, including values that the
chart can clip, combine or sort. It does not verify pixel placement.

- Use `interact` with `action: "activate"` only where advertised. The
  value is the zero-based input mark index below `markCount`. Heatmaps
  use row-major order. Calendar indices count days from the start date.
  Sankey links follow the nodes, so the first link has index `nodeCount`.
  An activation returns the index to application code. Treemaps with
  an app-owned selection also toggle that index. Reread application
  state to verify the effect.
- Use `set_value` with a fraction from 0 through 1 to seek a waveform.
  Histogram sliders take two ordered bounds. Time histograms take a
  pair of Unix times in seconds inside the displayed extent.
  A histogram thumb can round through a normalized float position.
  Read the returned value. An identical request can return unchanged
  even when the original request did not round-trip exactly.
- Other plots expose data only. Hover, crosshairs, native tooltips,
  zoom and arbitrary canvas content are outside the chart adapter.

Run `checkCharts` from `site/tests/ide-charts.mjs` with the WebMCP
executor, current target and first snapshot. It checks input values,
app event labels, invalid actions, read-only roles and repeated edits.

### Curves, gradients and timelines

Use `inspect_ui` or `find_component`, then `read_component` with the
current ID. Read `records` and the advertised actions before editing.
Indexes start at zero. Reread after edits because insertion, deletion
and sorting can change indexes. Lists above 128 records expose only a
preview. The timeline reports at most 128 tracks.

Use `interact` with the following values for `edit`. Omit the index for
`insert`. Pass only the index for `remove`. Standalone curves and
gradients must keep at least two records.

- Curves and timeline keys take `[index,x,y,mode?,inDx?,inDy?,outDx?,outDy?]`.
  Modes are smooth, free, linear and step. Supply all four relative
  handle coordinates together for free mode. Keys cannot cross neighbors.
- Gradient stops take `[index,x,"#RRGGBBAA"]` with x from 0 to 1.
  Events take `[index,time]` on the reported time step. Stops and events
  can change order. Choose an unoccupied position.
- Where the app stores selection, use `set_selected` with the index
  for standalone editors or `[index,1]` and `[index,0]` for timeline
  keys and clips.

On the timeline, `set_value` seeks in seconds. Use `set_range` with
`[start,end]` when the app supplies range storage. A `press` reports a
play toggle request. Check app feedback separately for actual playback.

Track actions take booleans. Use `set_muted` and `set_locked` where
enabled. Locks apply to the individual track. Locking a group leaves
child tracks editable. Use `set_collapsed` on groups. Collapsing a group
hides its children and invalidates their action targets.

Use `move_clip` with `[index,start]` to preserve duration. Use `trim_clip`
with `[index,start,end]` to adjust the interval and media offset. Clips
cannot overlap. The API supports removal but exposes no insertion
capacity for clips. A separate `timeline_item` exposes read-only
`data.time` and `data.description`.

Run `checkMotion` from `site/tests/ide-motion.mjs` against a fresh build
of `site/tests/ide-motion.x` with the WebMCP executor, current target and
first snapshot. The test checks semantic edits and app event labels.
Pointer gestures, zoom and rendering need separate checks.

### Node editors and custom canvases

Use `inspect_ui` for the full graph. A `node_editor` groups nodes and
links. Each node contains its pins and any ordinary controls under
`node_content`. Use the exact WebMCP ID as the interaction target.
Use the application's numeric IDs in event values. A node keeps its
WebMCP ID when its title or position changes.

- Set a node's `value` with `set_value [x,y]` in canvas points.
  Selection on cards and wires is read-only.
- Set the editor or `canvas_controls` view with
  `set_value [panX,panY,zoom]`. Each component reports its own zoom
  bounds. If they share storage, the editor can clamp a value that
  the controls accepted. Check `retained` and reread both views.
- Read each pin's `pinId`, `pinType` and `connected`. The snapshot
  derives connectivity from this frame's links, each with a `linkId`,
  `from` output and `to` input. CUI's pin return values inside app
  code use the previous frame.
- On the editor, use `connect [outputPinId,inputPinId]` across different
  nodes. Positive types must match. Use `disconnect linkId` to free an
  occupied input. Disconnect all attached wires before `delete_node nodeId`.
  These actions require the app to poll the corresponding CUI events
  inside the editor after submitting the graph. Delivery means the poll
  returned an event. The next graph shows whether the app accepted it.
  There is no general node creation event.
- A custom `canvas` exposes its width and height in points. Send
  `click_at [x,y]` relative to the upper left. Zero is valid on both axes.
  The right and bottom edges are excluded. This sets the local mouse,
  hovered and clicked fields for one call. It does not simulate a drag,
  change focus, inspect paint data or identify painted objects. Verify
  the effect through app feedback. A canvas may ignore clicks.

Run `checkGraph` in `site/tests/ide-graph.mjs` with a WebMCP executor,
target and first snapshot from a fresh build of `site/tests/ide-graph.x`.
The Patch bay app accepts wires 10 to 20 and 21 to 30. It counts but
declines a compatible clock connection from 11 to 31. The pad reports
accepted clicks in a label. The test checks that readback independently
of WebMCP delivery.

### Confirmation buttons

For `confirm_button`, inspect the label, confirmLabel and intended effect
before invoking `confirm`. Each request sends one pointer click on the
visible control. CUI still handles arming, expiration and cancellation.
A click can confirm an already armed button. Check the application after
each click. The dispatch result alone cannot establish confirmation.

### Menus, popovers, dialogs and sheets

Use `open` on an enabled `menu`, `user_menu`, `context_menu` or
`menu_bar_menu`. Read the open subtree. A `menu_item` reports checked,
danger, disabled and shortcut information. Use `press` to choose it.
Selection closes popups as CUI does. Reread the app's state to check the
effect. Use `dismiss` to close without choosing.

Use the application's trigger to show a popover, dialog or sheet. A
`confirm_popover` reports its title, description, labels and danger flag.
Only `confirm` returns approval. Use `cancel` to decline. Neither action
takes a value. For other layers use `dismiss` where advertised. A
persistent dialog without a close button needs an in-dialog action.

Only the last opened layer in the semantic tree accepts interactions.
Opening a nested popover disables the containing dialog's other actions
until the popover closes. Closing animation frames omit departing content.
For layer actions, `retained` describes the observed open or closed state.
It cannot establish that a business operation succeeded.

The IDE wrappers use the pinned CUI popup operations and trigger ID salts
from cui_overlay.c, cui_actions.c and cui_chrome.c. Recheck these when
updating CUI. Menu bars track their own current menu. For those triggers
the host checks the current hover at the trigger center before dispatching
a pointer press and verifying the requested menu opened. The trigger must
be visible. Context menus open at their anchor without a right-click.

Run `checkOverlay` in `site/tests/ide-overlay.mjs` with the WebMCP
executor, target and first snapshot of `site/tests/ide-overlay.x`.
Review desk uses local counters for all decisions. Its Apply button
closes Details after leaving the popover block so the close call resolves
the original ID.
