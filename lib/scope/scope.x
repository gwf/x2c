/*  scope.x -- memory allocation scope management

    Copyright (c) 2025 Gary William Flake.

    A `Scope` owns a group of individually managed allocations. Callers use
    the active scope, target an explicit scope slot, or open and close a
    nested region. Blocks support free and resize. Heap-backed blocks can
    also move between scopes without copying; slab-backed arena blocks
    remain with their owner.

    Public operations initialize the module on first use, so they are safe
    before the runtime calls `Scope.initialize`. Shutdown runs its hooks
    newest first and leaves the module terminal. Allocation accounting is
    enabled at initialization by `X2C_SCOPE_ACCOUNTING=1`; otherwise counters
    and automatic leak reporting are disabled.
*/

#pragma once
#include "error-macros.x"
#include <stddef.h>
#include <stdatomic.h>

#include "common.x"

/** Intrusive header stored immediately before each `Scope`-owned allocation.
    Its links are allocator-managed; callers must not construct or mutate it.
*/
typedef struct ScopeAlloc {
  struct ScopeAlloc *prev, *next;
} *ScopeAlloc;

/** Handle for a region and any open regions linked below it.
    The layout is public; only `Scope` operations create or mutate valid
    allocation and region links. Callers provide exclusive access to those
    links, including ownership parents, during allocation and lifetime changes.
*/
typedef struct Scope {
  ScopeAlloc first;
  struct Scope *down;
  struct Scope *parent, *children, *previous, *next;
} *Scope;

/** Value snapshot of process-wide `Scope` allocation and lifetime counters.
    It owns no storage; live object and scope counts are derived when the
    snapshot is taken. Every field is zero when accounting is disabled.
    Live and peak requested bytes count public payload only, excluding Scope
    metadata, native allocator overhead, and Pool's direct small-object blocks.
*/
typedef struct ScopeStats {
  size_t allocation_calls, reallocation_calls, free_calls, live_allocations;
  size_t scope_creations, scope_destructions, live_scopes, requested_bytes;
  size_t largest_request, live_requested_bytes, peak_live_requested_bytes;
} ScopeStats;

#include <stdlib.h>
protocol Cleanup(Scope);

#include <limits.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>

/* scope records

   Each thread installs one execution's base slot, active slot, pushed slots,
   and open retain records. Its native root cell remains stable across
   execution switches. Named scopes share one process-wide registry. */

module typedef struct ScopeRetain {
  Scope scope, *slot;
} ScopeRetain;

module typedef struct ScopeName {
  Scope scope, char *name, struct ScopeName *next;
} *ScopeName;

module typedef struct ScopeSlab {
  struct ScopeSlab *next;
  size_t capacity;
} *ScopeSlab;

_Static_assert(
  sizeof(struct ScopeSlab) % _Alignof(max_align_t) == 0,
  "Scope slab header must preserve payload alignment");

module typedef struct ScopeArena {
  ScopeSlab slabs;
  char *cursor, *end;
  size_t live_allocs, live_bytes;
} *ScopeArena;

/* An arena record owns the trailing ScopeArena in the same allocation. */
module typedef struct ScopeRecord {
  struct Scope scope;
  ScopeName name;
  ScopeArena arena;
} *ScopeRecord;

module typedef struct ScopeThreadState {
  Scope *base_slot, *active, **stack, int stack_size, stack_capacity;
  ScopeRetain *retains;
  int retain_count, retain_capacity;
} *ScopeThreadState;

module int scope_accounting;
module atomic_size_t scope_creations, scope_destructions;

// backing storage

module atomic_size_t raw_alloc_count, raw_free_count;

#include <pthread.h>

module {
  "allocation.x",
  "regions.x",
  "accounting.x",
  "runtime.x",
}

// C-style allocation names

/** Allocates uninitialized bytes in the active scope through `Scope.malloc`.
    The signature, ownership, zero-size behavior, and raised errors are the
    same. Release the result with `xfree` or let its scope reclaim it.
    See: Scope.malloc
*/
$x2c.foreign.alias(Scope.malloc)
meta native void *xmalloc(size_t size);

/** Allocates zeroed objects in the active scope through `Scope.calloc`.
    The count overflow check, zero-size behavior, and raised errors are the
    same. Release the result with `xfree` or let its scope reclaim it.
    See: Scope.calloc
*/
$x2c.foreign.alias(Scope.calloc)
meta native void *xcalloc(size_t count, size_t size);

/** Resizes scope-owned memory through `Scope.realloc`, preserving its owner.
    A NULL pointer allocates in the active scope, including for size zero.
    A nonnull pointer with size zero is freed and returns NULL.
    The signature and raised errors are the same as `Scope.realloc`.
    See: Scope.realloc
*/
$x2c.foreign.alias(Scope.realloc)
meta native void *xrealloc(void *ptr, size_t size);

/** Frees scope-owned memory through `Scope.free`; NULL does nothing.
    Native allocations, including buffers from `getline`, require native
    `free`. Passing them to `xfree` is undefined behavior.
    See: Scope.free
*/
$x2c.foreign.alias(Scope.free)
meta native void xfree(void *ptr);

/** Copies bytes into the active scope through `Scope.memdup`.
    A NULL source or zero size returns NULL without allocating. Copy a
    string's terminator too. The signature and raised errors are unchanged.
    See: Scope.memdup
*/
$x2c.foreign.alias(Scope.memdup)
meta native void *xmemdup(const void *ptr, size_t size);

$region.effect(Scope.malloc, %(alloc));
$region.effect(Scope.calloc, %(alloc));
$region.effect(Scope.memdup, %(alloc));
$region.effect(Scope.malloc_finalized, %(alloc));
$region.effect(xmalloc, %(alloc));
$region.effect(xcalloc, %(alloc));
$region.effect(xmemdup, %(alloc));
$region.effect(Scope.realloc, %(alloc moved));
$region.effect(xrealloc, %(alloc moved));
$region.effect(Scope.malloc_in, %(alloc slot));
$region.effect(Scope.calloc_in, %(alloc slot));
$region.effect(Scope.memdup_in, %(alloc slot));
$region.effect(Scope.malloc_finalized_in,
               %(alloc slot));
$region.effect(Scope.free, %(free scope));
$region.effect(xfree, %(free scope));
$region.effect(Scope.destroy, %(close local));
$region.effect(Scope.cleanup, %(close local));
$region.effect(Scope.open, %(open scope));
$region.effect(Scope.open_arena, %(open scope));
$region.effect(Scope.close, %(close scope));
$region.effect(Scope.push, %(open slot));
$region.effect(Scope.pop, %(close slot));
$region.effect(Scope.move, %(move));
$region.effect(Scope.new, %(summary 0 ()));
$region.effect(Scope.new_arena, %(summary 0 ()));
$region.effect(Scope.new_named, %(summary 0 ()));
$region.effect(Scope.new_arena_named, %(summary 0 ()));
