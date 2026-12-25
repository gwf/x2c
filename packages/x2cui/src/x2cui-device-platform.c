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
int x2c_camera_start(int rear) { (void) rear; return -1; }
int x2c_camera_status(void) { return -1; }
int x2c_camera_facing(void) { return 0; }
void x2c_camera_stop(void) {  }
int x2c_camera_frame(void *rgba, int width, int height, int *dimensions) { (void) rgba; (void) width; (void) height; (void) dimensions; return -1; }
int x2c_photo_start(void) { return -1; }
int x2c_photo_status(void) { return -1; }
void x2c_photo_stop(void) {  }
int x2c_photo_read(void *rgba, int width, int height, int *dimensions) { (void) rgba; (void) width; (void) height; (void) dimensions; return -1; }
int x2c_motion_start(void) { return -1; }
int x2c_motion_read(void *values) { (void) values; return -1; }
void x2c_motion_stop(void) {  }
int x2c_location_start(int watch) { (void) watch; return -1; }
int x2c_location_read(void *values) { (void) values; return -1; }
void x2c_location_stop(void) {  }
#endif
