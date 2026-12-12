# Load native functions

Build a native application with `x2c build --export-runtime` to let
loaded functions use its runtime. Include `native-module.x` in the host.
For example, save this function in `math.x`.

```x2c
long square(long n) => n * n;
```

The host can compile the file and look up the public function by name.

<!-- ignore: requires an adjacent math.x module file and a host built with --export-runtime -->
```x2c,ignore
#include "native-module.x"

int main(void) {
  NativeModule module = NativeModule.build("math.x");
  Func square = module["square"];
  printf("%ld\n", square(7).integer());
  return 0;
}
```

`module.names()` lists the exported functions. Lookup returns NULL for an
unknown name. To compile the module separately, build it with
`--kind module`. On macOS, `--loader` names the host, and the linker then
reports a runtime function that host lacks.

```sh
x2c build --export-runtime -o host host.x
x2c build --kind module --loader ./host -o math.so math.x
```

The complete example is in `examples/apps/native-functions/`. Build
`host.x` with `--export-runtime` and run `./host math.x` to print 49.

Pass the resulting path to `NativeModule.load`. The loader verifies the
compiler stamp before opening the image. Functions run in the host process
with its privileges and its Scope and Error conventions.

`NativeModule.build` uses the configured x2c installation and C toolchain.
It caches the compiled image under `X2C_CACHE_DIR` or in your x2c cache. The
cache key includes the source contents, path, host, and compiler stamp.

Changing the source produces a new image. Every image you load stays mapped
until the process exits. A `Func` you saved before the change still calls
the original implementation. For a new lookup, the module handle you pass
determines which implementation you get.

Load modules that register new descriptors before the first successful
`Thread.start`. After that point, modules can still add functions that use
existing types. Native modules require a supported POSIX dynamic loader.
