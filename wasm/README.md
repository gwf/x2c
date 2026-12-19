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
- To edit graphical programs and export an offline application, add the
  [x2cui SDK](ui/README.md) to the editor.
- To check that the Wasm compiler can regenerate x2c, run the optional
  [bootstrap checks](bootstrap/README.md).

The [website gallery](../site/scripts/playground-programs.mjs) precompiles
examples on the build machine. Adding the editor to the site is optional.
The editor uses the compiler in [src](../src/) and runtime in [lib](../lib/).
Use trusted programs and assets.
