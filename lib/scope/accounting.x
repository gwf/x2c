/*  accounting.x -- scope accounting */

/* The exit-time leak report enumerates named scopes only when
   accounting is on. */
static typedef struct ScopeName {
  ScopeRecord record, struct ScopeName *next;
} *ScopeName;

static ScopeName scope_names;

static pthread_mutex_t scope_metadata_mutex =
  (pthread_mutex_t) PTHREAD_MUTEX_INITIALIZER;

// statistics

static atomic_size_t scope_allocation_calls, scope_reallocation_calls;
static atomic_size_t scope_free_calls;
static atomic_size_t scope_requested_bytes, scope_largest_request;
static atomic_size_t scope_live_requested_bytes;
static atomic_size_t scope_peak_live_requested_bytes;

/** Returns the diagnostic name of `scope`, or NULL if it has none.
    The string belongs to the scope and stays valid until
    the scope is destroyed; do not free it. A scope from `Scope.new`, and one
    the runtime created implicitly for the first allocation into an empty
    slot, both have no name.
*/
const char *Scope.name(Scope scope) {
  _require_running();
  return scope ? ((ScopeRecord) scope).name : NULL;
}

/** Returns a snapshot of the allocator's counters.
    `live_allocations` and `live_scopes` are derived from the call counts, so
    read them before and after a routine to check that it leaves nothing
    behind. The snapshot also carries
    `allocation_calls`, `reallocation_calls`, `free_calls`,
    `scope_creations`, `scope_destructions`, `requested_bytes`,
    `largest_request`, `live_requested_bytes`, and
    `peak_live_requested_bytes`. Requested bytes are cumulative traffic;
    live requested bytes are the exact current managed payload total. Stats
    remain valid after shutdown. With accounting disabled, all fields are
    zero. Set `X2C_SCOPE_ACCOUNTING=1` before process startup to collect
    statistics and enable automatic exit-time leak reports.

    ```x2c
    ~int main(void) {
    size_t before = Scope.stats().live_allocations;
    Scope.open();
    char *scratch = xmalloc(128);
    scratch[0] = 0;
    Scope.close();
    printf("reclaimed = %d\n", Scope.stats().live_allocations == before);
    ~  return 0;
    ~}
    ```
*/
ScopeStats Scope.stats(void) {
  if (!scope_accounting) return (ScopeStats) {0};
  ScopeStats stats = {
    .reallocation_calls = atomic_load(&scope_reallocation_calls),
    .requested_bytes = atomic_load(&scope_requested_bytes),
    .largest_request = atomic_load(&scope_largest_request),
    .live_requested_bytes = atomic_load(&scope_live_requested_bytes),
    .peak_live_requested_bytes =
      atomic_load(&scope_peak_live_requested_bytes)
  };
  do {
    stats.allocation_calls = atomic_load(&scope_allocation_calls);
    stats.free_calls = atomic_load(&scope_free_calls);
  } while (stats.free_calls > stats.allocation_calls);
  do {
    stats.scope_creations = atomic_load(&scope_creations);
    stats.scope_destructions = atomic_load(&scope_destructions);
  } while (stats.scope_destructions > stats.scope_creations);
  stats.live_allocations = stats.allocation_calls - stats.free_calls;
  stats.live_scopes = stats.scope_creations - stats.scope_destructions;
  return stats;
}

static void _metadata_lock(void) {
  if (pthread_mutex_lock(&scope_metadata_mutex))
    _raw_fatal("could not lock metadata");
}

static void _metadata_unlock(void) {
  if (pthread_mutex_unlock(&scope_metadata_mutex))
    _raw_fatal("could not unlock metadata");
}

/* Return native allocation failure to the constructor, which frees its
   control record before raising without relying on Error cleanup. */
module char *_copy_name(ScopeRecord record, const char *name) {
  size_t bytes = strlen(name) + 1;
  char *copy = malloc(bytes);
  if (!copy) return NULL;
  memcpy(copy, name, bytes);
  if (!scope_accounting) return copy;
  ScopeName node = malloc(sizeof(struct ScopeName));
  if (!node) {
    free(copy);
    return NULL;
  }
  atomic_fetch_add(&raw_alloc_count, 2);
  node.record = record;
  _metadata_lock();
  node.next = scope_names;
  scope_names = node;
  _metadata_unlock();
  return copy;
}

module void _free_name(ScopeRecord record) {
  if (scope_accounting) {
    _metadata_lock();
    ScopeName *link = &scope_names;
    while ((*link).record != record) link = &(*link).next;
    ScopeName node = *link;
    *link = node.next;
    _metadata_unlock();
    _raw_free(node);
  }
  _raw_free(record.name);
}

module void _record_allocation(size_t size) {
  if (!scope_accounting) return;
  atomic_fetch_add(&scope_allocation_calls, 1);
  _record_request(size);
  _record_live_add(size);
}

module void _record_resize(size_t old_size, size_t size) {
  if (!scope_accounting) return;
  atomic_fetch_add(&scope_reallocation_calls, 1);
  _record_request(size);
  if (size >= old_size) _record_live_add(size - old_size);
  else _record_live_remove(old_size - size);
}

module void _record_free(size_t size) {
  if (!scope_accounting) return;
  atomic_fetch_add(&scope_free_calls, 1);
  _record_live_remove(size);
}

module void _record_arena_release(size_t count, size_t bytes) {
  if (!scope_accounting) return;
  atomic_fetch_add(&scope_free_calls, count);
  if (bytes) _record_live_remove(bytes);
}

static void _record_request(size_t size) {
  atomic_fetch_add_explicit(
    &scope_requested_bytes, size, memory_order_relaxed);
  size_t largest = atomic_load(&scope_largest_request);
  while (size > largest && !atomic_compare_exchange_weak(
    &scope_largest_request, &largest, size)) {}
}

static void _record_live_add(size_t size) {
  size_t live = atomic_fetch_add_explicit(
    &scope_live_requested_bytes, size, memory_order_relaxed) + size;
  size_t peak = atomic_load(&scope_peak_live_requested_bytes);
  while (live > peak && !atomic_compare_exchange_weak(
    &scope_peak_live_requested_bytes, &peak, live)) {}
}

static void _record_live_remove(size_t size) {
  atomic_fetch_sub_explicit(
    &scope_live_requested_bytes, size, memory_order_relaxed);
}

module void _report_leaks(void) {
  if (!scope_accounting) return;
  ScopeStats stats = Scope.stats();
  if (!stats.live_scopes && !stats.live_allocations &&
      atomic_load(&raw_alloc_count) == atomic_load(&raw_free_count))
    return;
  fprintf(stderr, "Scope leak detected:\n");
  fprintf(stderr, "\tlive_scopes: %zu\n", stats.live_scopes);
  fprintf(stderr, "\tlive_allocations: %zu\n", stats.live_allocations);
  for (ScopeName node = scope_names; node; node = node.next)
    fprintf(
      stderr, "\tscope \"%s\": %zu allocations\n", node.record.name,
      _allocation_count(&node.record.scope));
  size_t raw_allocs = atomic_load(&raw_alloc_count);
  size_t raw_frees = atomic_load(&raw_free_count);
  if (raw_allocs != raw_frees)
    fprintf(
      stderr, "\tlive_backing_allocations: %zu\n", raw_allocs - raw_frees);
}

static size_t _allocation_count(Scope s) {
  if (!s) return 0;
  ScopeArena arena = ((ScopeRecord) s).arena;
  size_t count = arena ? arena.live_allocs : 0;
  for (ScopeAlloc alloc = s.first; alloc; alloc = alloc.next) count++;
  return count;
}

module void _free_name_registry(void) {
  while (scope_names) {
    ScopeName next = scope_names.next;
    _raw_free(scope_names.record.name);
    _raw_free(scope_names);
    scope_names = next;
  }
}
