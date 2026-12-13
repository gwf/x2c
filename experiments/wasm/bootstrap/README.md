# Can the Wasm compiler regenerate x2c?

## Rebuild in a browser

Follow the [local preview instructions](../wave7.md). Open
`/bootstrap/` and click **Start rebuild**. The browser uses a separate
worker, so Stop can interrupt the run. Use a desktop browser with
Memory64, Wasm exception handling, Uint8Array base64 and hex conversion,
and gzip decompression. The Chromium test used version 159.

[Packaging](package.py) uses host Emscripten once to turn the checked-in
C and headers into a seed and reusable JavaScript bindings. It supplies
the source tree, include links, system libraries, file lists, reference
outputs and the files Make normally stages. The page also loads the
preview's YoWASP distribution and system headers.

After that preparation, [the worker](cycle.mjs) runs two generations.
The server only serves static files.

1. The seed translates 81 runtime and 64 compiler units. The worker
   compares the 290 generated C and header files to the checked-in
   bootstrap. It adds 48 forwarding headers and four native files.
2. Wasm Clang compiles 147 C files, including both native C inputs.
   Wasm LLD links a new compiler with the supplied system archives.
3. The worker instantiates that new compiler and repeats both steps.
   It compares the two new Wasm modules directly and prints their hashes.

On December 12, 2026, Chromium on macOS arm64 completed the first
generation in 68.1 seconds and the second in 65.7 seconds. These are
elapsed times from one loopback run. Both browser-built compilers
measured 6,271,081 bytes and had the same SHA-256 digest.

```text
74d68070f434ad93dc39c1f98aa59d42005cb69ef3ad89ea7cf4e7dfc8b3e299
```

The browser compiler uses the same JavaScript bindings across generations.
This tests the self-hosting source and C toolchain. It does not regenerate
Emscripten, LLVM, the JavaScript bindings or system libraries. The seed
has different compiler flags from the two browser-built modules.
The procedure uses the ordinary compiler sources. The playground's
private project-helper adaptations are separate.

Clang writes the final object to stdout. The YoWASP virtual filesystem
allocates and copies a file for each write, which made patching the
large object for `linked-meta.c` expensive. A separate Node comparison
produced the same 2,980,266 bytes by both routes. The worker yields
between translation units to allow reclamation of previous instances.

## Rebuild with host Emscripten

Run from a checkout with Git, Make, Python 3, Node with Memory64, and
Emscripten (`emcc` and `emar`). The probe uses a temporary build directory.

```sh
python3 -B experiments/wasm/bootstrap/prove.py
```

1. Build the browser compiler from the checked-in bootstrap C and headers.
2. Run that compiler in Node. Translate the runtime and compiler sources
   from `tools/sources.sh` with one job, fatal warnings and `X2C_CC=false`.
3. Use `builds/stage.mk` for forwarding headers and native files. Compare
   every staged C and header file with `bootstrap/` byte for byte.
4. Build the next Wasm compiler from the regenerated tree. Repeat steps 2
   and 3 with it. Compare the two `compiler.wasm` binaries byte for byte.

The Mac run used Node 26.12.1 and Emscripten 6.0.13-git. Each translation
of 81 runtime units and 64 compiler units produced 290 C and header files.
Make supplied 48 forwarding headers and four native files. All 342 files
matched the checked-in bootstrap and a separate native `make build-safe`
output. Both Wasm binaries were 10,537,678 bytes with SHA-256
`1cc74669e38950a0a3fa6b06b1db7a8d90c3ee46397a848f981cc8527f582477`.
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
