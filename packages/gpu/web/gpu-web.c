#include "gpu-private.h"
#include <emscripten.h>
#include <emscripten/html5.h>
#include <math.h>
#include <stdio.h>

static const char canvas[] = "#gpu";

EM_JS(void, show_overlay, (void *host, const char *text), {
    const overlay = document.getElementById("gpu-stats");
    if (overlay) {
        overlay.textContent = UTF8ToString(Number(text));
        overlay.hidden = false;
    }
});

EM_JS(void, add_slider, (void *host, const char *title, int *value, int min, int max, int step), {
    const controls = document.getElementById("gpu-controls");
    if (!controls) return;
    const name = UTF8ToString(Number(title));
    const index = Number(value) / 4;
    const row = document.createElement("label");
    const input = document.createElement("input");
    const output = document.createElement("output");
    input.type = "range";
    input.min = min;
    input.max = max;
    input.step = step;
    input.value = HEAP32[index];
    input.setAttribute("aria-label", name);
    const update = () => {
        HEAP32[index] = input.valueAsNumber;
        output.value = input.valueAsNumber.toLocaleString("en-US");
    };
    input.addEventListener("input", update);
    update();
    row.append(name, input, output);
    controls.append(row);
    controls.hidden = false;
});

static EM_BOOL tick(double milliseconds, void *user) {
    GpuContext *gpu = user;
    double w = 0, h = 0;
    emscripten_get_element_css_size(canvas, &w, &h);
    double scale = emscripten_get_device_pixel_ratio();
    int width = (int)round(w * scale), height = (int)round(h * scale);
    if (width > 0 && height > 0) {
        int old_w, old_h;
        emscripten_get_canvas_element_size(canvas, &old_w, &old_h);
        if (width != old_w || height != old_h)
            emscripten_set_canvas_element_size(canvas, width, height);
    }
    if (gpu_frame(gpu, width, height, milliseconds / 1000)) return EM_TRUE;
    gpu_destroy(gpu);
    return EM_FALSE;
}

static WGPUSurface canvas_surface(WGPUInstance instance, const char *selector) {
    WGPUEmscriptenSurfaceSourceCanvasHTMLSelector target =
        WGPU_EMSCRIPTEN_SURFACE_SOURCE_CANVAS_HTML_SELECTOR_INIT;
    target.selector = (WGPUStringView){ selector, WGPU_STRLEN };
    WGPUSurfaceDescriptor desc = WGPU_SURFACE_DESCRIPTOR_INIT;
    desc.nextInChain = &target.chain;
    return wgpuInstanceCreateSurface(instance, &desc);
}

GpuContext *gpu_attach_canvas(const char *selector, GpuSetup setup, GpuDraw draw) {
    WGPUInstance instance = wgpuCreateInstance(NULL);
    return gpu_attach(instance, canvas_surface(instance, selector), setup, draw);
}

int gpu_run(const char *title, GpuSetup setup, GpuDraw draw) {
    WGPUInstance instance = wgpuCreateInstance(NULL);
    WGPUSurface surface = canvas_surface(instance, canvas);
    GpuContext *gpu = surface ? gpu_create(instance, surface, setup, draw,
                                      (GpuHost){ NULL, show_overlay, add_slider }) : NULL;
    if (!gpu) {
        if (surface) wgpuSurfaceRelease(surface);
        wgpuInstanceRelease(instance);
        fprintf(stderr, "Could not open a WebGPU canvas\n");
        return 1;
    }
    emscripten_request_animation_frame_loop(tick, gpu);
    return 0;
}
