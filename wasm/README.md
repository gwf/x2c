# WebAssembly in x2c

Choose where to compile the program.

- To build on your machine and serve a text program, use
  [x2c web build](terminal/README.md). The browser runs the compiled
  program in a terminal. The terminal and the browser compiler share the
  [Memory64 runtime builder](runtime/wasm_runtime.py).
- To compile edits in the browser, build the [editor](editor/README.md).
  The [compiler build](compiler/build.py) packages x2c, its runtime and
  the tools for compiling generated C. Browser workers translate, compile,
  link and run each program. [Project helpers](editor/meta.md) handle
  compile-time calls.
- To compile graphical programs from another project's page, use the
  [x2cui SDK](ui/README.md). No page here has the screen or export controls.
- To check that the Wasm compiler can regenerate x2c, run the optional
  [bootstrap checks](bootstrap/README.md).

## Build a browser project in another repository

A separate project can compile and run x2c programs in the browser. It
keeps a checkout of this repository at one commit, prepares stage zero
with `make build-safe` and uses these parts.

| Part | Use |
| --- | --- |
| `make browser-sdk SDK=DIR` | Writes the browser compiler, C toolchain and [x2cui SDK](ui/README.md) to `DIR`. It needs Emscripten, Node and npm. |
| `make -C packages/x2cui APP_DIR=DIR builds/web/NAME.js` | Builds `DIR/NAME.x` as a browser program in `packages/x2cui/builds/web/`. Run `make wasm-runtime` first. |
| [Home Screen packager](../tools/app-package/README.md) | `writeApp` in `package.mjs` and `workerScript` in `bundle.mjs` create installable pages. `writeApp` accepts a `dynamicManifest` option. |
| `examples/manifest.txt` and `examples/cbn/labels.json` | The order and short titles of the example programs. |
| `wasm/terminal/hello.x` and `packages/x2cui/examples/` | Programs that the project includes in its own catalog. |

Give a program its own C files or link options in a second makefile.
Set `WEB_NATIVE` to the objects and append options to `WASM_LINK` for
the target `builds/web/NAME.js`.

```sh
make -C packages/x2cui -f Makefile -f /path/to/app/build.mk \
  APP_DIR=/path/to/app builds/web/NAME.js
```

The program loaders give a program only the functions that they provide.
They refuse a module that imports any other name.

## Website gallery

The [website gallery](../site/scripts/playground-programs.mjs) precompiles
examples on the build machine. Use trusted programs and assets.
