/* This Memory64 reactor has no environment or file descriptors.
 * Emscripten checks the environment at startup and x2c checks for a TTY.
 * Wasmtime traps every other unresolved import if the guest calls it. */
#include <wasi/api.h>

__wasi_errno_t __wasi_environ_sizes_get(
    __wasi_size_t *count, __wasi_size_t *length) {
  *count = *length = 0;
  return __WASI_ERRNO_SUCCESS;
}

__wasi_errno_t __wasi_environ_get(uint8_t **entries, uint8_t *bytes) {
  return __WASI_ERRNO_SUCCESS;
}

__wasi_errno_t __wasi_fd_fdstat_get(__wasi_fd_t fd, __wasi_fdstat_t *stat) {
  return __WASI_ERRNO_BADF;
}
