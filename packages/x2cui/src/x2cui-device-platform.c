#include "x2cui-device-platform.h"

/* Native applications have no browser file picker. */
#ifndef __EMSCRIPTEN__
int x2c_device_pick(int mode) {
  (void) mode;
  return -5;
}

int x2c_device_metadata(void *buffer, uint32_t capacity) {
  (void) buffer;
  (void) capacity;
  return -5;
}
#endif
