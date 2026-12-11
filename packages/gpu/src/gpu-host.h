#pragma once
#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>
#include <string.h>

typedef struct GpuContext GpuContext;
typedef struct GpuTexture GpuTexture;
typedef struct GpuBufferHandle GpuBufferHandle;
typedef struct GpuKernel GpuKernel;
typedef struct GpuPipeline GpuPipeline;
typedef struct GpuShader GpuShader;

typedef struct GpuFrame {
    float width_px, height_px, dt;
} GpuFrame;

typedef enum GpuShape { GPU_DISC, GPU_SEGMENT, GPU_MESH, GPU_IMAGE } GpuShape;
typedef enum GpuBlend { GPU_OPAQUE, GPU_OVER, GPU_ADDITIVE } GpuBlend;

typedef struct GpuView {
    float x, y, sx, sy;
    float opacity, width_px;
    float color[4];
    uint32_t clip_x, clip_y, clip_width, clip_height;
} GpuView;

typedef void (*GpuSetup)(GpuContext *);
typedef void (*GpuDraw)(GpuContext *, GpuFrame);
typedef void (*GpuRead)(const void *, size_t);

int gpu_run(const char *, GpuSetup, GpuDraw);
GpuBufferHandle *gpu_buffer(GpuContext *, size_t);
void gpu_write(GpuContext *, GpuBufferHandle *, size_t offset, const void *, size_t bytes);
GpuPipeline *gpu_shapes(GpuContext *, GpuShape, GpuBlend, bool offscreen);
void gpu_target(GpuContext *, GpuTexture *);
void gpu_resize_image(GpuContext *, GpuTexture *, uint32_t width, uint32_t height);
void gpu_draw_shapes(GpuContext *, GpuPipeline *, GpuBufferHandle *, GpuBufferHandle *,
                      unsigned count, GpuView);
GpuTexture *gpu_texture(GpuContext *, uint32_t width, uint32_t height, bool smooth);
void gpu_write_image(GpuContext *, GpuTexture *, uint32_t x, uint32_t y,
                      uint32_t width, uint32_t height, const void *, uint32_t stride);
void gpu_draw_image(GpuContext *, GpuPipeline *, GpuTexture *, GpuView);
GpuShader *gpu_shader(GpuContext *, const char *);
GpuKernel *gpu_compute(GpuContext *, GpuShader *, const char *);
GpuPipeline *gpu_triangles(GpuContext *, GpuShader *, const char *, const char *, bool additive);
void gpu_uniforms(GpuContext *, const void *, size_t);
void gpu_dispatch(GpuContext *, GpuKernel *, GpuBufferHandle *, unsigned);
void gpu_draw_instances(GpuContext *, GpuPipeline *, GpuBufferHandle *, unsigned, unsigned);
void gpu_read(GpuContext *, GpuBufferHandle *, GpuRead);
void gpu_overlay(GpuContext *, const char *);
void gpu_slider(GpuContext *, const char *, int *, int, int, int);
void gpu_close(GpuContext *);
