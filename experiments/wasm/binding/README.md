# Stateful i64 export as a native Lisp Func

Run from the repository root with a native LP64 compiler and the Wasmtime
50.0.0 C API for Linux or macOS. Set `prefix` to the directory containing
`include` and `lib` with the shared library.

```sh
mkdir -p debug && make build-safe >debug/bootstrap.log 2>&1
prefix=/absolute/path/to/wasmtime-c-api
src=experiments/wasm/binding
out=$(mktemp -d /tmp/binding.XXXXXXXX)
export X2C_CACHE_DIR="$out/cache"
builds/0/x2c translate -q --out-dir "$out" "$src/binding.x" &&
cc -O2 -pthread -fsigned-char -iquote builds/0/lib -I"$prefix/include" \
  "$out/binding.c" "$src/guest.c" builds/0/libx2c.a \
  -L"$prefix/lib" -Wl,-rpath,"$prefix/lib" -lwasmtime -lm -ldl -o "$out/check" &&
"$out/check"
```

Each version has its own store. The `step` export adds its updated counter
to the input. V1 increments by one and v2 by two. Input -1 traps before
mutation. The adapter raises `guest-trap` for this specific trap. Unexpected
engine failures exit the test. Rebinding leaves the old `Func` usable while
its Lisp session and store live. The copied context borrows a pointer.

Setup includes WAT conversion, engine creation, compilation, instantiation,
export lookup and Func creation. Both loops start with counter 4 and check
each result through the same direct Func call site. Lisp evaluation and
setup are outside the loops. Native runs first.

To use the same adapter with the [x2c reactor](../reactor.x), run the
following commands in the same shell. The first command also requires
Emscripten and the Wasmtime CLI. You can reuse an existing reactor binary.

```sh
experiments/wasm/reactor.sh "$out/reactor.wasm"
"$out/check" "$out/reactor.wasm"
```

The test calls `probe(7)` directly and evaluates `(probe 8)` and
`(probe 4294967303)` in native Lisp. The expected results are -41, 44
and 4294967339. All three calls use a single guest instance.
