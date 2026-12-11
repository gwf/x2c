#import <Cocoa/Cocoa.h>
#import <QuartzCore/QuartzCore.h>
#import "gpu-private.h"

@interface GpuSlider : NSSlider
@property(nonatomic, assign) int *value;
@property(nonatomic, assign) int step;
@property(nonatomic, weak) NSTextField *number;
- (void)changed:(id)sender;
@end

@implementation GpuSlider
- (void)changed:(id)sender {
    if (self.step <= 0 || self.maxValue <= self.minValue) return;
    int snapped = (int)self.minValue + self.step * lround((self.doubleValue - self.minValue) / self.step);
    *self.value = MIN(snapped, (int)self.maxValue);
    self.intValue = *self.value;
    self.number.stringValue = [NSNumberFormatter localizedStringFromNumber:@(*self.value)
                                                              numberStyle:NSNumberFormatterDecimalStyle];
}
@end

static NSString *safe_text(const char *text) {
    if (!text) return @"";
    NSString *value = [NSString stringWithUTF8String:text];
    return value ?: @"";
}

@interface GpuWindow : NSObject <NSWindowDelegate>
@property(nonatomic, strong) NSWindow *window;
@property(nonatomic, strong) CAMetalLayer *layer;
@property(nonatomic, strong) NSTextField *overlay;
@property(nonatomic, strong) NSStackView *controls;
@property(nonatomic, strong) CADisplayLink *link;
@property(nonatomic, assign) GpuContext *gpu;
@end

@implementation GpuWindow
- (void)tick:(CADisplayLink *)link {
    NSView *view = self.window.contentView;
    NSSize size = [view convertRectToBacking:view.bounds].size;
    self.layer.contentsScale = self.window.backingScaleFactor;
    if (gpu_frame(self.gpu, (uint32_t)size.width, (uint32_t)size.height,
                   link.targetTimestamp)) return;
    [link invalidate];
    [NSApp stop:nil];
    [NSApp postEvent:[NSEvent otherEventWithType:NSEventTypeApplicationDefined
        location:NSZeroPoint modifierFlags:0 timestamp:0 windowNumber:0
        context:nil subtype:0 data1:0 data2:0] atStart:NO];
}

- (void)windowWillClose:(NSNotification *)note {
    gpu_close(self.gpu);
}
@end

static void show_overlay(void *host, const char *text) {
    GpuWindow *app = (__bridge GpuWindow *)host;
    if (!app.overlay) {
        NSView *view = app.window.contentView;
        NSView *badge = [NSView new];
        badge.translatesAutoresizingMaskIntoConstraints = NO;
        badge.wantsLayer = YES;
        badge.layer.backgroundColor = [NSColor colorWithWhite:0 alpha:0.8].CGColor;
        badge.layer.cornerRadius = 4;

        app.overlay = [NSTextField labelWithString:@""];
        app.overlay.translatesAutoresizingMaskIntoConstraints = NO;
        app.overlay.font = [NSFont monospacedDigitSystemFontOfSize:10 weight:NSFontWeightMedium];
        app.overlay.textColor = NSColor.whiteColor;
        [view addSubview:badge];
        [badge addSubview:app.overlay];
        [NSLayoutConstraint activateConstraints:@[
            [badge.leadingAnchor constraintEqualToAnchor:view.leadingAnchor constant:8],
            [badge.topAnchor constraintEqualToAnchor:view.topAnchor constant:8],
            [app.overlay.leadingAnchor constraintEqualToAnchor:badge.leadingAnchor constant:6],
            [badge.trailingAnchor constraintEqualToAnchor:app.overlay.trailingAnchor constant:6],
            [app.overlay.topAnchor constraintEqualToAnchor:badge.topAnchor constant:4],
            [badge.bottomAnchor constraintEqualToAnchor:app.overlay.bottomAnchor constant:4]
        ]];
    }
    app.overlay.stringValue = safe_text(text);
}

static NSTextField *control_label(NSString *text) {
    NSTextField *label = [NSTextField labelWithString:text];
    label.font = [NSFont monospacedDigitSystemFontOfSize:11 weight:NSFontWeightMedium];
    label.textColor = NSColor.whiteColor;
    return label;
}

static void add_slider(void *host, const char *title, int *value, int min, int max, int step) {
    if (!value || step <= 0 || max <= min) return;
    GpuWindow *app = (__bridge GpuWindow *)host;
    if (!app.controls) {
        NSView *view = app.window.contentView;
        app.controls = [NSStackView new];
        app.controls.orientation = NSUserInterfaceLayoutOrientationVertical;
        app.controls.spacing = 4;
        app.controls.edgeInsets = NSEdgeInsetsMake(6, 8, 6, 8);
        app.controls.translatesAutoresizingMaskIntoConstraints = NO;
        app.controls.wantsLayer = YES;
        app.controls.layer.backgroundColor = [NSColor colorWithWhite:0 alpha:0.84].CGColor;
        app.controls.layer.cornerRadius = 4;
        [view addSubview:app.controls];
        [NSLayoutConstraint activateConstraints:@[
            [app.controls.leadingAnchor constraintEqualToAnchor:view.leadingAnchor constant:8],
            [view.bottomAnchor constraintEqualToAnchor:app.controls.bottomAnchor constant:8]
        ]];
    }
    NSString *name = safe_text(title);
    NSTextField *label = control_label(name);
    NSTextField *number = control_label(@"");
    number.alignment = NSTextAlignmentRight;
    GpuSlider *slider = [GpuSlider new];
    slider.accessibilityLabel = name;
    slider.minValue = min;
    slider.maxValue = max;
    slider.intValue = *value;
    slider.step = step;
    slider.value = value;
    slider.number = number;
    slider.continuous = YES;
    slider.target = slider;
    slider.action = @selector(changed:);
    [slider changed:slider];

    NSStackView *row = [NSStackView stackViewWithViews:@[label, slider, number]];
    row.alignment = NSLayoutAttributeCenterY;
    row.spacing = 8;
    [app.controls addArrangedSubview:row];
    [NSLayoutConstraint activateConstraints:@[
        [label.widthAnchor constraintEqualToConstant:48],
        [slider.widthAnchor constraintEqualToConstant:106],
        [number.widthAnchor constraintEqualToConstant:48]
    ]];
}

static WGPUSurface metal_surface(WGPUInstance instance, CAMetalLayer *metal) {
    WGPUSurfaceSourceMetalLayer layer = WGPU_SURFACE_SOURCE_METAL_LAYER_INIT;
    layer.layer = (__bridge void *)metal;
    WGPUSurfaceDescriptor desc = WGPU_SURFACE_DESCRIPTOR_INIT;
    desc.nextInChain = &layer.chain;
    return wgpuInstanceCreateSurface(instance, &desc);
}

GpuContext *gpu_attach_cocoa(void *native_window, GpuSetup setup, GpuDraw draw) {
    if (!native_window) return NULL;
    NSWindow *window = (__bridge NSWindow *)native_window;
    CAMetalLayer *layer = [CAMetalLayer layer];
    layer.contentsScale = window.backingScaleFactor;
    window.contentView.wantsLayer = YES;
    window.contentView.layer = layer;
    WGPUInstance instance = wgpuCreateInstance(NULL);
    if (!instance) return NULL;
    return gpu_attach(instance, metal_surface(instance, layer), setup, draw);
}

int gpu_run(const char *title, GpuSetup setup, GpuDraw draw) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        [NSApp setActivationPolicy:NSApplicationActivationPolicyRegular];
        NSWindowStyleMask styles = NSWindowStyleMaskTitled | NSWindowStyleMaskClosable |
                                   NSWindowStyleMaskResizable | NSWindowStyleMaskMiniaturizable;
        GpuWindow *app = [GpuWindow new];
        app.window = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 768, 512)
                             styleMask:styles backing:NSBackingStoreBuffered defer:NO];
        app.layer = [CAMetalLayer layer];
        app.window.contentView.wantsLayer = YES;
        app.window.contentView.layer = app.layer;
        app.window.title = safe_text(title);
        app.window.releasedWhenClosed = NO;
        app.window.delegate = app;

        WGPUInstance instance = wgpuCreateInstance(NULL);
        WGPUSurface surface = instance ? metal_surface(instance, app.layer) : NULL;
        app.gpu = surface ? gpu_create(instance, surface, setup, draw,
                                 (GpuHost){ (__bridge void *)app, show_overlay, add_slider }) : NULL;
        if (!app.gpu) {
            if (surface) wgpuSurfaceRelease(surface);
            if (instance) wgpuInstanceRelease(instance);
            fprintf(stderr, "Could not open a WebGPU surface\n");
            return 1;
        }

        [app.window center];
        [app.window makeKeyAndOrderFront:nil];
        [NSApp activate];
        if (!app.window.screen) {
            fprintf(stderr, "Could not open a display link without a screen\n");
            app.window.delegate = nil;
            [app.window close];
            gpu_destroy(app.gpu);
            return 1;
        }
        app.link = [app.window displayLinkWithTarget:app selector:@selector(tick:)];
        if (!app.link) {
            fprintf(stderr, "Could not open a display link\n");
            app.window.delegate = nil;
            [app.window close];
            gpu_destroy(app.gpu);
            return 1;
        }
        [app.link addToRunLoop:NSRunLoop.mainRunLoop forMode:NSRunLoopCommonModes];
        [NSApp run];
        [app.link invalidate];
        app.window.delegate = nil;
        [app.window close];
        int result = gpu_failed(app.gpu);
        gpu_destroy(app.gpu);
        return result;
    }
}
