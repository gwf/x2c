#include "cui-gpu.h"
#include <math.h>
#include <stdlib.h>

extern const char gpu_cui_wgsl[];

typedef struct CuiTexture {
    WGPUTexture texture;
    WGPUBindGroup binding;
    int channels;
} CuiTexture;

struct GpuCui {
    GpuContext *gpu;
    WGPURenderPipeline pipeline;
    WGPUSampler sampler;
    WGPUBindGroup screen;
    WGPUBuffer uniforms, alpha_modes[2], vertices, indices;
    size_t vertex_bytes, index_bytes;
    cui_texture white;
};

static WGPUStringView str(const char *text) {
    return (WGPUStringView){ text, WGPU_STRLEN };
}

static void update_texture(void *user, cui_texture handle, int x, int y, int w, int h,
                           const void *pixels, int stride) {
    if (w <= 0 || h <= 0) return;
    GpuCui *cui = user;
    CuiTexture *t = (CuiTexture *)handle;
    WGPUTexelCopyTextureInfo target = WGPU_TEXEL_COPY_TEXTURE_INFO_INIT;
    target.texture = t->texture;
    target.origin = (WGPUOrigin3D){ x, y, 0 };
    WGPUTexelCopyBufferLayout layout = WGPU_TEXEL_COPY_BUFFER_LAYOUT_INIT;
    layout.bytesPerRow = stride;
    layout.rowsPerImage = h;
    WGPUExtent3D size = { w, h, 1 };
    wgpuQueueWriteTexture(gpu_queue(cui->gpu), &target, pixels,
                          (size_t)stride * (h - 1) + (size_t)w * t->channels, &layout, &size);
}

static WGPUBindGroup bind_texture(GpuCui *cui, WGPUTextureView view, bool premultiplied) {
    WGPUBindGroupEntry entries[] = {
        WGPU_BIND_GROUP_ENTRY_INIT, WGPU_BIND_GROUP_ENTRY_INIT, WGPU_BIND_GROUP_ENTRY_INIT
    };
    entries[0].textureView = view;
    entries[1].binding = 1;
    entries[1].sampler = cui->sampler;
    entries[2].binding = 2;
    entries[2].buffer = cui->alpha_modes[premultiplied];
    entries[2].size = sizeof(uint32_t);
    WGPUBindGroupDescriptor desc = WGPU_BIND_GROUP_DESCRIPTOR_INIT;
    desc.layout = wgpuRenderPipelineGetBindGroupLayout(cui->pipeline, 1);
    desc.entryCount = 3;
    desc.entries = entries;
    WGPUBindGroup binding = wgpuDeviceCreateBindGroup(gpu_device(cui->gpu), &desc);
    wgpuBindGroupLayoutRelease(desc.layout);
    return binding;
}

static cui_texture create_texture(void *user, int w, int h, cui_texture_format format,
                                  const void *pixels) {
    if (w <= 0 || h <= 0) return 0;
    GpuCui *cui = user;
    CuiTexture *t = malloc(sizeof *t);
    if (!t) return 0;
    WGPUTextureDescriptor desc = WGPU_TEXTURE_DESCRIPTOR_INIT;
    desc.size = (WGPUExtent3D){ w, h, 1 };
    desc.usage = WGPUTextureUsage_TextureBinding | WGPUTextureUsage_CopyDst;
    desc.format = format == CUI_TEXTURE_R8 ? WGPUTextureFormat_R8Unorm : WGPUTextureFormat_RGBA8Unorm;
    t->texture = wgpuDeviceCreateTexture(gpu_device(cui->gpu), &desc);
    if (!t->texture) {
        free(t);
        return 0;
    }
    t->channels = format;
    WGPUTextureView view = wgpuTextureCreateView(t->texture, NULL);
    if (!view) {
        wgpuTextureRelease(t->texture);
        free(t);
        return 0;
    }
    t->binding = bind_texture(cui, view, false);
    wgpuTextureViewRelease(view);
    if (!t->binding) {
        wgpuTextureRelease(t->texture);
        free(t);
        return 0;
    }
    if (pixels) update_texture(user, (cui_texture)t, 0, 0, w, h, pixels, w * t->channels);
    return (cui_texture)t;
}

static void destroy_texture(void *user, cui_texture handle) {
    (void)user;
    CuiTexture *t = (CuiTexture *)handle;
    if (!t) return;
    if (t->binding) wgpuBindGroupRelease(t->binding);
    if (t->texture) wgpuTextureRelease(t->texture);
    free(t);
}

static WGPUBuffer buffer(GpuCui *cui, size_t bytes, WGPUBufferUsage usage) {
    WGPUBufferDescriptor desc = WGPU_BUFFER_DESCRIPTOR_INIT;
    desc.size = bytes;
    desc.usage = usage | WGPUBufferUsage_CopyDst;
    return wgpuDeviceCreateBuffer(gpu_device(cui->gpu), &desc);
}

static void upload(GpuCui *cui, WGPUBuffer *out, size_t *capacity,
                   const void *data, size_t size, WGPUBufferUsage usage) {
    if (size > *capacity) {
        if (*out) wgpuBufferRelease(*out);
        *capacity = (size + size / 2 + 3) & ~(size_t)3;
        *out = buffer(cui, *capacity, usage);
    }
    wgpuQueueWriteBuffer(gpu_queue(cui->gpu), *out, 0, data, size);
}

static WGPURenderPipeline pipeline(GpuContext *gpu) {
    WGPUShaderSourceWGSL source = WGPU_SHADER_SOURCE_WGSL_INIT;
    source.code = str(gpu_cui_wgsl);
    WGPUShaderModuleDescriptor shader_desc = WGPU_SHADER_MODULE_DESCRIPTOR_INIT;
    shader_desc.nextInChain = &source.chain;
    WGPUShaderModule shader = wgpuDeviceCreateShaderModule(gpu_device(gpu), &shader_desc);
    if (!shader) return NULL;
    static const WGPUVertexFormat formats[] = {
        WGPUVertexFormat_Float32x2, WGPUVertexFormat_Float32x2, WGPUVertexFormat_Float32x2,
        WGPUVertexFormat_Float32x2, WGPUVertexFormat_Float32x4, WGPUVertexFormat_Float32x2,
        WGPUVertexFormat_Unorm8x4, WGPUVertexFormat_Unorm8x4
    };
    static const size_t offsets[] = {
        offsetof(cui_vertex, x), offsetof(cui_vertex, u), offsetof(cui_vertex, lx),
        offsetof(cui_vertex, hw), offsetof(cui_vertex, r_tl), offsetof(cui_vertex, border),
        offsetof(cui_vertex, color), offsetof(cui_vertex, border_color)
    };
    WGPUVertexAttribute attrs[8];
    for (unsigned i = 0; i < 8; i++) {
        attrs[i] = (WGPUVertexAttribute)WGPU_VERTEX_ATTRIBUTE_INIT;
        attrs[i].format = formats[i];
        attrs[i].offset = offsets[i];
        attrs[i].shaderLocation = i;
    }
    WGPUVertexBufferLayout layout = WGPU_VERTEX_BUFFER_LAYOUT_INIT;
    layout.arrayStride = sizeof(cui_vertex);
    layout.attributeCount = 8;
    layout.attributes = attrs;
    WGPUBlendComponent over = { WGPUBlendOperation_Add, WGPUBlendFactor_One,
                                WGPUBlendFactor_OneMinusSrcAlpha };
    WGPUBlendState blend = { over, over };
    WGPUColorTargetState target = WGPU_COLOR_TARGET_STATE_INIT;
    target.format = gpu_format(gpu);
    target.blend = &blend;
    WGPUFragmentState fragment = WGPU_FRAGMENT_STATE_INIT;
    fragment.module = shader;
    fragment.entryPoint = str("ui_pixel");
    fragment.targetCount = 1;
    fragment.targets = &target;
    WGPURenderPipelineDescriptor desc = WGPU_RENDER_PIPELINE_DESCRIPTOR_INIT;
    desc.vertex.module = shader;
    desc.vertex.entryPoint = str("ui_vertex");
    desc.vertex.bufferCount = 1;
    desc.vertex.buffers = &layout;
    desc.fragment = &fragment;
    WGPURenderPipeline result = wgpuDeviceCreateRenderPipeline(gpu_device(gpu), &desc);
    wgpuShaderModuleRelease(shader);
    return result;
}

GpuCui *gpu_cui_create(GpuContext *gpu) {
    GpuCui *cui = calloc(1, sizeof *cui);
    if (!cui) return NULL;
    cui->gpu = gpu;
    cui->pipeline = pipeline(gpu);
    if (!cui->pipeline) {
        free(cui);
        return NULL;
    }
    WGPUSamplerDescriptor sampler = WGPU_SAMPLER_DESCRIPTOR_INIT;
    sampler.magFilter = sampler.minFilter = WGPUFilterMode_Linear;
    cui->sampler = wgpuDeviceCreateSampler(gpu_device(gpu), &sampler);
    cui->uniforms = buffer(cui, 8, WGPUBufferUsage_Uniform);
    WGPUBindGroupEntry binding = WGPU_BIND_GROUP_ENTRY_INIT;
    binding.buffer = cui->uniforms;
    binding.size = 8;
    WGPUBindGroupDescriptor desc = WGPU_BIND_GROUP_DESCRIPTOR_INIT;
    desc.layout = wgpuRenderPipelineGetBindGroupLayout(cui->pipeline, 0);
    desc.entryCount = 1;
    desc.entries = &binding;
    cui->screen = wgpuDeviceCreateBindGroup(gpu_device(gpu), &desc);
    wgpuBindGroupLayoutRelease(desc.layout);
    for (uint32_t mode = 0; mode < 2; mode++) {
        cui->alpha_modes[mode] = buffer(cui, sizeof mode, WGPUBufferUsage_Uniform);
        wgpuQueueWriteBuffer(gpu_queue(gpu), cui->alpha_modes[mode], 0, &mode, sizeof mode);
    }
    const uint32_t white = 0xffffffffu;
    cui->white = create_texture(cui, 1, 1, CUI_TEXTURE_RGBA8, &white);
    if (!cui->white) {
        gpu_cui_destroy(cui);
        return NULL;
    }
    return cui;
}

cui_renderer_iface gpu_cui_iface(GpuCui *cui) {
    return (cui_renderer_iface){ cui, create_texture, update_texture, destroy_texture };
}

static uint32_t clamp(float value, int max) {
    return (uint32_t)fminf(fmaxf(value, 0), max);
}

void gpu_cui_draw(GpuCui *cui, const cui_draw_data *data, bool over_scene) {
    WGPURenderPassColorAttachment color = WGPU_RENDER_PASS_COLOR_ATTACHMENT_INIT;
    color.view = gpu_drawable(cui->gpu);
    color.loadOp = over_scene ? WGPULoadOp_Load : WGPULoadOp_Clear;
    color.storeOp = WGPUStoreOp_Store;
    cui_color clear = data->clear_color;
    /* CUI surfaces store premultiplied color, including the clear. */
    double alpha = clear.a / 255.0;
    color.clearValue = (WGPUColor){ clear.r * alpha / 255.0, clear.g * alpha / 255.0,
                                   clear.b * alpha / 255.0, alpha };
    WGPURenderPassDescriptor desc = WGPU_RENDER_PASS_DESCRIPTOR_INIT;
    desc.colorAttachmentCount = 1;
    desc.colorAttachments = &color;
    WGPURenderPassEncoder pass = wgpuCommandEncoderBeginRenderPass(gpu_encoder(cui->gpu), &desc);
    if (data->index_count) {
        const float view[] = { data->width_px, data->height_px };
        wgpuQueueWriteBuffer(gpu_queue(cui->gpu), cui->uniforms, 0, view, sizeof view);
        upload(cui, &cui->vertices, &cui->vertex_bytes, data->vertices,
               (size_t)data->vertex_count * sizeof(cui_vertex), WGPUBufferUsage_Vertex);
        upload(cui, &cui->indices, &cui->index_bytes, data->indices,
               (size_t)data->index_count * sizeof(uint32_t), WGPUBufferUsage_Index);
        wgpuRenderPassEncoderSetPipeline(pass, cui->pipeline);
        wgpuRenderPassEncoderSetBindGroup(pass, 0, cui->screen, 0, NULL);
        wgpuRenderPassEncoderSetVertexBuffer(pass, 0, cui->vertices, 0, WGPU_WHOLE_SIZE);
        wgpuRenderPassEncoderSetIndexBuffer(pass, cui->indices, WGPUIndexFormat_Uint32, 0, WGPU_WHOLE_SIZE);
        CuiTexture *last = NULL;
        for (int i = 0; i < data->command_count; i++) {
            const cui_draw_cmd *draw = &data->commands[i];
            uint32_t x = clamp(floorf(draw->clip.x), data->width_px);
            uint32_t y = clamp(floorf(draw->clip.y), data->height_px);
            uint32_t right = clamp(ceilf(draw->clip.x + draw->clip.w), data->width_px);
            uint32_t bottom = clamp(ceilf(draw->clip.y + draw->clip.h), data->height_px);
            if (right <= x || bottom <= y) continue;
            CuiTexture *texture = (CuiTexture *)(draw->texture ? draw->texture : data->font_atlas);
            if (!texture) texture = (CuiTexture *)cui->white;
            if (texture != last) {
                last = texture;
                wgpuRenderPassEncoderSetBindGroup(pass, 1, texture->binding, 0, NULL);
            }
            wgpuRenderPassEncoderSetScissorRect(pass, x, y, right - x, bottom - y);
            wgpuRenderPassEncoderDrawIndexed(pass, draw->index_count, 1, draw->index_offset, 0, 0);
        }
    }
    wgpuRenderPassEncoderEnd(pass);
    wgpuRenderPassEncoderRelease(pass);
}

void gpu_cui_destroy(GpuCui *cui) {
    if (!cui) return;
    destroy_texture(cui, cui->white);
    if (cui->vertices) wgpuBufferRelease(cui->vertices);
    if (cui->indices) wgpuBufferRelease(cui->indices);
    if (cui->uniforms) wgpuBufferRelease(cui->uniforms);
    if (cui->alpha_modes[0]) wgpuBufferRelease(cui->alpha_modes[0]);
    if (cui->alpha_modes[1]) wgpuBufferRelease(cui->alpha_modes[1]);
    if (cui->screen) wgpuBindGroupRelease(cui->screen);
    if (cui->sampler) wgpuSamplerRelease(cui->sampler);
    if (cui->pipeline) wgpuRenderPipelineRelease(cui->pipeline);
    free(cui);
}

cui_texture gpu_cui_wrap(GpuCui *cui, WGPUTextureView view) {
    CuiTexture *texture = calloc(1, sizeof *texture);
    if (!texture) return 0;
    texture->binding = bind_texture(cui, view, true);
    return (cui_texture)texture;
}
