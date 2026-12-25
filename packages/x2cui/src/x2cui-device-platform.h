#ifndef X2CUI_DEVICE_PLATFORM_H
#define X2CUI_DEVICE_PLATFORM_H

#include <stdint.h>

/* Imports supplied by the browser SDK. */
int x2c_mic_capture_state(void);
int x2c_device_pick(int mode);
int x2c_device_metadata(void *buffer, uint32_t capacity);

int x2c_camera_start(int rear);
int x2c_camera_status(void);
int x2c_camera_facing(void);
void x2c_camera_stop(void);
int x2c_camera_frame(void *rgba, int width, int height, int *dimensions);
int x2c_photo_start(void);
int x2c_photo_status(void);
void x2c_photo_stop(void);
int x2c_photo_read(void *rgba, int width, int height, int *dimensions);
int x2c_motion_start(void);
int x2c_motion_read(void *values);
void x2c_motion_stop(void);
int x2c_location_start(int watch);
int x2c_location_read(void *values);
void x2c_location_stop(void);

#endif
