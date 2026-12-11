#include "gpu-host.h"

typedef GpuContext *Gpu;
typedef GpuBufferHandle *GpuBuffer;
typedef GpuKernel *Compute;
typedef GpuPipeline *Pipeline;
typedef GpuShader *Shader;
typedef GpuFrame Frame;
typedef GpuTexture *Texture;
typedef GpuView View2D;

meta native List gpu_kernel_support(List function);

/** Preserves the CPU function and adds NAME_shader, NAME_compute, and NAME_dispatch. */
macro Decorator $gpu.kernel(Unit $function) {
  $function
  @gpu_kernel_support($function)
}

int Gpu.run(const char *title, GpuSetup setup, GpuDraw draw) =>
  gpu_run(title, setup, draw);

/** Creates a persistent buffer usable as storage and as a vertex buffer. */
GpuBuffer Gpu.buffer(Gpu gpu, size_t bytes) => gpu_buffer(gpu, bytes);

/** Writes a byte range in a persistent GPU buffer. */
void Gpu.write(Gpu gpu, GpuBuffer buffer, size_t offset, const void *data, size_t bytes) =>
  gpu_write(gpu, buffer, offset, data, bytes);

/** Creates a reusable disc, segment, or triangle batch with its own camera. */
Pipeline Gpu.shapes(Gpu gpu, GpuShape shape, GpuBlend blend) =>
  gpu_shapes(gpu, shape, blend, false);

/** Creates a shape batch for use with an RGBA8 offscreen target. */
Pipeline Gpu.offscreen_shapes(Gpu gpu, GpuShape shape, GpuBlend blend) =>
  gpu_shapes(gpu, shape, blend, true);

/** Chooses the target for subsequent draws. Null restores the window. */
void Gpu.target(Gpu gpu, Texture target) => gpu_target(gpu, target);

void Gpu.resize_image(Gpu gpu, Texture target, uint32_t width, uint32_t height) =>
  gpu_resize_image(gpu, target, width, height);

/** Draws once per frame per batch. Disc inputs are float4 centers and
    (red, green, blue, radius) styles. Segment inputs are float4 centers and
    uint2 endpoints. Mesh inputs are float2/RGBA vertices and uint32 indices. */
void Gpu.draw_shapes(Gpu gpu, Pipeline batch, GpuBuffer points, GpuBuffer data,
                     unsigned count, View2D view) =>
  gpu_draw_shapes(gpu, batch, points, data, count, view);

/** Creates a persistent RGBA8 image and its sampler. */
Texture Gpu.texture(Gpu gpu, uint32_t width, uint32_t height, bool smooth) =>
  gpu_texture(gpu, width, height, smooth);

void Gpu.write_image(Gpu gpu, Texture image, uint32_t x, uint32_t y,
                     uint32_t width, uint32_t height, const void *rgba, uint32_t stride) =>
  gpu_write_image(gpu, image, x, y, width, height, rgba, stride);

/** Draws an image through a GPU_IMAGE pipeline. The camera maps the unit
    rectangle into framebuffer pixels. Its color tints the image. */
void Gpu.draw_image(Gpu gpu, Pipeline batch, Texture image, View2D view) =>
  gpu_draw_image(gpu, batch, image, view);

/** Compiles WGSL supplied by the caller. */
Shader Gpu.shader(Gpu gpu, const char *wgsl) => gpu_shader(gpu, wgsl);

Compute Gpu.compute(Gpu gpu, Shader shader, const char *entry) =>
  gpu_compute(gpu, shader, entry);

/** Uses one float4 per instance at vertex location 0. */
Pipeline Gpu.triangles(Gpu gpu, Shader shader, const char *vertex, const char *fragment) =>
  gpu_triangles(gpu, shader, vertex, fragment, false);

/** Adds the fragment color weighted by its alpha to the existing pixel. */
Pipeline Gpu.additive_triangles(Gpu gpu, Shader shader, const char *vertex,
                                const char *fragment) =>
  gpu_triangles(gpu, shader, vertex, fragment, true);

/** Uploads the frame parameters at group 0, binding 0. Call once per frame. */
void Gpu.uniforms(Gpu gpu, const void *data, size_t bytes) =>
  gpu_uniforms(gpu, data, bytes);

/** Binds the storage buffer at group 0, binding 1. */
void Gpu.dispatch(Gpu gpu, Compute kernel, GpuBuffer storage, unsigned groups_x) =>
  gpu_dispatch(gpu, kernel, storage, groups_x);

void Gpu.draw_instances(Gpu gpu, Pipeline pipeline, GpuBuffer instances,
                        unsigned vertices, unsigned count) =>
  gpu_draw_instances(gpu, pipeline, instances, vertices, count);

/** Copies the buffer after earlier work in the frame. The callback borrows the
    bytes for the duration of the call. Failure supplies NULL and zero bytes. */
void Gpu.read(Gpu gpu, GpuBuffer buffer, GpuRead callback) =>
  gpu_read(gpu, buffer, callback);

/** Displays a small status line over the surface. The host copies the text. */
void Gpu.overlay(Gpu gpu, const char *text) => gpu_overlay(gpu, text);

/** Binds an integer slider to application storage that lives for the run. */
void Gpu.slider(Gpu gpu, const char *title, int *value, int min, int max, int step) =>
  gpu_slider(gpu, title, value, min, max, step);

void Gpu.close(Gpu gpu) => gpu_close(gpu);
