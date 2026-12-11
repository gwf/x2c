#import <Cocoa/Cocoa.h>
#import <objc/runtime.h>
#include "x2cui-menu-platform.h"

/* Reuse CUI's application and Window menus. Remove only the items added here. */
@interface X2CUICommands : NSObject <NSMenuItemValidation>
@property(nonatomic) x2cui_app_menu *menu;
@property(nonatomic, strong) NSMutableArray<NSMenuItem *> *installed;
@end

@implementation X2CUICommands
- (BOOL)validateMenuItem:(NSMenuItem *)item {
    if (item.tag == X2CUI_ABOUT) return YES;
    if (item.tag == X2CUI_CHECK_UPDATES) return self.menu->offers_updates;
    NSWindow *window = (__bridge NSWindow *)cui_app_native_window(self.menu->app);
    return NSApp.keyWindow == window && x2cui_action_enabled(self.menu, (int)item.tag);
}
- (void)command:(NSMenuItem *)sender {
    if ([self validateMenuItem:sender]) x2cui_action_perform(self.menu, (int)sender.tag);
}
- (NSMenuItem *)item:(int)action title:(NSString *)title key:(NSString *)key {
    NSMenuItem *item = [[NSMenuItem alloc] initWithTitle:title action:@selector(command:) keyEquivalent:key];
    item.tag = action;
    item.target = self;
    if (action == X2CUI_REDO)
        item.keyEquivalentModifierMask = NSEventModifierFlagCommand | NSEventModifierFlagShift;
    return item;
}
@end

bool x2cui_native_about(x2cui_app_menu *menu) {
    NSMutableString *text = [NSMutableString string];
    if (menu->author) [text appendFormat:@"%s\n", menu->author];
    NSString *homepage = menu->homepage ? @(menu->homepage) : nil;
    NSRange link = NSMakeRange(text.length, homepage.length);
    if (homepage) [text appendFormat:@"%@\n", homepage];
    if (menu->built_with) [text appendString:@(menu->built_with)];
    NSMutableParagraphStyle *style = [[NSMutableParagraphStyle alloc] init];
    style.alignment = NSTextAlignmentCenter;
    NSMutableAttributedString *credits = [[NSMutableAttributedString alloc] initWithString:text
        attributes:@{NSParagraphStyleAttributeName: style}];
    NSURL *url = homepage ? [NSURL URLWithString:homepage] : nil;
    if (url) [credits addAttribute:NSLinkAttributeName value:url range:link];
    [NSApp orderFrontStandardAboutPanelWithOptions:@{
        NSAboutPanelOptionApplicationName: @(menu->name),
        NSAboutPanelOptionApplicationVersion: @(menu->version),
        NSAboutPanelOptionVersion: menu->build ? @(menu->build) : @"",
        NSAboutPanelOptionCredits: credits
    }];
    return true;
}

static const char commandsKey;
void x2cui_menu_attach(x2cui_app_menu *menu) {
    NSMenu *bar = NSApp.mainMenu;
    if (!bar.numberOfItems || [bar itemWithTitle:@"Edit"]) return;
    NSMenu *application = [bar itemAtIndex:0].submenu;
    if (!application || objc_getAssociatedObject(bar, &commandsKey)) return;
    X2CUICommands *target = [X2CUICommands new];
    target.installed = [NSMutableArray array];
    target.menu = menu;
    NSMenuItem *about = [target item:X2CUI_ABOUT title:
        [@"About " stringByAppendingString:@(menu->name)] key:@""];
    [application insertItem:about atIndex:0];
    [target.installed addObject:about];
    if (menu->offers_updates) {
        NSMenuItem *updates = [target item:X2CUI_CHECK_UPDATES title:@"Check for Updates\u2026" key:@""];
        [application insertItem:updates atIndex:target.installed.count];
        [target.installed addObject:updates];
    }
    if (menu->offers_settings) {
        NSMenuItem *settings = [target item:X2CUI_SETTINGS title:@"Settings\u2026" key:@","];
        [application insertItem:settings atIndex:target.installed.count];
        [target.installed addObject:settings];
    }
    NSMenuItem *separator = NSMenuItem.separatorItem;
    [application insertItem:separator atIndex:target.installed.count];
    [target.installed addObject:separator];
    NSMenuItem *edit = [[NSMenuItem alloc] initWithTitle:@"Edit" action:nil keyEquivalent:@""];
    [bar insertItem:edit atIndex:1];
    edit.submenu = [[NSMenu alloc] initWithTitle:@"Edit"];
    NSArray *keys = @[@"z", @"Z", @"x", @"c", @"v", @"a"];
    for (int action = X2CUI_UNDO; action <= X2CUI_SELECT_ALL; action++) {
        if (action == X2CUI_CUT || action == X2CUI_SELECT_ALL)
            [edit.submenu addItem:NSMenuItem.separatorItem];
        [edit.submenu addItem:[target item:action title:@(x2cui_action_title(action))
                                       key:keys[action - X2CUI_UNDO]]];
    }
    [target.installed addObject:edit];
    objc_setAssociatedObject(bar, &commandsKey, target, OBJC_ASSOCIATION_ASSIGN);
    menu->native = (__bridge_retained void *)target;
}

void x2cui_menu_detach(x2cui_app_menu *menu) {
    X2CUICommands *target = (__bridge_transfer X2CUICommands *)menu->native;
    NSMenu *bar = target.installed.lastObject.menu;
    for (NSMenuItem *item in target.installed) [item.menu removeItem:item];
    if (bar && objc_getAssociatedObject(bar, &commandsKey) == target)
        objc_setAssociatedObject(bar, &commandsKey, nil, OBJC_ASSOCIATION_ASSIGN);
}

/* The upper six points drag the frameless window without intercepting artwork
   elsewhere. The original resizable mask retains AppKit edge resizing. */
@interface X2CUIDragEdge : NSView
@property(nonatomic) NSWindowStyleMask originalStyle;
@end
@implementation X2CUIDragEdge
- (void)mouseDown:(NSEvent *)event { [self.window performWindowDragWithEvent:event]; }
@end

static const char edgeKey;
bool x2cui_set_frameless(void *native, bool frameless) {
    NSWindow *window = (__bridge NSWindow *)native;
    if (!window) return false;
    X2CUIDragEdge *edge = objc_getAssociatedObject(window, &edgeKey);
    if (!!edge == frameless) return true;
    if (!frameless) {
        window.styleMask = edge.originalStyle;
        [edge removeFromSuperview];
        objc_setAssociatedObject(window, &edgeKey, nil, OBJC_ASSOCIATION_ASSIGN);
        return true;
    }
    NSWindowStyleMask style = window.styleMask;
    if (!(style & NSWindowStyleMaskResizable)) return false;
    window.styleMask = NSWindowStyleMaskBorderless | NSWindowStyleMaskResizable | NSWindowStyleMaskClosable;
    if (!window.canBecomeKeyWindow) {
        window.styleMask = style;
        return false;
    }
    NSView *view = window.contentView;
    edge = [[X2CUIDragEdge alloc] initWithFrame:NSZeroRect];
    edge.originalStyle = style;
    edge.translatesAutoresizingMaskIntoConstraints = NO;
    [view addSubview:edge];
    [NSLayoutConstraint activateConstraints:@[
        [edge.topAnchor constraintEqualToAnchor:view.topAnchor],
        [edge.leadingAnchor constraintEqualToAnchor:view.leadingAnchor],
        [edge.trailingAnchor constraintEqualToAnchor:view.trailingAnchor],
        [edge.heightAnchor constraintEqualToConstant:6]
    ]];
    objc_setAssociatedObject(window, &edgeKey, edge, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    return true;
}
