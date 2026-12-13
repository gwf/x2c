#include "x2c.x"
#include "ffi.x"

$array.of(Counts, unsigned, box: 1);
static void _release(void *ptr) { free(ptr); }
$ffi.handle(Owned, void *, _release, 1);

unsigned freed_array(void) {
  Counts counts = Counts.new();
  counts.push(1);
  counts.var().counts().free();
  return counts[0];
}

void *freed_handle(void) {
  Owned handle = Owned.wrap(NULL);
  xfree(handle.var().owned());
  return handle.native();
}

Var escaped_handle(void) {
  auto {
    Owned handle = Owned.wrap(NULL);
    return handle;
  }
  return void;
}

Var other_tag(void) {
  Var value = [1];
  value.buffer_payload().free();
  return value;
}

// A zero-initialized result slot does not allocate a fresh element.
$array.of(Rows, Array);
$map.of(RowsByKey, int, Array);
