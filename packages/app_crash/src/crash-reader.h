#pragma once

// Fits the Linux task name including its terminating NUL.
#define X2C_TEST_THREAD "x2c-test-run"

// A single OS incident. Only the opaque key is persisted. Date and version
// identify the crashed build in the local banner, separate from the preview.
struct crash_report {
    char key[256], date[11], version[128], text[16384];
};

int app_crash_read(const char *id, const char *executable, const char *seen,
                   struct crash_report *result);
