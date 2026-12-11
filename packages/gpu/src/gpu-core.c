#include "gpu-private.h"
#include <stdatomic.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

extern const char gpu_shapes_wgsl[];

struct GpuBufferHandle {
    WGPUBuffer handle;
    size_t bytes;
    GpuBufferHandle *next;
};

struct GpuTexture {
    WGPUTexture handle;
    WGPUTextureView view;
    WGPUSampler sampler;
    uint32_t width, height;
    uint64_t generation;
    bool painted;
    GpuTexture *next;
};

struct GpuShader {
    WGPUShaderModule handle;
    GpuShader *next;
};

struct GpuKernel {
    WGPUComputePipeline handle;
    WGPUBindGroup bindings;
    GpuBufferHandle *storage;
    GpuKernel *next;
};

typedef struct ShapeDraw {
    WGPUBindGroup bindings;
    WGPUBuffer view;
    GpuBufferHandle *centers;
    uint64_t image_generation;
    struct ShapeDraw *next;
} ShapeDraw;

struct GpuPipeline {
    WGPURenderPipeline handle;
    WGPUBindGroup bindings;
    ShapeDraw *draws, **next_draw;
    GpuShape shape;
    GpuPipeline *next;
};

typedef struct GpuReadback {
    GpuContext *gpu;
    WGPUBuffer buffer;
    GpuRead callback;
} GpuReadback;

struct GpuContext {
    WGPUInstance instance;
    WGPUSurface surface;
    WGPUAdapter adapter;
    WGPUDevice device;
    WGPUQueue queue;
    WGPUTextureFormat format;
    WGPUCompositeAlphaMode alpha;
    WGPUCommandEncoder encoder;
    WGPUTextureView target;
    GpuTexture *offscreen;
    WGPUBuffer uniforms;
    size_t uniform_bytes;
    GpuReadback *readback;
    bool read_requested;
    GpuSetup setup;
    GpuDraw draw;
    GpuHost host;
    GpuBufferHandle *buffers;
    GpuTexture *textures;
    uint64_t next_texture_generation;
    GpuShader *shaders;
    GpuShader *shape_shader;
    GpuKernel *kernels;
    GpuPipeline *pipelines;
    uint32_t width, height;
    double previous;
    bool setup_done, painted, closed, destroying;
    atomic_bool failed;
};

static WGPUStringView string_view(const char *text) {
    return (WGPUStringView){ text, WGPU_STRLEN };
}

static void report(GpuContext *gpu, const char *operation, WGPUStringView message) {
    if (message.length == WGPU_STRLEN) message.length = message.data ? strlen(message.data) : 0;
    fprintf(stderr, "%s: %.*s\n", operation, (int)message.length,
            message.data ? message.data : "");
    atomic_store(&gpu->failed, true);
}

static void device_lost(WGPUDevice const *device, WGPUDeviceLostReason reason,
                        WGPUStringView message, void *user, void *unused) {
    if (reason != WGPUDeviceLostReason_Destroyed &&
        reason != WGPUDeviceLostReason_CallbackCancelled)
        report(user, "WebGPU device lost", message);
}

static void device_error(WGPUDevice const *device, WGPUErrorType type,
                         WGPUStringView message, void *user, void *unused) {
    report(user, "WebGPU device error", message);
}

static void device_ready(WGPURequestDeviceStatus status, WGPUDevice device,
                         WGPUStringView message, void *user, void *unused) {
    GpuContext *gpu = user;
    if (status == WGPURequestDeviceStatus_Success) {
        gpu->device = device;
        gpu->queue = wgpuDeviceGetQueue(device);
    } else if (status != WGPURequestDeviceStatus_CallbackCancelled) {
        report(gpu, "Could not open WebGPU device", message);
    }
}

static void adapter_ready(WGPURequestAdapterStatus status, WGPUAdapter adapter,
                          WGPUStringView message, void *user, void *unused) {
    GpuContext *gpu = user;
    if (status == WGPURequestAdapterStatus_CallbackCancelled) return;
    if (status != WGPURequestAdapterStatus_Success) {
        report(gpu, "Could not find WebGPU adapter", message);
        return;
    }
    gpu->adapter = adapter;
    WGPUSurfaceCapabilities caps = WGPU_SURFACE_CAPABILITIES_INIT;
    if (wgpuSurfaceGetCapabilities(gpu->surface, adapter, &caps) != WGPUStatus_Success ||
        !caps.formatCount || !caps.alphaModeCount) {
        wgpuSurfaceCapabilitiesFreeMembers(caps);
        report(gpu, "WebGPU", string_view("Surface is incompatible with the adapter"));
        return;
    }
    gpu->format = caps.formats[0];
    for (size_t i = 0; i < caps.formatCount; i++)
        if (caps.formats[i] == WGPUTextureFormat_BGRA8Unorm ||
            caps.formats[i] == WGPUTextureFormat_RGBA8Unorm) {
            gpu->format = caps.formats[i];
            break;
        }
    gpu->alpha = caps.alphaModes[0];
    wgpuSurfaceCapabilitiesFreeMembers(caps);

    WGPUDeviceDescriptor desc = WGPU_DEVICE_DESCRIPTOR_INIT;
    desc.deviceLostCallbackInfo.mode = WGPUCallbackMode_AllowProcessEvents;
    desc.deviceLostCallbackInfo.callback = device_lost;
    desc.deviceLostCallbackInfo.userdata1 = gpu;
    desc.uncapturedErrorCallbackInfo.callback = device_error;
    desc.uncapturedErrorCallbackInfo.userdata1 = gpu;
    wgpuAdapterRequestDevice(adapter, &desc, (WGPURequestDeviceCallbackInfo){
        .mode = WGPUCallbackMode_AllowProcessEvents, .callback = device_ready,
        .userdata1 = gpu
    });
}

GpuContext *gpu_create(WGPUInstance instance, WGPUSurface surface,
                  GpuSetup setup, GpuDraw draw, GpuHost host) {
    GpuContext *gpu = calloc(1, sizeof *gpu);
    if (!gpu) return NULL;
    atomic_init(&gpu->failed, false);
    gpu->instance = instance;
    gpu->surface = surface;
    gpu->setup = setup;
    gpu->draw = draw;
    gpu->host = host;
    WGPURequestAdapterOptions options = WGPU_REQUEST_ADAPTER_OPTIONS_INIT;
    options.compatibleSurface = surface;
    wgpuInstanceRequestAdapter(instance, &options, (WGPURequestAdapterCallbackInfo){
        .mode = WGPUCallbackMode_AllowProcessEvents, .callback = adapter_ready,
        .userdata1 = gpu
    });
    return gpu;
}

GpuContext *gpu_attach(WGPUInstance instance, WGPUSurface surface, GpuSetup setup, GpuDraw draw) {
    GpuContext *gpu = instance && surface ? gpu_create(instance, surface, setup, draw, (GpuHost){0}) : NULL;
    if (!gpu) {
        if (surface) wgpuSurfaceRelease(surface);
        if (instance) wgpuInstanceRelease(instance);
    }
    return gpu;
}

int gpu_ready(GpuContext *gpu) {
    wgpuInstanceProcessEvents(gpu->instance);
    return gpu_failed(gpu) ? -1 : gpu->device != NULL;
}

static void configure(GpuContext *gpu, uint32_t width, uint32_t height) {
    WGPUSurfaceConfiguration config = WGPU_SURFACE_CONFIGURATION_INIT;
    config.device = gpu->device;
    config.format = gpu->format;
    config.usage = WGPUTextureUsage_RenderAttachment;
    config.width = width;
    config.height = height;
    config.alphaMode = gpu->alpha;
    config.presentMode = WGPUPresentMode_Fifo;
    wgpuSurfaceConfigure(gpu->surface, &config);
    gpu->width = width;
    gpu->height = height;
}

static void mapped(WGPUMapAsyncStatus, WGPUStringView, void *, void *);

bool gpu_frame(GpuContext *gpu, uint32_t width, uint32_t height, double now) {
    wgpuInstanceProcessEvents(gpu->instance);
    if (gpu->closed || gpu_failed(gpu)) return gpu->readback != NULL;
    if (!gpu->device || !width || !height) {
        gpu->previous = now;
        return true;
    }
    if (!gpu->setup_done) {
        gpu->setup_done = true;
        if (gpu->setup) gpu->setup(gpu);
    }
    if (gpu_failed(gpu) || gpu->closed) return gpu->readback != NULL;
    if (width != gpu->width || height != gpu->height) configure(gpu, width, height);

    WGPUSurfaceTexture image = WGPU_SURFACE_TEXTURE_INIT;
    wgpuSurfaceGetCurrentTexture(gpu->surface, &image);
    switch (image.status) {
    case WGPUSurfaceGetCurrentTextureStatus_SuccessOptimal:
    case WGPUSurfaceGetCurrentTextureStatus_SuccessSuboptimal:
        break;
    case WGPUSurfaceGetCurrentTextureStatus_Timeout:
        return true;
    case WGPUSurfaceGetCurrentTextureStatus_Outdated:
    case WGPUSurfaceGetCurrentTextureStatus_Lost:
        gpu->width = 0;
        return true;
    default:
        report(gpu, "WebGPU", string_view("Could not acquire the drawable"));
        return false;
    }

    gpu->target = wgpuTextureCreateView(image.texture, NULL);
    gpu->encoder = wgpuDeviceCreateCommandEncoder(gpu->device, NULL);
    gpu->painted = false;
    gpu->offscreen = NULL;
    for (GpuPipeline *p = gpu->pipelines; p; p = p->next)
        p->next_draw = &p->draws;
    gpu->draw(gpu, (GpuFrame){ width, height, gpu->previous ? now - gpu->previous : 0 });
    gpu->previous = now;
    WGPUCommandEncoder encoder = gpu->encoder;
    gpu->encoder = NULL;
    WGPUCommandBuffer cmds = wgpuCommandEncoderFinish(encoder, NULL);
    wgpuQueueSubmit(gpu->queue, 1, &cmds);
    wgpuCommandBufferRelease(cmds);
    if (gpu->read_requested) {
        gpu->read_requested = false;
        WGPUBuffer buffer = gpu->readback->buffer;
        wgpuBufferMapAsync(buffer, WGPUMapMode_Read, 0,
                           wgpuBufferGetSize(buffer), (WGPUBufferMapCallbackInfo){
            .mode = WGPUCallbackMode_AllowProcessEvents, .callback = mapped,
            .userdata1 = gpu->readback
        });
    }
    wgpuCommandEncoderRelease(encoder);
    wgpuTextureViewRelease(gpu->target);
    gpu->target = NULL;
    wgpuTextureRelease(image.texture);
#ifndef __EMSCRIPTEN__
    if (wgpuSurfacePresent(gpu->surface) != WGPUStatus_Success) gpu->width = 0;
#endif
    return gpu->readback || (!gpu_failed(gpu) && !gpu->closed);
}

bool gpu_failed(const GpuContext *gpu) { return atomic_load(&gpu->failed); }
void gpu_set_context(GpuContext *gpu, void *context) { gpu->host.context = context; }
void *gpu_context(GpuContext *gpu) { return gpu->host.context; }

void gpu_overlay(GpuContext *gpu, const char *text) {
    if (gpu->host.overlay) gpu->host.overlay(gpu->host.context, text);
}
void gpu_slider(GpuContext *gpu, const char *title, int *value, int min, int max, int step) {
    if (gpu->host.slider) gpu->host.slider(gpu->host.context, title, value, min, max, step);
}
void gpu_close(GpuContext *gpu) { gpu->closed = true; }

static WGPUBuffer make_buffer(GpuContext *gpu, uint64_t bytes, WGPUBufferUsage usage) {
    WGPUBufferDescriptor desc = WGPU_BUFFER_DESCRIPTOR_INIT;
    desc.usage = usage;
    desc.size = bytes;
    return wgpuDeviceCreateBuffer(gpu->device, &desc);
}

GpuBufferHandle *gpu_buffer(GpuContext *gpu, size_t bytes) {
    GpuBufferHandle *buffer = malloc(sizeof *buffer);
    if (!buffer) {
        report(gpu, "WebGPU", string_view("Could not allocate a buffer handle"));
        return NULL;
    }
    *buffer = (GpuBufferHandle){ make_buffer(gpu, bytes, WGPUBufferUsage_Vertex |
        WGPUBufferUsage_Storage | WGPUBufferUsage_CopySrc | WGPUBufferUsage_CopyDst | WGPUBufferUsage_Index), bytes, gpu->buffers };
    gpu->buffers = buffer;
    return buffer;
}

void gpu_write(GpuContext *gpu, GpuBufferHandle *buffer, size_t offset, const void *data, size_t bytes) {
    wgpuQueueWriteBuffer(gpu->queue, buffer->handle, offset, data, bytes);
}

WGPUDevice gpu_device(GpuContext *gpu) { return gpu->device; }
WGPUQueue gpu_queue(GpuContext *gpu) { return gpu->queue; }
WGPUCommandEncoder gpu_encoder(GpuContext *gpu) { return gpu->encoder; }
WGPUTextureView gpu_drawable(GpuContext *gpu) { return gpu->target; }
WGPUTextureFormat gpu_format(GpuContext *gpu) { return gpu->format; }
WGPUBuffer gpu_buffer_handle(GpuBufferHandle *buffer) { return buffer->handle; }
WGPUTexture gpu_texture_handle(GpuTexture *texture) { return texture->handle; }

void gpu_target(GpuContext *gpu, GpuTexture *target) {
    gpu->offscreen = target;
    if (target) target->painted = false;
}

void gpu_resize_image(GpuContext *gpu, GpuTexture *texture, uint32_t width, uint32_t height) {
    if (!width || !height) return;
    if (texture->width == width && texture->height == height) return;
    if (texture->view) wgpuTextureViewRelease(texture->view);
    if (texture->handle) wgpuTextureRelease(texture->handle);
    texture->width = width;
    texture->height = height;
    WGPUTextureDescriptor desc = WGPU_TEXTURE_DESCRIPTOR_INIT;
    desc.format = WGPUTextureFormat_RGBA8Unorm;
    desc.usage = WGPUTextureUsage_TextureBinding | WGPUTextureUsage_CopyDst |
                 WGPUTextureUsage_CopySrc | WGPUTextureUsage_RenderAttachment;
    desc.size = (WGPUExtent3D){ width, height, 1 };
    texture->handle = wgpuDeviceCreateTexture(gpu->device, &desc);
    texture->view = wgpuTextureCreateView(texture->handle, NULL);
    texture->generation = ++gpu->next_texture_generation;
}

GpuTexture *gpu_texture(GpuContext *gpu, uint32_t width, uint32_t height, bool smooth) {
    if (!width || !height) return NULL;
    GpuTexture *texture = calloc(1, sizeof *texture);
    if (!texture) {
        report(gpu, "WebGPU", string_view("Could not allocate a texture handle"));
        return NULL;
    }
    gpu_resize_image(gpu, texture, width, height);
    WGPUSamplerDescriptor sampler = WGPU_SAMPLER_DESCRIPTOR_INIT;
    sampler.minFilter = sampler.magFilter = smooth ? WGPUFilterMode_Linear : WGPUFilterMode_Nearest;
    texture->sampler = wgpuDeviceCreateSampler(gpu->device, &sampler);
    texture->next = gpu->textures;
    gpu->textures = texture;
    return texture;
}

void gpu_write_image(GpuContext *gpu, GpuTexture *image, uint32_t x, uint32_t y,
                      uint32_t width, uint32_t height, const void *pixels, uint32_t stride) {
    if (!width || !height) return;
    WGPUTexelCopyTextureInfo target = WGPU_TEXEL_COPY_TEXTURE_INFO_INIT;
    target.texture = image->handle;
    target.origin = (WGPUOrigin3D){ x, y, 0 };
    WGPUTexelCopyBufferLayout layout = WGPU_TEXEL_COPY_BUFFER_LAYOUT_INIT;
    layout.bytesPerRow = stride;
    layout.rowsPerImage = height;
    WGPUExtent3D extent = { width, height, 1 };
    wgpuQueueWriteTexture(gpu->queue, &target, pixels, (size_t)stride * (height - 1) + width * 4,
                          &layout, &extent);
}

GpuShader *gpu_shader(GpuContext *gpu, const char *wgsl) {
    GpuShader *shader = malloc(sizeof *shader);
    if (!shader) {
        report(gpu, "WebGPU", string_view("Could not allocate a shader handle"));
        return NULL;
    }
    WGPUShaderSourceWGSL source = WGPU_SHADER_SOURCE_WGSL_INIT;
    source.code = string_view(wgsl);
    WGPUShaderModuleDescriptor desc = WGPU_SHADER_MODULE_DESCRIPTOR_INIT;
    desc.nextInChain = &source.chain;
    *shader = (GpuShader){ wgpuDeviceCreateShaderModule(gpu->device, &desc), gpu->shaders };
    gpu->shaders = shader;
    return shader;
}

GpuKernel *gpu_compute(GpuContext *gpu, GpuShader *shader, const char *entry) {
    if (!shader) return NULL;
    GpuKernel *kernel = calloc(1, sizeof *kernel);
    if (!kernel) {
        report(gpu, "WebGPU", string_view("Could not allocate a compute pipeline handle"));
        return NULL;
    }
    WGPUComputePipelineDescriptor desc = WGPU_COMPUTE_PIPELINE_DESCRIPTOR_INIT;
    desc.compute.module = shader->handle;
    desc.compute.entryPoint = string_view(entry);
    kernel->handle = wgpuDeviceCreateComputePipeline(gpu->device, &desc);
    kernel->next = gpu->kernels;
    gpu->kernels = kernel;
    return kernel;
}

static GpuPipeline *render_pipeline(GpuContext *gpu, GpuShader *shader,
                                     const char *vertex, const char *fragment,
                                     WGPUVertexBufferLayout *layouts, unsigned count, GpuBlend mode,
                                     WGPUTextureFormat format) {
    if (!shader) return NULL;
    GpuPipeline *pipeline = calloc(1, sizeof *pipeline);
    if (!pipeline) {
        report(gpu, "WebGPU", string_view("Could not allocate a render pipeline handle"));
        return NULL;
    }
    WGPUColorTargetState color = WGPU_COLOR_TARGET_STATE_INIT;
    color.format = format;
    WGPUBlendState blend = {
        .color = { .operation = WGPUBlendOperation_Add, .srcFactor = WGPUBlendFactor_SrcAlpha,
                   .dstFactor = WGPUBlendFactor_One },
        .alpha = { .operation = WGPUBlendOperation_Add, .srcFactor = WGPUBlendFactor_Zero,
                   .dstFactor = WGPUBlendFactor_One }
    };
    if (mode == GPU_OVER) {
        blend.color.dstFactor = WGPUBlendFactor_OneMinusSrcAlpha;
        blend.alpha.srcFactor = WGPUBlendFactor_One;
        blend.alpha.dstFactor = WGPUBlendFactor_OneMinusSrcAlpha;
    }
    if (mode != GPU_OPAQUE) color.blend = &blend;
    WGPUFragmentState pixels = WGPU_FRAGMENT_STATE_INIT;
    pixels.module = shader->handle;
    pixels.entryPoint = string_view(fragment);
    pixels.targetCount = 1;
    pixels.targets = &color;
    WGPURenderPipelineDescriptor desc = WGPU_RENDER_PIPELINE_DESCRIPTOR_INIT;
    desc.vertex.module = shader->handle;
    desc.vertex.entryPoint = string_view(vertex);
    desc.vertex.bufferCount = count;
    desc.vertex.buffers = layouts;
    desc.fragment = &pixels;
    pipeline->handle = wgpuDeviceCreateRenderPipeline(gpu->device, &desc);
    pipeline->next_draw = &pipeline->draws;
    pipeline->next = gpu->pipelines;
    gpu->pipelines = pipeline;
    return pipeline;
}

GpuPipeline *gpu_triangles(GpuContext *gpu, GpuShader *shader,
                             const char *vertex, const char *fragment, bool additive) {
    WGPUVertexAttribute attr = WGPU_VERTEX_ATTRIBUTE_INIT;
    attr.format = WGPUVertexFormat_Float32x4;
    WGPUVertexBufferLayout layout = WGPU_VERTEX_BUFFER_LAYOUT_INIT;
    layout.stepMode = WGPUVertexStepMode_Instance;
    layout.arrayStride = 16;
    layout.attributeCount = 1;
    layout.attributes = &attr;
    return render_pipeline(gpu, shader, vertex, fragment, &layout, 1,
                           additive ? GPU_ADDITIVE : GPU_OPAQUE, gpu->format);
}

typedef struct ShapeView {
    float origin[2], scale[2], size[2], opacity, width;
    float color[4];
} ShapeView;

GpuPipeline *gpu_shapes(GpuContext *gpu, GpuShape shape, GpuBlend blend, bool offscreen) {
    static const char *const vertex[] = { "disc", "segment", "mesh", "quad" };
    static const char *const fragment[] = { "disc_color", "flat_color", "flat_color", "image_color" };
    if (!gpu->shape_shader) gpu->shape_shader = gpu_shader(gpu, gpu_shapes_wgsl);
    WGPUVertexAttribute attrs[] = { WGPU_VERTEX_ATTRIBUTE_INIT, WGPU_VERTEX_ATTRIBUTE_INIT };
    WGPUVertexBufferLayout layouts[] = { WGPU_VERTEX_BUFFER_LAYOUT_INIT, WGPU_VERTEX_BUFFER_LAYOUT_INIT };
    attrs[0].format = shape == GPU_SEGMENT ? WGPUVertexFormat_Uint32x2 : WGPUVertexFormat_Float32x2;
    attrs[1].format = WGPUVertexFormat_Float32x4;
    attrs[1].shaderLocation = 1;
    attrs[1].offset = shape == GPU_MESH ? 8 : 0;
    layouts[0].stepMode = shape == GPU_MESH ? WGPUVertexStepMode_Vertex : WGPUVertexStepMode_Instance;
    layouts[0].arrayStride = shape == GPU_MESH ? 24 : shape == GPU_SEGMENT ? 8 : 16;
    layouts[0].attributeCount = shape == GPU_MESH ? 2 : 1;
    layouts[0].attributes = attrs;
    layouts[1].stepMode = WGPUVertexStepMode_Instance;
    layouts[1].arrayStride = 16;
    layouts[1].attributeCount = 1;
    layouts[1].attributes = &attrs[1];
    unsigned count = shape == GPU_DISC ? 2 : shape == GPU_IMAGE ? 0 : 1;
    GpuPipeline *p = render_pipeline(gpu, gpu->shape_shader, vertex[shape],
                                      fragment[shape], layouts, count, blend,
                                      offscreen ? WGPUTextureFormat_RGBA8Unorm : gpu->format);
    if (p) p->shape = shape;
    return p;
}

void gpu_uniforms(GpuContext *gpu, const void *data, size_t bytes) {
    if (bytes > gpu->uniform_bytes) {
        WGPUBuffer replacement = make_buffer(gpu, bytes,
                                             WGPUBufferUsage_Uniform | WGPUBufferUsage_CopyDst);
        if (!replacement) {
            report(gpu, "WebGPU", string_view("Could not allocate a uniform buffer"));
            return;
        }
        if (gpu->uniforms) wgpuBufferRelease(gpu->uniforms);
        gpu->uniforms = replacement;
        gpu->uniform_bytes = bytes;
        for (GpuKernel *kernel = gpu->kernels; kernel; kernel = kernel->next) {
            if (kernel->bindings) wgpuBindGroupRelease(kernel->bindings);
            kernel->bindings = NULL;
            kernel->storage = NULL;
        }
        for (GpuPipeline *pipeline = gpu->pipelines; pipeline; pipeline = pipeline->next) {
            if (pipeline->bindings) wgpuBindGroupRelease(pipeline->bindings);
            pipeline->bindings = NULL;
        }
    }
    wgpuQueueWriteBuffer(gpu->queue, gpu->uniforms, 0, data, bytes);
}

static WGPUBindGroup bindings(GpuContext *gpu, WGPUBindGroupLayout layout, GpuBufferHandle *storage,
                              WGPUBuffer uniforms, size_t uniform_bytes) {
    WGPUBindGroupEntry entries[] = { WGPU_BIND_GROUP_ENTRY_INIT, WGPU_BIND_GROUP_ENTRY_INIT };
    entries[0].buffer = uniforms;
    entries[0].size = uniform_bytes;
    if (storage) {
        entries[1].binding = 1;
        entries[1].buffer = storage->handle;
        entries[1].size = storage->bytes;
    }
    WGPUBindGroupDescriptor desc = WGPU_BIND_GROUP_DESCRIPTOR_INIT;
    desc.layout = layout;
    desc.entryCount = storage ? 2 : 1;
    desc.entries = entries;
    WGPUBindGroup group = wgpuDeviceCreateBindGroup(gpu->device, &desc);
    wgpuBindGroupLayoutRelease(layout);
    return group;
}

void gpu_dispatch(GpuContext *gpu, GpuKernel *kernel, GpuBufferHandle *storage, unsigned groups) {
    if (kernel->storage != storage) {
        if (kernel->bindings) wgpuBindGroupRelease(kernel->bindings);
        kernel->bindings = bindings(gpu, wgpuComputePipelineGetBindGroupLayout(kernel->handle, 0),
                                    storage, gpu->uniforms, gpu->uniform_bytes);
        kernel->storage = storage;
    }
    WGPUComputePassEncoder pass = wgpuCommandEncoderBeginComputePass(gpu->encoder, NULL);
    wgpuComputePassEncoderSetPipeline(pass, kernel->handle);
    wgpuComputePassEncoderSetBindGroup(pass, 0, kernel->bindings, 0, NULL);
    wgpuComputePassEncoderDispatchWorkgroups(pass, groups, 1, 1);
    wgpuComputePassEncoderEnd(pass);
    wgpuComputePassEncoderRelease(pass);
}

static WGPURenderPassEncoder draw_pass(GpuContext *gpu, GpuPipeline *pipeline, WGPUBindGroup group) {
    WGPURenderPassColorAttachment color = WGPU_RENDER_PASS_COLOR_ATTACHMENT_INIT;
    GpuTexture *offscreen = gpu->offscreen;
    bool *painted = offscreen ? &offscreen->painted : &gpu->painted;
    color.view = offscreen ? offscreen->view : gpu->target;
    color.loadOp = *painted ? WGPULoadOp_Load : WGPULoadOp_Clear;
    color.storeOp = WGPUStoreOp_Store;
    color.clearValue = (WGPUColor){ 0, 0, 0, offscreen ? 0 : 1 };
    WGPURenderPassDescriptor desc = WGPU_RENDER_PASS_DESCRIPTOR_INIT;
    desc.colorAttachmentCount = 1;
    desc.colorAttachments = &color;
    WGPURenderPassEncoder pass = wgpuCommandEncoderBeginRenderPass(gpu->encoder, &desc);
    wgpuRenderPassEncoderSetPipeline(pass, pipeline->handle);
    wgpuRenderPassEncoderSetBindGroup(pass, 0, group, 0, NULL);
    *painted = true;
    return pass;
}

void gpu_draw_instances(GpuContext *gpu, GpuPipeline *pipeline, GpuBufferHandle *instances,
                         unsigned vertices, unsigned count) {
    if (!pipeline->bindings)
        pipeline->bindings = bindings(gpu, wgpuRenderPipelineGetBindGroupLayout(pipeline->handle, 0),
                                      NULL, gpu->uniforms, gpu->uniform_bytes);
    WGPURenderPassEncoder pass = draw_pass(gpu, pipeline, pipeline->bindings);
    wgpuRenderPassEncoderSetVertexBuffer(pass, 0, instances->handle, 0, instances->bytes);
    wgpuRenderPassEncoderDraw(pass, vertices, count, 0, 0);
    wgpuRenderPassEncoderEnd(pass);
    wgpuRenderPassEncoderRelease(pass);
}

static ShapeDraw *shape_draw(GpuContext *gpu, GpuPipeline *p) {
    ShapeDraw *draw = *p->next_draw;
    if (!draw) {
        draw = calloc(1, sizeof *draw);
        if (!draw) {
            report(gpu, "WebGPU", string_view("Could not allocate shape draw parameters"));
            return NULL;
        }
        draw->view = make_buffer(gpu, sizeof(ShapeView), WGPUBufferUsage_Uniform | WGPUBufferUsage_CopyDst);
        *p->next_draw = draw;
    }
    p->next_draw = &draw->next;
    return draw;
}

static WGPURenderPassEncoder shape_pass(GpuContext *gpu, GpuPipeline *p, ShapeDraw *draw, GpuView view) {
    GpuTexture *target = gpu->offscreen;
    ShapeView params = { {view.x, view.y}, {view.sx, view.sy},
                         {target ? target->width : gpu->width, target ? target->height : gpu->height},
                         view.opacity, view.width_px,
                         {view.color[0], view.color[1], view.color[2], view.color[3]} };
    wgpuQueueWriteBuffer(gpu->queue, draw->view, 0, &params, sizeof params);
    if (view.clip_width && view.clip_height) {
        uint32_t width = target ? target->width : gpu->width;
        uint32_t height = target ? target->height : gpu->height;
        uint32_t x = view.clip_x < width ? view.clip_x : width;
        uint32_t y = view.clip_y < height ? view.clip_y : height;
        uint32_t right = view.clip_width < width - x ? x + view.clip_width : width;
        uint32_t bottom = view.clip_height < height - y ? y + view.clip_height : height;
        if (right == x || bottom == y) return NULL;
        WGPURenderPassEncoder pass = draw_pass(gpu, p, draw->bindings);
        wgpuRenderPassEncoderSetScissorRect(pass, x, y, right - x, bottom - y);
        return pass;
    }
    return draw_pass(gpu, p, draw->bindings);
}

void gpu_draw_shapes(GpuContext *gpu, GpuPipeline *p, GpuBufferHandle *points, GpuBufferHandle *data,
                      unsigned count, GpuView view) {
    ShapeDraw *draw = shape_draw(gpu, p);
    if (!draw) return;
    GpuBufferHandle *centers = p->shape == GPU_SEGMENT ? points : NULL;
    if (!draw->bindings || draw->centers != centers) {
        if (draw->bindings) wgpuBindGroupRelease(draw->bindings);
        draw->bindings = bindings(gpu, wgpuRenderPipelineGetBindGroupLayout(p->handle, 0),
                                  centers, draw->view, sizeof(ShapeView));
        draw->centers = centers;
    }
    WGPURenderPassEncoder pass = shape_pass(gpu, p, draw, view);
    if (!pass) return;
    GpuBufferHandle *first = p->shape == GPU_SEGMENT ? data : points;
    wgpuRenderPassEncoderSetVertexBuffer(pass, 0, first->handle, 0, first->bytes);
    switch (p->shape) {
    case GPU_DISC:
        wgpuRenderPassEncoderSetVertexBuffer(pass, 1, data->handle, 0, data->bytes);
        wgpuRenderPassEncoderDraw(pass, 6, count, 0, 0);
        break;
    case GPU_SEGMENT:
        wgpuRenderPassEncoderDraw(pass, 6, count, 0, 0);
        break;
    case GPU_MESH:
        wgpuRenderPassEncoderSetIndexBuffer(pass, data->handle, WGPUIndexFormat_Uint32, 0, data->bytes);
        wgpuRenderPassEncoderDrawIndexed(pass, count, 1, 0, 0, 0);
        break;
    default:
        break;
    }
    wgpuRenderPassEncoderEnd(pass);
    wgpuRenderPassEncoderRelease(pass);
}

void gpu_draw_image(GpuContext *gpu, GpuPipeline *p, GpuTexture *image, GpuView view) {
    ShapeDraw *draw = shape_draw(gpu, p);
    if (!draw) return;
    if (draw->image_generation != image->generation) {
        if (draw->bindings) wgpuBindGroupRelease(draw->bindings);
        WGPUBindGroupEntry entries[] = {
            WGPU_BIND_GROUP_ENTRY_INIT, WGPU_BIND_GROUP_ENTRY_INIT, WGPU_BIND_GROUP_ENTRY_INIT
        };
        entries[0].buffer = draw->view;
        entries[0].size = sizeof(ShapeView);
        entries[1].binding = 2;
        entries[1].textureView = image->view;
        entries[2].binding = 3;
        entries[2].sampler = image->sampler;
        WGPUBindGroupDescriptor desc = WGPU_BIND_GROUP_DESCRIPTOR_INIT;
        desc.layout = wgpuRenderPipelineGetBindGroupLayout(p->handle, 0);
        desc.entryCount = 3;
        desc.entries = entries;
        draw->bindings = wgpuDeviceCreateBindGroup(gpu->device, &desc);
        wgpuBindGroupLayoutRelease(desc.layout);
        draw->image_generation = image->generation;
    }
    WGPURenderPassEncoder pass = shape_pass(gpu, p, draw, view);
    if (!pass) return;
    wgpuRenderPassEncoderDraw(pass, 6, 1, 0, 0);
    wgpuRenderPassEncoderEnd(pass);
    wgpuRenderPassEncoderRelease(pass);
}

static void mapped(WGPUMapAsyncStatus status, WGPUStringView message,
                   void *user, void *unused) {
    GpuReadback *readback = user;
    GpuContext *gpu = readback->gpu;
    if (gpu) gpu->readback = NULL;
    WGPUBuffer buffer = readback->buffer;
    if (!gpu || gpu->destroying || status == WGPUMapAsyncStatus_CallbackCancelled) {
        if (buffer) wgpuBufferRelease(buffer);
        free(readback);
        return;
    }
    size_t bytes = wgpuBufferGetSize(buffer);
    const void *data = status == WGPUMapAsyncStatus_Success
                     ? wgpuBufferGetConstMappedRange(buffer, 0, bytes) : NULL;
    readback->callback(data, data ? bytes : 0);
    if (data) wgpuBufferUnmap(buffer);
    wgpuBufferRelease(buffer);
    free(readback);
}

void gpu_read(GpuContext *gpu, GpuBufferHandle *buffer, GpuRead callback) {
    if (!gpu->encoder || gpu->readback) {
        callback(NULL, 0);
        return;
    }
    GpuReadback *readback = calloc(1, sizeof *readback);
    if (!readback) {
        callback(NULL, 0);
        return;
    }
    readback->buffer = make_buffer(gpu, buffer->bytes,
                                   WGPUBufferUsage_MapRead | WGPUBufferUsage_CopyDst);
    if (!readback->buffer) {
        free(readback);
        callback(NULL, 0);
        return;
    }
    readback->gpu = gpu;
    readback->callback = callback;
    gpu->readback = readback;
    gpu->read_requested = true;
    wgpuCommandEncoderCopyBufferToBuffer(gpu->encoder, buffer->handle, 0,
                                         readback->buffer, 0, buffer->bytes);
}

void gpu_destroy(GpuContext *gpu) {
    if (!gpu) return;
    gpu->destroying = true;
    if (gpu->readback) {
        GpuReadback *readback = gpu->readback;
        gpu->readback = NULL;
        readback->gpu = NULL;
        WGPUBuffer buffer = readback->buffer;
        readback->buffer = NULL;
        if (buffer) wgpuBufferRelease(buffer);
        if (gpu->read_requested) free(readback);
    }
    while (gpu->pipelines) {
        GpuPipeline *p = gpu->pipelines;
        gpu->pipelines = p->next;
        if (p->bindings) wgpuBindGroupRelease(p->bindings);
        while (p->draws) {
            ShapeDraw *draw = p->draws;
            p->draws = draw->next;
            if (draw->bindings) wgpuBindGroupRelease(draw->bindings);
            if (draw->view) wgpuBufferRelease(draw->view);
            free(draw);
        }
        wgpuRenderPipelineRelease(p->handle);
        free(p);
    }
    while (gpu->kernels) {
        GpuKernel *k = gpu->kernels;
        gpu->kernels = k->next;
        if (k->bindings) wgpuBindGroupRelease(k->bindings);
        wgpuComputePipelineRelease(k->handle);
        free(k);
    }
    while (gpu->shaders) {
        GpuShader *s = gpu->shaders;
        gpu->shaders = s->next;
        wgpuShaderModuleRelease(s->handle);
        free(s);
    }
    while (gpu->buffers) {
        GpuBufferHandle *b = gpu->buffers;
        gpu->buffers = b->next;
        wgpuBufferRelease(b->handle);
        free(b);
    }
    while (gpu->textures) {
        GpuTexture *t = gpu->textures;
        gpu->textures = t->next;
        if (t->sampler) wgpuSamplerRelease(t->sampler);
        if (t->view) wgpuTextureViewRelease(t->view);
        if (t->handle) wgpuTextureRelease(t->handle);
        free(t);
    }
    if (gpu->width) wgpuSurfaceUnconfigure(gpu->surface);
    wgpuSurfaceRelease(gpu->surface);
    if (gpu->uniforms) wgpuBufferRelease(gpu->uniforms);
    if (gpu->queue) wgpuQueueRelease(gpu->queue);
    if (gpu->device) {
        wgpuDeviceDestroy(gpu->device);
        wgpuDeviceRelease(gpu->device);
    }
    if (gpu->adapter) wgpuAdapterRelease(gpu->adapter);
    wgpuInstanceRelease(gpu->instance);
    free(gpu);
}
