# Can the Wasm compiler regenerate x2c?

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
