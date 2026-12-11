#include "ffi.x"

static void _release(int *value) { (void) value; }

$ffi.handle(RegionHandle, int *, _release, 1);

RegionHandle escaped_handle(int *value) {
  auto RegionHandle handle = RegionHandle.wrap(value);
  return handle;
}
