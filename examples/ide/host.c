#include "host.h"
#include <emscripten.h>
#include <SDL.h>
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
EM_JS(void, ide_app, (const char *path, const char *error), {
  if (path) Module.ide.apps.push(UTF8ToString(Number(path)));
  if (error) Module.ide.appError = UTF8ToString(Number(error));
});
EM_JS(int, ide_save, (const char *path, const char *source, int creating), {
  return Module.ide.save(UTF8ToString(Number(path)), UTF8ToString(Number(source)), creating);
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

static ide_handler handle_tool;
void ide_bind_tools(ide_handler reader) { handle_tool = reader; }
EMSCRIPTEN_KEEPALIVE int ide_tool(int tool) {
  if (!handle_tool || tool < 0 || tool > 8) return 0;
  handle_tool(tool);
  // An idle frame is already inside SDL_WaitEvent. Wake it to process compiler events.
  if (tool >= 4 && tool != 6) {
    SDL_Event event = { .type = SDL_USEREVENT };
    SDL_PushEvent(&event);
  }
  return 1;
}

EM_JS(void, ide_workspace, (const char *path, const char *status, int modified, int building, int running, int attempt_matches, int graphics, int unsaved, int waiting), {
  Module.ide.answer = {file:UTF8ToString(Number(path)), status:UTF8ToString(Number(status)),
    mode:graphics ? "graphics" : "console", unsaved:!!unsaved, waitingForInput:!!waiting,
    modified:!!modified, building:!!building, running:!!running, matchesLastAttempt:!!attempt_matches};
});
EM_JS(void, ide_source, (const char *path, const char *text), {
  Module.ide.answer = {file:UTF8ToString(Number(path)), source:UTF8ToString(Number(text))};
});
EM_JS(void, ide_issue, (const char *file, int line, int column, const char *severity, const char *message), {
  Module.ide.issues.push({file:UTF8ToString(Number(file)), line, column,
    severity:UTF8ToString(Number(severity)), message:UTF8ToString(Number(message))});
});

EM_JS(int, ide_replace, (char *dest, int capacity, const char *local), {
  const text = Module.ide.replacement;
  if (typeof text !== 'string' || lengthBytesUTF8(text) >= capacity) return 0;
  // Capture only after the editor has accepted this write and checked capacity.
  if (local && !Module.ide.backup(UTF8ToString(Number(local)), UTF8ToString(Number(dest)))) return 0;
  stringToUTF8(text, Number(dest), capacity);
  return 1;
});
EM_JS(void, ide_row, (int terminal, const char *text, int size), {
  Module.ide.rows[terminal].push(UTF8ToString(Number(text), size));
});
EM_JS(void, ide_result, (int revision, int attempt, int launched, int previous), {
  Object.assign(Module.ide.answer, {revision, attempt, outputAttempt:launched, previous:!!previous});
});
