/*  regions.x -- values that can outlive the region that allocated them

    Copyright (c) 2026 Gary William Flake.

    A region is an `auto` block, a `Scope.open` and `Scope.close`
    pair, an `auto (&slot)` push, a `Pool.open` bracket, an initializer `auto`
    local, a Scope local that `Scope.destroy` ends, or the function's own
    storage, which an address taken with `&` borrows. The pass reads the
    typed forms the parser produced, before the transform driver rewrites
    them, so a region is still the call that opens it and the `defer` beside
    it that closes it. It warns when a value born in a region reaches storage
    that outlives the region and when a local is read after it was freed.

    A function's summary is two facts: which owner supplies fresh returned
    storage, and where each parameter is sunk. The unit's functions reach a
    fixpoint over their summaries. A call into another unit has a summary
    only through a declared effect, so warnings do not depend on which units
    were translated before it. A `meta` function is walked when it is
    defined, against the summaries of the `meta` functions before it, and a
    finding there is an error, because a compile-time call frees its locals
    when it returns.

    The warnings name departures from the lexical pattern. A raw C store
    into unknown-lifetime storage does not establish frame retention after
    return. Strict, audit and meta walks report that possible escape. Pointer
    arithmetic, callbacks, and storage the runtime did not allocate remain
    outside the model.
*/

#pragma once
#pragma x2c strict-regions
#include "compiler/compiler.x"
#include "typed-array.x"

#include "meta.x"
#include "grammar.x"

#include "ast.x"
#include "stage.x"
#include "type.x"

// walk state

/* Each possible value has its own mutable list of cleanup registrations.
   Assignments share those cells; a branch joins the possible values without
   changing the identities held by other bindings. */
module typedef List Acquired;  // entries point to List cells holding Regions

/* An open or closed region. `kind` is scope, pool, slot, auto, local: the
   storage of a Scope local whose end has not been seen, or frame: the
   storage of the function's locals and parameters. `depth` is the
   block depth it belongs to, `origin` the statement that opened it, `slot`
   the binding a pushed slot or mutable cleanup reads, and `outer` the next
   open region. A disarmed cleanup has no kind.
   A Scope's storage also ends when its acquired handle is cleaned. */
module typedef struct Region {
  Symbol kind;
  int depth, origin, closed;
  struct Fact *slot;
  struct Region *outer;
  Acquired acquired;
} *Region;

/* Recorded facts about one local or parameter: the block depth that
   declares it, its parameter index or -1, whether it holds storage born in
   this function, whether a free or a realloc ended it (`ending` while the
   expression that ends it is walked), the region its value belongs to
   (and the Pool alternative of a mixed result), the region a Scope local's
   own storage forms, and for a pointer taken
   with `&`, the local and place it names. `born` records a scoped or pooled
   result, including when the allocation has no local region. `allocation`
   records the owner for element reads. Taking a local's address borrows its
   frame without making the frame own its elements. A mutable binding's
   `release` reads the value in that binding at block exit.
   `element` distinguishes a parameter element from the parameter handle
   when a function summary records its uses. `constant`
   marks a stable cleanup target; `empty` distinguishes a NULL handle from
   the value its slot may later acquire. */
module typedef struct Fact {
  int depth, origin, param, born, constant, empty, element;
  Symbol dead, ending;
  struct Region *region, *other, *owner, *allocation, *release;
  struct Fact *points;
  List place;
  Acquired acquired;
} *Fact;

/* The acquired values before each binding's first store in one if arm. */
module typedef struct Branch {
  struct Branch *outer;
  Map before;
  int depth, exits;
} Branch;

/* The walk state for one unit. `facts` maps a binding to its Fact, `open`
   is the innermost open region, `frame` is the region of the function's
   own storage, and `restored` holds the places a `with` or another `defer`
   puts back before its block ends. `fresh` and `sinks` accumulate the
   current function's summary, `warnings` holds the current walk's, and
   `pending` and `freed` are the expression walk's stacks. `readers` maps a
   function name to the positions of the functions whose walks read its
   summary, `stale` marks the positions to walk again, and `current` is the
   position being walked. `meta` is set while a `meta` definition is
   walked. */
module typedef struct Walk {
  Compiler c;
  Map summaries, facts, sinks, restored, effects, readers, jumps;
  Array warnings, pending, freed;
  ArrayInt stale;
  Region open, frame;
  Branch *branch;
  int conditional;
  String function;
  int depth, origin, fresh, changed, meta, audit, strict, current;
} Walk;

module {
  "runtime.x",
  "values.x",
  "flows.x",
  "walk.x",
  "analysis.x",
}
