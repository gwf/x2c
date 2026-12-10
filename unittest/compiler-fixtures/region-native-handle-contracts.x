#include "ffi.x"

static void _drop(int *resource) { (void) resource; }
$ffi.handle(NativeHandle, int *, _drop);

NativeHandle escapes(int *resource) {
  auto NativeHandle handle = NativeHandle.wrap(resource);
  return handle;
}

int read_released(int *resource) {
  NativeHandle handle = NativeHandle.wrap(resource);
  handle.close();
  return *handle.value;
}
