#pragma once
#include <stddef.h>

// Read a newer OS incident for this application. Results contain only
// display-safe fields. The opaque key orders incidents within this app.
int app_crash_read(const char *id, const char *executable, const char *seen,
                   char *key, size_t key_size, char *text, size_t size);
