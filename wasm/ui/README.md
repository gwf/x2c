# Edit and run x2cui in the browser

Open `/try/?example=x2cui/counter`. Press **Run** and click **Add one**.
Change `clicks++` to `clicks += 7` and rename the button. Run again.
Switch between **App**, **Output**, **Generated C** and **Header** while
the program runs. **Restart** creates a new window from the cached module.
**Stop**, editing the source or changing examples closes the window.

After **Compile** or **Run**, click **Export Application** below the
output pane to save the current build. See [standalone applications](export.md)
for offline use and the optional conversion for macOS WebKit.
Use **Export Web App** for [Home Screen installation](web-app.md),
offline startup from a URL and saved files. Try **x2cui/pocket-counter.x**.

The SDK supplies the compiled helper for the first run.
Look for **Packaged helper** in the footer. Press **Run** after changing
the heading or increment. The footer shows **Reused helper** when x2c
accepts the [saved helper](../editor/meta.md). **Run All** rebuilds the helper.

The selector also includes [orders](../../packages/x2cui/examples/orders.x),
[mail](../../packages/x2cui/examples/mail.x) and
[todo](../../packages/x2cui/examples/todo.x). Try sorting a column,
selecting a message or adding a task. The app's filesystem lasts only
until its window closes.

## Build the UI editor

Use the [editor prerequisites](../editor/README.md#build-and-run) and the
[x2cui web dependencies](../../packages/x2cui/README.md). Use a
fresh stage zero. Run these commands at the repository root.

Use a fresh Git checkout with the site dependencies available. The SDK
and bootstrap scripts use `git ls-files`. A source archive alone will fail.
If the gallery reports that another compiler built `autodiff`, the package
build below uses the checkout's stage-zero compiler. Run the sequence in
a separate clone to leave existing package builds untouched.

The editor lists console examples from the precompiled program manifest.
Require precompilation so missing tools stop the build before Astro runs.

```sh
npm ci --prefix site
make -C packages/autodiff build
d=$(mktemp -d /tmp/x2c-ui.XXXXXXXX)
python3 -B wasm/compiler/build.py --site "$d/assets"
node wasm/ui/package.mjs "$d/assets"
(cd site && PLAYGROUND_REQUIRED=1 node scripts/playground-programs.mjs compile) &&
(cd site && X2C_TRY_DIR="$d/assets" node_modules/.bin/astro build --outDir "$d/preview")
python3 -B -m http.server 0 --bind 127.0.0.1 --directory "$d/preview"
```

For the optional browser checks, run
`node site/tests/try-browser.mjs http://127.0.0.1:PORT/` with the printed
port. For the console editor and Lisp alone, follow the
[console build](../editor/README.md#build-the-site-editor).
A normal site build omits the editor. Selecting an example loads no compiler or SDK.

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
mounts it at `examples/cbn/chrome.x` and each CBN build compiles it with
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
The [page adapter](../../examples/ide/expand.mjs) requests the same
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
