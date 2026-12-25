# Edit and run x2cui in the browser

Open [x2c.build](https://x2c.build/) and select **Graphics / counter.x**.
Press **Run** and click **Add one**.
Change `clicks++` to `clicks += 7` and rename the button. Run again.
The filename menu lists the generated C and header.

The three starters are `hello.x`, `foreach.x` and `counter.x`. To run
[Orders](../../packages/x2cui/examples/orders.x), copy its source into
a new file. To try a project with three files, open the Board gallery
page and choose **Edit a copy in x2c.build**. The [planner](../../packages/x2cui/examples/planner/README.md)
uses one model for the board, groups and inspector. Press **Run** to start
it. Its preview filesystem lasts until the preview closes.

## Build the browser SDK

Use the [editor prerequisites](../editor/README.md#build-and-run), the
[x2cui web dependencies](../../packages/x2cui/README.md) and a fresh
stage zero in a Git checkout. The build scripts use `git ls-files`, so a
source archive alone will fail.

`make browser-sdk SDK=DIR` runs `wasm/compiler/build.py --site` and
[package.mjs](package.mjs). [The interface](../README.md) describes how a
page uses the result.

[export.mjs](export.mjs) and [web-app.mjs](web-app.mjs) create
[standalone applications](export.md) and [Home Screen apps](web-app.md).

## Embed the SDK

Copy `sdk.json` and each `assets[name].file` to the same relative path.
Version 1 lists the stored byte count and SHA-256 in base64. Serve the
files as stored. A gzip entry is a compressed file the loader inflates
itself. The loader uses the hash of each download in its URL and verifies
the bytes with Subresource Integrity. `revision` identifies the complete
asset map. `runtime` identifies the pair `ui/host.mjs` and
`ui/bindings.json`. Check both the runtime and the app digest before
running a shared build.

Set `globalThis.ideFrameWait` to a function returning a promise for the
requested delay in milliseconds to control scheduling in an embedded
window. A regular window uses a timer. To support Copy in a sandbox,
allow `clipboard-write` on the app frame. Copy needs a user action and
canvas focus. Listen for `x2cui-copy-error` on the canvas for failures.
Cut removes a selection only after a synchronous copy succeeds.

Import `scenes` and `componentProgram` from `ui/examples.mjs` for an
excerpt or a complete runnable program by scene name. See [inspection
and editing](inspection.md) for scoped parameters, tables and boards.

Run these checks from the repository root with a packaged SDK. Browser
checks use the site's Playwright installation and Chromium.

```sh
node wasm/ui/check-sdk.mjs DIR
node site/tests/ide-actions.mjs DIR
node site/tests/ide-instruments.mjs DIR
node site/tests/ide-picker.mjs DIR
node site/tests/ide-planner.mjs DIR
node site/tests/ide-clipboard.mjs DIR
node site/tests/ide-capture.mjs DIR
```

## What the browser builds

- [package.mjs](package.mjs) builds the web libraries and uses the stock
  counter to generate Emscripten's JavaScript bindings. It packages headers,
  x2cui sources, archives, the binding information and a separate
  `helper.gz` with the Wasm helper and its manifest. The reference
  executable stays in the temporary build directory and is discarded.
- The [translator](../editor/translate.mjs) mounts the x2cui units.
  The [adapter](../compiler/meta.py) compiles the groups selected for
  the dispatch table. It keeps all generated headers.
- Clang and LLD run as Wasm in workers. The project helper uses Wasm
  exceptions. The [application](toolchain.mjs) uses Emscripten longjmp
  to match the shipped web library ABI. Only the edited application
  compiles against the UI archives. Rebuilding the libraries still
  requires the native toolchain.
- [display.mjs](display.mjs) runs each linked module in a fresh frame.
  Clang exports `main` or `__main_argc_argv` depending on the signature.
  Both receive zero command-line arguments. At startup the host sets
  `X2C_TOUCH=1` if the browser reports touch support and leaves it unset
  otherwise. A touchscreen laptop reports touch even with a mouse attached.
  SDL embeds JavaScript calls
  at addresses that can move when a string changes. The host verifies
  the section bytes and adjusts those addresses by the difference
  between the two section bases. Different bindings require a new SDK.

## Optional keyboard handoff for embedded apps

The [CBN examples](../../examples/cbn/README.md) share toolbar, playback,
palette and footer code in [chrome.x](../../examples/cbn/chrome.x).
The SDK includes this source once in `ui/headers.gz`. The translator
mounts it at `examples/cbn/chrome.x` and `local/chrome.x`, and each CBN build compiles it with
the selected model. Installed builds run without the source file.

The linker exports
`x2c_embed_keys` only when the program defines it. This unsigned byte
records the keyboard state of the current frame. Bit 0 keeps Escape and
Tab in an open panel. Bit 1 identifies the last control before the
browser's size button. A zero value allows Escape to request restoration.
The host reads the byte directly without calling suspended Wasm code.

The IDE puts the size button in the CBN footer. For other graphical
apps, the browser reserves space below the canvas. F6 focuses the
button and the app retains control of Tab and Escape.
The page can request the same
behavior with `embed=1` and supplies a message port to the player origin.
Only focus and restore requests travel back on that port. The browser
sets `X2C_EMBED=1` in these contexts. A participating guest reserves a Tab stop
behind the button so that keyboard focus can leave the canvas.
A standalone launch needs no containing page or keyboard messages.

## Browser requirements

Use trusted examples in a browser with Memory64, exception handling,
JSPI and WebGL 2. Compilation runs in workers. The UI shares the page
thread. A loop that never yields through `app.frame()` can prevent
**Stop** from responding.

## Selected file metadata

Use `DevicePicker.new()` to request files or a directory. See the
[file size chart](../../packages/x2cui/examples/file-sizes.x) for
iteration over `DeviceFile` records. The picker reports names and logical
sizes. It never reads file contents.

The browser host supplies two imports to graphical programs that ask users to
select files. Device Lab uses the same
[file input](../../packages/x2cui/web/file-picker.mjs) directly from its browser
button handler. The IDE preview and player use the host bundled by this SDK.

```c
extern int x2c_device_pick(int mode);
extern int x2c_device_metadata(void *buffer, uint32_t capacity);
```

Mode 1 requests a folder and mode 2 requests files. A return of 1 starts a
selection. Call from the original button action so the host can open the
system picker directly. If user activation has expired by the time the
frame runs, the host offers a Choose button and Cancel.
A return of 0 means the request was rejected or another selection is active.
A return of -4 means the browser does not support folder selection. Use file
mode in that case.

Poll from the frame loop with a buffer of 4096 to 65536 bytes. A positive return
gives the number of bytes written. Zero means the result is pending. The final
result is -1 for completion, -2 for cancellation, or -3 for rejected metadata.
Each record has a little-endian 32-bit path length with bit 31 set when the
browser supplied only a filename, a little-endian 64-bit logical file size, and
the path as UTF-8 bytes. The path has no terminator. A folder selection lists
files and their relative paths. Empty directories do not appear in that list.
The host releases its file objects after completion, cancellation, or failure.
