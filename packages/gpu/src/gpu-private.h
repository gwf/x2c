#pragma once
#include "gpu-raw.h"

typedef struct GpuHost {
    void *context;
    void (*overlay)(void *, const char *);
    void (*slider)(void *, const char *, int *, int, int, int);
} GpuHost;

GpuContext *gpu_create(WGPUInstance, WGPUSurface, GpuSetup, GpuDraw, GpuHost);
bool gpu_frame(GpuContext *, uint32_t, uint32_t, double);
void gpu_destroy(GpuContext *);
bool gpu_failed(const GpuContext *);
