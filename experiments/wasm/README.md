# WebAssembly experiments

For a local editor, start with the [browser compiler](wave7.md).
The [optional UI SDK](ui/README.md) adds editable x2cui examples and
application export. Normal site builds omit the editor. Preview assets
belong outside the published website. Use trusted source and assets.

For Home Screen distribution use the
[shared packaging commands](../../tools/app-package/README.md).
[Pace Card](app/README.md) demonstrates a small Wasm app.
MSet and MDEdit have their own repositories and release processes.

## Experiment history

The wave reports describe the versions tested at the time. Rebuild
against the current checkout before comparing results.

[Wave 18](ui/web-app.md) exports an x2cui program as an installable
web app. Pocket Counter saves a file on each device, starts offline
after installation and keeps its count across program updates.

[Wave 17](wave17.md) lets the browser translate ordinary examples and
use packaged or saved helpers without fetching the C toolchain. Building
a new helper or compiling a program still loads Clang and LLD.

[Wave 16](wave16.md) packages the runtime and x2cui interfaces with
the browser compiler. For the edited phone counter in desktop Chromium,
x2c linear memory fell from 265.5 to 144 MiB.

[Wave 15](phone/README.md) packages a Safari test for building an edited
x2cui counter on the phone. It records each compiler stage and checks
touch and submitted text. The physical iPhone test is pending.

[Wave 14](ui/apple/README.md) ran the edited counter in Safari on a
physical iPhone with both Memory64 and the converted program. It also
packages the exported HTML in a SwiftUI app for Mac and iPhone.
The native app ran in a Mac test harness. The iPhone build is unsigned.

[Waves 12 and 13](ui/export.md) export an edited x2cui application as
one offline HTML file. A separate local conversion ran the counter in
macOS WKWebView with Memory64 disabled.

[Wave 11](wave11.md) removes the unused LLVM resource files from the
browser toolchain and measures the transfer with Brotli enabled.

[Wave 10](wave10.md) packages the x2cui helper once for all four graphical
examples. The first **Run** can use it. **Run All** builds it from source.

[Wave 9](wave9.md) reuses one compiled helper across browser edits.
x2c checks its existing dependency manifest. Each translation still runs
in a fresh worker with new compiler and helper instances.

[Wave 8](ui/README.md) lets you edit, build and run four x2cui programs
in the browser. The translator sees the complete package. Each application
links against prebuilt UI libraries. The extra tools load on demand.

[Wave 7](wave7.md) adds an opt-in website editor, a stateful Lisp REPL,
a [bootstrap experiment](bootstrap/README.md) and an
[x2cui counter](ui/README.md). The bootstrap test rebuilds the compiler.
The editor uses a separate translation worker with the project helper
support from Wave 6.

[Wave 6](browser/meta.md) builds project helpers during translation in a
browser. A helper can ask the live compiler about the user's types. The
browser runs both instances in one worker, with separate Wasm memories.
The two examples that stopped in [Wave 5](browser/README.md) now run.
The ordinary playground also supports separate translation, compilation,
execution of a saved module and a complete rebuild with Run All.

[Wave 4](wave4.md) found a duplicate include option that caused x2c to
repeat 489 calls per UI example. Removing it in a disposable package
reduced the median time to build four executables from 8.49 s to 6.88 s.
We also ran one Mac-built helper on Linux and translated editable x2c
source inside a browser.

Keep the native paths. In [Wave 3](project/README.md), the compiler
translated the complete x2cui view unit with a real Memory64 project helper.
The output matched. Moving the helper into the compiler process gave no
consistent time saving. The separate [Lisp experiment](binding/README.md)
shows how to call a Wasm export and retain an older version across a reload.

These are opt-in experiments on `codex/wasm-experiments`, based on
`dev` at `e9b379485`. They do not change the compiler, runtime, build or CI.
Measurements below are from 2026-12-12.

## Which calls would change?

- [Project meta](../../src/meta-helper-client.x) uses two pipes. A helper
  can ask the compiler questions during a call. The compiler can make a
  nested call while it answers. Moving the helper in process still requires
  a representation for each argument and result, including errors.
- [NativeModule](../../lib/native-module.x) already uses `dlopen` in the host.
  A retained `Func` can keep calling an old image after a rebuild. A Wasm
  binding would have to preserve the corresponding instance and its state.
- [The existing Wasm build](../../tools/wasm-build) runs x2c on the host.
  The compiler evaluates the compile-time expressions before Emscripten
  produces the program and JavaScript loader. The Node control checked all
  40 expected output bytes on both systems.

The [native module probe](../../unittest/probes/run-runtime-native-module.sh)
passed on both systems, including the retained function check. One
50-line module took 355.155 ms cold and 0.166 ms cached on the Mac.
The Linux run took 578.506 ms cold and 0.174 ms cached. These are single
observations on a different workload from the Lisp probe below.

## How much work do the pipes carry?

On the Mac, translating [x2cui-view.x](../../packages/x2cui/src/x2cui-view.x)
made 492 helper calls. Each call starts with an empty cache.
Both cache guards in [`_ask`](../../etc/meta-helper.x#L267) test
[`Map.truth`](../../lib/map/generics.x#L301), which requires
[at least one entry](../../lib/map/grouped.x#L355). This prevents the first
insertion. In a disposable copy, `native/view.py` changes only those two
guards to test `helper_query_cache != NULL` for the timing comparison.

| Measurement | Original | Non-null guards |
| --- | ---: | ---: |
| Compiler queries for the unit | 6,462 | 3,735 |
| Of those, queries from `x2cui_view_table` | 1,666 | 208 |
| Median warm translation, first 10 pairs | 1,388.561 ms | 1,311.538 ms |
| Median warm translation, second 10 pairs | 1,512.825 ms | 1,603.710 ms |

The script traces queries separately from timing. It alternates the order
of paired runs and compares the generated C and header across 24
translations per run. Both runs reproduced the query counts. Both files
matched every time. The changed guards reduced elapsed time in nine of
the first ten warm pairs and five of the next ten. The median reversed
direction, so we have no reliable speedup. This one unit cannot establish
cache correctness across mutations, nested calls or changes to borrowed
values.

A second experiment asks for three sets of 33 function signatures. The
direct version reads parameter types from `Code.named_parameters` and skips
the separate `Type.parameters(Code.type(...))` lookup. Both versions query
the return type. A separate Linux trace counted 495 and 297 queries,
respectively. Each translation started a fresh helper process even when
the executable was cached.

| Median of six warm translations | Split lookup | Direct lookup |
| --- | ---: | ---: |
| macOS arm64 | 145.926 ms | 144.590 ms |
| Debian 13 x86-64 | 243.030 ms | 243.179 ms |

The smaller query count gave no clear time saving here. On each system,
all 21 emitted programs passed, including the real compiler query fixture.
Compilation and execution of the emitted C were outside the timer.

## What ran inside Wasmtime?

The [reactor](reactor.x) exports `probe(long)`. Each invocation calls
`x2c_initialize`, creates a Lisp session, binds an x2c addition function
inside the guest, converts an Array to a List, evaluates the call and
checks cleanup through the result. Input 7 triggers a caught exception
and returns -41. Input 8 takes the normal path and returns 44.

The [C host](engines/host.c) calls `_initialize` once per instance. It
checks the first result and then 1,000 alternating calls. The native
driver uses the same function and sequence. Each row below gives the
median of three runs. Compilation measures Wasmtime compiling an existing
Wasm binary. It excludes x2c translation and Emscripten.

| Work | Mac native | Mac Wasmtime | Linux Wasmtime |
| --- | ---: | ---: | ---: |
| Compile module | - | 95.304 ms | 716.184 ms |
| Instantiate | - | 0.080 ms | 0.100 ms |
| First probe | - | 3.498 ms | 11.779 ms |
| Repeated probe, per call | 1.098 ms | 2.906 ms | 9.649 ms |

The times include creating and releasing a Lisp session on every call.
They cannot isolate call overhead or predict compiler translation time.
The two machines differ. Compare the native and Wasmtime columns on the
Mac. A separate Linux run checked 10,001 calls on one instance.

Both systems produced the same 832,462-byte Memory64 module with SHA-256
`82ed2efb9e31b9151186a3e0bb0cc1beb350f382db1e633bbacf1fb89b646fc6`.
The reactor starts with 64 MiB of linear memory. Its
[startup functions](empty-environment.c) provide an empty environment and
no descriptors. Calls to unresolved imports trap. This probe exercises
neither host I/O nor compiler callbacks.

### Compatibility limits

- Wasmtime 50.0.0 ran the reactor. The tested Linux prebuilt distributions
  of Wasmer 7.6.0 and WAMR 2.4.6 rejected Memory64. Other builds may differ.
- Keep `-m64` for the next test. Emscripten's deprecated `-sMEMORY64=2`
  also ran the reactor, but increased its size to 875,341 bytes.
- Both modes failed the separate standalone program test without the
  startup functions. Wasmtime Preview 1 expects four i32 arguments to
  `fd_read`. The guest imports one i32 and three i64 arguments. Node WASI
  exited successfully with zero output bytes. The script checks stdout too.

## Reproduce

Run from the repository root. The Mac used Apple Clang 21, Emscripten
6.0.13-git and Node 26.12.1. Linux used Clang 19.1.7, Emscripten 6.0.13
and Node 24.22.3. The standalone probes require the Wasmtime CLI.
The host also needs the matching C headers and library.

```sh
mkdir -p debug
make build-safe >debug/bootstrap.log 2>&1
make wasm-runtime >debug/wasm-runtime.log 2>&1
experiments/wasm/pilot.sh
python3 experiments/wasm/native/bench.py
bash unittest/probes/run-runtime-native-module.sh
```

For the UI comparison, pass the include directory for the pinned CUI
headers. These commands use the installed Darwin dependency.

```sh
p=$(python3 -B packages/tools/deps.py path packages/x2cui/dependency-darwin.json prefix)
python3 experiments/wasm/native/view.py "$p/include"
```

Set `api` to the Wasmtime C API prefix for your system. The reactor script
builds a separate runtime with Wasm exceptions enabled throughout.

```sh
api=/opt/homebrew/opt/wasmtime
d=$(mktemp -d /tmp/x2c-wasm.XXXXXXXX)
export X2C_CACHE_DIR="$d/cache"
experiments/wasm/reactor.sh "$d/reactor.wasm"
cc -std=c11 -O2 -Wall -Wextra -Werror -I"$api/include" \
  experiments/wasm/engines/host.c -L"$api/lib" -lwasmtime -o "$d/host"
builds/0/x2c build -q -Os -o "$d/native" \
  experiments/wasm/reactor.x experiments/wasm/native/repeat.x
for i in 1 2 3; do
  "$d/native"
  "$d/host" "$d/reactor.wasm"
done
```

Run `experiments/wasm/reactor.sh --compare` separately. On the tested
versions it exits 1 after collecting the two standalone failures in
each memory mode. Both reactor checks should still print -41 and 44.

## Wave 2. Native Lisp calling Wasm

The [binding test](binding/README.md) passes a store and an exported
function to a native adapter through [`Func.new_context`](../../lib/func/func.x#L352).
Lisp calls version 1, then binds version 2 under the same name. The retained
version 1 function still advances its own counter. Version 2 raises a
catchable error on a deliberate trap and succeeds on the next call.

| Median of three processes | Native Func | Wasm Func |
| --- | ---: | ---: |
| Mac, final binding test | 64.7 ns/call | 129.0 ns/call |
| Linux, initial scalar test | 142.0 ns/call | 304.6 ns/call |

Each process checks 200,000 results per path, including values above
32 bits. The loops use the same direct call site and exclude setup and
Lisp evaluation. The initial Linux test used Wasmtime's direct instance
constructor. The final Mac test used its linker to support both guests.
The small Wasm module took 0.886 ms to prepare on the Mac for version 1
and 0.304 ms for version 2, including engine creation.

On the Mac the same adapter also called the original x2c Memory64 reactor
from native Lisp. The test keeps both stores alive explicitly until the
session ends. It establishes neither automatic ownership of a store by
an escaping function nor safe concurrent reloading.

## Wave 2. Wasm calling the compiler

The [driver](callbacks/run.py) relinks a private stage zero compiler under
`/tmp`. It redirects only [`score`](callbacks/score.x). The two native
variants run the actual project meta function through the helper pipes.
The [Wasm guest](callbacks/score.wat) asks the live compiler the same
`Type.is_text` questions through an import. Each question uses the same
invocation token and compiler as the surrounding translation.

Four calls ask whether `Name` and `Size` are text types. The first call
asks once per type. Each subsequent call repeats the pair 128 times.
The driver compares generated C and headers, compiles every output and
checks the exact stdout. All 24 translations per run passed. Separate
traces checked the request and answer bytes outside the timing runs.

| Mac, 770 logical queries | Original helper | PR helper | Wasm |
| --- | ---: | ---: | ---: |
| Actual compiler queries | 770 | 8 | 770 |
| Query and answer bytes with framing | 37,730 | 392 | 37,730 |
| First call including startup | 3.628 ms | 3.632 ms | 1.389 ms |
| Next three calls together | 7.846 ms | 0.210 ms | 1.473 ms |
| Whole warm translation | 170.890 ms | 158.040 ms | 157.002 ms |

The medians cover six warm translations, one for each order of the three
variants. The Mac run used the exact helper from commit `25dd13792`.
On Linux the initial two-guard change gave the same query counts. The
three repeated calls took 111.260 ms originally, 2.836 ms with caching
and 5.644 ms in Wasm. Compare variants within one machine.

With `--pairs 1`, each path sent eight queries in total. On the Mac the
last three calls took 0.136 ms originally, 0.157 ms with caching and
0.019 ms in Wasm. Whole translation medians were 155.583 ms, 155.074 ms
and 152.568 ms, respectively. These short operations have small absolute
costs. Warm translation times overlap in both workloads.

### What the comparison leaves out

The guest uses hand-written Wasm with 32-bit memory, two pre-encoded
questions and a fixed offset for the Boolean answer. The host decodes
each request and serializes each reply. The outer call passes one integer
each way. The guest has no query cache. Both the guest and native runs
prepare the native helper executable. Only the native runs start it.

These shortcuts favor the guest on serialization and the cached helper
on repeated questions. The numbers do not isolate the cost of pipes.
The [Wave 3 comparison](project/README.md) runs the generated project
functions with the same query cache, variable-size values and several
failure cases.

### Run the callback comparison

Use the Wasmtime C API prefix and stage zero build from above. The default
cached baseline uses the temporary two-guard change. To reproduce the PR
comparison, supply the helper file from the separate fix branch. The
`git show` command requires the [fix commit](https://github.com/gwf/x2c/commit/25dd137927028f092daf330614756924b97b94d5)
in the local repository.

```sh
python3 -B experiments/wasm/callbacks/run.py "$api"
git show 25dd13792:etc/meta-helper.x >"$d/cached.x"
python3 -B experiments/wasm/callbacks/run.py "$api" --helper "$d/cached.x"
python3 -B experiments/wasm/callbacks/run.py "$api" --helper "$d/cached.x" --pairs 1
```
