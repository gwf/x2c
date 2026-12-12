#define _POSIX_C_SOURCE 200809L
#include <inttypes.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#include <wasmtime.h>

static double now(void) {
  struct timespec t;
  if (clock_gettime(CLOCK_MONOTONIC, &t)) exit(1);
  return t.tv_sec + t.tv_nsec * 1e-9;
}

static void check(wasmtime_error_t *error, wasm_trap_t *trap) {
  wasm_name_t message;
  if (error) wasmtime_error_message(error, &message);
  else if (trap) wasm_trap_message(trap, &message);
  else return;
  fprintf(stderr, "%.*s\n", (int)message.size, message.data);
  exit(1);
}

static wasmtime_func_t lookup(wasmtime_context_t *ctx,
                              const wasmtime_instance_t *instance,
                              const char *name) {
  wasmtime_extern_t item;
  if (!wasmtime_instance_export_get(ctx, instance, name, strlen(name), &item)
      || item.kind != WASMTIME_EXTERN_FUNC) {
    fprintf(stderr, "missing function %s\n", name);
    exit(1);
  }
  wasmtime_func_t fn = item.of.func;
  wasmtime_extern_delete(&item);
  return fn;
}

static void probe(wasmtime_context_t *ctx, const wasmtime_func_t *fn, int i) {
  wasmtime_val_t arg = {.kind = WASMTIME_I64, .of.i64 = 7 + (i & 1)};
  wasmtime_val_t result;
  wasm_trap_t *trap = NULL;
  wasmtime_error_t *error = wasmtime_func_call(ctx, fn, &arg, 1, &result, 1, &trap);
  check(error, trap);
  if (result.kind != WASMTIME_I64 || result.of.i64 != ((i & 1) ? 44 : -41)) {
    fprintf(stderr, "wrong result at call %d for %" PRId64 "\n", i + 1, arg.of.i64);
    exit(1);
  }
}

int main(int argc, char **argv) {
  if (argc != 2) {
    fprintf(stderr, "usage: %s reactor.wasm\n", argv[0]);
    return 2;
  }
  FILE *file = fopen(argv[1], "rb");
  if (!file || fseek(file, 0, SEEK_END)) {
    perror(argv[1]);
    return 1;
  }
  long size = ftell(file);
  rewind(file);
  if (size <= 0) return 1;
  uint8_t *bytes = malloc(size);
  if (!bytes || fread(bytes, 1, size, file) != (size_t)size) return 1;
  fclose(file);

  wasm_config_t *config = wasm_config_new();
  wasmtime_config_wasm_memory64_set(config, true);
  wasmtime_config_wasm_exceptions_set(config, true);
  wasm_engine_t *engine = wasm_engine_new_with_config(config);
  wasmtime_store_t *store = wasmtime_store_new(engine, NULL, NULL);
  wasmtime_context_t *ctx = wasmtime_store_context(store);
  wasmtime_linker_t *linker = wasmtime_linker_new(engine);
  wasmtime_module_t *module;
  wasmtime_instance_t instance;
  wasm_trap_t *trap = NULL;

  double start = now();
  check(wasmtime_module_new(engine, bytes, size, &module), NULL);
  double compiled = now();
  check(wasmtime_linker_define_unknown_imports_as_traps(linker, module), NULL);
  double linked = now();
  wasmtime_error_t *error =
      wasmtime_linker_instantiate(linker, ctx, module, &instance, &trap);
  check(error, trap);
  double instantiated = now();
  wasmtime_func_t init = lookup(ctx, &instance, "_initialize");
  wasmtime_func_t fn = lookup(ctx, &instance, "probe");
  double ready = now();
  error = wasmtime_func_call(ctx, &init, NULL, 0, NULL, 0, &trap);
  check(error, trap);
  double initialized = now();
  probe(ctx, &fn, 0);
  double first = now();
  enum { repeats = 1000 };
  for (int i = 1; i <= repeats; i++) probe(ctx, &fn, i);
  double done = now();

  printf("%ld bytes compile=%.3f ms link=%.3f ms instantiate=%.3f ms "
         "init=%.3f us first=%.3f ms %d repeats=%.3f ms (%.3f ms/call) OK\n",
         size, (compiled - start) * 1e3, (linked - compiled) * 1e3,
         (instantiated - linked) * 1e3, (initialized - ready) * 1e6,
         (first - initialized) * 1e3, repeats, (done - first) * 1e3,
         (done - first) * 1e3 / repeats);
  free(bytes);
  wasmtime_module_delete(module);
  wasmtime_linker_delete(linker);
  wasmtime_store_delete(store);
  wasm_engine_delete(engine);
  return 0;
}
