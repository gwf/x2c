/* Synchronous Memory64 transport. The host consumes each slice before
 * returning and supplies the next call or answer when pull is invoked. */
#include <stdio.h>

__attribute__((import_module("env"), import_name("pull")))
extern size_t host_pull(void *dest, size_t capacity);

__attribute__((import_module("env"), import_name("push")))
extern void push(const void *data, size_t length);

size_t pull(void *dest, size_t capacity) {
  return host_pull(dest, capacity);
}

void reply_frame(const void *body, size_t length) {
  char header[32];
  int n = snprintf(header, sizeof header, "%zu\n", length);
  push(header, n);
  push(body, length);
}
