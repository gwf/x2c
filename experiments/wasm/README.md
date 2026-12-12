# Can Wasm replace a compiler helper?

Keep the native paths. Test an optional Wasmtime binding next. The C host
can repeatedly call a real x2c function without a child process. We have
yet to measure a round trip from Wasm back into a running compiler.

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

## Next comparison

Try a scalar Wasm export through [`Func.new_context`](../../lib/func/func.x#L352)
in native Lisp. Test a retained function across a reload. Then measure a
guest calling back into the host with realistic compiler queries. Compare
equal outputs and whole translation times against both native baselines.
Include startup, copying and error handling. Keep the native process
boundary until nested calls, failure handling and timeouts have an
equivalent design.
