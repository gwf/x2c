# Run x2c programs in a browser

For the opt-in site editor and stateful Lisp REPL, see [Wave 7](../wave7.md).
The site build also prepares [unit interfaces](../wave16.md) with Node.
With [Wave 17](../wave17.md), **Translate** skips the C toolchain when
the source needs no helper or x2c can use an existing one.
For user-defined meta functions in a standalone playground, use the
[Wave 6 build](meta.md).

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

From the repository root, use a stage zero build, Python 3, Emscripten
with `emcc` and `emar`, and npm. The Mac run used Emscripten 6.0.13-git
and npm 11.20.0. Use a browser with Memory64, modern Wasm exceptions,
module workers and gzip decompression. We tested Chromium 159.

```sh
# Prepare stage zero in a fresh checkout.
mkdir -p debug
make build-safe >debug/bootstrap.log 2>&1

d=$(mktemp -d /tmp/x2c-playground.XXXXXXXX)
python3 -B experiments/wasm/browser/build.py --playground "$d/site"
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
  In the [meta playground](meta.md) and site editor this also forces a
  [new build of the project helper](../wave9.md) when one is needed.
- **Stop** terminates the workers. **Reset** restores the selected
  example. Edits survive switching examples until the page reloads.

The footer shows elapsed time for each step performed by the last
action. Compile includes any time still needed to load the toolchain
after translation. Link includes
preparing the WebAssembly module. Run includes instantiation and delivery
of output. Editing, switching or resetting the example clears both the
translation and the executable. Reset also drops the cached helper.

To build the smaller [Wave 4 translator](../wave4.md) without npm, omit
`--playground` and supply an HTML filename instead of a directory.

```sh
python3 -B experiments/wasm/browser/build.py "$d/translator.html"
```

## What runs where

At build time [build.py](build.py) compiles the stage zero C and runtime
for Memory64. [toolchain.py](toolchain.py) downloads the pinned
[YoWASP Clang and LLD package](https://github.com/YoWASP/clang)
`@yowasp/clang@22.0.0-git20695-13` into temporary storage. It stages
the Wasm compiler and linker beside the page. It also packs the runtime,
a subset of SDK headers and the standalone Emscripten libraries.
The original Wave 5 directory totaled 122,436,924 bytes, including 104,399,981
bytes for the YoWASP files. [Wave 11](../wave11.md) reduced the YoWASP
files to 74,766,445 bytes. No binaries are checked in.

On the first edit of an x2cui example with no saved helper, the editor
starts collecting a fixed `import "x2cui";` in the translator worker.
The edited source stays in the page until a build is requested. A request
during compiler loading skips the extra collection. A request during
collection waits for it. Clang preparation still starts on Compile or Run.

The [site editor](editor.js) keeps the translator across edits to a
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

## Wave 5 observations on 2026-12-12

In headless Chromium on macOS arm64, 14 of the 16 repository examples
tested end to end matched the files in [examples/expected](../../../examples/expected)
and exited 0. The following examples passed.

- `foreach`
- `love/list-methods` and `love/lists`
- `magic/derive`, `magic/lambdas`, `magic/macros`, `magic/range-and-swap`,
  `magic/runtime` and `magic/templates`
- `power/classes`, `power/destructuring`, `power/iterators`, `power/match`
  and `power/scopes`

The first `foreach.x` run took 1,675 ms. Editing 3 to 97 and rerunning
with networking disabled took 1,263 ms. These single observations include
translation through execution and exclude the initial page load. The
initial generated C and header matched native stage zero byte for byte.
Both `sizeof(long)` and `sizeof(void *)` returned 8. Tests also covered a
nonzero exit, a caught and an uncaught error, parse, compile and link
diagnostics, a trap, the output limit, and stopping an infinite loop.

### Where translation stopped

For `magic/compile-time.x` and `magic/ways-to-agree.x`, x2c tried to build
a project helper for a user-defined `meta` function. The worker could
not start `/x2c` to translate `meta-helper.x`. Both failed before the C
compiler ran. To isolate that step, we translated both examples with
native stage zero and passed the C and headers to the same browser
worker. Both then matched their expected output. A separate Linux run
also compiled and linked natively translated `magic/compile-time.x`
using YoWASP under Node 24.

The [Wave 6 experiment](meta.md) builds a project helper inside the
browser. Both examples now run with that option.
