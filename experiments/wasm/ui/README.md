# Wave 8. Edit and run x2cui in the browser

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

[Wave 10](../wave10.md) supplies the compiled helper for the first run.
Look for **Packaged helper** in the footer. Press **Run** after changing
the heading or increment. The footer shows **Reused helper** when x2c
accepts the [saved helper](../wave9.md). **Run All** rebuilds the helper.

The selector also includes [orders](../../../packages/x2cui/examples/orders.x),
[mail](../../../packages/x2cui/examples/mail.x) and
[todo](../../../packages/x2cui/examples/todo.x). Try sorting a column,
selecting a message or adding a task. The app's filesystem lasts only
until its window closes.

## Build the local experiment

Use the [Wave 7 prerequisites](../wave7.md) and the
[x2cui web dependencies](../../../packages/x2cui/README.md). Use a
fresh stage zero. Run these commands at the repository root.

Use a fresh Git checkout with the site dependencies available. The SDK
and bootstrap scripts use `git ls-files`. A source archive alone will fail.
If the gallery reports that another compiler built `autodiff`, the package
build below uses the checkout's stage-zero compiler. Run the sequence in
a separate clone to leave existing package builds untouched.

The editor lists console examples from the precompiled program manifest.
Require precompilation so missing tools stop the build before Astro runs.

```sh
make -C packages/autodiff build
d=$(mktemp -d /tmp/x2c-ui.XXXXXXXX)
python3 -B experiments/wasm/browser/build.py --site "$d/assets"
node experiments/wasm/ui/package.mjs "$d/assets"
(cd site && PLAYGROUND_REQUIRED=1 node scripts/playground-programs.mjs compile) &&
(cd site && X2C_TRY_DIR="$d/assets" node_modules/.bin/astro build --outDir "$d/preview")
python3 -B -m http.server 0 --bind 127.0.0.1 --directory "$d/preview"
```

For the optional browser checks, run
`node site/tests/try-browser.mjs http://127.0.0.1:PORT/` with the printed
port. Omit the package command for the console editor and Lisp alone.
A normal site build omits the editor. The Wave 18 UI files occupy
8.73 MB of the 98.43 MB SDK. Selecting an example loads no compiler or SDK.

## What the browser builds

- [package.mjs](package.mjs) builds the web libraries and uses the stock
  counter to generate Emscripten's JavaScript bindings. It packages headers,
  x2cui sources, archives, the binding information and a separate
  `helper.gz` with the Wasm helper and its manifest. The reference
  executable stays in the temporary build directory and is discarded.
- The [translator](../browser/translate.mjs) mounts all eight x2cui units.
  The compiler selected helper groups 1, 2, 3 and 5 for the counter.
  Four other groups had deferred errors. The old browser adapter picked up
  their partial C files, including a reference to an undefined `TextField`.
  The [adapter](../browser/meta.py) now uses the same `h.built` list as
  the compiler's dispatch table. It keeps all generated headers.
- Clang and LLD run as Wasm in workers. The project helper uses Wasm
  exceptions. The [application](toolchain.mjs) uses Emscripten longjmp
  to match the shipped web library ABI. Only the edited application
  compiles against the UI archives. Rebuilding the libraries still
  requires the native toolchain.
- [display.mjs](display.mjs) runs each linked module in a fresh frame.
  Clang exports `main` or `__main_argc_argv` depending on the signature.
  Both receive zero command-line arguments. SDL embeds JavaScript calls
  at addresses that can move when a string changes. The host verifies
  the section bytes and adjusts those addresses by the difference
  between the two section bases. Different bindings require a new SDK.

## Browser observations on 2026-12-12

Chromium displayed all four applications. Editing the counter's heading,
button and handler gave 7 and 14 on successive clicks. Clicking once after
Restart gave 7. Two further builds printed strings of 64 and 1,024 bytes.
Both counters responded to input. Selecting a message marked it read.
Entering a task and pressing Enter added it to the list.

One local edited build took 6,912 ms to translate, 537 ms to compile,
104 ms to link and 14 ms to start the runtime. Restart took 19 ms.
These are individual measurements, excluding time to paint. The helper
made 3,561 queries. This initial build included compiling the helper.

Use trusted examples in a browser with Memory64, exception handling,
JSPI and WebGL 2. Compilation runs in workers. The UI shares the page
thread. A loop that never yields through `app.frame()` can prevent
**Stop** from responding. The reference and edited programs both log
an Emscripten main-loop timing error at startup. Input and rendering
worked in the tested programs. Other imports and arbitrary packages
remain untested.

## Earlier Node comparison

Wave 7 used a reduced x2cui interface and changed the heading to
"Edited in Wasm". The Node probe now loads all units. The resulting
2,243,821-byte program matched the earlier build byte for byte. The
probe compares the names and kinds of 400 imports and 29 exports.

Use the Wave 6 prerequisites and a fresh stage zero. Set `site` to the
absolute directory produced by the Wave 6 build with `--meta`. Run these
commands at the repository root. The observed tool versions were Node
26.12.1 and Emscripten 6.0.13. Use a browser with Memory64, JSPI and WebGL2.

```sh
out=$(mktemp -d /tmp/x2c-counter.XXXXXXXX)
make wasm-runtime
make -C packages/x2cui builds/web/counter.rsp
prefix=$(CC=emcc AR=emar python3 -B packages/tools/deps.py path packages/x2cui/dependency-wasm.json prefix)
lib=$(dirname "$(emcc -m64 --print-file-name=libc.a)")
(
  cd packages/x2cui
  tools/wasm-cc -O0 -g2 @builds/web/counter.rsp -o "$out/base.mjs" \
    -sALLOW_MEMORY_GROWTH=1 -sEXIT_RUNTIME=1 -sINITIAL_MEMORY=64MB \
    -sMAXIMUM_MEMORY=1GB -sSTACK_SIZE=8MB -sMODULARIZE=1 -sEXPORT_ES6=1 \
    -sENVIRONMENT=web -sJSPI -sASYNCIFY_IGNORE_INDIRECT=1 \
    -sMIN_WEBGL_VERSION=2 -sMAX_WEBGL_VERSION=2 -sGL_ENABLE_GET_PROC_ADDRESS=1
)
node experiments/wasm/ui/counter.mjs "$site" "$out" "$prefix" "$lib"
cp experiments/wasm/ui/index.html "$out/"
python3 -m http.server 0 --bind 127.0.0.1 --directory "$out"
```

Open `/?base` to see "A tiny counter". Open `/` for the edited program.
Click the button several times. The script also writes the changed x2c
source and its generated C to the temporary directory.
