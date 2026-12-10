#pragma once
#include "gpu-host.h"
#include <webgpu/webgpu.h>

/* Borrowed handles. Encoder and drawable view are valid during the draw callback. */
WGPUDevice gpu_device(GpuContext *);
WGPUQueue gpu_queue(GpuContext *);
WGPUCommandEncoder gpu_encoder(GpuContext *);
WGPUTextureView gpu_drawable(GpuContext *);
WGPUTextureFormat gpu_format(GpuContext *);
WGPUBuffer gpu_buffer_handle(GpuBufferHandle *);
WGPUTexture gpu_texture_handle(GpuTexture *);

/* Attached hosts own their window and call gpu_frame from the host loop. */
/* Native callers may poll once per host tick or wait during setup. */
int gpu_ready(GpuContext *);
void gpu_set_context(GpuContext *, void *);
void *gpu_context(GpuContext *);
GpuContext *gpu_attach(WGPUInstance, WGPUSurface, GpuSetup, GpuDraw);
GpuContext *gpu_attach_cocoa(void *window, GpuSetup, GpuDraw);
GpuContext *gpu_attach_x11(void *display, uint64_t window, GpuSetup, GpuDraw);
GpuContext *gpu_attach_canvas(const char *selector, GpuSetup, GpuDraw);
bool gpu_frame(GpuContext *, uint32_t width, uint32_t height, double now);
void gpu_destroy(GpuContext *);
bool gpu_failed(const GpuContext *);
