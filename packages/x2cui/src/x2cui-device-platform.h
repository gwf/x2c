#ifndef X2CUI_DEVICE_PLATFORM_H
#define X2CUI_DEVICE_PLATFORM_H

#include <stdint.h>

/* Imports supplied by the browser SDK's file-picker.mjs. */
int x2c_device_pick(int mode);
int x2c_device_metadata(void *buffer, uint32_t capacity);

#endif
