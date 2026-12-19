# x2c Playground

The [workspace](../ide.x) uses x2cui for the explorer, tabs, source editor,
splitters, build log and output. Each file is a separate console program.
Select a file and press Run. Run again without editing to reuse its module.
Stop cancels a build or terminates execution. Restore replaces the selected
draft with its original source. Drafts survive switching files until reload.

The browser [adapter](compiler.mjs) keeps the compiled module and compiler
workers outside the IDE's memory. A new launch clears the output. A failed
build leaves the previous output visible. Use the build panel to jump to
an x2c source error. Generated C locations stay in the log.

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

## Limits

The editor uses C syntax colors. Each draft has room for 65,535 UTF-8
bytes. The output terminal displays stdout and has no interactive input.
Open the classic editor for the full catalog, Lisp, generated C, graphical
apps and exports. An existing `/try/?example=...` link opens that editor.
