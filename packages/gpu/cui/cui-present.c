#define _POSIX_C_SOURCE 200809L
#include "cui-present.h"
#include <stdlib.h>
#include <string.h>
#include <time.h>
#ifdef __EMSCRIPTEN__
#include <emscripten.h>
#endif

typedef struct CUIHost {
    cui_app *app;
    GpuContext *gpu;
    GpuCui *cui;
    GpuCuiScene scene;
    GpuCuiClose close;
    void *user;
    const cui_draw_data *frame;
    bool drawn;
} CUIHost;

static double now(void) {
#ifdef __EMSCRIPTEN__
    return emscripten_get_now() / 1000;
#else
    struct timespec ts;
    clock_gettime(CLOCK_MONOTONIC, &ts);
    return ts.tv_sec + ts.tv_nsec / 1e9;
#endif
}

static void wait_event(void) {
#ifdef __EMSCRIPTEN__
    emscripten_sleep(1);
#else
    nanosleep(&(struct timespec){ .tv_nsec = 1000000 }, NULL);
#endif
}

static void setup(GpuContext *gpu) { (void)gpu; }

static void draw(GpuContext *gpu, GpuFrame frame) {
    CUIHost *host = gpu_context(gpu);
    bool over = host->scene && host->scene(host->user, gpu, host->cui, frame);
    gpu_cui_draw(host->cui, host->frame, over);
    host->drawn = true;
}

static bool present(void *user, const cui_draw_data *data) {
    CUIHost *host = user;
    host->frame = data;
    host->drawn = false;
    bool running = gpu_frame(host->gpu, data->width_px, data->height_px, now());
    host->frame = NULL;
    if (!running) cui_app_quit(host->app);
#ifdef __EMSCRIPTEN__
    /* An over-budget animation frame can bypass SDL's timed event wait. */
    emscripten_sleep(0);
#endif
    return running && host->drawn;
}

static void close_host(void *user) {
    CUIHost *host = user;
    if (host->close) host->close(host->user);
    if (host->cui) gpu_cui_destroy(host->cui);
    if (host->gpu) gpu_destroy(host->gpu);
    free(host);
}

bool gpu_cui_install(cui_app *app, const char *selector, GpuCuiScene scene,
                     GpuCuiClose close, void *user) {
    if (!app) return false;
    CUIHost *host = calloc(1, sizeof *host);
    if (!host) return false;
    host->app = app;
#ifdef __EMSCRIPTEN__
    host->gpu = gpu_attach_canvas(selector, setup, draw);
#elif defined(__APPLE__)
    (void)selector;
    host->gpu = gpu_attach_cocoa(cui_app_native_window(app), setup, draw);
#else
    (void)selector;
    if (strcmp(cui_app_backend(app), "x11") == 0)
        host->gpu = gpu_attach_x11(cui_app_native_display(app),
                                   (uintptr_t)cui_app_native_window(app), setup, draw);
#endif
    if (host->gpu) {
        double deadline = now() + 5;
        int ready;
        while ((ready = gpu_ready(host->gpu)) == 0 && now() < deadline) wait_event();
        if (ready > 0) host->cui = gpu_cui_create(host->gpu);
    }
    if (host->cui) {
        gpu_set_context(host->gpu, host);
        host->scene = scene;
        host->user = user;
        if (cui_app_set_presenter(app, &(cui_app_presenter){
            .user = host, .renderer = gpu_cui_iface(host->cui),
            .present = present, .shutdown = close_host
        })) {
            host->close = close;
            return true;
        }
    }
    close_host(host);
    return false;
}
