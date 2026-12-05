#include "block.x"
static void drop(void *p) { *((unsigned char *)p) = 0; }
static Bytes resize_view(Bytes v) {
  Block owner = v;
  Scope.malloc_finalized_in(&owner.lifetime, 1, drop);
  return v.reserve(80);
}
$region.effect(resize_view, %(view-grow "Bytes_block"));
static void consume(void) {
  Bytes v = Bytes.new(1);
  v = resize_view(v);
  v.cleanup();
}
int main(void) {
  ScopeStats before = Scope.stats();
  consume();
  ScopeStats after = Scope.stats();
  printf("live before %zu, live after %zu, frees %zu, reallocations %zu\n",
         before.live_allocations, after.live_allocations,
         after.free_calls - before.free_calls,
         after.reallocation_calls - before.reallocation_calls);
  return before.live_allocations != after.live_allocations ||
         after.reallocation_calls <= before.reallocation_calls ||
         after.free_calls <= before.free_calls;
}
