#pragma once
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <wasmtime.h>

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
