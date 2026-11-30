#include <emscripten.h>

EM_JS(void, report_browser, (int stage), {
    window.exitFixture = stage;
});

void exit_browser_report(int stage) { report_browser(stage); }
