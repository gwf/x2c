#!/usr/bin/env bash
# Build a public input directory from the x2c source. All tools run locally.
set -euo pipefail
output=${1:?usage: build.sh NEW_PUBLIC_DIR}
mkdir "$output"
output=$(cd "$output" && pwd)
work=$(mktemp -d /tmp/x2c-pace.XXXXXXXX)
trap 'rm -rf "$work"' EXIT
cd "$(dirname "$0")/../../../.."
src=experiments/wasm/app/pace
export X2C_CACHE_DIR="$work/cache"
builds/0/x2c translate --out-dir "$work" "$src/pace.x"
# Use the x2c headers with their normal 64-bit data layout. The pure
# calculation needs no support library or browser-specific imports.
emcc -m64 -Os -c -iquote builds/0/lib -iquote include/x2c "$work/pace.c" -o "$work/pace.o"
"$(em-config LLVM_ROOT)/wasm-ld" -mwasm64 --no-entry --export=finish_seconds \
  --strip-all "$work/pace.o" -o "$work/pace64.wasm"
mkdir "$output/calc"
"$(em-config BINARYEN_ROOT)/bin/wasm-opt" "$work/pace64.wasm" \
  --enable-memory64 --memory64-lowering -Oz -o "$output/calc/pace.wasm"
cp "$src/index.html" "$src/app.webmanifest" "$output/"
cp site/public/apple-touch-icon.png "$output/app-icon.png"
