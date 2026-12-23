# Can the Wasm compiler regenerate x2c?

## Rebuild in a browser

Prepare stage zero, then build the [browser SDK](../README.md) and the
rebuild page into one directory and serve it.

```sh
d=$(mktemp -d /tmp/x2c-rebuild.XXXXXXXX)
make browser-sdk SDK="$d/sdk"
python3 -B wasm/bootstrap/package.py "$d/bootstrap"
python3 -m http.server 0 --bind 127.0.0.1 --directory "$d"
```

Open `/bootstrap/` and click **Start rebuild**. The browser uses a separate
worker, so Stop can interrupt the run. Use a desktop browser with
Memory64, Wasm exception handling, Uint8Array base64 and hex conversion,
and gzip decompression.

[Packaging](package.py) uses host Emscripten once to turn the checked-in
C and headers into a seed and reusable JavaScript bindings. It supplies
the source tree, include links, system libraries, file lists, reference
outputs and the files Make normally stages. The page also loads the
SDK's YoWASP distribution and system headers.

After that preparation, [the worker](cycle.mjs) runs two generations.
The server only serves static files.

1. The seed translates the runtime and compiler. The worker compares
   generated C and headers with the checked-in bootstrap. It adds
   forwarding headers and native files.
2. Wasm Clang compiles the C files. Wasm LLD links a new compiler
   with the supplied system archives.
3. The worker instantiates the new compiler and repeats both steps.
   It compares the two new Wasm modules directly and prints their hashes.

The browser compiler uses the same JavaScript bindings across generations.
This tests the self-hosting source and C toolchain. It does not regenerate
Emscripten, LLVM, the JavaScript bindings or system libraries. The seed
has different compiler flags from the two browser-built modules.
The procedure uses the ordinary compiler sources. The playground's
private project-helper adaptations are separate.

## Rebuild with host Emscripten

Run from a checkout with Git, Make, Python 3, Node with Memory64, and
Emscripten (`emcc` and `emar`). The probe uses a temporary build directory.

```sh
python3 -B wasm/bootstrap/prove.py
```

1. Build the browser compiler from the checked-in bootstrap C and headers.
2. Run that compiler in Node. Translate the runtime and compiler sources
   from `tools/sources.sh` with one job, fatal warnings and `X2C_CC=false`.
3. Use `builds/stage.mk` for forwarding headers and native files. Compare
   every staged C and header file with `bootstrap/` byte for byte.
4. Build the next Wasm compiler from the regenerated tree. Repeat steps 2
   and 3 with it. Compare the two `compiler.wasm` binaries byte for byte.

The compiler flags map each temporary stage prefix out of `__FILE__`.
The test compares the actual outputs without editing them.

The browser package omits `etc/init.xlisp`, which the runtime embeds.
The probe supplies that file and restores the `include/x2c/group-match.h`
symlink in the virtual filesystem. A separate copy of that header caused
an extra prototype in `pool.c` and `substring-map.c`.

This proves self-translation with a host C toolchain. No native x2c
executable is needed. Emscripten on the host still compiles C, builds the
runtime archive, links Wasm and writes the JavaScript loader. The probe
excludes unit interfaces, project-specific helpers and the build command.
