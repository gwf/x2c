# The x2c Python package

`import name` in Python compiles `name.x` and returns a module whose
functions are the public functions of that file. The book chapter
[Call x2c from Python](../../docs/src/guide/python.md) describes what a
user sees. This page describes how the package is built and checked.

This package is not an x2c library package: nothing imports it from x2c,
and `packages/Makefile` does not list it. Its checks are optional.

## Build the wheel

```sh
make python-wheel
```

The target installs the checkout's toolchain into `builds/home`, builds
the bridge, and writes `builds/dist/x2c-<version>-cp312-abi3-<platform>.whl`.
The wheel holds the compiler, the build driver, the runtime archive and
headers, the bridge, the import hook, and type stubs. Nothing is uploaded.

## Print the scoreboard

```sh
python3 packages/python/harness/scoreboard.py
```

The scoreboard prints one row for each acceptance measure and one cell for
each platform, from the results recorded under `builds/scoreboard/`. A
cell with no recorded result prints `not run`.

```sh
make python-check                                        # macOS or Linux host
python3 packages/python/harness/scoreboard.py linux      # Linux x86-64 containers
python3 packages/python/harness/scoreboard.py run --scale 0.02 hostile
```

`run` installs the wheel into a fresh virtual environment in a temporary
directory and runs each row there. `linux` copies the checkout into a
container, builds it, runs the rows inside, and runs the install row in a
fresh container of each CPython image. `--scale` shrinks every count for a
trial; a row is green only at scale 1, and a trial never replaces a recorded
full-scale result.

`--jobs N` (4 unless given) is the most processes a row runs at once and the
CPU limit of each Linux container. The emulated Linux build is slow and
takes every CPU it is allowed. Run the speed row on an otherwise idle
machine; its numbers are wrong under load. A Linux speed result from a
container that the host emulates says so in its cell.

A row whose process ends without a result is red. Its cell gives the exit
reason, the last case the row recorded, and the end of its output. A
hostile worker that dies is reported with its signal and the call each of
its threads had begun.

## Layout

| Path | Holds |
| --- | --- |
| `src/` | the bridge, an x2c module over the CPython stable ABI |
| `x2c/` | the Python package: build cache, loader, stubs, value classes |
| `_x2c_hook.py`, `x2c.pth` | the import finder and the line that installs it |
| `wheel.py` | stages the package and packs the wheel |
| `harness/scoreboard.py` | prints and runs the scoreboard |
| `harness/rows/` | one program for each row |
| `harness/cases/` | the x2c sources the rows import |

## How a call works

The bridge is `x2c/_core.abi3.so`, a runtime image: a shared object built
with `x2c build --kind module --export-runtime` that holds the one copy
of the x2c runtime in the process. Each imported source file is a module
built with `x2c build --kind module --function-report`. It leaves the
runtime undefined and binds to the bridge's copy when Python loads it.

The function report lists every public function with the Var tag of each
argument and result. The bridge plans each function's conversions from
that report when the module loads, so a call converts arguments, calls
the function's `Func`, and converts the result without a lookup by name.

Each call from Python runs in its own x2c region, which the bridge frees
when the call returns. A result that is a handle keeps that region alive
until Python drops the handle.
