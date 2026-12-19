/* A synchronous call between two independent Memory64 instances. */
#include "meta-helper-client.h"
#include <emscripten.h>

extern List answer_guest(void *call);

EM_JS(int, browser_editor, (void), { return !!Module['editor']; });

int in_process(void) { return 1; }
void elapsed_call(double start) {}
void record_bytes(int reply, const void *bytes, size_t size) {}

typedef struct {
  void *call;
  MetaHelper helper;
  List *failure;
  size_t pos;
} Exchange;

EM_JS(void, send_bytes, (const char *bytes, size_t offset, size_t length), {
  const start = Number(bytes);
  new Uint8Array(Module['project'].memory.buffer, Number(offset), Number(length))
    .set(HEAPU8.subarray(start, start + Number(length)));
});

EM_JS(void, receive_bytes, (char *bytes, size_t offset, size_t length), {
  const view = new Uint8Array(Module['project'].memory.buffer, Number(offset), Number(length));
  HEAPU8.set(view, Number(bytes));
});

EMSCRIPTEN_KEEPALIVE
size_t browser_pull(Exchange *x, size_t offset, size_t capacity) {
  Buffer output = x->helper->output;
  if (x->pos == Buffer_len(output)) {
    EM_ASM({ Module['project'].stats.queries++; });
    *x->failure = answer_guest(x->call);
    if (*x->failure) return 0;
    x->pos = 0;
  }
  size_t n = Buffer_len(output) - x->pos;
  if (n > capacity) n = capacity;
  send_bytes(output->content->bytes + x->pos, offset, n);
  x->pos += n;
  return n;
}

EMSCRIPTEN_KEEPALIVE
void browser_push(Exchange *x, size_t offset, size_t length) {
  char bytes[4096];
  while (length) {
    size_t n = length < sizeof bytes ? length : sizeof bytes;
    receive_bytes(bytes, offset, n);
    Buffer_write_len(x->helper->input, bytes, n);
    offset += n;
    length -= n;
  }
}

EM_JS(int, invoke, (const char *path, Exchange *x), {
  return Module['project'].invoke(UTF8ToString(Number(path)),
    (offset, n) => Module['_browser_pull'](x, offset, n),
    (offset, n) => Module['_browser_push'](x, offset, n));
});

int run_guest(void *call, MetaHelper helper, double deadline, List *failure) {
  Exchange x = {call, helper, failure, 0};
  return invoke(helper->path, &x);
}
