/*  allocation.x -- scope allocation */

#if defined(__SANITIZE_ADDRESS__)
#include <sanitizer/asan_interface.h>
#elif defined(__has_feature)
#if __has_feature(address_sanitizer)
#include <sanitizer/asan_interface.h>
#endif
#endif

static const size_t ARENA_MIN_SLAB = 4096;
static const size_t ARENA_MAX_SLAB = 65536;
static const size_t ARENA_MAX_ALLOC = 4096;

// block layout

/* Native allocation alignment leaves the low pointer bits clear. A listed
   allocation's `prev` is the preceding ScopeAlloc, or NULL at the head. Arena
   allocations store a 16-byte header with bit 1 set in its first word. */
static macro Expression $scope.ptr_alloc(Expr $p) =>
  ((ScopeAlloc) ((char *) ($p) - sizeof(struct ScopeAlloc)));
static macro Expression $scope.alloc_ptr(Expr $a) =>
  ((void *) ((char *) ($a) + sizeof(struct ScopeAlloc)));

static typedef struct ScopeArenaHeader {
  uintptr_t owner_tagged;
  size_t requested_size;
} ScopeArenaHeader;

_Static_assert(
  sizeof(ScopeArenaHeader) == sizeof(struct ScopeAlloc) &&
  sizeof(ScopeArenaHeader) % _Alignof(max_align_t) == 0 &&
  sizeof(uintptr_t) == sizeof(ScopeAlloc),
  "Scope arena header must match ScopeAlloc layout and alignment");

static macro Expression $scope.ptr_arena(Expr $p) =>
  (((ScopeArenaHeader *) ($p)) - 1);

/* Every listed allocation keeps its requested payload size and owning Scope
   before the public header. ScopeAlloc remains immediately before the payload.
   Owner bit 0 marks an allocation with a ScopeFinalizer before its metadata.
   The combined prefix preserves native allocation alignment either way. */
static typedef struct ScopeMetadata {
  size_t requested_size;
  uintptr_t owner_tagged;
} ScopeMetadata;

static typedef struct ScopeFinalizer {
  void (*drop)(void *), *padding;
} ScopeFinalizer;

static const size_t ALLOC_PREFIX =
  sizeof(ScopeMetadata) + sizeof(struct ScopeAlloc);
static const size_t MAX_ALLOC_SIZE =
  SIZE_MAX - sizeof(ScopeFinalizer) - sizeof(ScopeMetadata) -
    sizeof(struct ScopeAlloc);

_Static_assert(
  (sizeof(ScopeMetadata) + sizeof(struct ScopeAlloc)) %
    _Alignof(max_align_t) == 0 &&
  sizeof(ScopeFinalizer) % _Alignof(max_align_t) == 0,
  "Scope allocation prefix must preserve payload alignment");

static macro Expression $scope.alloc_meta(Expr $a) =>
  (((ScopeMetadata *) ($a)) - 1);

// allocation

/** Allocates `size` uninitialized bytes in the active scope.
    The result is managed memory. `Scope.realloc` resizes it, `Scope.free`
    ends its life early, `Scope.move` reassigns its owner, and
    `Scope.close` or `Scope.destroy` reclaims whatever is left. The active
    scope at the time of allocation owns the result; a later open or push
    does not move it.
    Raises: `<size-limit>` when the size would overflow the allocation header,
    or `<alloc-fail>` when the underlying allocation fails. Before `Error`
    initialization they terminate at the error floor.
*/
meta native void *Scope.malloc(size_t size) {
  _require_running();
  return _malloc_in(_thread().active, size, NULL);
}

/** Allocates `size` uninitialized bytes in the active scope with a finalizer.
    `drop` runs exactly once with the block's pointer when the block is
    reclaimed: by `Scope.free`, by `Scope.realloc` to size zero, by the
    close or destruction of its scope, or by thread and process shutdown.
    The finalizer follows the block through `Scope.move` and survives
    `Scope.realloc`, which passes `drop` the resized pointer. A dying scope
    destroys its child scopes first, then reclaims its own blocks most recent
    first. A finalizer sees older blocks of its own scope still live, but not
    storage in a child scope, such as the hash table of a very large Map.

    A wrapper for a native handle allocates its record this way and releases
    the handle from `drop`; an explicit early release that clears the field
    leaves nothing for the finalizer to do. `drop` runs on the thread that
    reclaims the block, with the block already unlinked, so it must not free
    or move the block itself. It must not raise. It may allocate into other
    scopes. In the dying scope, it may allocate only scratch storage that
    the same destruction reclaims.
    Raises: `<bad-arg>` when `drop` is NULL, `<size-limit>` when the size
    would overflow the allocation header, or `<alloc-fail>` when the
    underlying allocation fails. Before `Error` initialization they
    terminate at the error floor.
*/
void *Scope.malloc_finalized(size_t size, void (*drop)(void *)) {
  _require_running();
  if (!drop) $scope.fail(<bad-arg>, "Scope.malloc_finalized");
  return _malloc_in(_thread().active, size, drop);
}

/** Allocates `size` uninitialized bytes in the scope held by `slot`.
    `slot` is the address of a `Scope` variable; if it holds NULL, a fresh
    unnamed scope is created and stored there. Targeting a slot does not
    touch the active-scope stack, so an intervening `Scope.open` or
    `Scope.push` cannot redirect the allocation. Pass `Scope.top()` to name
    the active slot explicitly.
    Raises: `<bad-arg>` when `slot` is NULL, `<size-limit>` when the size
    overflows, or `<alloc-fail>` when allocation fails. Before `Error`
    initialization they terminate at the error floor.
*/
void *Scope.malloc_in(Scope *slot, size_t size) {
  _require_running();
  return _malloc_in(slot, size, NULL);
}

/** Allocates `size` bytes with finalizer `drop` in the scope held by `s`.
    The slot-targeted form of `Scope.malloc_finalized`, with the same lazy
    scope creation as `Scope.malloc_in`; the active scope is left alone.
    Raises: `<bad-arg>` when `s` or `drop` is NULL, `<size-limit>` when
    the size overflows, or `<alloc-fail>` when allocation fails. Before
    `Error` initialization they terminate at the error floor.
*/
void *Scope.malloc_finalized_in(Scope *s, size_t size, void (*drop)(void *)) {
  _require_running();
  if (!drop) $scope.fail(<bad-arg>, "Scope.malloc_finalized_in");
  return _malloc_in(s, size, drop);
}

// zeroed and copied allocation

/** Allocates `count` objects of `size` bytes each, zeroed, in the active
    scope. The product is checked for overflow before anything is allocated,
    and the bytes are set to zero; in every other respect this behaves like
    `Scope.malloc`. A request that multiplies out to zero still returns a
    distinct pointer the scope owns, so it is not a failure signal.
    Raises: `<size-limit>` when the object count overflows, or `<alloc-fail>`
    when allocation fails. Before `Error` initialization they terminate at the
    error floor.
*/
meta native void *Scope.calloc(size_t count, size_t size) {
  _require_running();
  return _calloc_in(_thread().active, count, size);
}

/** Allocates `count` zeroed objects of `size` bytes in the scope in `slot`.
    The slot-targeted form of `Scope.calloc`, with the same overflow check and
    the same lazy scope creation as `Scope.malloc_in`; the active scope is left
    alone.
    Raises: `<bad-arg>` when `slot` is NULL, `<size-limit>` when the object
    count overflows, or `<alloc-fail>` when allocation fails. Before `Error`
    initialization they terminate at the error floor.
*/
void *Scope.calloc_in(Scope *slot, size_t count, size_t size) {
  _require_running();
  return _calloc_in(slot, count, size);
}

/** Copies `size` bytes from `ptr` into a new allocation in the active scope.
    The scope owns the copy and reclaims it on close. Use `Scope.free` to
    release it sooner. The copy retains no information about the source. To
    duplicate a C string, include the terminator as in `xmemdup(text,
    strlen(text) + 1)`.

    A NULL `ptr` or a zero `size` returns NULL and allocates nothing.
    Raises: `<size-limit>` or `<alloc-fail>` from the underlying allocation.
    A NULL `ptr` or zero `size` returns NULL without raising.
*/
meta native void *Scope.memdup(const void *ptr, size_t size) {
  _require_running();
  return _memdup_in(_thread().active, ptr, size);
}

/** Copies `size` bytes from `ptr` into the scope held by `slot`. Use this form
    of `Scope.memdup` when the copy must outlive the current region. An empty
    slot gets a scope on first allocation, as in `Scope.malloc_in`. A NULL
    source or zero size returns NULL without allocating.
    Raises: `<bad-arg>` when `slot` is NULL, or `<size-limit>` or
    `<alloc-fail>` from the underlying allocation. A NULL `ptr` or zero
    `size` returns NULL without raising.
*/
void *Scope.memdup_in(Scope *slot, const void *ptr, size_t size) {
  _require_running();
  return _memdup_in(slot, ptr, size);
}

// freeing, moving, and resizing

/** Frees one scope-owned allocation before its scope ends.
    `ptr` must be a pointer returned by `Scope.malloc`, `Scope.calloc`,
    `Scope.memdup`, one of their `_in` forms, or `Scope.realloc`. It is
    unlinked from whichever scope owns it now, which after a `Scope.move` may
    not be the active one.

    Freeing a pointer twice or passing a pointer from another source is
    undefined behavior. The runtime diagnoses neither case. Invalid pointers
    include stack addresses, interned `String`s, and plain `malloc` results.

    A NULL `ptr` does nothing.
*/
meta native void Scope.free(void *ptr) {
  _require_running();
  if (!ptr) return;
  if (__builtin_expect(_is_arena(ptr), 0)) {
    _arena_free(ptr);
    return;
  }
  _free($scope.ptr_alloc(ptr));
}

/** Returns the `Scope` that currently owns `ptr`.
    `ptr` must be a live pointer returned by a `Scope` allocator. `Context`
    uses this to leave ancestor-owned objects where they are while moving
    results out of its own `Scope` chain. Passing any other nonnull pointer is
    undefined behavior, matching `Scope.free` and `Scope.move`.
*/
Scope Scope.owner(void *ptr) {
  _require_running();
  if (!ptr) return NULL;
  uintptr_t word = _header_word(ptr);
  if (__builtin_expect((word & (uintptr_t) 2) != 0, 0))
    return (Scope) (word & ~(uintptr_t) 3);
  return _owner($scope.ptr_alloc(ptr));
}

/** Relinks one allocation onto the scope held by `slot`.
    The bytes are not copied and the pointer does not change; only ownership
    moves, so a temporary region can compute one result that outlives it. If
    `slot` holds NULL a fresh unnamed scope is created there, as the `_in`
    allocators do.

    ```x2c
    ~int main(void) {
    Scope keep = Scope.new_named("results");
    Scope.open();
    char *text = xmemdup("survivor", 9);
    Scope.move(text, &keep);
    Scope.close();
    puts(text);
    Scope.destroy(keep);
    ~  return 0;
    ~}
    ```

    You do not need this for a `String`, a `List`, or a `Symbol`. Canonical
    values already outlive the scope that was active when they were built.
    Raises: `<bad-arg>` when `slot` is NULL, `<bad-state>` when moving an
    arena-allocated block to a different scope, or `<alloc-fail>` when a new
    destination scope cannot be allocated. These failures leave ownership
    unchanged. A NULL `ptr` does nothing. Before `Error` initialization they
    terminate at the error floor.
*/
meta native void Scope.move(void *ptr, Scope *slot) {
  _require_running();
  if (!_needs_move(ptr, slot)) return;
  if (!*slot) *slot = _new_scope(NULL);
  ScopeAlloc alloc = $scope.ptr_alloc(ptr);
  _detach(alloc);
  _attach((*slot), alloc);
}

/** Checks one allocation before a compound move can change ownership.
    Raises the same causes as the argument and arena checks in `Scope.move`.
*/
void x2c_scope_check_move(void *ptr, Scope *slot) {
  (void) _needs_move(ptr, slot);
}

/** Moves one allocation immediately before another in its owner's list.
    Both pointers must name distinct live Scope allocations under exclusive
    access. This internal storage-replacement operation preserves payloads
    and finalizers. An arena block can stay with an anchor in the same scope.
    Raises: `<bad-state>` when moving an arena-allocated block to a different
    owner.
*/
void Scope.move_before(void *ptr, void *anchor) {
  uintptr_t word = _header_word(ptr);
  if (__builtin_expect((word & (uintptr_t) 2) != 0, 0)) {
    if ((Scope) (word & ~(uintptr_t) 3) == Scope.owner(anchor)) return;
    $scope.fail(<bad-state>, "Scope.move_before");
  }
  ScopeAlloc alloc = $scope.ptr_alloc(ptr);
  uintptr_t anchor_word = _header_word(anchor);
  if (anchor_word & (uintptr_t) 2) {
    _detach(alloc);
    _attach((Scope) (anchor_word & ~(uintptr_t) 3), alloc);
    return;
  }
  ScopeAlloc before = $scope.ptr_alloc(anchor);
  _detach(alloc);
  _set_owner(alloc, _owner(before));
  _relink(alloc, before.prev, before);
}

/** Resizes a scope-owned allocation and returns the new pointer. The original
    scope retains ownership even if another scope is active. As with C's
    `realloc`, a NULL `ptr` allocates `size` bytes in the active scope. A
    `size` of zero frees the allocation and returns NULL, so a NULL result
    alone does not indicate failure.

    After a successful resize, stop using the old pointer.
    Raises: `<size-limit>` when the size overflows, or `<alloc-fail>` when
    allocation fails. Before `Error` initialization these failures terminate at
    the error floor.
*/
meta native void *Scope.realloc(void *ptr, size_t size) {
  _require_running();
  if (!ptr) return _malloc_in(_thread().active, size, NULL);
  if (__builtin_expect(_is_arena(ptr), 0)) return _arena_realloc(ptr, size);
  if (!size) {
    _free($scope.ptr_alloc(ptr));
    return NULL;
  }
  ScopeAlloc old = $scope.ptr_alloc(ptr), next = old.next, prev = old.prev;
  ScopeMetadata *old_meta = $scope.alloc_meta(old);
  size_t old_size = old_meta.requested_size;
  if (size > MAX_ALLOC_SIZE) $scope.fail(<size-limit>, "Scope.realloc");
  char *base = _native_base(old_meta);
  size_t prefix = (char *) ptr - base;
  base = _raw_realloc(base, prefix + size);
  ScopeAlloc replacement = $scope.ptr_alloc(base + prefix);
  $scope.alloc_meta(replacement).requested_size = size;
  _relink(replacement, prev, next);
  _record_resize(old_size, size);
  return $scope.alloc_ptr(replacement);
}

static int _needs_move(void *ptr, Scope *slot) {
  if (!ptr) return 0;
  if (!slot) $scope.fail(<bad-arg>, "Scope.move");
  uintptr_t word = _header_word(ptr);
  if (__builtin_expect((word & (uintptr_t) 2) != 0, 0)) {
    if (*slot == (Scope) (word & ~(uintptr_t) 3)) return 0;
    $scope.fail(<bad-state>, "Scope.move");
  }
  return 1;
}

static void *_malloc_in(Scope *slot, size_t size, void (*drop)(void *)) {
  if (!slot) $scope.fail(<bad-arg>, "Scope.malloc");
  if (size > MAX_ALLOC_SIZE) {
    if (x2c_error_runtime_ready)
      $scope.fail(<size-limit>, "Scope.malloc");
    _raw_fatal("allocation size overflow");
  }
  if (!*slot) *slot = _new_scope(NULL);
  ScopeRecord record = (ScopeRecord) *slot;
  if (__builtin_expect(record.arena != NULL, 0) && !drop &&
      size <= ARENA_MAX_ALLOC)
    return _arena_alloc(record, size);
  void *ptr = _heap_alloc((*slot), size, drop);
  _record_allocation(size);
  return ptr;
}

static void *_arena_alloc(ScopeRecord rec, size_t size) {
  void *ptr = _arena_bump(rec, size);
  if (scope_accounting) {
    rec.arena.live_allocs++;
    rec.arena.live_bytes += size;
    _record_allocation(size);
  }
  return ptr;
}

static void *_arena_bump(ScopeRecord rec, size_t size) {
  size_t payload = _arena_capacity(size);
  size_t need = sizeof(ScopeArenaHeader) + payload;
  if (!rec.arena.cursor ||
      (size_t) (rec.arena.end - rec.arena.cursor) < need)
    _arena_grow(rec.arena, need);
  ScopeArenaHeader *hdr = (ScopeArenaHeader *) rec.arena.cursor;
  rec.arena.cursor += need;
  hdr.owner_tagged = (uintptr_t) &rec.scope | (uintptr_t) 2;
  hdr.requested_size = size;
  void *ptr = hdr + 1;
  _asan_poison((char *) ptr + size, payload - size);
  return ptr;
}

static size_t _arena_capacity(size_t size) {
  size_t alignment = _Alignof(max_align_t);
  return ((size ? size : 1) + alignment - 1) & ~(alignment - 1);
}

static void _arena_grow(ScopeArena arena, size_t need) {
  size_t slab_size = arena.slabs ? arena.slabs.capacity * 2 : ARENA_MIN_SLAB;
  if (slab_size > ARENA_MAX_SLAB) slab_size = ARENA_MAX_SLAB;
  while (slab_size < sizeof(struct ScopeSlab) + need) slab_size *= 2;
  ScopeSlab slab = _data_malloc(slab_size);
  slab.next = arena.slabs;
  slab.capacity = slab_size;
  arena.slabs = slab;
  arena.cursor = (char *) slab + sizeof(struct ScopeSlab);
  arena.end = (char *) slab + slab_size;
}

static void *_heap_alloc(Scope scope, size_t size, void (*drop)(void *)) {
  size_t prefix = ALLOC_PREFIX + (drop ? sizeof(ScopeFinalizer) : 0);
  char *base = _data_malloc(prefix + size);
  if (drop) ((ScopeFinalizer *) base).drop = drop;
  ScopeAlloc alloc = $scope.ptr_alloc(base + prefix);
  *$scope.alloc_meta(alloc) = (ScopeMetadata) {
    .requested_size = size, .owner_tagged = drop != NULL
  };
  _attach(scope, alloc);
  return $scope.alloc_ptr(alloc);
}

static int _is_arena(void *ptr) => (_header_word(ptr) & (uintptr_t) 2) != 0;

static uintptr_t _header_word(void *ptr) {
  uintptr_t word;
  memcpy(&word, (char *) ptr - sizeof(struct ScopeAlloc), sizeof(word));
  return word;
}

static void _arena_free(void *ptr) {
  ScopeArenaHeader *hdr = $scope.ptr_arena(ptr);
  size_t size = hdr.requested_size;
  if (scope_accounting) {
    ScopeRecord rec = (ScopeRecord) (hdr.owner_tagged & ~(uintptr_t) 3);
    rec.arena.live_allocs--;
    rec.arena.live_bytes -= size;
    _record_free(size);
  }
  _asan_poison(ptr, _arena_capacity(size));
}

static void *_arena_realloc(void *ptr, size_t size) {
  if (!size) {
    _arena_free(ptr);
    return NULL;
  }
  ScopeArenaHeader *hdr = $scope.ptr_arena(ptr);
  size_t old_size = hdr.requested_size;
  Scope owner = (Scope) (hdr.owner_tagged & ~(uintptr_t) 3);
  ScopeRecord rec = (ScopeRecord) owner;
  if (size <= old_size) {
    _asan_poison((char *) ptr + size, _arena_capacity(old_size) - size);
    hdr.requested_size = size;
    if (scope_accounting) {
      rec.arena.live_bytes -= old_size - size;
      _record_resize(old_size, size);
    }
    return ptr;
  }
  if (size > MAX_ALLOC_SIZE) $scope.fail(<size-limit>, "Scope.realloc");
  int stays_arena = size <= ARENA_MAX_ALLOC;
  void *replacement = stays_arena ? _arena_bump(rec, size)
                                  : _heap_alloc(owner, size, NULL);
  if (old_size) memcpy(replacement, ptr, old_size);
  _asan_poison(ptr, _arena_capacity(old_size));
  if (scope_accounting) {
    if (stays_arena) rec.arena.live_bytes += size - old_size;
    else {
      rec.arena.live_allocs--;
      rec.arena.live_bytes -= old_size;
    }
    _record_resize(old_size, size);
  }
  return replacement;
}

static void _asan_poison(void *ptr, size_t size) {
#ifdef ASAN_POISON_MEMORY_REGION
  ASAN_POISON_MEMORY_REGION(ptr, size);
#else
  (void) ptr; (void) size;
#endif
}

module void _asan_unpoison(void *ptr, size_t size) {
#ifdef ASAN_UNPOISON_MEMORY_REGION
  ASAN_UNPOISON_MEMORY_REGION(ptr, size);
#else
  (void) ptr; (void) size;
#endif
}

/* New blocks go first, so destruction reclaims the newest block first. */
static void _attach(Scope scope, ScopeAlloc alloc) {
  _set_owner(alloc, scope);
  alloc.next = scope.first;
  alloc.prev = NULL;
  if (scope.first) scope.first.prev = alloc;
  scope.first = alloc;
}

static Scope _owner(ScopeAlloc alloc) =>
  (Scope) ($scope.alloc_meta(alloc).owner_tagged & ~(uintptr_t) 1);

static void _set_owner(ScopeAlloc alloc, Scope scope) {
  ScopeMetadata *meta = $scope.alloc_meta(alloc);
  meta.owner_tagged = (uintptr_t) scope | (meta.owner_tagged & 1);
}

module void *_data_malloc(size_t size) {
  void *ptr = malloc(size);
  if (!ptr) $scope.fail(<alloc-fail>, "Scope.malloc");
  return ptr;
}

static void *_calloc_in(Scope *slot, size_t count, size_t size) {
  if (count && size > SIZE_MAX / count) {
    if (x2c_error_runtime_ready)
      $scope.fail(<size-limit>, "Scope.calloc");
    _raw_fatal("calloc size overflow");
  }
  size_t total = count * size, void *ptr = _malloc_in(slot, total, NULL);
  if (total) memset(ptr, 0, total);
  return ptr;
}

static void *_memdup_in(Scope *slot, const void *ptr, size_t size) {
  if (!ptr || !size) return NULL;
  void *copy = _malloc_in(slot, size, NULL);
  memcpy(copy, ptr, size);
  return copy;
}

static void _free(ScopeAlloc alloc) {
  _detach(alloc);
  _release(alloc);
}

module void _detach(ScopeAlloc alloc) {
  ScopeAlloc next = alloc.next, prev = alloc.prev;
  if (prev) prev.next = next;
  else _owner(alloc).first = next;
  if (next) next.prev = prev;
}

/* The block is already unlinked, so a drop that allocates or frees other
   storage sees a consistent list. */
module void _release(ScopeAlloc alloc) {
  ScopeMetadata *meta = $scope.alloc_meta(alloc);
  void *base = _native_base(meta);
  _record_free(meta.requested_size);
  if (base != meta) ((ScopeFinalizer *) base).drop($scope.alloc_ptr(alloc));
  free(base);
}

/* A finalized allocation starts at its ScopeFinalizer. */
static void *_native_base(ScopeMetadata *meta) =>
  meta.owner_tagged & 1 ? (void *) ((ScopeFinalizer *) meta - 1) : meta;

/* Puts `alloc`, with its owner set, where a block between `prev` and `next`
   was. */
static void _relink(
  ScopeAlloc alloc, ScopeAlloc prev, ScopeAlloc next) {
  alloc.next = next;
  alloc.prev = prev;
  if (next) next.prev = alloc;
  if (prev) prev.next = alloc;
  else _owner(alloc).first = alloc;
}
