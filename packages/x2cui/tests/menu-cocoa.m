#import <Cocoa/Cocoa.h>

bool menu_test_items(const char *name, bool present) {
    NSMenu *bar = NSApp.mainMenu;
    NSMenu *app = [bar itemAtIndex:0].submenu;
    NSMenu *edit = [bar itemWithTitle:@"Edit"].submenu;
    NSString *about = [@"About " stringByAppendingString:@(name)];
    return !![app itemWithTitle:about] == present &&
        !![app itemWithTitle:@"Settings\u2026"] == present &&
        !![edit itemWithTitle:@"Copy"] == present &&
        !![edit itemWithTitle:@"Select All"] == present;
}
bool menu_test_check_updates(bool choose) {
    NSMenu *app = [NSApp.mainMenu itemAtIndex:0].submenu;
    NSInteger index = [app indexOfItemWithTitle:@"Check for Updates\u2026"];
    if (index < 0) return false;
    if (choose) [app performActionForItemAtIndex:index];
    return true;
}
bool menu_test_borderless(void *native, bool expected) {
    NSWindow *window = (__bridge NSWindow *)native;
    BOOL titled = (window.styleMask & NSWindowStyleMaskTitled) != 0;
    return titled != expected && window.canBecomeKeyWindow &&
        (window.styleMask & NSWindowStyleMaskResizable);
}
void menu_test_close(void *native) { [(__bridge NSWindow *)native performClose:nil]; }
