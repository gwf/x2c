#!/usr/bin/env bash
# Compare native x2c with a standalone Memory64 reactor. Requires stage zero.
set -euo pipefail
root=$(cd "$(dirname "$0")/../.." && pwd)
work=$(mktemp -d "${TMPDIR:-/tmp}/x2c-reactor.XXXXXXXX")
trap 'rm -rf "$work"' EXIT
output=${1:-"$work/reactor.wasm"}
if [[ $output != /* ]]; then output="$PWD/$output"; fi
cd "$root"
src=experiments/wasm
export X2C_CACHE_DIR="$work/cache"
builds/0/x2c run -q -DPROBE_NATIVE "$src/reactor.x" >"$work/native"
printf '%s\n' -41 44 | diff -u - "$work/native"
builds/0/x2c translate --out-dir "$work" "$src/reactor.x"

# Build separately from the browser archive. The exception mode must agree
# across all objects, including the x2c runtime, and at link time.
flags=(-m64 -Os -fsigned-char -sSUPPORT_LONGJMP=wasm -sWASM_LEGACY_EXCEPTIONS=0
       -iquote builds/0/lib -iquote include/x2c)
for c in builds/0/lib/*.c; do
  "${WASM_CC:-emcc}" "${flags[@]}" -c "$c" -o "$work/$(basename "$c" .c).o"
done
"${WASM_AR:-emar}" rcs "$work/runtime.a" "$work"/*.o
"${WASM_CC:-emcc}" "${flags[@]}" "$work/reactor.c" "$src/empty-environment.c" \
  "$work/runtime.a" --no-entry -sEXPORTED_FUNCTIONS=_probe \
  -sINITIAL_MEMORY=64MB -sSTACK_SIZE=8MB -o "$output"
for n in 7 8; do
  wasmtime run -Scli=n -Wunknown-imports-trap --invoke probe "$output" "$n"
done >"$work/wasm"
diff -u "$work/native" "$work/wasm"
cat "$work/wasm"
