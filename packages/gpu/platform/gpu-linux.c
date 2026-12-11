#define _POSIX_C_SOURCE 200809L
#include "gpu-private.h"

#include <X11/Xlib.h>
#include <X11/keysym.h>
#include <errno.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>

enum {
    MARGIN = 8, LINE_HEIGHT = 24, CONTROL_WIDTH = 276,
    TRACK_START = 88, TRACK_WIDTH = 110
};

typedef struct Slider {
    struct Slider *next;
    Window window;
    int *value, min, max, step;
    char title[];
} Slider;

typedef struct X11Host {
    Display *display;
    Window window, badge;
    Atom close;
    GC gc;
    unsigned long black, white;
    int width, height;
    bool visible, closed;
    Slider *sliders, *last_slider;
    char stats[160];
} X11Host;

static Window control_window(X11Host *host, int y, unsigned width, long events) {
    Window child = XCreateSimpleWindow(host->display, host->window, MARGIN, y,
                                       width, LINE_HEIGHT, 0, host->black, host->black);
    XSelectInput(host->display, child, ExposureMask | events);
    XMapRaised(host->display, child);
    return child;
}

static void draw_overlay(X11Host *host) {
    XClearWindow(host->display, host->badge);
    XDrawString(host->display, host->badge, host->gc, MARGIN, 16,
                host->stats, (int)strlen(host->stats));
}

static void show_overlay(void *context, const char *text) {
    X11Host *host = context;
    if (!host->window) return;
    snprintf(host->stats, sizeof host->stats, "%s", text);
    unsigned width = 2 * MARGIN + (unsigned)strlen(host->stats) * 6;
    if (host->badge) XResizeWindow(host->display, host->badge, width, LINE_HEIGHT);
    else host->badge = control_window(host, MARGIN, width, 0);
    draw_overlay(host);
}

static void draw_slider(X11Host *host, const Slider *slider) {
    char value[16];
    int n = snprintf(value, sizeof value, "%d", *slider->value);
    int knob = TRACK_START + ((long long)*slider->value - slider->min) * TRACK_WIDTH /
                              ((long long)slider->max - slider->min);
    Display *d = host->display;
    Window window = slider->window;
    XClearWindow(d, window);
    XDrawString(d, window, host->gc, MARGIN, 16, slider->title, (int)strlen(slider->title));
    XDrawLine(d, window, host->gc, TRACK_START, 12, TRACK_START + TRACK_WIDTH, 12);
    XFillArc(d, window, host->gc, knob - 4, 8, 8, 8, 0, 360 * 64);
    XDrawString(d, window, host->gc, 216, 16, value, n);
}

static void place_sliders(X11Host *host) {
    int y = host->height - MARGIN;
    for (Slider *slider = host->sliders; slider; slider = slider->next) y -= LINE_HEIGHT;
    if (y < 40) y = 40;
    for (Slider *slider = host->sliders; slider; slider = slider->next, y += LINE_HEIGHT)
        XMoveWindow(host->display, slider->window, MARGIN, y);
}

static void add_slider(void *context, const char *title, int *value, int min, int max, int step) {
    X11Host *host = context;
    if (!host->window || !value || step <= 0 || max <= min) return;
    Slider *slider = malloc(sizeof *slider + strlen(title) + 1);
    if (!slider) return;
    *slider = (Slider){ .value = value, .min = min, .max = max, .step = step };
    strcpy(slider->title, title);
    long events = ButtonPressMask | Button1MotionMask | KeyPressMask;
    slider->window = control_window(host, host->height - LINE_HEIGHT - MARGIN,
                                    CONTROL_WIDTH, events);
    if (host->last_slider) host->last_slider->next = slider;
    else host->sliders = slider;
    host->last_slider = slider;
    place_sliders(host);
}

static void change_slider(X11Host *host, Slider *slider, long long value) {
    if (value < slider->min) value = slider->min;
    if (value > slider->max) value = slider->max;
    *slider->value = (int)value;
    draw_slider(host, slider);
}

static void slider_pointer(X11Host *host, Slider *slider, int x) {
    int position = x - TRACK_START;
    if (position < 0) position = 0;
    if (position > TRACK_WIDTH) position = TRACK_WIDTH;
    long long span = (long long)slider->max - slider->min;
    long long interval = (long long)TRACK_WIDTH * slider->step;
    long long snapped = (span * position + interval / 2) / interval * slider->step;
    change_slider(host, slider, slider->min + snapped);
}

static void slider_event(X11Host *host, Slider *slider, XEvent *event) {
    switch (event->type) {
    case Expose: draw_slider(host, slider); break;
    case ButtonPress:
        if (event->xbutton.button == Button1) {
            XSetInputFocus(host->display, slider->window, RevertToParent, event->xbutton.time);
            slider_pointer(host, slider, event->xbutton.x);
        }
        break;
    case MotionNotify: slider_pointer(host, slider, event->xmotion.x); break;
    case KeyPress:
        switch (XLookupKeysym(&event->xkey, 0)) {
        case XK_Left: change_slider(host, slider, (long long)*slider->value - slider->step); break;
        case XK_Right: change_slider(host, slider, (long long)*slider->value + slider->step); break;
        case XK_Home: change_slider(host, slider, slider->min); break;
        case XK_End: change_slider(host, slider, slider->max); break;
        default: break;
        }
        break;
    }
}

static void window_event(X11Host *host, XEvent *event) {
    switch (event->type) {
    case ClientMessage:
        if ((Atom)event->xclient.data.l[0] == host->close) host->closed = true;
        break;
    case ConfigureNotify:
        host->width = event->xconfigure.width;
        host->height = event->xconfigure.height;
        place_sliders(host);
        break;
    case MapNotify: host->visible = true; break;
    case UnmapNotify: host->visible = false; break;
    case DestroyNotify: host->window = None; host->closed = true; break;
    }
}

static void poll_events(X11Host *host) {
    XEvent event;
    while (XPending(host->display)) {
        XNextEvent(host->display, &event);
        if (event.type == KeyPress && XLookupKeysym(&event.xkey, 0) == XK_Escape)
            host->closed = true;
        if (event.xany.window == host->window) window_event(host, &event);
        else if (event.xany.window == host->badge && event.type == Expose) draw_overlay(host);
        else for (Slider *slider = host->sliders; slider; slider = slider->next) {
            if (event.xany.window != slider->window) continue;
            slider_event(host, slider, &event);
            break;
        }
    }
}

static void destroy_host(X11Host *host) {
    while (host->sliders) {
        Slider *slider = host->sliders;
        host->sliders = slider->next;
        free(slider);
    }
    XFreeGC(host->display, host->gc);
    if (host->window) XDestroyWindow(host->display, host->window);
    XCloseDisplay(host->display);
}

static void wait_refresh(struct timespec ts) {
    ts.tv_nsec += 1000000000 / 60;
    if (ts.tv_nsec >= 1000000000) {
        ts.tv_nsec -= 1000000000;
        ts.tv_sec++;
    }
    while (clock_nanosleep(CLOCK_MONOTONIC, TIMER_ABSTIME, &ts, NULL) == EINTR) {}
}

static WGPUSurface x11_surface(WGPUInstance instance, Display *display, Window window) {
    WGPUSurfaceSourceXlibWindow source = WGPU_SURFACE_SOURCE_XLIB_WINDOW_INIT;
    source.display = display;
    source.window = window;
    WGPUSurfaceDescriptor desc = WGPU_SURFACE_DESCRIPTOR_INIT;
    desc.nextInChain = &source.chain;
    return wgpuInstanceCreateSurface(instance, &desc);
}

GpuContext *gpu_attach_x11(void *display, uint64_t window, GpuSetup setup, GpuDraw draw) {
    if (!display || !window) return NULL;
    WGPUInstance instance = wgpuCreateInstance(NULL);
    if (!instance) return NULL;
    return gpu_attach(instance, x11_surface(instance, display, window), setup, draw);
}

int gpu_run(const char *title, GpuSetup setup, GpuDraw draw) {
    XInitThreads();
    Display *display = XOpenDisplay(NULL);
    if (!display) {
        fprintf(stderr, "Could not open the X11 display\n");
        return 1;
    }
    int screen = DefaultScreen(display);
    X11Host host = { .display = display, .width = 768, .height = 512,
                     .black = BlackPixel(display, screen), .white = WhitePixel(display, screen) };
    host.window = XCreateSimpleWindow(display, RootWindow(display, screen), 0, 0,
                                      host.width, host.height, 0, host.black, host.black);
    host.gc = XCreateGC(display, host.window, 0, NULL);
    XSetForeground(display, host.gc, host.white);
    XSelectInput(display, host.window, StructureNotifyMask | KeyPressMask);
    host.close = XInternAtom(display, "WM_DELETE_WINDOW", False);
    XSetWMProtocols(display, host.window, &host.close, 1);
    XStoreName(display, host.window, title);
    XMapWindow(display, host.window);
    XSync(display, False);

    WGPUInstance instance = wgpuCreateInstance(NULL);
    WGPUSurface surface = instance ? x11_surface(instance, display, host.window) : NULL;
    GpuHost callbacks = { &host, show_overlay, add_slider };
    GpuContext *gpu = surface ? gpu_create(instance, surface, setup, draw, callbacks) : NULL;
    if (!gpu) {
        if (surface) wgpuSurfaceRelease(surface);
        if (instance) wgpuInstanceRelease(instance);
        destroy_host(&host);
        fprintf(stderr, "Could not open a WebGPU surface\n");
        return 1;
    }

    for (;;) {
        struct timespec ts;
        clock_gettime(CLOCK_MONOTONIC, &ts);
        poll_events(&host);
        if (host.closed) gpu_close(gpu);
        unsigned width = host.visible ? host.width : 0, height = host.visible ? host.height : 0;
        if (!gpu_frame(gpu, width, height, ts.tv_sec + ts.tv_nsec * 1e-9)) break;
        wait_refresh(ts);
    }
    int result = gpu_failed(gpu);
    gpu_destroy(gpu);
    destroy_host(&host);
    return result;
}
