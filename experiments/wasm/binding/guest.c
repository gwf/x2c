#include "../engines/exports.h"

_Static_assert(sizeof(long) == 8, "requires 64-bit long");

typedef struct {
  wasmtime_store_t *store;
  wasmtime_context_t *context;
  wasmtime_func_t step;
} Guest;

static Guest *instantiate(const uint8_t *bytes, size_t size, int reactor) {
  wasm_config_t *config = wasm_config_new();
  wasmtime_config_wasm_memory64_set(config, true);
  wasmtime_config_wasm_exceptions_set(config, true);
  wasm_engine_t *engine = wasm_engine_new_with_config(config);
  wasmtime_module_t *module;
  check(wasmtime_module_new(engine, bytes, size, &module), NULL);

  Guest *g = malloc(sizeof *g);
  if (!g) exit(1);
  g->store = wasmtime_store_new(engine, NULL, NULL);
  g->context = wasmtime_store_context(g->store);
  wasmtime_instance_t instance;
  wasm_trap_t *trap = NULL;
  wasmtime_linker_t *linker = wasmtime_linker_new(engine);
  if (reactor)
    check(wasmtime_linker_define_unknown_imports_as_traps(linker, module), NULL);
  wasmtime_error_t *error =
      wasmtime_linker_instantiate(linker, g->context, module, &instance, &trap);
  check(error, trap);
  if (reactor) {
    wasmtime_func_t init = lookup(g->context, &instance, "_initialize");
    error = wasmtime_func_call(g->context, &init, NULL, 0, NULL, 0, &trap);
    check(error, trap);
  }
  g->step = lookup(g->context, &instance, reactor ? "probe" : "step");
  wasmtime_linker_delete(linker);
  wasmtime_module_delete(module);
  wasm_engine_delete(engine);
  return g;
}

void *guest_reactor(const void *bytes, size_t size) {
  return instantiate(bytes, size, 1);
}

void *guest_new(int delta) {
  char wat[512];
  int n = snprintf(wat, sizeof wat,
    "(module (global $count (mut i64) (i64.const 0))"
    " (func (export \"step\") (param $x i64) (result i64)"
    "  (if (i64.eq (local.get $x) (i64.const -1)) (then unreachable))"
    "  (global.set $count (i64.add (global.get $count) (i64.const %d)))"
    "  (i64.add (local.get $x) (global.get $count))))", delta);
  if (n < 0 || (size_t)n >= sizeof wat) exit(1);
  wasm_byte_vec_t bytes;
  check(wasmtime_wat2wasm(wat, n, &bytes), NULL);
  Guest *g = instantiate((uint8_t *)bytes.data, bytes.size, 0);
  wasm_byte_vec_delete(&bytes);
  return g;
}

int guest_call(void *guest, long x, long *out) {
  Guest *g = guest;
  wasmtime_val_t arg = {.kind = WASMTIME_I64, .of.i64 = x}, result;
  wasm_trap_t *trap = NULL;
  check(wasmtime_func_call(g->context, &g->step, &arg, 1, &result, 1, &trap), NULL);
  if (trap) {
    wasmtime_trap_code_t code;
    if (!wasmtime_trap_code(trap, &code)
        || code != WASMTIME_TRAP_CODE_UNREACHABLE_CODE_REACHED) exit(1);
    wasm_trap_delete(trap);
    return 0;
  }
  if (result.kind != WASMTIME_I64) exit(1);
  *out = result.of.i64;
  return 1;
}

void guest_delete(void *guest) {
  Guest *g = guest;
  wasmtime_store_delete(g->store);
  free(g);
}
