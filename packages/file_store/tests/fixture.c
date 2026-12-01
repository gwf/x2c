#ifdef __EMSCRIPTEN__
#include <emscripten.h>
EM_JS(void, fixture_remove, (const char *space), {
    const name = UTF8ToString(Number(space));
    const removing = new Promise((resolve, reject) => {
        const request = indexedDB.deleteDatabase(name);
        request.onsuccess = () => resolve();
        request.onerror = () => reject(request.error);
    });
    window.fileStoreRemovals = window.fileStoreRemovals || [];
    window.fileStoreRemovals.push(removing);
});
EM_JS(void, fixture_report, (int result), { window.fileStoreResult = result; });
const char *fixture_backend(void) { return "browser"; }
void fixture_pause(void) { emscripten_sleep(1); }
void fixture_cleanup(const char *space) { fixture_remove(space); }
void fixture_finish(int result) { fixture_report(result); }
#else
const char *fixture_backend(void) { return "directory"; }
void fixture_pause(void) { }
void fixture_cleanup(const char *space) { (void)space; }
void fixture_finish(int result) { (void)result; }
#endif
