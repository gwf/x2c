/* Native exit interception belongs to x2cui; CUI keeps its own delegate. */
#import <Cocoa/Cocoa.h>
#include "x2cui-exit-platform.h"

@interface X2CUIAppExit : NSObject <NSWindowDelegate, NSApplicationDelegate>
@property(nonatomic, strong) NSWindow *window;
@property(nonatomic, strong) id previous;
@property(nonatomic, assign) void *user;
@property(nonatomic, assign) x2cui_exit_request_fn request;
@end

static __weak X2CUIAppExit *attached;

@implementation X2CUIAppExit
- (BOOL)respondsToSelector:(SEL)selector {
    return [super respondsToSelector:selector] || [self.previous respondsToSelector:selector];
}
- (id)forwardingTargetForSelector:(SEL)selector {
    if ([self.previous respondsToSelector:selector]) return self.previous;
    return [super forwardingTargetForSelector:selector];
}
- (BOOL)windowShouldClose:(NSWindow *)window {
    (void)window;
    self.request(self.user, false);
    return NO;
}
- (NSApplicationTerminateReply)applicationShouldTerminate:(NSApplication *)sender {
    (void)sender;
    self.request(self.user, true);
    return NSTerminateCancel;
}
@end

static bool single_window(NSWindow *window) {
    // AppKit auxiliary windows can delegate to themselves.
    for (NSWindow *other in NSApp.windows)
        if (other != window && other.delegate && (id)other.delegate != (id)other) return false;
    return true;
}

bool x2cui_exit_supported(void *native_window) {
    @autoreleasepool {
        NSWindow *window = (__bridge NSWindow *)native_window;
        return [NSThread isMainThread] && window && !attached &&
            window.delegate && (id)NSApp.delegate == (id)window.delegate && single_window(window);
    }
}

bool x2cui_exit_has_native_close(void) { return true; }
bool x2cui_exit_has_unload_notification(void) { return false; }

void *x2cui_exit_attach(void *native_window, void *user, x2cui_exit_request_fn request) {
    @autoreleasepool {
        if (!x2cui_exit_supported(native_window)) return NULL;
        X2CUIAppExit *helper = [X2CUIAppExit new];
        helper.window = (__bridge NSWindow *)native_window;
        helper.previous = helper.window.delegate;
        helper.user = user;
        helper.request = request;
        helper.window.delegate = helper;
        NSApp.delegate = helper;
        attached = helper;
        return (__bridge_retained void *)helper;
    }
}

bool x2cui_exit_attached(void *attachment) {
    @autoreleasepool {
        X2CUIAppExit *helper = (__bridge X2CUIAppExit *)attachment;
        return [NSThread isMainThread] && helper && helper.window.delegate == helper &&
            NSApp.delegate == helper && single_window(helper.window);
    }
}

void x2cui_exit_wake(void *attachment) {
    @autoreleasepool {
        (void)attachment;
        NSEvent *event = [NSEvent otherEventWithType:NSEventTypeApplicationDefined
            location:NSZeroPoint modifierFlags:0 timestamp:0 windowNumber:0
            context:nil subtype:0 data1:0 data2:0];
        [NSApp postEvent:event atStart:NO];
    }
}

void x2cui_exit_unsaved(void *attachment, bool unsaved) {
    (void)attachment;
    (void)unsaved;
}

void x2cui_exit_detach(void *attachment) {
    @autoreleasepool {
        X2CUIAppExit *helper = (__bridge_transfer X2CUIAppExit *)attachment;
        if (helper.window.delegate == helper) helper.window.delegate = helper.previous;
        if (NSApp.delegate == helper) NSApp.delegate = helper.previous;
        if (attached == helper) attached = nil;
    }
}
