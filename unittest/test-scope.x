/*  test-scope.x -- unit tests for scope allocator */

#include "test-support.x"
#include <pthread.h>
#include <stdatomic.h>
#include <stdint.h>
#include <stdio.h>
#include <signal.h>
#include <string.h>
#include <sys/wait.h>
#include <unistd.h>

// Flush first so the child cannot write the parent's buffered output again.
static int _scope_rejected(void (*action)(void)) {
  fflush(NULL);
  pid_t pid = fork();
  if (pid < 0) return 0;
  if (pid == 0) {
    freopen("/dev/null", "w", stderr);
    action();
    _exit(0);
  }
  int status = 0;
  if (waitpid(pid, &status, 0) != pid) return 0;
  return WIFSIGNALED(status) && WTERMSIG(status) == SIGABRT;
}

static void _destroy_active_root(void) {
  Scope.open();
  Scope.destroy(*Scope.top());
}

static void _destroy_active_pushed(void) {
  Scope slot = Scope.new();
  Scope.push(&slot);
  slot.destroy();
}

static void _destroy_outer_stack_slot(void) {
  Scope outer = Scope.new(), inner = Scope.new();
  Scope.push(&outer);
  Scope.push(&inner);
  outer.destroy();
}

static void _release_without_retain(void) {
  Scope.close();
}

static void _release_wrong_slot(void) {
  Scope.open();
  Scope slot = NULL;
  Scope.push(&slot);
  Scope.close();
}

static void _malloc_overflow(void) {
  xmalloc(SIZE_MAX);
}

static void _calloc_overflow(void) {
  xcalloc(SIZE_MAX, 2);
}

static void _realloc_overflow(void) {
  void *allocation = xmalloc(8);
  xrealloc(allocation, SIZE_MAX);
}

static void fill(char *dst, const char *src) {
  strcpy(dst, src);
}

static void scope_alloc_release(void) {
  Scope.open();
  char *buf = xmalloc(8);
  EXPECT_NOT_NULL(buf);
  if (buf) {
    fill(buf, "x2c");
    EXPECT_STR_EQ(buf, "x2c");
  }
  Scope.close();
}

static void scope_push_pop_destroy(void) {
  Scope.open();
  Scope outer = Scope.new(), inner = Scope.new(), *initial = Scope.top();
  Scope.push(&outer);
  char *outer_mem = xmalloc(6);
  fill(outer_mem, "outer");
  Scope.push(&inner);
  xmalloc(6);

  EXPECT_TRUE(Scope.top() == &inner);
  EXPECT_STR_EQ(outer_mem, "outer");
  Scope.pop();
  EXPECT_TRUE(Scope.top() == &outer);
  inner.destroy();
  EXPECT_STR_EQ(outer_mem, "outer");
  Scope.pop();
  EXPECT_TRUE(Scope.top() == initial);
  outer.destroy();
  Scope.close();
}

static void scope_realloc_grows_and_shrinks(void) {
  Scope.open();
  char *buf = xmalloc(8);
  fill(buf, "1234");
  char *bigger = xrealloc(buf, 32);
  EXPECT_NOT_NULL(bigger);
  if (bigger) EXPECT_STR_EQ(bigger, "1234");
  char *smaller = xrealloc(bigger, 6);
  EXPECT_NOT_NULL(smaller);
  if (smaller) {
    smaller[4] = '\0';
    EXPECT_STR_EQ(smaller, "1234");
    EXPECT_NULL(xrealloc(smaller, 0));
  }
  Scope.close();
}

static void scope_free_unlinks_any_position(void) {
  Scope.open();
  char *tail = xmemdup("tail", 5);
  char *middle = xmemdup("middle", 7);
  char *head = xmemdup("head", 5);

  xfree(head);
  EXPECT_STR_EQ(middle, "middle");
  EXPECT_STR_EQ(tail, "tail");
  xfree(tail);
  EXPECT_STR_EQ(middle, "middle");
  xfree(middle);
  xfree(NULL);
  Scope.close();
}

static void scope_realloc_updates_any_position(void) {
  Scope.open();
  char *tail = xmemdup("tail", 5);
  char *middle = xmemdup("middle", 7);
  char *head = xmemdup("head", 5);

  middle = xrealloc(middle, 64);
  EXPECT_NOT_NULL(middle);
  if (middle) EXPECT_STR_EQ(middle, "middle");
  head = xrealloc(head, 64);
  EXPECT_NOT_NULL(head);
  if (head) EXPECT_STR_EQ(head, "head");
  EXPECT_STR_EQ(tail, "tail");
  Scope.close();
}

static void scope_name_lifetime_and_registry_removal(void) {
  Scope first = Scope.new_named("first"), unnamed = Scope.new();
  Scope middle = Scope.new_named("middle"), last = Scope.new_named("last");
  EXPECT_NULL(Scope.name(NULL));
  EXPECT_NULL(unnamed.name());
  EXPECT_STR_EQ(first.name(), "first");
  const char *last_name = last.name();
  middle.destroy();
  unnamed.destroy();
  EXPECT_TRUE(last.name() == last_name);
  EXPECT_STR_EQ(first.name(), "first");
  first.destroy();
  EXPECT_STR_EQ(last.name(), "last");
  last.destroy();
  Scope null_name = Scope.new_named(NULL);
  EXPECT_NULL(null_name.name());
  null_name.destroy();
}

typedef struct ScopeChurn {
  Scope shared;
  int index;
  atomic_int failed;
} ScopeChurn;

/* Creates and destroys named and unnamed Scopes while other threads change
   the name registry, reading a name that the main thread registered. */
static void *_scope_churn(void *data) {
  ScopeChurn *churn = data;
  char name[32];
  snprintf(name, sizeof(name), "churn-%d", churn.index);
  for (int i = 0; i < 2000; i++) {
    Scope named = Scope.new_named(name), unnamed = Scope.new();
    const char *seen = named.name();
    if (!seen || strcmp(seen, name) || unnamed.name() ||
        strcmp(churn.shared.name(), "shared"))
      atomic_store(&churn.failed, 1);
    unnamed.destroy();
    named.destroy();
  }
  x2c_thread_state_release();
  return NULL;
}

static void scope_threads_create_and_destroy_named_scopes(void) {
  Scope shared = Scope.new_named("shared");
  ScopeChurn churns[4] = {0};
  pthread_t threads[4];
  int launched = 0;
  for (int i = 0; i < 4; i++) {
    churns[i].shared = shared;
    churns[i].index = i;
    int error = pthread_create(&threads[i], NULL, _scope_churn, &churns[i]);
    EXPECT_INT_EQ(error, 0);
    if (error) break;
    launched++;
  }
  for (int i = 0; i < launched; i++) {
    EXPECT_INT_EQ(pthread_join(threads[i], NULL), 0);
    EXPECT_FALSE(atomic_load(&churns[i].failed));
  }
  EXPECT_STR_EQ(shared.name(), "shared");
  shared.destroy();
}

static void scope_named_direct_allocation(void) {
  ScopeStats before = Scope.stats();
  Scope *active = Scope.top();
  char name[] = "named-test";
  Scope named = Scope.new_named(name);
  name[0] = 'x';
  char *copy = Scope.memdup_in(&named, "copy", 5);
  int *zeroes = Scope.calloc_in(&named, 4, sizeof(int));

  EXPECT_TRUE(Scope.top() == active);
  EXPECT_STR_EQ(named.name(), "named-test");
  EXPECT_STR_EQ(copy, "copy");
  EXPECT_NOT_NULL(zeroes);
  if (zeroes) for (int i = 0; i < 4; i++) EXPECT_INT_EQ(zeroes[i], 0);

  ScopeStats during = Scope.stats();
  if (Scope.accounting_enabled()) {
    EXPECT_INT_EQ(during.allocation_calls, before.allocation_calls + 2);
    EXPECT_INT_EQ(during.live_scopes, before.live_scopes + 1);
    EXPECT_INT_EQ(during.live_allocations, before.live_allocations + 2);
    EXPECT_INT_EQ(
      during.live_requested_bytes, before.live_requested_bytes + 21);
    EXPECT_INT_EQ(during.requested_bytes, before.requested_bytes + 21);
  }
  named.destroy();
  ScopeStats after = Scope.stats();
  if (Scope.accounting_enabled()) {
    EXPECT_INT_EQ(after.free_calls, before.free_calls + 2);
    EXPECT_INT_EQ(after.scope_creations, before.scope_creations + 1);
    EXPECT_INT_EQ(after.scope_destructions, before.scope_destructions + 1);
  }
  EXPECT_INT_EQ(after.live_scopes, before.live_scopes);
  EXPECT_INT_EQ(after.live_allocations, before.live_allocations);
  EXPECT_INT_EQ(after.live_requested_bytes, before.live_requested_bytes);
}

static void scope_allocator_edge_behavior(void) {
  ScopeStats before = Scope.stats();
  Scope.open();
  void *zero = xmalloc(0);
  void *zeroed = xcalloc(0, sizeof(int));
  void *from_null = xrealloc(NULL, 8);

  EXPECT_NOT_NULL(zero);
  EXPECT_NOT_NULL(zeroed);
  EXPECT_NOT_NULL(from_null);
  EXPECT_NULL(xmemdup(NULL, 4));
  EXPECT_NULL(xmemdup("x", 0));
  if (Scope.accounting_enabled())
    EXPECT_INT_EQ(
      Scope.stats().live_requested_bytes, before.live_requested_bytes + 8);
  EXPECT_NULL(xrealloc(from_null, 0));
  xfree(zero);
  xfree(zeroed);
  Scope.close();
  EXPECT_INT_EQ(
    Scope.stats().live_requested_bytes, before.live_requested_bytes);
}

static void scope_c_allocation_aliases(void) {
  EXPECT_TRUE(xmalloc == Scope.malloc);
  EXPECT_TRUE(xcalloc == Scope.calloc);
  EXPECT_TRUE(xrealloc == Scope.realloc);
  EXPECT_TRUE(xfree == Scope.free);
  EXPECT_TRUE(xmemdup == Scope.memdup);

  ScopeStats before = Scope.stats();
  Scope.open();
  char *outer = xmemdup("outer", 6);
  Scope owner = Scope.owner(outer), pushed = NULL;
  Scope.push(&pushed);
  char *buffer = xmalloc(8);
  fill(buffer, "copy");
  int *zeroes = xcalloc(3, sizeof(int));
  EXPECT_TRUE(Scope.owner(buffer) == pushed);
  EXPECT_TRUE(Scope.owner(zeroes) == pushed);
  for (int i = 0; i < 3; i++) EXPECT_INT_EQ(zeroes[i], 0);

  Scope pushed_owner = pushed;
  Scope.open();
  char *inner = xmemdup(buffer, 5);
  EXPECT_TRUE(Scope.owner(inner) == *Scope.top());
  EXPECT_TRUE(Scope.owner(inner) != pushed_owner);
  outer = xrealloc(outer, 64);
  EXPECT_TRUE(Scope.owner(outer) == owner);
  EXPECT_STR_EQ(outer, "outer");
  EXPECT_STR_EQ(inner, "copy");
  xfree(buffer);
  Scope.close();
  Scope.pop();
  pushed.destroy();
  EXPECT_STR_EQ(outer, "outer");
  Scope.close();
  EXPECT_INT_EQ(Scope.stats().live_allocations, before.live_allocations);
  EXPECT_INT_EQ(
    Scope.stats().live_requested_bytes, before.live_requested_bytes);
}

static void scope_c_allocation_alias_edges(void) {
  ScopeStats before = Scope.stats();
  Scope.open();
  void *zero = xmalloc(0), *zeroed = xcalloc(0, sizeof(int));
  void *empty = xcalloc(3, 0), *from_null = xrealloc(NULL, 0);
  EXPECT_NOT_NULL(zero);
  EXPECT_NOT_NULL(zeroed);
  EXPECT_NOT_NULL(empty);
  EXPECT_NOT_NULL(from_null);
  EXPECT_TRUE(zero != zeroed && zero != empty && zero != from_null);
  EXPECT_NULL(xmemdup(NULL, 4));
  EXPECT_NULL(xmemdup("x", 0));
  EXPECT_NULL(xrealloc(from_null, 0));
  char *buffer = xrealloc(NULL, 8);
  fill(buffer, "grow");
  buffer = xrealloc(buffer, 32);
  EXPECT_STR_EQ(buffer, "grow");
  buffer = xrealloc(buffer, 5);
  EXPECT_STR_EQ(buffer, "grow");
  xfree(buffer);
  xfree(zero);
  xfree(zeroed);
  xfree(empty);
  xfree(NULL);
  Scope.close();
  EXPECT_INT_EQ(Scope.stats().live_allocations, before.live_allocations);
}

static void scope_size_limits_are_terminal(void) {
  EXPECT_TRUE(_scope_rejected(_malloc_overflow));
  EXPECT_TRUE(_scope_rejected(_calloc_overflow));
  EXPECT_TRUE(_scope_rejected(_realloc_overflow));
}

static void scope_nested_stats_restore(void) {
  ScopeStats before = Scope.stats();
  Scope.open();
  Scope.open();
  xmalloc(16);
  ScopeStats nested = Scope.stats();
  if (Scope.accounting_enabled()) {
    EXPECT_INT_EQ(nested.live_scopes, before.live_scopes + 2);
    EXPECT_INT_EQ(nested.live_allocations, before.live_allocations + 1);
    EXPECT_INT_EQ(
      nested.live_requested_bytes, before.live_requested_bytes + 16);
  }
  Scope.close();
  Scope.close();
  ScopeStats after = Scope.stats();
  EXPECT_INT_EQ(after.live_scopes, before.live_scopes);
  EXPECT_INT_EQ(after.live_allocations, before.live_allocations);
  EXPECT_INT_EQ(after.live_requested_bytes, before.live_requested_bytes);
}

static void scope_release_requires_matching_retain(void) {
  EXPECT_TRUE(_scope_rejected(_release_without_retain));
  EXPECT_TRUE(_scope_rejected(_release_wrong_slot));
  Scope *before = Scope.top();
  Scope.open();
  Scope.close();
  EXPECT_PTR_EQ(Scope.top(), before);
}

static void scope_stack_grows_and_restores(void) {
  Scope slots[20] = { NULL }, *before = Scope.top();
  for (int i = 0; i < 20; i++) {
    Scope.push(&slots[i]);
    xmalloc(1);
  }
  EXPECT_TRUE(Scope.top() == &slots[19]);
  for (int i = 19; i >= 0; i--) {
    Scope.pop();
    Scope.destroy(slots[i]);
  }
  EXPECT_TRUE(Scope.top() == before);
}

static void scope_execution_regions_share_borrowed_base(void) {
  Scope.open();
  Scope *caller_slot = Scope.top(), borrowed = *caller_slot;
  void *first = x2c_scope_execution_new(borrowed);
  void *second = x2c_scope_execution_new(borrowed);

  x2c_scope_execution_swap(first);
  Scope *first_slot = Scope.top();
  EXPECT_TRUE(first_slot != caller_slot);
  EXPECT_PTR_EQ(*first_slot, borrowed);
  Scope.open();
  Scope first_region = *first_slot;
  char *first_value = xmalloc(8);
  fill(first_value, "first");
  x2c_scope_execution_swap(first);
  EXPECT_PTR_EQ(Scope.top(), caller_slot);

  x2c_scope_execution_swap(second);
  Scope *second_slot = Scope.top();
  EXPECT_TRUE(second_slot != first_slot);
  EXPECT_TRUE(second_slot != caller_slot);
  Scope.open();
  EXPECT_PTR_EQ((*second_slot).down, borrowed);
  EXPECT_PTR_EQ(*first_slot, first_region);
  char *caller_value = Scope.malloc_in(caller_slot, 8);
  fill(caller_value, "caller");
  EXPECT_PTR_EQ(Scope.owner(caller_value), borrowed);
  x2c_scope_execution_swap(second);

  x2c_scope_execution_swap(first);
  EXPECT_PTR_EQ(Scope.top(), first_slot);
  EXPECT_PTR_EQ(*first_slot, first_region);
  EXPECT_STR_EQ(first_value, "first");
  Scope.close();
  EXPECT_PTR_EQ(*first_slot, borrowed);
  x2c_scope_execution_swap(first);

  x2c_scope_execution_swap(second);
  EXPECT_PTR_EQ(Scope.top(), second_slot);
  Scope.close();
  EXPECT_PTR_EQ(*second_slot, borrowed);
  x2c_scope_execution_swap(second);
  x2c_scope_execution_free(first);
  x2c_scope_execution_free(second);
  EXPECT_PTR_EQ(Scope.top(), caller_slot);
  EXPECT_STR_EQ(caller_value, "caller");
  Scope.close();
}

static void scope_execution_grown_records_survive_exchange(void) {
  Scope.open();
  Scope *caller_slot = Scope.top(), slots[24] = { NULL };
  void *execution = x2c_scope_execution_new(*caller_slot);
  x2c_scope_execution_swap(execution);
  Scope *base_slot = Scope.top();
  for (int i = 0; i < 24; i++) {
    Scope.push(&slots[i]);
    Scope.open();
    xmalloc(i + 1);
  }
  x2c_scope_execution_swap(execution);
  EXPECT_PTR_EQ(Scope.top(), caller_slot);
  Scope.open();
  Scope.close();
  x2c_scope_execution_swap(execution);
  EXPECT_PTR_EQ(Scope.top(), &slots[23]);
  for (int i = 23; i >= 0; i--) {
    EXPECT_PTR_EQ(Scope.top(), &slots[i]);
    Scope.close();
    EXPECT_NULL(slots[i]);
    Scope.pop();
  }
  EXPECT_PTR_EQ(Scope.top(), base_slot);
  EXPECT_PTR_EQ(*base_slot, *caller_slot);
  x2c_scope_execution_swap(execution);
  x2c_scope_execution_free(execution);
  Scope.close();
}

static void _move_without_slot(void) {
  Scope.open();
  void *ptr = xmalloc(4);
  Scope.move(ptr, NULL);
}

static void scope_move_between_scopes(void) {
  ScopeStats before = Scope.stats();
  Scope from = Scope.new_named("move-from"), to = Scope.new_named("move-to");
  char *a = Scope.malloc_in(&from, 16);
  char *b = Scope.malloc_in(&from, 16);
  char *c = Scope.malloc_in(&from, 16);
  fill(a, "alpha");
  fill(b, "beta");
  fill(c, "gamma");
  Scope.move(b, &to);  // middle of the source list
  Scope.move(c, &to);  // head of the source list
  from.destroy();
  EXPECT_STR_EQ(b, "beta");
  EXPECT_STR_EQ(c, "gamma");
  to.destroy();
  ScopeStats after = Scope.stats();
  EXPECT_INT_EQ(after.live_allocations, before.live_allocations);
  EXPECT_INT_EQ(after.live_scopes, before.live_scopes);
  if (Scope.accounting_enabled()) {
    EXPECT_INT_EQ(after.allocation_calls, before.allocation_calls + 3);
    EXPECT_INT_EQ(after.free_calls, before.free_calls + 3);
  }
  EXPECT_TRUE(_scope_rejected(_move_without_slot));
}

static void scope_move_materializes_and_self_moves(void) {
  ScopeStats before = Scope.stats();
  Scope.move(NULL, NULL);  // NULL pointer is a no-op even without a slot
  Scope slot = NULL;
  Scope.open();
  char *a = xmalloc(8);
  fill(a, "kept");
  Scope.move(a, &slot);  // materializes the destination scope
  Scope.close();
  EXPECT_NOT_NULL(slot);
  EXPECT_STR_EQ(a, "kept");
  Scope.move(a, &slot);  // self-move while at the head
  char *b = Scope.malloc_in(&slot, 8);
  fill(b, "second");
  Scope.move(a, &slot);  // self-move while not at the head
  EXPECT_STR_EQ(a, "kept");
  EXPECT_STR_EQ(b, "second");
  slot.destroy();
  ScopeStats after = Scope.stats();
  EXPECT_INT_EQ(after.live_allocations, before.live_allocations);
  EXPECT_INT_EQ(after.live_scopes, before.live_scopes);
}

static void scope_destroy_detached_contract(void) {
  ScopeStats before = Scope.stats();
  Scope.destroy(NULL);
  ScopeStats after_null = Scope.stats();
  EXPECT_INT_EQ(after_null.scope_destructions, before.scope_destructions);

  Scope slot = NULL;
  Scope.push(&slot);
  Scope.open();
  xmalloc(4);
  Scope.open();
  xmalloc(8);
  Scope.pop();
  slot.destroy();

  ScopeStats after = Scope.stats();
  EXPECT_INT_EQ(after.live_scopes, before.live_scopes);
  EXPECT_INT_EQ(after.live_allocations, before.live_allocations);
  if (Scope.accounting_enabled()) {
    EXPECT_INT_EQ(after.scope_creations, before.scope_creations + 2);
    EXPECT_INT_EQ(after.scope_destructions, before.scope_destructions + 2);
    EXPECT_INT_EQ(after.free_calls, before.free_calls + 2);
  }

  EXPECT_TRUE(_scope_rejected(_destroy_active_root));
  EXPECT_TRUE(_scope_rejected(_destroy_active_pushed));
  EXPECT_TRUE(_scope_rejected(_destroy_outer_stack_slot));
}

static int drop_count;
static size_t drop_live_bytes;
static void *drop_order[4];

static void _count_drop(void *ptr) {
  drop_live_bytes = Scope.stats().live_requested_bytes;
  drop_order[drop_count < 4 ? drop_count : 3] = ptr;
  drop_count++;
}

static void scope_splice_preserves_owners_and_finalizers(void) {
  ScopeStats before = Scope.stats();
  Scope target = Scope.new(), source = Scope.new();
  drop_count = 0;
  char *a = Scope.malloc_finalized_in(&target, 8, _count_drop);
  char *b = Scope.malloc_finalized_in(&target, 8, _count_drop);
  char *c = Scope.malloc_finalized_in(&target, 8, _count_drop);
  char *d = Scope.malloc_finalized_in(&source, 8, _count_drop);
  strcpy(d, "moved");
  ScopeStats allocated = Scope.stats();
  Scope.move_before(d, c);
  Scope.move_before(a, b);
  Scope.move_before(c, a);
  Scope.move_before(d, b);
  EXPECT_PTR_EQ(Scope.owner(a), target);
  EXPECT_PTR_EQ(Scope.owner(b), target);
  EXPECT_PTR_EQ(Scope.owner(c), target);
  EXPECT_PTR_EQ(Scope.owner(d), target);
  EXPECT_INT_EQ(Scope.stats().allocation_calls, allocated.allocation_calls);
  EXPECT_INT_EQ(Scope.stats().scope_creations, allocated.scope_creations);
  source.destroy();
  EXPECT_INT_EQ(drop_count, 0);
  EXPECT_STR_EQ(d, "moved");
  target.destroy();
  EXPECT_INT_EQ(drop_count, 4);
  EXPECT_PTR_EQ(drop_order[0], c);
  EXPECT_PTR_EQ(drop_order[1], a);
  EXPECT_PTR_EQ(drop_order[2], d);
  EXPECT_PTR_EQ(drop_order[3], b);
  EXPECT_INT_EQ(Scope.stats().live_allocations, before.live_allocations);
  EXPECT_INT_EQ(Scope.stats().live_scopes, before.live_scopes);
}

static Scope dying_scope;

static void _scratch_drop(void *ptr) {
  (void) ptr;
  Scope.malloc_in(&dying_scope, 8);
  drop_count++;
}

static void _finalize_without_drop(void) {
  Scope.open();
  Scope.malloc_finalized(8, NULL);
}

static void scope_finalizer_runs_once(void) {
  ScopeStats before = Scope.stats();
  drop_count = 0;
  Scope.open();
  char *a = Scope.malloc_finalized(16, _count_drop);
  fill(a, "finalized");
  EXPECT_INT_EQ(drop_count, 0);
  Scope.close();
  EXPECT_INT_EQ(drop_count, 1);
  EXPECT_TRUE(drop_order[0] == a);
  EXPECT_INT_EQ(drop_live_bytes, before.live_requested_bytes);

  drop_count = 0;
  Scope.open();
  char *b = Scope.malloc_finalized(16, _count_drop);
  char *c = Scope.malloc_finalized(16, _count_drop);
  xfree(b);
  EXPECT_INT_EQ(drop_count, 1);
  EXPECT_TRUE(xrealloc(c, 0) == NULL);
  EXPECT_INT_EQ(drop_count, 2);
  Scope.close();
  EXPECT_INT_EQ(drop_count, 2);

  ScopeStats after = Scope.stats();
  EXPECT_INT_EQ(after.live_allocations, before.live_allocations);
  EXPECT_INT_EQ(after.live_requested_bytes, before.live_requested_bytes);
  if (Scope.accounting_enabled())
    EXPECT_INT_EQ(after.free_calls, before.free_calls + 3);
  EXPECT_TRUE(_scope_rejected(_finalize_without_drop));
}

static void scope_finalizer_order_and_move(void) {
  ScopeStats before = Scope.stats();
  drop_count = 0;
  Scope from = Scope.new_named("finalize-from"), to = NULL;
  char *a = Scope.malloc_finalized_in(&from, 8, _count_drop);
  char *plain = Scope.malloc_in(&from, 8);
  char *b = Scope.malloc_finalized_in(&from, 8, _count_drop);
  char *c = Scope.malloc_finalized_in(&from, 8, _count_drop);
  fill(plain, "plain");
  Scope.move(b, &to);  // middle of the source list
  Scope.move(c, &to);  // head of the source list
  Scope.move(c, &to);  // self-move keeps the finalizer
  EXPECT_PTR_EQ(Scope.owner(a), from);
  EXPECT_PTR_EQ(Scope.owner(plain), from);
  EXPECT_PTR_EQ(Scope.owner(b), to);
  EXPECT_PTR_EQ(Scope.owner(c), to);
  if (Scope.accounting_enabled())
    EXPECT_INT_EQ(
      Scope.stats().live_requested_bytes, before.live_requested_bytes + 32);
  from.destroy();
  EXPECT_INT_EQ(drop_count, 1);
  EXPECT_TRUE(drop_order[0] == a);
  to.destroy();
  EXPECT_INT_EQ(drop_count, 3);
  EXPECT_TRUE(drop_order[1] == c);  // most recent block first
  EXPECT_TRUE(drop_order[2] == b);
  ScopeStats after = Scope.stats();
  EXPECT_INT_EQ(after.live_allocations, before.live_allocations);
  EXPECT_INT_EQ(after.live_requested_bytes, before.live_requested_bytes);
  EXPECT_INT_EQ(after.live_scopes, before.live_scopes);
}

static void scope_finalizer_realloc_and_scratch(void) {
  ScopeStats before = Scope.stats();
  drop_count = 0;
  Scope.open();
  xmalloc(8);
  char *a = Scope.malloc_finalized(8, _count_drop);
  xmalloc(8);
  fill(a, "grow");
  a = xrealloc(a, 4096);
  if (Scope.accounting_enabled())
    EXPECT_INT_EQ(
      Scope.stats().live_requested_bytes,
      before.live_requested_bytes + 8 + 4096 + 8);
  EXPECT_STR_EQ(a, "grow");
  EXPECT_PTR_EQ(Scope.owner(a), *Scope.top());
  a = xrealloc(a, 8);
  if (Scope.accounting_enabled())
    EXPECT_INT_EQ(
      Scope.stats().live_requested_bytes,
      before.live_requested_bytes + 24);
  EXPECT_STR_EQ(a, "grow");
  Scope.close();
  EXPECT_INT_EQ(drop_count, 1);
  EXPECT_TRUE(drop_order[0] == a);

  dying_scope = Scope.new_named("finalize-scratch");
  Scope.malloc_finalized_in(&dying_scope, 8, _scratch_drop);
  dying_scope.destroy();
  dying_scope = NULL;
  EXPECT_INT_EQ(drop_count, 2);
  ScopeStats after = Scope.stats();
  EXPECT_INT_EQ(after.live_allocations, before.live_allocations);
  EXPECT_INT_EQ(after.live_requested_bytes, before.live_requested_bytes);
  EXPECT_INT_EQ(after.live_scopes, before.live_scopes);
  if (Scope.accounting_enabled()) {
    EXPECT_INT_EQ(after.reallocation_calls, before.reallocation_calls + 2);
    EXPECT_TRUE(
      after.peak_live_requested_bytes >= before.live_requested_bytes + 4112);
  }
}

static const char *arena_live_probe;
static int arena_live_seen;

static void _arena_scratch_drop(void *ptr) {
  if (arena_live_probe && !strcmp(arena_live_probe, "live-arena"))
    arena_live_seen++;
  char *scratch = Scope.malloc_in(&dying_scope, 64);
  if (scratch) fill(scratch, "scratch");
  drop_order[drop_count < 4 ? drop_count : 3] = ptr;
  drop_count++;
}

static void scope_arena_alloc_calloc_memdup_and_zero(void) {
  ScopeStats before = Scope.stats();
  size_t align = _Alignof(max_align_t);
  Scope.open_arena();
  Scope active = *Scope.top();
  char *buf = xmalloc(24);
  int *zeroes = xcalloc(4, sizeof(int));
  char *copy = xmemdup("arena", 6);
  void *z1 = xmalloc(0), *z2 = xcalloc(0, 8), *z3 = xrealloc(NULL, 0);
  EXPECT_NOT_NULL(buf);
  EXPECT_NOT_NULL(zeroes);
  EXPECT_NOT_NULL(copy);
  EXPECT_NOT_NULL(z1);
  EXPECT_NOT_NULL(z2);
  EXPECT_NOT_NULL(z3);
  EXPECT_TRUE(z1 != z2 && z1 != z3 && z2 != z3);
  EXPECT_INT_EQ((uintptr_t) buf % align, 0);
  EXPECT_INT_EQ((uintptr_t) z1 % align, 0);
  EXPECT_INT_EQ((uintptr_t) z2 % align, 0);
  EXPECT_PTR_EQ(Scope.owner(buf), active);
  EXPECT_PTR_EQ(Scope.owner(zeroes), active);
  EXPECT_PTR_EQ(Scope.owner(copy), active);
  EXPECT_PTR_EQ(Scope.owner(z1), active);
  for (int i = 0; i < 4; i++) EXPECT_INT_EQ(zeroes[i], 0);
  EXPECT_STR_EQ(copy, "arena");
  EXPECT_NULL(xmemdup(NULL, 4));
  EXPECT_NULL(xmemdup("x", 0));
  if (Scope.accounting_enabled()) {
    ScopeStats during = Scope.stats();
    EXPECT_INT_EQ(during.live_allocations, before.live_allocations + 6);
    EXPECT_INT_EQ(
      during.live_requested_bytes, before.live_requested_bytes + 46);
  }
  Scope.close();

  Scope named = Scope.new_arena_named("arena-named");
  Scope unnamed = Scope.new_arena();
  EXPECT_STR_EQ(named.name(), "arena-named");
  EXPECT_NULL(unnamed.name());
  char *direct = Scope.memdup_in(&named, "direct", 7);
  EXPECT_STR_EQ(direct, "direct");
  EXPECT_PTR_EQ(Scope.owner(direct), named);
  unnamed.destroy();
  named.destroy();
  ScopeStats after = Scope.stats();
  EXPECT_INT_EQ(after.live_scopes, before.live_scopes);
  EXPECT_INT_EQ(after.live_allocations, before.live_allocations);
  EXPECT_INT_EQ(after.live_requested_bytes, before.live_requested_bytes);
}

static void scope_arena_geometric_growth_and_oversized(void) {
  ScopeStats before = Scope.stats();
  Scope.open_arena();
  Scope active = *Scope.top();
  unsigned char *blocks[200];
  for (int i = 0; i < 200; i++) {
    blocks[i] = xmalloc(1000);
    EXPECT_NOT_NULL(blocks[i]);
    memset(blocks[i], i & 0xff, 1000);
  }
  for (int i = 0; i < 200; i++) {
    EXPECT_PTR_EQ(Scope.owner(blocks[i]), active);
    EXPECT_INT_EQ(blocks[i][0], i & 0xff);
    EXPECT_INT_EQ(blocks[i][999], i & 0xff);
  }
  char *oversized = xmalloc(4097);
  memset(oversized, 'L', 4096);
  oversized[4096] = '\0';
  EXPECT_PTR_EQ(Scope.owner(oversized), active);
  Scope keep = Scope.new();
  Scope.move(oversized, &keep);
  Scope.close();
  EXPECT_PTR_EQ(Scope.owner(oversized), keep);
  EXPECT_INT_EQ(oversized[0], 'L');
  EXPECT_INT_EQ(oversized[4095], 'L');
  keep.destroy();

  Scope.open_arena();
  char *edge = xmalloc(4096);
  memset(edge, 'E', 4096);
  EXPECT_PTR_EQ(Scope.owner(edge), *Scope.top());
  EXPECT_INT_EQ(edge[4095], 'E');
  Scope.close();

  ScopeStats after = Scope.stats();
  EXPECT_INT_EQ(after.live_scopes, before.live_scopes);
  EXPECT_INT_EQ(after.live_allocations, before.live_allocations);
  EXPECT_INT_EQ(after.live_requested_bytes, before.live_requested_bytes);
}

static void scope_arena_finalizers_and_dying_scratch(void) {
  ScopeStats before = Scope.stats();
  drop_count = 0;
  arena_live_seen = 0;
  dying_scope = Scope.new_arena_named("arena-finalize");
  arena_live_probe = Scope.memdup_in(&dying_scope, "live-arena", 11);
  char *f1 = Scope.malloc_finalized_in(&dying_scope, 16, _arena_scratch_drop);
  char *f2 = Scope.malloc_finalized_in(&dying_scope, 16, _arena_scratch_drop);
  EXPECT_PTR_EQ(Scope.owner(f1), dying_scope);
  EXPECT_PTR_EQ(Scope.owner(f2), dying_scope);
  dying_scope.destroy();
  dying_scope = NULL;
  arena_live_probe = NULL;

  EXPECT_INT_EQ(drop_count, 2);
  EXPECT_INT_EQ(arena_live_seen, 2);
  EXPECT_PTR_EQ(drop_order[0], f2);
  EXPECT_PTR_EQ(drop_order[1], f1);
  ScopeStats after = Scope.stats();
  EXPECT_INT_EQ(after.live_scopes, before.live_scopes);
  EXPECT_INT_EQ(after.live_allocations, before.live_allocations);
  EXPECT_INT_EQ(after.live_requested_bytes, before.live_requested_bytes);
  if (Scope.accounting_enabled()) {
    EXPECT_INT_EQ(after.allocation_calls, before.allocation_calls + 5);
    EXPECT_INT_EQ(after.free_calls, before.free_calls + 5);
  }
}

static void scope_arena_free_and_realloc(void) {
  ScopeStats before = Scope.stats();
  Scope.open_arena();
  Scope active = *Scope.top();
  void *early = xmalloc(32), *zero = xmalloc(0);
  xfree(early);
  xfree(zero);
  if (Scope.accounting_enabled()) {
    ScopeStats freed = Scope.stats();
    EXPECT_INT_EQ(freed.live_allocations, before.live_allocations);
    EXPECT_INT_EQ(freed.live_requested_bytes, before.live_requested_bytes);
  }

  char *buf = xmalloc(64);
  uintptr_t addr = (uintptr_t) buf;
  fill(buf, "arena-grow");
  char *shrunk = xrealloc(buf, 16);
  EXPECT_INT_EQ((uintptr_t) shrunk, addr);
  EXPECT_STR_EQ(shrunk, "arena-grow");
  char *same = xrealloc(shrunk, 16);
  EXPECT_INT_EQ((uintptr_t) same, addr);
  char *grown = xrealloc(same, 256);
  EXPECT_PTR_EQ(Scope.owner(grown), active);
  EXPECT_STR_EQ(grown, "arena-grow");
  char *spilled = xrealloc(grown, 8192);
  EXPECT_PTR_EQ(Scope.owner(spilled), active);
  EXPECT_STR_EQ(spilled, "arena-grow");
  if (Scope.accounting_enabled()) {
    ScopeStats during = Scope.stats();
    EXPECT_INT_EQ(during.allocation_calls, before.allocation_calls + 3);
    EXPECT_INT_EQ(during.free_calls, before.free_calls + 2);
    EXPECT_INT_EQ(during.reallocation_calls, before.reallocation_calls + 4);
    EXPECT_INT_EQ(during.live_allocations, before.live_allocations + 1);
    EXPECT_INT_EQ(
      during.live_requested_bytes, before.live_requested_bytes + 8192);
  }

  void *drop_zero = xmalloc(24);
  EXPECT_NULL(xrealloc(drop_zero, 0));
  Scope.close();

  ScopeStats after = Scope.stats();
  EXPECT_INT_EQ(after.live_scopes, before.live_scopes);
  EXPECT_INT_EQ(after.live_allocations, before.live_allocations);
  EXPECT_INT_EQ(after.live_requested_bytes, before.live_requested_bytes);

  Scope.open_arena();
  void *overflow = xmalloc(16);
  int caught = 0;
  try (void) xrealloc(overflow, SIZE_MAX);
  catch %(size-limit *): caught++;
  EXPECT_INT_EQ(caught, 1);
  Scope.close();
}

static void scope_arena_move_and_move_before(void) {
  Scope arena = Scope.new_arena(), other = Scope.new(), empty = NULL;
  char *a = Scope.memdup_in(&arena, "stay", 5);
  char *b = Scope.memdup_in(&arena, "peer", 5);
  char *h = Scope.memdup_in(&other, "heap", 5);

  Scope.move(a, &arena);
  EXPECT_PTR_EQ(Scope.owner(a), arena);
  int bad_other = 0, bad_empty = 0, bad_before = 0;
  try Scope.move(a, &other);
  catch %(bad-state (operation "Scope.move")): bad_other++;
  try Scope.move(a, &empty);
  catch %(bad-state (operation "Scope.move")): bad_empty++;
  EXPECT_INT_EQ(bad_other, 1);
  EXPECT_INT_EQ(bad_empty, 1);
  EXPECT_NULL(empty);
  EXPECT_PTR_EQ(Scope.owner(a), arena);

  Scope.move_before(a, b);
  try Scope.move_before(a, h);
  catch %(bad-state (operation "Scope.move_before")): bad_before++;
  EXPECT_INT_EQ(bad_before, 1);
  Scope.move_before(h, a);
  EXPECT_PTR_EQ(Scope.owner(h), arena);
  other.destroy();
  EXPECT_STR_EQ(h, "heap");
  EXPECT_STR_EQ(a, "stay");
  arena.destroy();

  ScopeStats before = Scope.stats();
  Scope second = Scope.new_arena(), donor = Scope.new();
  char *x = Scope.memdup_in(&second, "one", 4);
  char *y = Scope.memdup_in(&donor, "two", 4);
  Scope.move(x, &second);
  Scope.move_before(y, x);
  donor.destroy();
  second.destroy();
  ScopeStats after = Scope.stats();
  EXPECT_INT_EQ(after.live_scopes, before.live_scopes);
  EXPECT_INT_EQ(after.live_allocations, before.live_allocations);
  EXPECT_INT_EQ(after.live_requested_bytes, before.live_requested_bytes);
}

static void scope_arena_block_move_preserves_large_backing(void) {
  Scope arena = auto Scope.new_arena(), destination = NULL;
  Block block = NULL;
  auto (&arena) block = Block.new(8192);
  void *backing = (unsigned char *) block.bytes - sizeof(Block);
  int rejected = 0;
  try block.move_to(&destination);
  catch %(bad-state (operation "Scope.move")): rejected++;
  EXPECT_INT_EQ(rejected, 1);
  EXPECT_NULL(destination);
  EXPECT_PTR_EQ(Scope.owner(block), arena);
  EXPECT_PTR_EQ(Scope.owner(backing), arena);
  block.free();
  destination.destroy();
}

static void scope_arena_buffer_move_checks_both_blocks(void) {
  Scope arena = auto Scope.new_arena(), destination = auto Scope.new();
  Buffer buffer = Buffer.new();
  buffer.move_to(&arena);
  Buffer donor = NULL;
  auto (&arena) donor = Buffer.new();
  /* Exchange two empty indent stacks owned by the same arena. */
  Block previous = buffer.indents;
  buffer.indents = donor.indents;
  donor.indents = previous;
  int rejected = 0;
  try buffer.move_to(&destination);
  catch %(bad-state (operation "Scope.move")): rejected++;
  EXPECT_INT_EQ(rejected, 1);
  EXPECT_PTR_EQ(Scope.owner(buffer), arena);
  EXPECT_PTR_EQ(Scope.owner(buffer.content), arena);
  EXPECT_PTR_EQ(Scope.owner(buffer.indents), arena);
  EXPECT_PTR_EQ(
    Scope.owner((unsigned char *) buffer.content.bytes - sizeof(Block)), arena);
  donor.free();
  buffer.free();
}

static void scope_arena_map_growth(void) {
  ScopeStats before = Scope.stats();
  Scope.open();
  Map outer = {};
  Scope.open_arena();
  Map table = {};
  for (int i = 0; i < 400; i++) {
    table[i] = i * 3 + 1;
    outer[i] = i * 5 + 2;
  }
  EXPECT_INT_EQ(table.len(), 400);
  for (int i = 0; i < 400; i++) EXPECT_INT_EQ(table[i].int(), i * 3 + 1);
  Scope.close();
  EXPECT_INT_EQ(outer.len(), 400);
  for (int i = 0; i < 400; i++) EXPECT_INT_EQ(outer[i].int(), i * 5 + 2);
  Scope.close();
  ScopeStats after = Scope.stats();
  EXPECT_INT_EQ(after.live_scopes, before.live_scopes);
  EXPECT_INT_EQ(after.live_allocations, before.live_allocations);
  EXPECT_INT_EQ(after.live_requested_bytes, before.live_requested_bytes);
}

class ArenaPayload {
  int value;
  struct ArenaPayload *child;
} *;

static void ArenaPayload.init(
  ArenaPayload node, int value, ArenaPayload child) {
  node.value = value;
  node.child = child;
}

static void scope_arena_transfer_and_channel_send_owned(void) {
  ScopeStats before = Scope.stats();
  Scope parent = Scope.new(), child = Scope.new_arena();
  char *text = Scope.memdup_in(&child, "adopted", 8);
  child.transfer(parent);
  EXPECT_PTR_EQ(child.parent(), parent);
  EXPECT_TRUE(parent.contains(child));
  EXPECT_STR_EQ(text, "adopted");
  parent.destroy();
  ScopeStats after_transfer = Scope.stats();
  EXPECT_INT_EQ(after_transfer.live_scopes, before.live_scopes);
  EXPECT_INT_EQ(after_transfer.live_allocations, before.live_allocations);
  EXPECT_INT_EQ(
    after_transfer.live_requested_bytes, before.live_requested_bytes);

  Channel channel = Channel.new(1);
  for (int pass = 0; pass < 2; pass++) {
    ScopeStats pass_before = Scope.stats();
    Scope owner = Scope.new_arena();
    Scope.push(&owner);
    ArenaPayload leaf = ArenaPayload.new(7, NULL);
    ArenaPayload root = ArenaPayload.new(42, leaf);
    Scope.pop();
    channel.send_owned(root);
    ArenaPayload received = channel.receive();
    EXPECT_INT_EQ(received.value, 42);
    EXPECT_NOT_NULL(received.child);
    EXPECT_INT_EQ(received.child.value, 7);
    EXPECT_PTR_EQ(Scope.owner(received), owner);
    EXPECT_PTR_EQ(Scope.owner(received.child), owner);
    Scope.owner(received).destroy();
    if (pass == 1) {
      ScopeStats pass_after = Scope.stats();
      EXPECT_INT_EQ(pass_after.live_scopes, pass_before.live_scopes);
      EXPECT_INT_EQ(pass_after.live_allocations, pass_before.live_allocations);
      EXPECT_INT_EQ(
        pass_after.live_requested_bytes, pass_before.live_requested_bytes);
    }
  }
  channel.free();
}

#include "test-macros.x"

void scope_suite(void) {
  $test.run(scope_name_lifetime_and_registry_removal);
  $test.run(scope_threads_create_and_destroy_named_scopes);
  $test.run(scope_splice_preserves_owners_and_finalizers);
  $test.run(scope_alloc_release);
  $test.run(scope_push_pop_destroy);
  $test.run(scope_realloc_grows_and_shrinks);
  $test.run(scope_free_unlinks_any_position);
  $test.run(scope_realloc_updates_any_position);
  $test.run(scope_named_direct_allocation);
  $test.run(scope_allocator_edge_behavior);
  $test.run(scope_c_allocation_aliases);
  $test.run(scope_c_allocation_alias_edges);
  $test.run(scope_size_limits_are_terminal);
  $test.run(scope_nested_stats_restore);
  $test.run(scope_release_requires_matching_retain);
  $test.run(scope_move_between_scopes);
  $test.run(scope_move_materializes_and_self_moves);
  $test.run(scope_stack_grows_and_restores);
  $test.run(scope_execution_regions_share_borrowed_base);
  $test.run(scope_execution_grown_records_survive_exchange);
  $test.run(scope_destroy_detached_contract);
  $test.run(scope_finalizer_runs_once);
  $test.run(scope_finalizer_order_and_move);
  $test.run(scope_finalizer_realloc_and_scratch);
  $test.run(scope_arena_alloc_calloc_memdup_and_zero);
  $test.run(scope_arena_geometric_growth_and_oversized);
  $test.run(scope_arena_finalizers_and_dying_scratch);
  $test.run(scope_arena_free_and_realloc);
  $test.run(scope_arena_move_and_move_before);
  $test.run(scope_arena_block_move_preserves_large_backing);
  $test.run(scope_arena_buffer_move_checks_both_blocks);
  $test.run(scope_arena_map_growth);
  $test.run(scope_arena_transfer_and_channel_send_owned);
}
