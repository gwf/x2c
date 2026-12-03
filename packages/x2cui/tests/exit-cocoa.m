#import <Cocoa/Cocoa.h>
#include <cui/cui_app.h>

static id replacement;

bool exit_test_title_hidden(void *window) {
    return [(__bridge NSWindow *)window titleVisibility] == NSWindowTitleHidden;
}
unsigned long exit_test_style(void *window) {
    return [(__bridge NSWindow *)window styleMask];
}
double exit_test_titlebar_height(void *window) {
    NSWindow *w = (__bridge NSWindow *)window;
    return w.frame.size.height - [w contentRectForFrameRect:w.frame].size.height;
}

void exit_test_close(void *window) { [(__bridge NSWindow *)window performClose:nil]; }
void *exit_test_delegate(void *window) {
    return (__bridge void *)[(__bridge NSWindow *)window delegate];
}
void *exit_test_application_delegate(void) { return (__bridge void *)NSApp.delegate; }
const char *exit_test_title(void *window) {
    return [(__bridge NSWindow *)window title].UTF8String;
}
void exit_test_replace_delegate(void *window) {
    replacement = [NSObject new];
    [(__bridge NSWindow *)window setDelegate:replacement];
}
void exit_test_forward_move(void *window) {
    NSWindow *w = (__bridge NSWindow *)window;
    [w.delegate windowDidMove:[NSNotification notificationWithName:NSWindowDidMoveNotification object:w]];
}

static NSTimer *watchdog;

void exit_test_schedule_quit(void *app) {
    [NSTimer scheduledTimerWithTimeInterval:0.05 repeats:NO block:^(NSTimer *timer) {
        (void)timer;
        [NSApp terminate:nil];
    }];
    watchdog = [NSTimer scheduledTimerWithTimeInterval:1.0 repeats:NO block:^(NSTimer *timer) {
        (void)timer;
        cui_app_quit(app);
        NSEvent *event = [NSEvent otherEventWithType:NSEventTypeApplicationDefined
            location:NSZeroPoint modifierFlags:0 timestamp:0 windowNumber:0
            context:nil subtype:0 data1:0 data2:0];
        [NSApp postEvent:event atStart:NO];
    }];
}
void exit_test_cancel_watchdog(void) { [watchdog invalidate]; watchdog = nil; }

@interface ExitAuxiliaryWindow : NSWindow <NSWindowDelegate>
@end
@implementation ExitAuxiliaryWindow
@end

static ExitAuxiliaryWindow *auxiliary;

void exit_test_auxiliary(bool create) {
    if (!create) { [auxiliary close]; auxiliary = nil; return; }
    auxiliary = [[ExitAuxiliaryWindow alloc] initWithContentRect:NSMakeRect(0, 0, 10, 10)
        styleMask:NSWindowStyleMaskBorderless backing:NSBackingStoreBuffered defer:NO];
    auxiliary.releasedWhenClosed = NO;
    auxiliary.delegate = auxiliary;
}

void *exit_test_second_window(bool borderless) {
    cui_app *app = cui_app_create(&(cui_app_desc){ .hidden = true,
        .renderer = CUI_RENDERER_SOFTWARE });
    if (borderless)
        [(__bridge NSWindow *)cui_app_native_window(app) setStyleMask:NSWindowStyleMaskBorderless];
    return app;
}
void exit_test_destroy_window(void *app) { cui_app_destroy(app); }
