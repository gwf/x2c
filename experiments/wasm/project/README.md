# Wave 3. Running the project helper in Wasmtime

Keep the native helper. The in-process version translated the full
[x2cui view unit](../../../packages/x2cui/src/x2cui-view.x) correctly.
Caching Wasmtime's compiled code reduced the first call's cost, but the
remaining 491 calls took longer in the first two runs. Whole translation
times overlapped. This experiment gives no performance reason to change
the compiler or replace the independent native module loader.

## What ran

[The driver](run.py) uses the branch's stage zero compiler and a private
copy with one client object replaced. All modes use the same helper source
from [the query cache fix](https://github.com/gwf/x2c/pull/867). The driver
reads Git blob `479169a2e768d2db69c3b6ee016996ad0ee1079b` into a temporary
x2c home. The experimental branch stays on its original compiler sources.

1. The unmodified stage zero executable supplies the expected exit status,
   stdout, diagnostics, C and header. It has a separate project cache.
2. The [private compiler](client.py) runs the native helper over pipes.
   Its normal project build produces the C for the meta functions and
   the table of entry points. The native helper uses the usual `-O1`.
3. [The guest builder](guest.py) compiles the groups with native object
   files and the same `tables.c` into a Memory64 module with Emscripten.
   It translates a copy of the x2c helper with process startup and pipe
   I/O replaced. The guest runs the real dispatcher, per-call query cache,
   datum codec and project functions.
4. The private compiler runs the module in [Wasmtime](host.c). The guest
   [pushes reply bytes and pulls requests](guest.c). When the guest asks a
   question, [the bridge](bridge.x) calls the compiler's existing
   `_answer` with the original call site. Compiler errors propagate after
   control returns from Wasmtime.

This preserves serialization and copies across the memory boundary.
It measures the cost of changing where the helper executes. It cannot
isolate the cost of a pipe or predict a new compiler API's performance.

## What matched

The driver compares the two complete byte streams in separate trace runs.
It excludes only the final native `(quit)`. The Wasm host deletes the store
instead. Counts include framing, reset, calls, questions, answers and
results. The largest reply column excludes its length prefix.

| Unit | Calls | Compiler queries | Total bytes | Largest reply in bytes |
| --- | ---: | ---: | ---: | ---: |
| [Repeated type questions](../callbacks/score.x) | 4 | 8 | 564 | 33 |
| [Nested lists of parameters and options](cases/view.x) | 2 | 29 | 2,901 | 348 |
| x2cui view | 492 | 3,735 | 1,884,007 | 230,613 |

The driver compares generated C and headers on every successful translation.
It also compiles and runs the two small programs from each trace. The first
prints `1 128 128 128`. The second checks the exact names, order and types
in the nested lists. For x2cui, the comparison ends at the translation of
one library unit. It does not build or run the application.

The following cases compare diagnostic text and exit status and check that
the compiler emits neither C nor a header.

- [Diagnostics](cases/diagnostics.x) produces a warning, an explicit
  failure and a raised error. The next call returns `"width"`.
- [A rejected query](../../../unittest/compiler-fixtures/meta-helper-query-failure.x)
  asks for the fields of a non-record type.
- [A loop](cases/timeout.x) exceeds a 0.5 second limit. Both paths report
  the timeout. A fresh helper or store returns `41` on the next call.

## Timing

Each sample starts a new compiler process. Each run uses all six orders
of the following three modes. The trace runs warm the executable and
compiled-module caches before timing.

- `pipes` starts the cached native executable.
- `jit` compiles the existing Wasm file with no Wasmtime compilation cache.
- `cached` loads the same file with Wasmtime's private compilation cache.

All three retain the compiler's normal native project preparation. Only
`pipes` launches the native helper. Timings exclude generating the Wasm
file and building its runtime. They include helper startup, execution and
compiler work. The call timer includes setup in the first call. Each
median comes from six samples. Sum the calls within each translation
before taking the median for all calls.

### Full x2cui view translation

These are elapsed milliseconds on macOS arm64. The optimization flag
applies to the Wasm guest and its runtime. The native build stays the
same. The first two runs preceded the separate stage zero control. Both
included the trace and output comparisons between the private paths.

| Run | Mode | Whole translation | First call | Next 491 | All 492 |
| --- | --- | ---: | ---: | ---: | ---: |
| 1, -Os | pipes | 1,336.35 | 9.96 | 149.52 | 159.78 |
| 1, -Os | jit | 1,421.08 | 75.39 | 171.38 | 247.98 |
| 1, -Os | cached | 1,352.21 | 4.98 | 172.09 | 177.05 |
| 2, -O3 | pipes | 1,366.34 | 9.88 | 151.40 | 161.81 |
| 2, -O3 | jit | 1,476.44 | 84.28 | 165.30 | 247.21 |
| 2, -O3 | cached | 1,361.26 | 5.38 | 161.03 | 166.26 |

The native path finished first in four of six comparisons with cached
Wasm in run 1 and one of six in run 2. Run 2 includes a 2,038 ms native
sample. Although the whole translation median favored cached Wasm by
5 ms in run 2, its calls took 4.45 ms longer in total at the median.

Generating the UI module took another 1,470 ms for 556,899 bytes at
`-Os` and 1,504 ms for 629,825 bytes at `-O3`. Building the shared guest
runtime once took 5.97 s and 7.30 s respectively. These are single
observations. A replacement build would need to generate and invalidate
Wasm artifacts directly. Adding these times to an existing native build
would count work that such a replacement could avoid.

### Repeat with the independent control

The final runner added the separate stage zero translation and printed
the sum of all calls directly. All checks passed. During this `-Os` run
the one-minute load average exceeded 40 on a 16-logical-CPU Mac. The
native call total ranged from 193 to 675 ms. Keep this run separate.

| Mode | Whole translation, ms | First call, ms | Next 491, ms | All 492, ms |
| --- | ---: | ---: | ---: | ---: |
| pipes | 1,750.29 | 9.85 | 200.82 | 210.00 |
| jit | 1,815.40 | 121.02 | 201.28 | 322.94 |
| cached | 1,706.63 | 5.29 | 194.27 | 199.51 |

Cached Wasm finished first in four of six comparisons with pipes. The
load varied during the run. A controlled parallel build would be needed
to attribute any difference to scheduling.

## Limits

- Use trusted project sources only. The guest has 64 MiB of initial
  memory, an 8 MiB stack, an empty environment and no file descriptors.
  Remaining unresolved imports trap. The protocol test does not establish
  filesystem, subprocess or native library support.
- The test translates one unit in a dedicated process. It does not establish
  correct behavior across units, concurrent use or a new helper invocation
  inside a compiler answer.
- A process timer advances the Wasmtime epoch to interrupt running Wasm.
  The timer assumes exclusive use of `SIGALRM`. It cannot preempt a
  blocking native callback or module setup. The host checks elapsed time
  when control returns. This gives less isolation than a separate process.
- Emscripten reports two return-path warnings in the generated helper C,
  in `Code_binding_spelling` and `Code_source_text`. They also occur with
  the original generated support code. The experiment leaves them visible.

## Reproduce

Run from the repository root. The paired measurements used macOS arm64,
Apple Clang 21, Emscripten 6.0.13-git (`emcc` and `emar`) and Wasmtime
50.0.0 with C headers, library and cache support. Use Python 3.9 or later
and a Git checkout with the helper blob. If a single-branch clone lacks
the blob, fetch `dev` without merging it. The revision used here was
`b8d9bf15921303a2618b35ad7aab685bf0845075`.

Build stage zero in a new checkout. Set `api` to the Wasmtime prefix.
The first command after setup runs all cases except the full UI unit.

```sh
mkdir -p debug
make build-safe >debug/bootstrap.log 2>&1
api=/opt/homebrew/opt/wasmtime
python3 -Bu experiments/wasm/project/run.py "$api"
```

To include the UI unit, use the installed CUI headers. The driver checks
all four hashes in [headers.sha256](../../../packages/x2cui/headers.sha256).
It builds the compiler and guests under a temporary directory.

```sh
p=$(python3 -B packages/tools/deps.py path packages/x2cui/dependency-darwin.json prefix)
python3 -Bu experiments/wasm/project/run.py "$api" --cui-include "$p/include"
GUEST_OPT=-O3 python3 -Bu experiments/wasm/project/run.py "$api" --cui-include "$p/include"
```
