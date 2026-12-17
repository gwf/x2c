/* Private, single-unit driver for score.x and its trusted guest only. */
#include "meta-native.h"
#include "meta-helper-client.h"
#include "../engines/exports.h"
#include <assert.h>
#include <time.h>

static wasm_engine_t *engine;
static wasmtime_store_t *store;
static wasmtime_context_t *ctx;
static wasmtime_func_t score;
static wasmtime_memory_t memory;
static int trace;

typedef struct {
  Compiler compiler;
  Token site;
  Buffer out, scratch;
  int queries;
} ScoreCall;

static double now(void) {
  struct timespec t;
  clock_gettime(CLOCK_MONOTONIC, &t);
  return t.tv_sec * 1e3 + t.tv_nsec * 1e-6;
}

static wasm_trap_t *query(void *env, wasmtime_caller_t *caller,
                          const wasmtime_val_t *args, size_t nargs,
                          wasmtime_val_t *results, size_t nresults) {
  (void)env;
  (void)nargs;
  (void)results;
  (void)nresults;
  wasmtime_context_t *context = wasmtime_caller_context(caller);
  ScoreCall *call = wasmtime_context_get_data(context);
  Buffer out = call->out;
  int offset = args[0].of.i32;
  assert(offset == 0 || offset == 48);
  char *base = (char *)wasmtime_memory_data(context, &memory);
  Buffer_write_len(Buffer_clear(out), base + offset, 36);
  Var request;
  size_t pos = 0;
  if (!Buffer_read_datum_frame(out, &pos, &request)) abort();
  List q = Var_list(request);
  Var value = Compiler_apply_meta_function(call->compiler, Var_string(List_cadr(q)),
                                          Var_list(List_caddr(q)), call->site);
  List answer = cons(Symbol_var(Symbol_new("answer")), cons(value, NULL));
  if (!Buffer_write_datum_frame_with(Buffer_clear(out), call->scratch, List_var(answer))
      || Buffer_len(out) != 13) abort();
  memcpy(base + 96, out->content->bytes, 13);
  if (trace) fprintf(stderr, "%.36s%.13s", base + offset, base + 96);
  call->queries++;
  return NULL;
}

static void finish(void) {
  wasmtime_store_delete(store);
  wasm_engine_delete(engine);
}

static void start(const char *path) {
  char wat[4096];
  FILE *file = fopen(path, "rb");
  if (!file) { perror(path); exit(1); }
  size_t n = fread(wat, 1, sizeof wat, file);
  if (!feof(file)) abort();
  fclose(file);
  wasm_byte_vec_t bytes;
  check(wasmtime_wat2wasm(wat, n, &bytes), NULL);
  engine = wasm_engine_new();
  store = wasmtime_store_new(engine, NULL, NULL);
  ctx = wasmtime_store_context(store);
  wasmtime_module_t *module;
  check(wasmtime_module_new(engine, (uint8_t *)bytes.data, bytes.size, &module), NULL);
  wasm_byte_vec_delete(&bytes);
  wasm_functype_t *type = wasm_functype_new_1_0(wasm_valtype_new_i32());
  wasmtime_extern_t imp = {.kind = WASMTIME_EXTERN_FUNC}, item;
  wasmtime_func_new(ctx, type, query, NULL, NULL, &imp.of.func);
  wasm_functype_delete(type);
  wasmtime_instance_t instance;
  wasm_trap_t *trap = NULL;
  wasmtime_error_t *err = wasmtime_instance_new(ctx, module, &imp, 1, &instance, &trap);
  check(err, trap);
  wasmtime_module_delete(module);
  if (!wasmtime_instance_export_get(ctx, &instance, "memory", 6, &item)
      || item.kind != WASMTIME_EXTERN_MEMORY) abort();
  memory = item.of.memory;
  wasmtime_extern_delete(&item);
  score = lookup(ctx, &instance, "score");
  trace = getenv("TRACE_SCORE") != NULL;
  atexit(finish);
}

/* Only the private copy of meta-native.o calls this entry point. */
Var measured_call(Compiler c, String name, Token token, List args, String provider) {
  if (strcmp(name, "score")) return Compiler_meta_helper_call(c, name, token, args, provider);
  int n = Var_int(List_car(args));
  const char *wat = getenv("SCORE_WAT");
  double begin = now(), init = 0;
  Var result;
  if (!wat) result = Compiler_meta_helper_call(c, name, token, args, provider);
  else {
    if (!store) {
      start(wat);
      init = now() - begin;
    }
    ScoreCall call = {c, token, Buffer_new(NULL), Buffer_new(NULL), 0};
    wasmtime_context_set_data(ctx, &call);
    wasmtime_val_t arg = {.kind = WASMTIME_I32, .of.i32 = n}, ret;
    wasm_trap_t *trap = NULL;
    wasmtime_error_t *err = wasmtime_func_call(ctx, &score, &arg, 1, &ret, 1, &trap);
    check(err, trap);
    wasmtime_context_set_data(ctx, NULL);
    Buffer_free(call.out);
    Buffer_free(call.scratch);
    if (call.queries != 2 * n) abort();
    result = int_var(ret.of.i32);
  }
  double elapsed = now() - begin;
  if (Var_int(result) != n) abort();
  fprintf(stderr, "score %d %.6f %.6f\n", n, elapsed, init);
  return result;
}
