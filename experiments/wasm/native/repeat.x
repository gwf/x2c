#include "../reactor.x"
#include "time.x"

// Match the Wasmtime host's call sequence and exclude the first call.
int main(void) {
  if (probe(7) != -41) return 1;
  Duration start = Time.monotonic();
  for (int i = 1; i <= 1000; i++)
    if (probe(7 + (i & 1)) != ((i & 1) ? 44 : -41)) return 1;
  double ms = Time.monotonic().sub(start).total_seconds() * 1000;
  printf("native 1000 repeats=%.3f ms (%.3f ms/call) OK\n", ms, ms / 1000);
  return 0;
}
