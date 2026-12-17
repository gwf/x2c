#!/usr/bin/env bash
# Compare native x2c with a standalone Memory64 reactor. Requires stage zero.
set -euo pipefail
root=$(cd "$(dirname "$0")/../.." && pwd)
work=$(mktemp -d "${TMPDIR:-/tmp}/x2c-reactor.XXXXXXXX")
trap 'rm -rf "$work"' EXIT
modes=(-m64)
output="$work/reactor.wasm"
if [[ $# == 1 && ${1:-} == --compare ]]; then
  modes+=(-sMEMORY64=2)
elif [[ $# == 1 && $1 == *.wasm ]]; then
  output=$1
  if [[ $output != /* ]]; then output="$PWD/$output"; fi
elif [[ $# != 0 ]]; then
  echo 'usage: reactor.sh [output.wasm | --compare]' >&2
  exit 2
fi
cd "$root"
src=experiments/wasm
export X2C_CACHE_DIR="$work/cache"
builds/0/x2c run -q -DPROBE_NATIVE "$src/reactor.x" >"$work/native"
printf '%s\n' -41 44 | diff -u - "$work/native"
builds/0/x2c translate --out-dir "$work" "$src/reactor.x"

# Compile separately from the browser archive. The exception mode must agree
# across all objects, including the x2c runtime, and at link time.
compile() {
  "${WASM_CC:-emcc}" "$mode" -Os -fsigned-char -sSUPPORT_LONGJMP=wasm \
    -sWASM_LEGACY_EXCEPTIONS=0 -iquote builds/0/lib -iquote include/x2c "$@"
}

# Check both status and stdout. A WASI host can exit successfully but emit
# nothing when its I/O interface does not match the guest's.
failed=0
if [[ $# == 1 && ${1:-} == --compare ]]; then
  builds/0/x2c translate --out-dir "$work" examples/magic/compile-time.x
fi
for mode in "${modes[@]}"; do
  echo "Building $mode" >&2
  for c in builds/0/lib/*.c; do
    compile -c "$c" -o "$work/$(basename "$c" .c).o"
  done
  "${WASM_AR:-emar}" rcs "$work/runtime.a" "$work"/*.o
  link=("$work/runtime.a" -sINITIAL_MEMORY=64MB -sSTACK_SIZE=8MB)
  compile "$work/reactor.c" "$src/empty-environment.c" "${link[@]}" \
    --no-entry -sEXPORTED_FUNCTIONS=_probe -o "$output"
  for n in 7 8; do
    wasmtime run -Scli=n -Wunknown-imports-trap --invoke probe "$output" "$n"
  done >"$work/wasm"
  diff -u "$work/native" "$work/wasm"
  cat "$work/wasm"

  [[ ${1:-} == --compare ]] || continue
  program="$work/program.wasm"
  compile "$work/compile-time.c" "${link[@]}" -o "$program"
  wc -c "$output" "$program"
  wasmtime run "$program" >"$work/wasmtime" || failed=1
  node --input-type=module -e '
    import { readFileSync } from "node:fs";
    import { WASI } from "node:wasi";
    const wasi = new WASI({ version: "preview1" });
    const bytes = readFileSync(process.argv[1]);
    const { instance } = await WebAssembly.instantiate(bytes, wasi.getImportObject());
    process.exitCode = wasi.start(instance);
  ' "$program" >"$work/node" || failed=1
  for host in wasmtime node; do
    diff -u examples/expected/magic-compile-time.stdout "$work/$host" || failed=1
  done
done
exit "$failed"
