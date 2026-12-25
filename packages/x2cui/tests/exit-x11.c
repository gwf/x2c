/* Send the same client message a window manager sends on closing a window. */
#include <X11/Xlib.h>
#include <assert.h>
#include <stdint.h>

void exit_test_close(void *connection, void *window) {
    Display *display = connection;
    XEvent message = {0};
    message.xclient.type = ClientMessage;
    message.xclient.window = (Window)(uintptr_t)window;
    message.xclient.message_type = XInternAtom(display, "WM_PROTOCOLS", False);
    message.xclient.format = 32;
    message.xclient.data.l[0] = XInternAtom(display, "WM_DELETE_WINDOW", False);
    assert(XSendEvent(display, message.xclient.window, False, NoEventMask, &message));
    XSync(display, False);
}
