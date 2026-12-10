#import <Foundation/Foundation.h>
#import <QuartzCore/CAMetalLayer.h>

#include <stdio.h>
#include "gpu-raw.h"

static GpuDraw draw_frame;
static unsigned drawn;

static void draw_offscreen(GpuContext *gpu, GpuFrame frame) {
    draw_frame(gpu, frame);
    drawn++;
}

int gpu_run(const char *title, GpuSetup setup, GpuDraw draw) {
    (void)title;
    @autoreleasepool {
        CAMetalLayer *layer = [CAMetalLayer layer];
        WGPUInstance instance = wgpuCreateInstance(NULL);
        WGPUSurfaceSourceMetalLayer metal = WGPU_SURFACE_SOURCE_METAL_LAYER_INIT;
        metal.layer = (__bridge void *)layer;
        WGPUSurfaceDescriptor desc = WGPU_SURFACE_DESCRIPTOR_INIT;
        desc.nextInChain = &metal.chain;
        GpuContext *gpu = gpu_attach(instance,
            instance ? wgpuInstanceCreateSurface(instance, &desc) : NULL,
            setup, draw_offscreen);
        if (!gpu) return 1;

        draw_frame = draw;
        bool running = true;
        for (unsigned tick = 0; tick < 240 && drawn < 24 && running; tick++) {
            running = gpu_frame(gpu, drawn < 3 ? 768 : 640, 512, tick / 60.0);
            [NSThread sleepForTimeInterval:0.004];
        }
        bool ok = !gpu_failed(gpu) && drawn >= 2;
        gpu_destroy(gpu);
        if (ok) printf("Rendered %u frames on an offscreen Metal layer\n", drawn);
        return !ok;
    }
}
