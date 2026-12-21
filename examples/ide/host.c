#include "host.h"
#include <emscripten.h>
#include <cui/cui_app.h>

// Resize the window directly so an idle editor wakes before the next tap.
EMSCRIPTEN_KEEPALIVE void ide_resize(int width, int height) {
  cui_vec2 size = cui_app_size(NULL);
  if (size.x != width || size.y != height) cui_app_set_size(NULL, width, height);
}

int ide_available(void) { return 1; }
EM_JS(int, ide_mac, (void), { return /Mac|iPhone|iPad/.test(navigator.platform); });

EM_JS(void, ide_forget, (void), { Module.ide.forget(); });
EM_JS(int, ide_current, (const char *source), {
  return Module.ide.current(UTF8ToString(Number(source)));
});
EM_JS(int, ide_generated, (int header, char *dest, int capacity), {
  const text = Module.ide.generatedText(header);
  if (!capacity) return lengthBytesUTF8(text) + 1;
  return stringToUTF8(text, Number(dest), capacity);
});

EM_JS(void, ide_prepare, (const char *path, int edited), {
  Module.ide.prepare(UTF8ToString(Number(path)), !!edited);
});
EM_JS(void, ide_name, (int open, const char *error), {
  Module.ide.nameApp(!!open, UTF8ToString(Number(error)));
});
EM_JS(void, ide_offline, (void), { Module.ide.offline(); });
EM_JS(int, ide_save, (const char *path, const char *source), {
  return Module.ide.save(UTF8ToString(Number(path)), UTF8ToString(Number(source)));
});
EM_JS(void, ide_run, (const char *path, const char *source, int graphics, int saved), {
  Module.ide.run(UTF8ToString(Number(path)), UTF8ToString(Number(source)), !!graphics, !!saved);
});
EM_JS(void, ide_place, (float x, float y, float w, float h, int footer), {
  Module.ide.place(x, y, w, h, footer);
});
EM_JS(void, ide_host, (int draft_differs, int build_failed), {
  Module.ide.hostApp(!!draft_differs, !!build_failed);
});
EM_JS(int, ide_matches, (const char *source, int attempt), {
  return Module.ide.matches(UTF8ToString(Number(source)), attempt);
});
EM_JS(void, ide_cancel, (void), { Module.ide.cancel(); });
EM_JS(void, ide_stop, (void), { Module.ide.stop(); });
EM_JS(int, ide_poll, (char *text, int capacity), {
  const event = Module.ide.events.shift();
  if (!event) return 0;
  stringToUTF8(event[1], Number(text), capacity);
  return event[0];
});

EM_JS(void, ide_send, (const char *line), {
  Module.ide.send(line ? UTF8ToString(Number(line)) : null);
});
