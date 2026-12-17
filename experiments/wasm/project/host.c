/* Single-unit host for the trusted, generated project helpers. */
#include "meta-helper-client.h"
#include "../engines/exports.h"
#include <time.h>
#include <sys/time.h>

extern List answer_guest(void *call);

static wasm_engine_t *engine;
static wasmtime_store_t *store;
static wasmtime_context_t *context;
static wasmtime_memory_t memory;
static wasmtime_func_t run;

typedef struct {
  MetaHelper helper;
  void *call;
  size_t pos;
  List failure;
} Exchange;

static double now(void) {
  struct timespec time;
  if (clock_gettime(CLOCK_MONOTONIC, &time)) abort();
  return time.tv_sec + time.tv_nsec * 1e-9;
}

int in_process(void) { return getenv("PROJECT_GUEST") != NULL; }

void elapsed_call(double start) {
  fprintf(stderr, "meta-ms %.6f\n", (now() - start) * 1000);
}

/* Compare streams, independent of how the OS splits or coalesces reads. */
void record_bytes(int reply, const void *bytes, size_t size) {
  const char *path = getenv(reply ? "TRACE_REPLIES" : "TRACE_REQUESTS");
  if (!path) return;
  FILE *file = fopen(path, "ab");
  if (!file || fwrite(bytes, 1, size, file) != size || fclose(file)) abort();
}

/* pull reads the call or the compiler's answer. push appends the helper's
   query, notice or final result. Only pull needs a return value. */
static wasm_trap_t *transfer(void *unused, wasmtime_caller_t *caller,
    const wasmtime_val_t *args, size_t nargs, wasmtime_val_t *out, size_t nout) {
  (void)unused;
  (void)nargs;
  wasmtime_context_t *ctx = wasmtime_caller_context(caller);
  Exchange *x = wasmtime_context_get_data(ctx);
  size_t offset = args[0].of.i64, n = args[1].of.i64;
  size_t size = wasmtime_memory_data_size(ctx, &memory);
  if (offset > size || n > size - offset) abort();
  if (!nout) {
    char *bytes = (char *)wasmtime_memory_data(ctx, &memory) + offset;
    record_bytes(1, bytes, n);
    Buffer_write_len(x->helper->input, bytes, n);
    return NULL;
  }
  Buffer buf = x->helper->output;
  if (x->pos == Buffer_len(buf)) {
    x->failure = answer_guest(x->call);
    if (x->failure) return wasmtime_trap_new("query failed", 12);
    x->pos = 0;
  }
  size_t left = Buffer_len(buf) - x->pos;
  if (n > left) n = left;
  memcpy(wasmtime_memory_data(ctx, &memory) + offset, buf->content->bytes + x->pos, n);
  x->pos += n;
  *out = (wasmtime_val_t){.kind = WASMTIME_I64, .of.i64 = n};
  return NULL;
}

static void finish(void) {
  if (store) wasmtime_store_delete(store);
  if (engine) wasm_engine_delete(engine);
  store = NULL;
  engine = NULL;
}

/* This private translator runs one unit, with no other alarm users.
   Only interrupt Wasm. Never jump out through a Wasmtime stack frame. */
static void interrupt(int sig) {
  (void)sig;
  wasmtime_engine_increment_epoch(engine);
}

static void start(void) {
  double begin = now();
  const char *path = getenv("PROJECT_GUEST");
  FILE *file = fopen(path, "rb");
  if (!file || fseek(file, 0, SEEK_END)) { perror(path); exit(1); }
  long length = ftell(file);
  rewind(file);
  if (length <= 0) abort();
  uint8_t *bytes = malloc(length);
  if (!bytes || fread(bytes, 1, length, file) != (size_t)length) abort();
  fclose(file);
  wasm_config_t *config = wasm_config_new();
  wasmtime_config_wasm_memory64_set(config, true);
  wasmtime_config_wasm_exceptions_set(config, true);
  wasmtime_config_epoch_interruption_set(config, true);
  const char *cache = getenv("PROJECT_CACHE");
  if (cache) check(wasmtime_config_cache_config_load(config, cache), NULL);
  engine = wasm_engine_new_with_config(config);
  store = wasmtime_store_new(engine, NULL, NULL);
  context = wasmtime_store_context(store);
  wasmtime_context_set_epoch_deadline(context, 1);
  wasmtime_module_t *module;
  check(wasmtime_module_new(engine, bytes, length, &module), NULL);
  free(bytes);
  double compiled = now();
  wasmtime_linker_t *linker = wasmtime_linker_new(engine);
  wasm_functype_t *pull = wasm_functype_new_2_1(
      wasm_valtype_new_i64(), wasm_valtype_new_i64(), wasm_valtype_new_i64());
  wasm_functype_t *push = wasm_functype_new_2_0(
      wasm_valtype_new_i64(), wasm_valtype_new_i64());
  check(wasmtime_linker_define_func(linker, "env", 3, "pull", 4,
                                   pull, transfer, NULL, NULL), NULL);
  check(wasmtime_linker_define_func(linker, "env", 3, "push", 4,
                                   push, transfer, NULL, NULL), NULL);
  wasm_functype_delete(pull);
  wasm_functype_delete(push);
  check(wasmtime_linker_define_unknown_imports_as_traps(linker, module), NULL);
  wasmtime_instance_t instance;
  wasm_trap_t *trap = NULL;
  wasmtime_error_t *error = wasmtime_linker_instantiate(
      linker, context, module, &instance, &trap);
  check(error, trap);
  wasmtime_extern_t item;
  if (!wasmtime_instance_export_get(context, &instance, "memory", 6, &item)
      || item.kind != WASMTIME_EXTERN_MEMORY) abort();
  memory = item.of.memory;
  wasmtime_extern_delete(&item);
  wasmtime_func_t init = lookup(context, &instance, "_initialize");
  run = lookup(context, &instance, "run");
  error = wasmtime_func_call(context, &init, NULL, 0, NULL, 0, &trap);
  check(error, trap);
  wasmtime_linker_delete(linker);
  wasmtime_module_delete(module);
  fprintf(stderr, "module-ms %.6f init-ms %.6f\n",
          (compiled - begin) * 1000, (now() - compiled) * 1000);
}

int run_guest(void *call, MetaHelper helper, double deadline, List *failure) {
  if (!store) { start(); atexit(finish); }
  Exchange x = {.helper = helper, .call = call};
  void *previous = wasmtime_context_get_data(context);
  int timed = deadline > 0 && !previous;
  struct sigaction old;
  if (timed) {
    double left = deadline - now();
    if (left <= 0) { finish(); return -1; }
    struct sigaction action = {.sa_handler = interrupt};
    sigemptyset(&action.sa_mask);
    if (sigaction(SIGALRM, &action, &old)) abort();
    struct itimerval timer = {0};
    timer.it_value.tv_sec = (time_t)left;
    timer.it_value.tv_usec = (left - timer.it_value.tv_sec) * 1e6;
    if (!timer.it_value.tv_sec && !timer.it_value.tv_usec) timer.it_value.tv_usec = 1;
    if (setitimer(ITIMER_REAL, &timer, NULL)) abort();
  }
  wasmtime_context_set_data(context, &x);
  wasm_trap_t *trap = NULL;
  wasmtime_error_t *error = wasmtime_func_call(context, &run, NULL, 0, NULL, 0, &trap);
  wasmtime_context_set_data(context, previous);
  if (timed) {
    struct itimerval stop = {0};
    if (setitimer(ITIMER_REAL, &stop, NULL) || sigaction(SIGALRM, &old, NULL)) abort();
  }
  int expired = timed && now() >= deadline;
  if (!expired && !error && !trap) return 1;
  *failure = x.failure;
  if (error) wasmtime_error_delete(error);
  if (trap) wasm_trap_delete(trap);
  if (!previous) finish();
  return expired ? -1 : 0;
}
