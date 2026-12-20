# Single-window desktop applications

Build and install the native bundles for x2cui, app_update, file_store,
app_crash and app_native in that order from the same x2c checkout.
Generate the application's header with `x2c-app-package identity --x2cui`
using its compiler and installed x2cui BUNDLE.json. The application supplies
the name, id, slug, version, build, author, homepage, commit and HTTPS
support page. The packager adds the compiler and toolkit versions.

```x2c
import "x2cui" with App, Ui;
import "app_native" with NativeApp;
#include "app-identity.h"

int main(void) {
  App app = auto App.open(title: APP_NAME, app_id: APP_ID, width: 800, height: 600);
  auto NativeApp host = $native_app(app, false);
  Ui ui = app.ui();
  while (host.menu.frame()) {
    host.menu.draw();
    ui.box (dir: stack, width: fill, height: fill) {
      ui.column (width: fill, height: fill) ui.text("Content");
      host.notice(ui);
    }
    host.dialogs(ui);
  }
  return 0;
}
```

The macro reads the application identity at the call site. Pass true to
offer Settings and handle the request returned by `host.menu.draw()`.
The application owns the window, frame loop and exit policy. Release the
host before the window. Draw the notice last in a full-size stack so the workspace keeps its size.
Draw the update dialog after the stack on each UI submission. Only the update command starts
a check.

Custom input handlers should yield when `host.owns_input(ui, event)` is
true. This includes pointer events over the crash banner. Native gestures
without a CUI event can check `host.modal()`. Use `host.menu.presenting()`
separately where the application needs to yield to menus.

Run `make -C packages/app_native check-window` in a desktop session to
exercise both Settings choices, About, input routing and repeated attachment.
