/*  regions.x -- scope regions */

static threaded Scope scope_root;
static threaded struct ScopeThreadState scope_thread;

static typedef struct ScopeExecution {
  Scope base;
  struct ScopeThreadState state;
} *ScopeExecution;

// the active slot

/** Makes the scope in `scope` active until a matching `Scope.pop`.
    `scope` is the address of a caller-owned `Scope` variable, and it may hold
    NULL: the slot is filled lazily by the first allocation that lands in it.
    Pushing lets several operations share one lifetime without threading a
    slot through every call. Slots stack, and each push needs one pop.

    ```x2c
    ~int main(void) {
    Scope work = NULL;
    Scope.push(&work);
    char *buffer = xmalloc(16);
    snprintf(buffer, 16, "in work");
    Scope.pop();
    puts(buffer);
    Scope.destroy(work);
    ~  return 0;
    ~}
    ```

    The pointer stays valid after the pop. Popping changes which slot is
    active; `work` still owns the allocation until it is destroyed. A pushed
    slot cannot be destroyed while it is on the stack.
    Raises: `<bad-arg>` when `scope` is NULL, `<size-limit>` when the stack
    cannot grow within its representation, or `<alloc-fail>` when its storage
    cannot be allocated. These failures leave the active slot unchanged.
    Before `Error` initialization they terminate at the error floor.
*/
meta native void Scope.push(Scope *scope) {
  _require_running();
  if (!scope) $scope.fail(<bad-arg>, "Scope.push");
  ScopeThreadState state = _thread();
  state.stack = _raw_grow(
    state.stack, state.stack_size, state.stack_capacity,
    sizeof(*state.stack));
  state.active = state.stack[state.stack_size++] = scope;
}

/** Restores the slot that was active before the matching `Scope.push`.
    Popping frees nothing. The popped slot keeps its scope and every
    allocation in it, so you can destroy that scope later or pass it
    elsewhere. With no pushes outstanding, the execution base slot becomes
    active again.
    Raises: `<bad-state>` when the scope stack is empty, so a mismatched push
    and pop raises instead of redirecting allocations. The failure leaves the
    active slot unchanged. Before `Error` initialization it terminates at the
    error floor.
*/
meta native void Scope.pop(void) {
  _require_running();
  ScopeThreadState state = _thread();
  if (!state.stack_size) $scope.fail(<bad-state>, "Scope.pop");
  state.stack_size--;
  state.active = state.stack_size ? state.stack[state.stack_size - 1]
                                 : state.base_slot;
}

// open regions

/** Opens a new scope in the active slot and makes it the current one.
    Allocations that follow are charged to the new scope. The scope that was
    there is linked below it and becomes current again on close, so open
    regions nest. Open a nested region when a group of temporaries should die
    before the surrounding work does. Each `Scope.open` must be paired with
    exactly one `Scope.close`.

    Pair them with `defer`. `Error` transfer does not close a region. A raise
    that jumps past a plain `Scope.close` leaves that region live for the
    rest of the process, so use `defer` in any function that both opens a
    region and can raise.

    ```x2c
    ~static void report(int width) {
    Scope.open();
    defer Scope.close();
    char *line = xmalloc(width + 1);
    snprintf(line, width + 1, "%d bytes", width);
    puts(line);
    ~}
    ~
    ~int main(void) {
    ~  report(16);
    ~  return 0;
    ~}
    ```

    A scope wrapped around nothing but canonical values does nothing, since
    those values already outlive it, and adds a close that is easy to omit.
    Raises: `<alloc-fail>` when the scope or its region record cannot be
    allocated, or `<size-limit>` when that record cannot grow. Before `Error`
    initialization they terminate at the error floor.
*/
meta native void Scope.open(void) {
  _require_running();
  _open_scope(_new_scope(NULL));
}

/** Opens a new bump-arena scope in the active slot and makes it current.
    Small unfinalized allocations bump from geometric slabs released on
    `Scope.close`; oversized and finalized allocations use the ordinary list.
    Individual arena allocations cannot move to another scope.
    Raises: `<alloc-fail>` when the scope or its region record cannot be
    allocated, or `<size-limit>` when that record cannot grow. Before `Error`
    initialization they terminate at the error floor.
*/
meta native void Scope.open_arena(void) {
  _require_running();
  _open_scope(_new_arena_scope(NULL));
}

/** Destroys the scope in the active slot and frees everything it owns.
    Every allocation charged to that scope is freed: `Scope.malloc`,
    `Scope.calloc`, and `Scope.memdup` results, and the backing storage of the
    `Block`s, `Array`s, `Buffer`s, and boxed wide `Var`s built while it was
    active.
    The scope linked below it then becomes active again.

    Canonical values are not reclaimed. Interned `String`s, `List` cells, and
    `Symbol`s built inside the region remain valid after the close.
    An allocation relinked with `Scope.move` now belongs to its new scope and
    survives. Anything owned by another scope or another slot is untouched,
    and memory from plain `malloc` is unaffected.

    The active region must be the one opened by a matching `Scope.open` on
    this same slot. Closing an empty slot, a directly allocated root, or a
    region opened on another pushed slot is an imbalance and raises. An
    extra close cannot destroy the surrounding region, and an empty open
    region still closes normally.

    The compiler diagnoses some escapes from closed regions and reports them
    as errors with `--strict-regions`. The runtime does not track pointers
    after close; using one afterwards is undefined behavior.
    With accounting enabled, `Scope.stats` confirms that nothing stays live.
    Raises: `<bad-state>` when no matching open owns the active region. The
    failure leaves the active region intact. Before `Error` initialization it
    terminates at the error floor.
*/
meta native void Scope.close(void) {
  _require_running();
  ScopeThreadState state = _thread();
  alias state.active as active {
    if (!*active || !_forget_retain((*active), active))
      $scope.fail(<bad-state>, "Scope.close");
    Scope top = *active;
    /* Restore and detach the surviving lower region before destruction, so
       the active slot never names freed storage and `_destroy_chain`
       cannot follow `down` into the surrounding lifetime. */
    *active = top.down;
    top.down = NULL;
    _destroy_chain(top);
  }
}

// detached scopes

/** Creates a detached, unnamed scope and returns it.
    A detached scope sits in no slot and is not active, so nothing is charged
    to it until you allocate through `Scope.malloc_in` and friends or make it
    active with `Scope.push`. End it with `Scope.destroy`. Prefer
    `Scope.new_named` for anything long-lived; the name appears in the
    exit-time leak report when accounting is enabled.
    Raises: `<alloc-fail>` when the scope cannot be allocated. Before `Error`
    initialization it terminates at the error floor.
*/
meta native Scope Scope.new(void) {
  _require_running();
  return _new_scope(NULL);
}

/** Creates a detached, unnamed bump-arena scope and returns it.
    Small unfinalized allocations bump from geometric slabs released on
    `Scope.destroy`; oversized and finalized allocations use the ordinary
    list. Individual arena allocations cannot move to another scope.
    Raises: `<alloc-fail>` when the scope cannot be allocated. Before `Error`
    initialization it terminates at the error floor.
*/
meta native Scope Scope.new_arena(void) {
  _require_running();
  return _new_arena_scope(NULL);
}

/** Creates a storage scope owned by the active allocation scope.
    Its allocations and adopted children are reclaimed with its owner unless
    explicitly transferred or destroyed first. No object graph is traversed.
    Raises: `<alloc-fail>` while creating the scope or its initial owner.
*/
Scope Scope.child(void) {
  Scope *active = Scope.top();
  if (!*active) *active = _new_scope(NULL);
  Scope child = _new_scope(NULL);
  child.transfer(*active);
  return child;
}

/** Returns the address of the active scope slot.
    The result is the slot, not the scope. Pass it to the `_in` allocators to
    name the active slot explicitly. Dereferencing it gives the scope, which
    may be NULL before anything has been allocated into the slot. It names the
    slot that was active at the call; a later `Scope.push`, `Scope.pop`,
    `Scope.open`, or `Scope.close` changes which slot is active, so read
    it again instead of caching it.
*/
Scope *Scope.top(void) {
  _require_running();
  return _thread().active;
}

/** Returns this scope's lifetime parent, or NULL for a detached scope.
    This is independent of the active allocation stack and open regions.
*/
Scope Scope.parent(Scope scope) {
  return scope ? scope.parent : NULL;
}

/** Reparents this storage scope and its adopted descendants without copying.
    A NULL destination detaches the subtree; its allocations remain owned by
    their existing scopes until reattachment or explicit destruction.
    The source must be inactive. A nonnull destination must be live and must
    not be the source or one of its descendants. Callers provide exclusive
    access to the affected ownership lists and coordinate payload access.
    Transfer does not follow payload references or revoke aliases.
*/
void Scope.transfer(Scope scope, Scope destination) {
  if (!scope) return;
  if (scope.parent != destination) {
    _detach_scope(scope);
    scope.parent = destination;
    if (destination) {
      scope.next = destination.children;
      if (scope.next) scope.next.previous = scope;
      destination.children = scope;
    }
  }
}

/** Reports whether `scope` owns `candidate` through lifetime parent links.
    A scope contains itself. Both handles must remain live during the query.
    This walks scope parents, never object references.
*/
int Scope.contains(Scope scope, Scope candidate) {
  if (!scope || !candidate) return 0;
  while (candidate && candidate != scope) candidate = candidate.parent;
  return candidate == scope;
}

/** Creates a detached scope carrying a copy of `name` for diagnostics.
    The name is copied, so a temporary buffer is fine. `Scope.name` reports
    it in either accounting mode. With accounting enabled, the allocator
    prints it at exit if anything the scope owns is still alive, as a line
    like `scope "request": 3 allocations`. A NULL `name` behaves like
    `Scope.new`.

    ```x2c
    ~int main(void) {
    Scope work = Scope.new_named("request");
    char *copy = Scope.memdup_in(&work, "payload", 8);
    puts(copy);
    Scope.destroy(work);
    ~  return 0;
    ~}
    ```
    Raises: `<alloc-fail>` when the scope or name copy cannot be
    allocated. Before `Error` initialization this failure terminates the
    process.
*/
meta native Scope Scope.new_named(const char *name) {
  _require_running();
  return _new_scope(name);
}

/** Creates a detached bump-arena scope carrying a copy of `name`.
    The name behaves like `Scope.new_named` and appears in the exit-time leak
    report when accounting is enabled. A NULL `name` behaves like
    `Scope.new_arena`.
    Raises: `<alloc-fail>` when the scope or name copy cannot be allocated.
    Before `Error` initialization this failure terminates the process.
*/
meta native Scope Scope.new_arena_named(const char *name) {
  _require_running();
  return _new_arena_scope(name);
}

/** Ends the owned lifetime when a managed local leaves its block. */
meta native void Scope.cleanup(Scope value) { value.destroy(); }

/** Destroys a scope and frees its allocations and adopted child scopes.
    An adopted scope first detaches from its lifetime parent. This ends a
    scope you hold in a variable, and is the counterpart to
    `Scope.new` and `Scope.new_named`. It frees the scope's allocations and
    discards its name; pointers into it are dangling afterwards, and nothing
    diagnoses their use. Any regions still linked below it, opened and never
    closed, are destroyed with it.

    The caller must own the right to destroy the chain and keep borrowed
    owners alive until their users finish. Destroying an attached lower region
    or any storage still in use violates that lifetime contract.
    `Scope.destroy` rejects the current execution base and pushed slots, but
    does not track other executions or diagnose every invalid destruction.
    The handle points into destroyed storage, so destroying it again is
    undefined behavior.
    Raises: `<bad-state>` for the active base or a pushed slot. The failure
    leaves the scope intact. A NULL `scope` does nothing. Before `Error`
    initialization it terminates at the error floor.
*/
meta native void Scope.destroy(Scope s) {
  if (!s) return;
  _require_running();
  ScopeThreadState state = _thread();
  if (s == *state.base_slot)
    $scope.fail(<bad-state>, "Scope.destroy");
  for (int i = 0; i < state.stack_size; i++)
    if (s == *state.stack[i])
      $scope.fail(<bad-state>, "Scope.destroy");
  _forget_retains(s);
  _destroy_chain(s);
}

/** Destroys this thread's `Scope` chain and its push and region stacks.
    It runs last in `x2c_thread_state_release` and repeats harmlessly; a
    thread that never created a `Scope` has nothing to destroy.
*/
void x2c_scope_thread_release(void) {
  ScopeThreadState state = &scope_thread;
  if (scope_root) _destroy_chain(scope_root);
  scope_root = NULL;
  _raw_free(state.stack);
  state.stack = NULL;
  state.stack_size = state.stack_capacity = 0;
  _raw_free(state.retains);
  state.retains = NULL;
  state.retain_count = state.retain_capacity = 0;
  state.base_slot = state.active = &scope_root;
}

/** Creates saved allocation bindings for an execution borrowing `borrowed`.
    The owner must remain live through completion. The stable base cell is
    separate from the installed TLS record and owns no allocation lifetime.
*/
void *x2c_scope_execution_new(Scope borrowed) {
  _require_running();
  ScopeExecution execution = _raw_malloc(sizeof(struct ScopeExecution));
  *execution = (struct ScopeExecution) { .base = borrowed };
  execution.state.base_slot = execution.state.active = &execution.base;
  return execution;
}

/** Exchanges saved and installed bindings at an execution boundary.
    Both base cells and explicitly pushed caller cells keep their addresses.
    No allocation or callback occurs during the exchange.
*/
void x2c_scope_execution_swap(void *saved) {
  ScopeExecution execution = saved;
  ScopeThreadState state = _thread();
  struct ScopeThreadState previous = *state;
  *state = execution.state;
  execution.state = previous;
}

/** Releases saved execution bindings after restoring the caller's state.
    The execution has already completed its cleanup. Its borrowed base and
    ordinary allocations remain owned by their existing lifetimes.
*/
void x2c_scope_execution_free(void *saved) {
  ScopeExecution execution = saved;
  _raw_free(execution.state.stack);
  _raw_free(execution.state.retains);
  _raw_free(execution);
}

module ScopeThreadState _thread(void) {
  ScopeThreadState state = &scope_thread;
  if (!state.active) state.active = state.base_slot = &scope_root;
  return state;
}

static void _open_scope(Scope scope) {
  ScopeThreadState state = _thread();
  _record_retain(scope, state.active);
  scope.down = *state.active;
  *state.active = scope;
}

static void _record_retain(Scope scope, Scope *slot) {
  ScopeThreadState state = _thread();
  state.retains = _raw_grow(
    state.retains, state.retain_count, state.retain_capacity,
    sizeof(*state.retains));
  state.retains[state.retain_count++] =
    (ScopeRetain) { .scope = scope, .slot = slot };
}

static Scope _new_arena_scope(const char *name) {
  ScopeRecord record = _new_record(
    name, sizeof(struct ScopeRecord) + sizeof(struct ScopeArena));
  record.arena = (ScopeArena) (record + 1);
  *record.arena = (struct ScopeArena) {0};
  return &record.scope;
}

module Scope _new_scope(const char *name) {
  ScopeRecord record = _new_record(name, sizeof(struct ScopeRecord));
  return &record.scope;
}

static ScopeRecord _new_record(const char *name, size_t size) {
  ScopeRecord record = _data_malloc(size);
  *record = (struct ScopeRecord) {0};
  Scope scope = &record.scope;
  if (name) {
    record.name = _register_name(scope, name);
    if (!record.name) {
      free(record);
      $scope.fail(<alloc-fail>, "Scope.new");
    }
  }
  if (scope_accounting) atomic_fetch_add(&scope_creations, 1);
  return record;
}

static int _forget_retain(Scope scope, Scope *slot) {
  ScopeThreadState state = _thread();
  for (int i = state.retain_count - 1; i >= 0; i--) {
    if (state.retains[i].scope != scope ||
        state.retains[i].slot != slot) continue;
    state.retains[i] = state.retains[--state.retain_count];
    return 1;
  }
  return 0;
}

/* Popping the head keeps the list valid while a finalizer runs, so scratch
   it allocates into the dying scope is reclaimed by the same loop. Arena
   slabs remain live until children and finalizers finish. */
static void _destroy_chain(Scope scope) {
  while (scope) {
    Scope down = scope.down;
    _detach_scope(scope);
    while (1) {
      Scope child = scope.children;
      ScopeAlloc alloc = child ? NULL : scope.first;
      if (alloc) _detach(alloc);
      if (child) _destroy_chain(child);
      else if (alloc) _release(alloc);
      else break;
    }
    ScopeRecord record = (ScopeRecord) scope;
    if (__builtin_expect(record.arena != NULL, 0)) _free_slabs(record.arena);
    _unregister_name(record.name);
    if (scope_accounting) atomic_fetch_add(&scope_destructions, 1);
    free(scope);
    scope = down;
  }
}

static void _free_slabs(ScopeArena arena) {
  _record_arena_release(arena.live_allocs, arena.live_bytes);
  for (ScopeSlab slab = arena.slabs; slab;) {
    ScopeSlab next = slab.next;
    _asan_unpoison(
      (char *) slab + sizeof(struct ScopeSlab),
      slab.capacity - sizeof(struct ScopeSlab));
    free(slab);
    slab = next;
  }
}

static void _detach_scope(Scope scope) {
  if (scope.previous) scope.previous.next = scope.next;
  else if (scope.parent) scope.parent.children = scope.next;
  if (scope.next) scope.next.previous = scope.previous;
  scope.parent = scope.previous = scope.next = NULL;
}

static void _forget_retains(Scope scope) {
  ScopeThreadState state = _thread();
  for (Scope cur = scope; cur; cur = cur.down)
    for (int i = state.retain_count - 1; i >= 0; i--)
      if (state.retains[i].scope == cur)
        state.retains[i] = state.retains[--state.retain_count];
}
