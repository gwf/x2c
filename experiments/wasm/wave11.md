# Wave 11. Reduce the browser C toolchain

The [packager](browser/toolchain.py) supplies an empty 1,024-byte tar
at the path the pinned YoWASP loader always opens. The editor and
[bootstrap](bootstrap/README.md) already supply wasm64 headers and
libraries. The original tar contained 29,634,560 bytes. The package
stamp now covers the staged files, including the empty archive.
The npm download at build time is unchanged.

## Transfer over loopback on December 13, 2026

I served the six files under `try/clang/` with HTTP Brotli encoding
at quality 11. Chromium fetched each file once in a fresh page. I summed
the Resource Timing body sizes and checked the decoded bytes against the
files on disk. The table excludes HTTP headers, the x2c translator,
sysroot, UI libraries and page assets. The ordinary Python preview
server serves the uncompressed files.

| C toolchain | Decoded bytes | Encoded bytes |
| --- | ---: | ---: |
| Original | 104,399,981 | 17,045,050 |
| Empty resource archive | 74,766,445 | 14,564,767 |
| Empty archive and Binaryen trial | 57,515,337 | 14,056,614 |

The first reduction saved 2,480,283 bytes per download with Brotli.
The Binaryen trial saved a further 508,153 bytes and took 64 seconds
to optimize the core module on this Mac. I kept the vendor Wasm modules
in the preview. The extra packaging step is unnecessary for the archive
reduction.

## Reproduction and limits

Build the [UI preview](ui/README.md). To repeat the size trial in a
scratch copy, set `core` to the original `try/clang/llvm.core.wasm` and
`out` to the copy. I used Binaryen 133.

```sh
wasm-opt -Oz --strip-debug --strip-producers --enable-bulk-memory \
  --enable-sign-ext --enable-mutable-globals --enable-nontrapping-float-to-int \
  --enable-reference-types --enable-multivalue "$core" -o "$out"
```

Using `--all-features` instead enabled an import encoding that Node
26.12.1 rejected. The command above produced a usable core module.

For an isolated comparison I kept the same translator and sysroot across
all three builds. I ran the editor's translation and build functions
under Node on 46 console examples, Lisp and all four x2cui applications.
SHA-256 matched for the generated C and headers, 51 application modules
and 10 helper builds. Independent packages can embed different temporary
paths for `private/loop.x` in `loop.o` and its linked helpers.

With the empty archive, I ran the browser bootstrap with the vendor
module and again with the optimized module. Both generations in each
run reproduced the recorded 6,271,081-byte compiler. The checks cover
the current x2c inputs and command lines. Tools relying on YoWASP's
own sysroot need the original distribution.
