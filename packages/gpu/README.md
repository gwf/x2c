# gpu.x

Use `import "gpu"` to open a native window or a browser canvas and run the same x2c frame
callback on either target. The [disc example](examples/discs.x) runs one
compute pass and one instanced draw for 300,000 moving discs. Its
[WGSL shader](examples/discs.wgsl) initializes and advances the particles.
The draw reads the same GPU buffer and assigns each particle a stable color.
Additive blending makes overlapping discs brighter without sorting. Only the
frame parameters are uploaded during ordinary animation. The overlay updates
twice per second with the particle count, average frame cadence and interval,
and physical framebuffer size.

Use the sliders to show 10,000 to 1,000,000 discs, set their diameter to 1 to
12 physical pixels, select 1 to 6 colors, or set speed from 0% to 400%.
The demo starts at 300,000 discs and 100% speed. At 0%, the positions pause
while the other sliders stay active. Reducing the count pauses the hidden
particles until they are shown again.

## Run the example

The native profiles support macOS arm64 with the macOS 15 SDK or later,
and Linux x86-64 with X11.
The browser profile uses Emscripten and a Chrome build with WebGPU and
WebAssembly Memory64. Use the matching x2c build and runtime.

```sh
make wasm-runtime
make -C packages/gpu run-discs
make -C packages/gpu serve-discs
```

Open [the local viewer](http://127.0.0.1:4418/). Use `PORT_NUMBER` to choose
another port. Set `X2C` and `WASM_RUNTIME` to absolute paths if you already
have matching installed tools. The dependency downloads are pinned in the
[profile](PROFILE.md). Both targets import an independently staged `gpu`
archive and compile the same application and embedded shader.

## Package interface

- `Gpu.run` opens the host and calls setup once the device is ready. The frame
  callback receives physical framebuffer dimensions and elapsed seconds.
  On the web the callbacks run after `main` returns, so callback state needs
  application lifetime. The package releases its handles when the host closes.
- Create storage/vertex buffers, shaders and pipelines during setup. Compute
  shaders receive the frame uniform at group 0 binding 0 and a storage buffer
  at binding 1. The drawing pipeline receives the same uniform and one
  `float32x4` attribute per instance. The first draw clears the drawable.
- Write one uniform block per frame. Its size stays fixed for the lifetime of
  the run. Use a size and layout compatible with each shader that reads it.
  The package encodes dispatches and draws in the order the callback calls them.
- `Gpu.read` schedules an asynchronous buffer copy. A run supports one pending
  read. The callback can use the returned bytes until it returns. Animation
  needs no readback.

## Experimental compute kernels

`$gpu.kernel()` keeps an ordinary x2c function for CPU calls and emits
`NAME_shader()`, `NAME_compute(gpu)`, and
`NAME_dispatch(gpu, compute, buffer, params)`. The shader text is generated
while x2c compiles the application. No shader file or embedding rule is
needed. See [the scalar example](tests/kernel-generated.x) and the
[struct example](tests/kernel-struct.x). Hand-written WGSL and the existing
`Gpu` methods remain available.

The current decorator accepts a `static void NAME(unsigned index, Params p,
Storage *values)` function. `Params` has exactly four scalar fields, each
`float` or `uint32_t`, with a final `uint32_t count`. The generated dispatch
packs those fields into four 32-bit words in declaration order. It therefore
does not need a padding member in the x2c struct. The storage element is
`float`, a two- or four-component float vector, `float[4]`, or a struct of
one to four 32-bit scalar fields. Each invocation accesses its own storage
element; component access uses literal indices 0 through 3. The dispatch
uses 64 threads per workgroup and skips indices at or above `count`.

The body accepts initialized scalar locals (`float`, `unsigned`, `int`, or
`bool`), scalar literals and field/index reads, `+`, `-`, `*`, `/`, comparisons,
assignment, `+=`, `-=`, `++`, `--`, `if`/`else`, and `for` loops with a scalar
initializer. A call can inline an earlier decorated kernel in the same source
file when all three parameter names match. The decorator rejects other syntax
at a source location. In particular, casts, library calls, global variables,
other buffer indices, arbitrary array bounds, and general vector operations
are outside this prototype.

The optional offscreen and browser examples compare GPU readback against the
ordinary CPU function. Run `make builds/kernel-generated-offscreen` or
`make builds/web/kernel-generated.js builds/web/kernel-generated.html` in
this package. `tools/random-kernels.py` builds twelve seeded scalar cases
for both targets after the native and Wasm package stages exist; its browser
pages are placed in `builds/web/random` for headless Chrome testing.

## Install the package

Use an x2c installation built from the same revision as the package.
Pass `GPU=1` to `make -C packages check` to include the package in a
full local package check.

```sh
make -C packages/gpu native-stage PREFIX=/path/to/x2c X2C=/path/to/x2c/bin/x2c
make -C packages/gpu stage PREFIX=/path/to/x2c X2C=/path/to/x2c/bin/x2c \
  WASM_RUNTIME=/path/to/x2c/lib/wasm/libx2c.a
```

The first command installs the native bundle. The second also installs the
Wasm64 archive, headers and Emdawnwebgpu port. Use the installed
`packages/gpu/tools/wasm-cc` to link the browser application.

With `gpu` and `x2cui` installed in the same prefix, run
`make check-installed PREFIX=/path/to/x2c X2C=/path/to/x2c/bin/x2c` from
this package. The check imports both packages, links the GPU runtime,
and renders a CUI heading offscreen.

## Verify movement

Run `make check-offscreen` in this package on macOS for the Metal test
with no desktop window. Run `builds/discs --verify` from this package, or add `?verify` to the browser
URL and inspect the console. The fixed-step check reads back the initial
positions and the positions after one step, then checks the wrap rule for
all 300,000 particles. Success prints `Verified 300000 particle positions`.
Use `--verify-resize` or `?verify-resize` to put a resize between the two
samples. Resize the drawable once the program prints `Ready to verify resize`.

Use `--bench` or `?bench` to report callback intervals after one second of
warm-up at the current physical framebuffer size. The program reports another
sample after resize.

## Shared shape batches

Run the scatterplot with `make -C packages/gpu run-scatter`. Build its browser
version with `make -C packages/gpu web-scatter` and serve `builds/web`. The
scatterplot and the particle field use the same disc pipeline. The plot also
draws indexed triangles, endpoint-indexed segments, and a textured quad.
Pan and zoom update the camera while positions, styles, and indices stay resident.

The installed package includes `gpu-raw.h` and its pinned `webgpu/webgpu.h`.
Use the raw interface for WebGPU operations outside the ordinary x2c API.
Borrow the device and queue for the session and the command encoder and drawable
during the frame callback. Applications must keep owned resource references
alive through their use and must not submit the borrowed encoder themselves.
