#!/bin/sh
# Run against an installed native + Wasm x2cui package.
set -eu
prefix=${X2C_HOME:?Set X2C_HOME to the installed prefix}
here=$(cd "$(dirname "$0")" && pwd)
cc=$here/../../tools/wasm-cc
ui=$prefix/packages/x2cui/wasm
out=$(mktemp -d "${TMPDIR:-/tmp}/x2cui-cut.XXXXXX")
trap 'rm -rf "$out"' EXIT
"$prefix/bin/x2c" build -c --cc "$cc" --meta-cc cc -Os \
    --build-dir "$out/obj" --output "$out/field.o" --package-dir "$prefix/packages" \
    --c-include-dir "$ui/include" "$here/field.x"
"$cc" -Os "$out/field.o" "$ui/lib/libx2cui.a" \
    -Wl,--whole-archive "$prefix/lib/wasm/libx2c.a" -Wl,--no-whole-archive "$ui/lib/libcui.a" \
    -sMODULARIZE -sEXPORT_ES6 -sENVIRONMENT=web -sALLOW_MEMORY_GROWTH -sINITIAL_MEMORY=64MB \
    -sMAXIMUM_MEMORY=1GB -sSTACK_SIZE=8MB -sJSPI -sASYNCIFY_IGNORE_INDIRECT=1 \
    -sMIN_WEBGL_VERSION=2 -sMAX_WEBGL_VERSION=2 -sGL_ENABLE_GET_PROC_ADDRESS=1 \
    -sEXPORTED_RUNTIME_METHODS=UTF8ToString \
    -sEXPORTED_FUNCTIONS=_main,_cut_field,_cut_frames,_cut_edits,_cut_selected,_cut_select_all,_cut_from_menu \
    -o "$out/field.js"
NODE_PATH="${NODE_PATH:-$here/../../../../site/node_modules}" node "$here/check.cjs" "$out"
