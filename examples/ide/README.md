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
