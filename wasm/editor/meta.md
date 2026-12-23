# Compile a project helper during browser translation

The browser can run user-defined x2c meta functions. The editor source
determines which helper the browser builds. The helper can call back
into the same x2c instance that is translating the program. The compiler,
helper and final program each have their own Memory64 instance.

## Try it

Use the [playground prerequisites](README.md#build-and-run). The build
uses the current checkout's helper and query sources.

```sh
d=$(mktemp -d /tmp/x2c-browser-meta.XXXXXXXX)
python3 -B wasm/compiler/build.py --meta "$d/site"
python3 -m http.server 0 --bind 127.0.0.1 --directory "$d/site"
```

Open the local address. Select [score.x](../examples/score.x).

1. Press **Translate**. The footer shows eight compiler queries. The
   four calls each ask about two types. The helper reuses answers within
   a call. You can inspect the generated C and header.
2. Press **Compile**. The browser uses that C and links the executable.
3. Press **Run**. Expect `1 128 128 128`. Press Run again to instantiate
   the same compiled module with fresh program state.
4. Change `typedef String Name;` to `typedef int Name;`. Press **Run All**.
   The compiler now reports that neither type is text. Expect `0 0 0 0`.

The query count measures requests that reach the compiler. An example
such as [fields.x](../../examples/magic/fields.x) can run a helper
with zero queries because x2c passes the type description as an argument.

## What happens during Translate

1. At page build time [meta.py](../compiler/meta.py) prepares private copies of the
   project builder and client. It keeps
   the original source layout for generated header guards. It precompiles
   the helper loop, query wrappers and [transport](../helpers/guest.c).
2. At translation time the browser worker loads the Wasm translator. The
   x2c compiler scans the source and checks
   the previous helper's manifest. When a build is necessary, x2c emits
   group C and headers and writes the normal dispatch table. The private
   builder records the source files for that table and defers compilation
   and linking. A group with a deferred error can leave partial C in the
   directory. Compile only the groups in the dispatch table.
3. On the first helper request [project.mjs](../helpers/project.mjs) uses the
   compiled module if x2c accepted the manifest. It loads the C tools
   only when a build is required. In that case,
   the [shared toolchain](engine.mjs) runs Clang and LLD synchronously
   after loading YoWASP. It links the project objects
   with the prepared loop, runtime and reactor startup object. The worker
   initializes the helper once for that translation.
4. [host.c](../helpers/host.c) copies framed calls and answers across the two
   memories. The [client](../helpers/bridge.x) handles queries and relays
   compiler errors. Returning from a meta function lets x2c continue
   translation. Each translation gets a fresh helper instance, even when
   the editor keeps the translator worker across edits.

The Translate time includes preparation, helper compilation and calls.
Compile and Link in the footer refer to the final program.

## Limits

Use trusted single-file examples. The page runs serial translation and
one helper per translation. The standalone playground loads x2c in a fresh
worker. The [full editor](README.md#build-and-run) can retain x2c across
edits to a console example without a helper or to an x2cui example
with a reusable helper. The program worker retains its own compiler resources.
Stop terminates workers.
There is no automatic native-style interruption of a spinning helper.
The playground does not implement project-wide caching, package builds
or native library dependencies. Native x2c and its helper are unchanged.
