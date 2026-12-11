#pragma once
#include "gpu-raw.h"
#include <cui/cui.h>

typedef struct GpuCui GpuCui;

GpuCui *gpu_cui_create(GpuContext *);
cui_renderer_iface gpu_cui_iface(GpuCui *);
void gpu_cui_draw(GpuCui *, const cui_draw_data *, bool over_scene);
void gpu_cui_destroy(GpuCui *);

/* A wrapped view stays borrowed through the binding's lifetime. Destroy the
   returned CUI image through its renderer interface when no longer in use. */
cui_texture gpu_cui_wrap(GpuCui *, WGPUTextureView);
