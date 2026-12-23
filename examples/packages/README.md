# Creating and using packages

These examples cover creating a package, combining packages, and using each
maintained third-party adapter.

- [greet](greet/): a minimal package used by the
  [Greet example](../power/greet-client.x). This is part of `make examples`.
  Releases publish it as a source package; install it and build a program
  that imports it:

  ```sh
  x2c install greet
  x2c build --output greet-client greet-client.x
  ./greet-client
  ```

  From a checkout, `x2c install ./examples/packages/greet` installs the
  directory instead.
- [HTTP and JSON releases](http-json-releases/): an application that combines
  libcurl requests with yyjson parsing. Its local fixture test is part of
  the optional `make packages-check`.

## Package examples

Third-party examples live beside their adapters under the repository's
`packages/` directory. Follow the links below to their source and build
instructions.

| Examples | Purpose | Package instructions |
| --- | --- | --- |
| [pcre2](../../packages/pcre2/examples/) | Regular expressions and named captures | [PCRE2](../../packages/pcre2/README.md) |
| [yyjson](../../packages/yyjson/examples/) | JSON parsing and writing | [yyjson](../../packages/yyjson/README.md) |
| [libcurl](../../packages/libcurl/examples/) | HTTP requests and transfers | [libcurl](../../packages/libcurl/README.md) |
| [termbox2](../../packages/termbox2/examples/) | Interactive terminal applications | [termbox2](../../packages/termbox2/README.md) |
| [blis](../../packages/blis/examples/) | Matrix and vector computations | [BLIS](../../packages/blis/README.md) |
| [libuv](../../packages/libuv/examples/) | Event loops, processes, and networking | [libuv](../../packages/libuv/README.md) |
| [raylib](../../packages/raylib/examples/) | Images, charts, and optional windows | [raylib](../../packages/raylib/README.md) |
| [sqlite](../../packages/sqlite/examples/) | Databases, bound parameters, and row Lists | [SQLite](../../packages/sqlite/README.md) |
| [torch](../../packages/torch/examples/) | Tensors, training, MNIST, and TorchScript over libtorch | [torch](../../packages/torch/README.md) |
| [autodiff](../../packages/autodiff/examples/) | Generated derivatives and gradient fitting | [autodiff](../../packages/autodiff/README.md) |
| [x2cui](../../packages/x2cui/examples/) | Windows and drawn UI components | [x2cui](../../packages/x2cui/README.md) |
| [gpu](../../packages/gpu/examples/) | Experimental native and WebGPU rendering | [gpu](../../packages/gpu/README.md) |

## Build and run

From the repository root, build all packages and their examples, then play
Game of Life:

```sh
make packages
./packages/termbox2/builds/game-of-life
```

This builds x2c, the dependencies, adapters, and example executables without
running tests or requiring Expect. The second command runs the game in your
terminal; press any key to quit.

To build and play only Game of Life after building x2c:

```sh
make -C packages/termbox2 run-life-interactive
```

Use the package Makefile rather than running its source directly with
`x2c run`: it supplies the package search paths, native headers, and link
settings.

Each package README lists its example commands. The first build may download
its pinned native dependency; later builds reuse the shared cache. The
optional `make packages-check` runs the checked adapters listed in
`packages/Makefile`, outside ordinary `make examples`.
