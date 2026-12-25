#include "x2cui-device-platform.h"

/* Native applications have no browser device host. */
#ifndef __EMSCRIPTEN__
int x2c_mic_capture_state(void) { return -1; }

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
