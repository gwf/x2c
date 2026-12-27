# Run x2c programs in a browser

The playground translates one x2c source file, compiles the generated C,
links a Memory64 executable and runs it. All four steps run in browser
workers. The loopback HTTP server serves static files. Edits, generated
files and program output stay in the browser.

Try `examples/magic/runtime.x` in the example menu. The program binds the
typed x2c function `seats_left` to Lisp. Two Lisp policies use the same
function to decide how many guests to admit. Change the free plan's seat
count from 2 to 5 and update the assertion to expect 5. Press Run. The
output changes from `together: 0; split: 2` to `together: 0; split: 5`.

## Build and run

Run these commands from the root of a Git checkout. The build uses
`git ls-files`. Install Python 3, Emscripten with `emcc` and `emar`, npm
and tar. Use a browser with Memory64, modern Wasm exceptions, module
workers and gzip decompression.

For a standalone playground with user-defined meta functions, follow
[the project helper instructions](meta.md) after preparing stage zero.
For another project's page, build the [browser SDK](../README.md).

```sh
mkdir -p debug
make build-safe >debug/bootstrap.log 2>&1
```

## Build the standalone playground

```sh
d=$(mktemp -d /tmp/x2c-playground.XXXXXXXX)
python3 -B wasm/compiler/build.py --playground "$d/site"
python3 -m http.server 0 --bind 127.0.0.1 --directory "$d/site"
```

Open the HTTP address that Python prints. Keep the server running for
page reloads and worker restarts. Selecting or resetting an example
loads its source and waits for your next action.

- **Translate** generates the C and header. Inspect either with the tabs.
- **Compile** uses the current C, translating first if necessary. It
  compiles and links a Wasm module and stops before execution.
- **Run** or Command/Ctrl+Enter executes the current module in a fresh
  instance. It builds any missing stages first.
- **Run All** always translates, compiles, links and runs from scratch.
  In the [meta playground](meta.md) this also forces a
  [new build of the project helper](meta.md) when one is needed.
- **Stop** terminates the workers. **Reset** restores the selected
  example. Edits survive switching examples until the page reloads.

The footer shows elapsed time for each step performed by the last
action. Compile includes any time still needed to load the toolchain
after translation. Link includes
preparing the WebAssembly module. Run includes instantiation and delivery
of output. Editing, switching or resetting the example clears both the
translation and executable in the editor. If the next Run generates
identical C and headers, the worker can reuse the executable. Compile
and Run All always request a fresh link. Reset also drops the cached helper.

To build the smaller translator without npm, omit
`--playground` and supply an HTML filename instead of a directory.

```sh
python3 -B wasm/compiler/build.py "$d/translator.html"
```

## Check SDK packaging

The IDE at [x2c.build](https://x2c.build/) uses the same workers. The site
no longer serves the original editor. To check SDK packaging with an empty
Emscripten cache, prepare stage zero and run
`python3 -B wasm/compiler/check-cold-site.py`.

The [execution worker](execute.mjs) can also keep a Lisp program running
between expressions. No current page offers that session.

## Build a workspace in the SDK

Pass `files` alongside the translator's `input` and `source`. Use a map
from workspace paths to source text. Include the entry, its project files
and the shared library only when that app uses it. For example,

```js
const input = 'local/Sketch/main.x';
const files = {
  [input]: '#include "lib/colors.x"\nint main(void) { return color(); }',
  'local/lib/colors.x': 'int color(void);\nint color(void) => 0;'
};
translator.postMessage({input, source:files[input], files, host, ui, packaged:true});
```

On success, forward `files`, `sources` and `checks` from the **result** to
the execution worker with the same `ui` setting. The result's `files`
holds generated C and headers by path. The worker compiles and links
`sources` in order. It also compiles `checks`, the rest of the library,
without linking those objects. The result's `dependencies` lists the
source files used by the app, including spliced module members.

Each translated unit gets fresh compiler state. The execution worker
retains one library object set for each backend. Changing generated
library code, headers or compiler flags invalidates that set. Stopping
the worker releases it.

The execution worker also keeps its last successful build. The same
generated files, ordered sources and checks, and build modes return
that result with `reused:true` and no compilation or linking stages.
Pass `fresh:true` to bypass this reuse. Each Run starts a fresh instance.

Check the staged SDK with
`node wasm/editor/check-workspace.mjs /path/to/browser-sdk`.

## What runs where

At build time [build.py](../compiler/build.py) compiles the stage zero C and runtime
for Memory64. [toolchain.py](../compiler/toolchain.py) downloads the pinned
[YoWASP Clang and LLD package](https://github.com/YoWASP/clang)
`@yowasp/clang@22.0.0-git20695-13` into temporary storage. It stages
the Wasm compiler and linker beside the page. It also packs the runtime,
a subset of SDK headers and the standalone Emscripten libraries.
On the first edit of an x2cui example with no saved helper, the editor
starts collecting a fixed `import "x2cui";` in the translator worker.
The edited source stays in the page until a build is requested. A request
during compiler loading skips the extra collection. A request during
collection waits for it. Clang preparation still starts on Compile or Run.

The [editor](editor.js) keeps the translator across edits to a
single console example without a project helper. For x2cui it keeps
the translator when x2c reuses the helper. The private browser compiler
drops the edited file's collection entry and source hash after emission.
It keeps SDK declarations. SDK packaging still writes interfaces.

A console helper can depend on the edited file. The editor restores its
manifest in a fresh filesystem and x2c checks the dependencies again.
Each translation gets a fresh helper instance. A failed translation,
helper rebuild, example change, Reset, Stop or Run All discards the
translator worker. After 32 successful translations the worker replaces
the compiler instance to release retained collection storage. It keeps
the compiled Wasm module.

On Run or Compile the [program worker](execute.mjs) starts preparing
Clang alongside translation for both console and UI programs. This can
load Clang even if translation fails. Translate alone still loads Clang
only to build a missing or changed project helper. The worker encodes
the SDK headers once per toolchain and reuses the bytes across builds.
It calls Clang's frontend with `wasm64-unknown-emscripten`
and LLD with `-mwasm64`. This keeps the generated code compatible with
the x2c runtime. Each executable gets a fresh Wasm instance.

The host supplies a small set of imports, including 64-bit I/O vectors.
Standard input returns EOF. The host combines stdout and stderr and stops
the program above 1 MiB of output. Lisp pulls some file and process
operations into the link even for a pure expression. The worker supplies
explicit imports that trap if called. Other unresolved symbols still
produce link errors. Use trusted, single-file examples. The host provides
no general filesystem, network access, native libraries or subprocesses.
