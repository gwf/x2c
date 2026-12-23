/*  cache.x -- cached literal slots and deferred file-static initializers

    Copyright (c) 2025 Gary William Flake.

    This module materializes a unit's cached literals between lowering and C
    emission: it declares their static slots, initializes them in the unit's
    initialization phases, and moves file-static initializers C cannot
    evaluate into generated helpers. Immutable values share generated
    storage; mutable collections are copied at use sites, so caching does not
    change identity.

    `Compiler.cache` in compiler/literal-cache.x decides cache-key equality
    and assigns the `(cache id)` nodes whose ids index `Compiler.id_keys`;
    this module trusts that mapping. Header and source regions may
    materialize the same immutable value in separate static slots; `String`
    and `List` canonicalization preserves value identity across them.
*/
#pragma once
#pragma x2c strict-regions
#include "compiler/compiler.x"
#include "typed-array.x"
#include "ast-rewrite.x"
#include "type.x"
#include "var/var.x"
#include "string/string.x"
#include "transform/transform.x"
#include "cleanup/cleanup.x"
#include "expressions/expressions.x"
#include "generate/generate.x"
#include "logger.x"
#include <stdio.h>
#include <stdint.h>
#include <assert.h>

// diagnostics

static macro Stmt $fail.cache_init_cycle(Expr $c, Expr $origin, Expr $notes) {
  $c.report_error(
    <cache>, "file-static x2c initializer dependency cycle",
    $origin, @($notes));
}

// cache materialization

/* The deferred file-static initializers of both regions, recorded as
   `(binding assignment helper arms)` and grouped by binding in `pending`.
   `arms` holds the conditional arms around the declaration being rewritten;
   `state` maps a visiting binding to `<visiting>`, then to its area. */
static typedef struct StaticQueue {
  Compiler c, Array initializers, Map pending, state;
  List arms, Symbol deferred_kind;
} StaticQueue;

// header caches

/* One translation-unit-local immutable cache in a generated header. The
   constructor eagerly establishes process-lifetime values; patched inline
   entries retain the same guard-based fallback as source-resident caches. */
static typedef struct HeaderCache {
  Compiler c;
  String owner;
  List guard, initializer;
  Map bindings;
} HeaderCache;

/** Materializes cached literals and deferred file-static initialization.
    `header` and `source` must be partitioned lowered AST regions from this
    compiler. Every `(cache id)` must index `c.id_keys`, and file-static
    dependency state from the full parse must be complete.
    Returns `(header source bindings)`; `bindings`
    maps source cache ids to emitted slots. Appends initialization work
    to the `<prepare>`, `<statics>`, and `<finish>` initialization areas; the
    operation is not idempotent. Header cache storage remains private to each
    C translation unit that includes it.
*/
List Compiler.setup_cache_init(Compiler c, List header, List source) {
  StaticQueue statics = {c, [], {}, {}};
  header = _rewrite_statics(c, header, statics);
  ArrayInt header_ids = _cache_ids(c, header);
  /* A deferred header initializer is now in the source's initializer,
     so its slots belong to the source region. */
  Array scan = [];
  scan.push(source);
  foreach (List initializer in statics.initializers) scan.push(initializer);
  foreach (Symbol area in %<protocol prepare statics finish>)
    scan.push(c.init_statements(area));
  ArrayInt source_ids = _cache_ids(c, scan.list_free());
  if (header_ids) header = _header_cache(c, header, header_ids);
  Map bindings = _cache_bindings(c, source_ids, NULL);
  source = _source_cache(c, source, source_ids, bindings, statics);
  statics.initializers.free();
  return $(header, source, bindings);
}

/** Preserves native initializer shape so C infers dimensions and checks
   designators before cached values are assigned during initialization.
*/
List Compiler.zero_initializer(Compiler c, List value) {
  List zero = %(expr (int) (literal (int) "0"));
  match (value) {
    case %(expr ?type (!set ?body (initval *))): {
      List header = NULL;
      List cases = Ast.initializer_cases(body, header);
      Array zeroed = [];
      foreach (List choice in cases) {
        (List condition, List path, Type destination, List input) = choice;
        if (destination) input = %(expr $destination @(input.cddr()));
        zeroed.push(
          $(condition, path, destination, c.zero_initializer(input)));
      }
      return %(expr $type (initval @(zeroed.list_free())));
    }
    case %(expr ?type (!set ?inner (composite *))):
      return %(expr $type $(c.zero_initializer(inner)));
    case %(expr ?type ?): {
      Type resolved = c.sym.resolve_key(type);
      // A string can fill a whole char array, where a zero fills one char.
      if (resolved.is_array())
        return %(expr (* char) (literal (* char) "\"\""));
      // A bare brace could take an enclosing array whose braces are elided.
      return resolved.is_aggregate()
        ? _composite_value(type, %(composite (commas $zero)), value) : zero;
    }
    case %(composite (commas *items)): {
      Array zeroed = [];
      foreach (List item in items) zeroed.push(c.zero_initializer(item));
      return %(composite (commas @(zeroed.list_free())));
    }
    case %((!or ?tag dotinit indexinit) ?key ?inner):
      return $(tag, key, c.zero_initializer(inner));
  }
  return zero;
}

/** Returns the declaration of the file's initialization `guard`, which
    starts at zero.
*/
List Compiler.initialization_guard(Compiler c, List guard) =>
  c.rebuild_statement($!{ static int $guard = 0; }).cadr();

// stored literals and initialization

static List _header_cache(Compiler c, List header, ArrayInt ids) {
  String owner = c.header_guard();
  Map bindings = auto _cache_bindings(c, ids, owner);
  HeaderCache cache = {
    c, owner, c.sym.introduce(c.stable_global(%"cache-guard:$owner")),
    c.sym.introduce(c.stable_global(%"cache-init:$owner")), bindings};
  return _entries(cache, header, _prelude(cache, ids));
}

static List _prelude(HeaderCache &h, ArrayInt ids) {
  Compiler c = h.c;
  Array declarations = [];
  foreach (List declaration in _slot_declarations(c, ids, h.bindings))
    declarations.push(declaration);
  declarations.push(c.initialization_guard(h.guard));
  Array statements = [];
  foreach (int id in ids) {
    List statement = _cache_initializer(c, id, h.bindings, 1);
    statements.push(_cache_refs(statement, h.bindings, NULL));
  }
  List body = _cache_batches(c, statements, declarations, h.owner);
  List type = %(("__attribute__((constructor))") static void);
  body = c.run_once_body(
    Ast.entry_call("x2c_initialize_protocols"), h.guard, body);
  declarations.push(c.initializer_function(type, h.initializer, body));
  ids.free();
  return declarations.list_free();
}

/* The prelude precedes the first function that reads a cache, and each
   such function calls the header's initializer through the same entry
   decision as source functions. */
static List _entries(HeaderCache &h, List header, List prelude) {
  Init entry = {.c = h.c, .guard = h.guard, .entry = h.initializer};
  Array output = [];
  foreach (List node in header) {
    int replaced = 0;
    node = _cache_refs(node, h.bindings, replaced);
    int captured = node.car() == <sourceinit>;
    List function = captured ? node.cadr() : node;
    if (function ~= %(function ? ? (block *)) && replaced) {
      foreach (List item in prelude) output.push(item);
      prelude = NULL;
      function = entry.enter(function, 1);
      node = captured ? %(sourceinit $function) : function;
    }
    output.push(node);
  }
  return output.list_free();
}

// Header regions replace references before their private guard is installed.
static List _cache_refs(List node, Map bindings, int &?replaced) {
  if (!node) return node;
  match (node)
    case %(cache ?id): {
      if (replaced) replaced = 1;
      List binding = bindings[id];
      return %(ident $binding);
    }
  List child;
  $ast.rewrite_children(node, child, _cache_refs(child, bindings, replaced));
}

/* source caches

   Source cache slots and the deferred file-static initializers run in the
   unit's `<prepare>`, `<statics>`, or `<finish>` initialization area. */

/* Materialize source cache slots before ordinary file-static assignments.
   While generating String.initialize or List.initialize, a cache graph that
   requires that same canonicalizer runs in `<finish>`, after the
   initializer body; dependent file-static assignments move with it. */
static List _source_cache(
  Compiler c, List source, ArrayInt ids, Map bindings, StaticQueue &statics) {
  source = _rewrite_statics(c, source, statics);
  Symbol deferred_kind = 0;
  if (c.init_fn == "String_initialize") deferred_kind = <string>;
  else if (c.init_fn == "List_initialize") deferred_kind = <cons>;
  if (!ids) {
    _queue(statics, deferred_kind);
    return source;
  }
  Array early = [], late = [], declarations = [];
  foreach (List declaration in _slot_declarations(c, ids, bindings))
    declarations.push(declaration);
  foreach (int id in ids) {
    List stmt = _cache_initializer(c, id, bindings, 0);
    int deferred =
      deferred_kind && _reaches_kind(c, %(cache $id), deferred_kind);
    (deferred ? late : early).push(stmt);
  }
  foreach (List stmt in _cache_batches(c, early, declarations, NULL))
    c.add_init(<prepare>, stmt);
  foreach (List stmt in _cache_batches(c, late, declarations, NULL))
    c.add_init(<finish>, stmt);
  _queue(statics, deferred_kind);
  ids.free();
  return c.place_source_prelude(source, declarations.list_free());
}

/* file-static rewrites

   C does not allow a non-constant static initializer, and after lowering
   most file-static initializers are calls. Each such binding keeps its
   declaration and moves its assignment into a generated helper. */

/* Apply file-scope initializer rewrites across one generated region. Both
   regions share one queue, so a header definition deferred into the
   source's initializer is ordered against the file statics it reads. */
static List _rewrite_statics(Compiler c, List code, StaticQueue &q) {
  Array output = [];
  q.arms = NULL;
  foreach (List item in code) {
    int first = q.initializers.len();
    match (item) {
      case %(!set ?declaration (declare *)):
        item = _rewrite_static(c, declaration, q);
      case %(preproc ?content):
        q.arms = Compiler.preproc_track_arms(q.arms, content);
    }
    output.push(item);
    for (int i = first; i < q.initializers.len(); i++) {
      List initializer = q.initializers[i];
      List function = c.initializer_function(
        %(static void), initializer.caddr(), $(initializer.cadr()));
      output.push(%(sourceinit $function));
    }
  }
  return output.list_free();
}

/* Lowering turns most non-const file-static initializers into calls, so they
   run in the initializer phase. A public object or a const object defers only
   where its initializer is not a C constant expression; otherwise nothing
   assigns its slot. */
static List _rewrite_static(Compiler c, List decl, StaticQueue &q) {
  match (decl)
    case %(declare (!and ?decltype (static *) (!not (* const *)))
                   (bindings *bound_list)):
      return _defer_bindings(c, decltype, bound_list, q);
  if (!c.static_value_is_runtime(decl, NULL)) return decl;
  match (decl)
    case %(declare (!not ?decltype (* const *))
                   (bindings *bound_list)):
      return _defer_bindings(c, decltype, bound_list, q);
  match (decl)
    case %(declare ?decltype (bindings *bound_list)):
      return _defer_bindings(
        c, Compiler.without_const(decltype), bound_list, q);
  return decl;
}

static List _defer_bindings(
  Compiler c, List decltype, List bound_list, StaticQueue &q) {
  Array values = [];
  foreach (Ast bound in bound_list)
    values.push(_defer_binding(c, decltype, bound, q));
  return %(declare $decltype (bindings @(values.list_free())));
}

static List _defer_binding(
  Compiler c, List decltype, Ast bound, StaticQueue &q) {
  match (bound) {
    case %(bind *): return bound;
    case %(op = (bind ?name ?mods) (expr ?type ?value)): {
      List declaration = %(declare $decltype (bindings (bind $name $mods)));
      Type object = declaration.type_from_ast().declared();
      if (object.car() == <const>) {
        if (!c.static_value_is_runtime(value, NULL)) return bound;
        mods = Compiler.without_const(mods);
      }
      Type declared = object.canonicalize();
      Type resolved = c.sym.resolve_key(declared);
      // C initializes constant braces in place, including const fields.
      if ((resolved.is_array() ||
           (resolved.is_aggregate() && value ~= %(composite ?))) &&
          !c.static_value_is_runtime(value, NULL)) return bound;
      if (resolved.is_array()) {
        match (value)
          case %(composite (commas *items)): {
            List target = $!($declared){ $name };
            List assign = _array_block(c, target, resolved, items, 0);
            List binding = _record(q, name, mods, assign);
            List zero = c.zero_initializer(value);
            return %(op = $binding (expr $type $zero));
          }
        return bound;
      }
      List stored = _initializer_rhs(decltype, name, mods, type, value);
      List assign = _assignment(name, type, stored);
      return _record(q, name, mods, assign);
    }
  }
  return bound;
}

static List _record(StaticQueue &q, List name, List mods, List assign) {
  List helper = q.c.sym.introduce(q.c.fresh_global());
  List initializer = $(name, assign, helper, q.arms);
  q.initializers.push(initializer);
  q.pending.setdefault(name, []).array().push(initializer);
  return %(bind $name $mods);
}

/** Removes const from the C declaration of a runtime-initialized object.
    Its semantic declared type retains the qualifier for x2c checks.
*/
List Compiler.without_const(List specifiers) =>
  specifiers.filter(%!(specifier) => specifier != <const>);

// static array blocks

/* C checks an alternative it does not select, so a `guarded` brace assigns
   each value it reaches instead of a compound literal. */
static List _array_block(
  Compiler c, List target, Type owner, List items, int guarded) {
  Array statements = [];
  foreach (List row in c.initializer_rows(owner, items, target)) {
    (List original, List cases) = row;
    statements.push(_array_row(c, target, original, cases, guarded));
  }
  return %(block @(statements.list_free()));
}

static List _array_row(
  Compiler c, List target, List original, List cases, int guarded) {
  List terminal = original, header = NULL, source = NULL;
  while (terminal.car() == <dotinit> || terminal.car() == <indexinit>)
    terminal = terminal.caddr();
  List functions = NULL;
  match (terminal)
    case %(expr ? (!set ?body (initval *))): {
      Ast.initializer_cases(body, header);
      functions = Ast.initializer_functions(body, source);
    }
  Array assigned = [];
  List applicable = NULL;
  int unconditional = 0;
  foreach (List choice in cases) {
    List assignment =
      _array_choice(c, target, choice, guarded, applicable, unconditional);
    if (assignment) assigned.push(assignment);
  }
  List code = assigned.list_free();
  if (functions && code)
    code = _array_input(c, code, header, source, applicable, unconditional);
  else if (header) code = %(initcode $header $code);
  return code;
}

static List _array_choice(
  Compiler c, List target, List choice, int guarded,
  List &applicable, int &unconditional) {
  (List condition, List path, Type type, List value) = choice;
  if (!type) return NULL;
  List tests = NULL;
  List slot = _array_slot(c, target, path, tests);
  List assignment = _array_assignment(
    c, slot, type, value, condition, guarded);
  if (condition) tests = cons(condition, tests);
  List active = NULL;
  foreach (List test in tests) {
    active = active ? $!int{ $active && $test } : test;
    assignment = c.rebuild_statement($!{ if ($test) $assignment }).cadr();
  }
  if (!active) unconditional = 1;
  else applicable = applicable
    ? $!int{ $applicable || $active } : active;
  return assignment;
}

static List _array_assignment(
  Compiler c, List slot, Type type, List value, List condition,
  int guarded) {
  List inner = NULL, rhs = value;
  match (value) {
    case %(expr ? (!set ?body (composite *))): inner = body;
    case %(!set ?body (composite *)): inner = body;
  }
  Type resolved = c.sym.resolve_key(type);
  int array = resolved.is_array();
  guarded = guarded || condition;
  if (inner && (array || guarded))
    return _array_block(c, slot, type, inner.cadr().cdr(), guarded);
  // A string fills a char array only as an initializer, so braces give it
  // the array's whole object to copy.
  if (array) inner = %(composite (commas $value));
  if (inner) rhs = _composite_value(type, inner, slot);
  if (condition) {
    List zero = _composite_value(
      type, %(composite (commas (expr (int) (literal (int) "0")))), slot);
    rhs = $!($type){ __builtin_choose_expr($condition, $rhs, $zero) };
  }
  // The checked memcpy macro makes C warn about a slot it never reaches.
  if (array)
    return c.rebuild_statement(
      $!{ __builtin_memcpy($slot, $rhs, sizeof($slot)); }).cadr();
  return c.rebuild_statement($!{ $slot = $rhs; }).cadr();
}

/* Reuse ordinary indexed assignments, recursing only for explicit array
   braces. C can warn and ignore excess positional values, so writes use the
   native object's actual dimensions rather than the initializer count. */
static List _array_slot(Compiler c, List target, List path, List &tests) {
  List slot = target;
  tests = %();
  foreach (List frame in path.reverse()) {
    (Type owner, Symbol kind, Var selector, Type selected, List rest) = frame;
    List parent = slot;
    slot = c.initializer_slot(parent, $(frame));
    if (kind == <index>) {
      List length = %(expr (unsigned)
        (op / (expr (unsigned) (sizeof (parens $parent)))
              (expr (unsigned) (sizeof (parens $slot)))));
      tests = cons($!int{ $selector < $length }, tests);
    }
  }
  return slot;
}

static List _array_input(
  Compiler c, List code, List header, List source, List applicable,
  int unconditional) {
  Type type = source.cadr();
  List binding = c.sym.introduce(c.fresh_local());
  List local = %(expr $type (ident $binding));
  List input = header.cadr();
  List formal = %(expr $type $(input.car()));
  code = code.search_replace(%(!quote $formal), local);
  List initial = source;
  if (!unconditional) {
    List zero = _composite_value(
      type, %(composite (commas (expr (int) (literal (int) "0")))), source);
    initial = %(expr $type (op ? $applicable $source $zero));
  }
  List declaration =
    c.rebuild_statement($!{ $type $binding = $initial; }).cadr();
  return $(declaration, @code);
}

static List _initializer_rhs(
  List decltype, List binding, List mods, List type, List value) {
  if (!(value ~= %(composite *))) return %(expr $type $value);
  List bound = %(bind $binding $mods);
  List decl_ast = %(declare $decltype (bindings $bound));
  Type declared = decl_ast.type_from_ast();
  return _composite_value(
    declared, value, %(expr $declared (ident $binding)));
}

/* A compound literal of `type`, spelled through its declarator. An
   anonymous struct or union has no spelling, so C takes it from `object`. */
static List _composite_value(Type type, List value, List object) {
  if (type) type = type.canonicalize();
  Type native = Type.tag(type) ~= %((gensym *))
    ? %("__typeof__" (parens $object)) : type;
  return %(expr $type (cast $native (expr () $value)));
}

// initializer batches

/* Large literal graphs otherwise become one enormous native basic block.
   Bound only their generated assignments, keeping their dependency order
   and initialization phase. Small caches keep the direct assignments. */
static List _cache_batches(
  Compiler c, Array statements, Array declarations, String owner) {
  int limit = 512, count = statements.len();
  if (count <= limit) return statements.list_free();
  Array calls = [];
  List type = %(("__attribute__((noinline, cold))") static void);
  for (int first = 0; first < count; first += limit) {
    Array batch = [];
    for (int i = first; i < count && i < first + limit; i++)
      batch.push(statements[i]);
    String name = owner
      ? c.stable_global(%"cache-batch:$(owner):$first") : c.fresh_global();
    List helper = c.sym.introduce(name);
    declarations.push(c.initializer_function(type, helper, batch.list_free()));
    calls.push(_helper_call(c, helper));
  }
  statements.free();
  return calls.list_free();
}

// deferred initialization

/* Queue a stable dependency walk. Dependencies precede their consumers, and
   independent roots retain source order. A dependency queued in `<finish>`
   moves every consuming initializer there as well. */
static void _queue(StaticQueue &q, Symbol deferred_kind) {
  q.deferred_kind = deferred_kind;
  foreach (List initializer in q.initializers) _visit(q, initializer.car());
}

// Returns the initialization area; dependencies precede this binding.
static Symbol _visit(StaticQueue &q, List binding) {
  Var status = q.state[binding];
  if (status == <visiting>) _report_cycle(q);
  if (status is not void) return status;
  q.state[binding] = <visiting>;
  Array definitions = q.pending[binding];
  Symbol area = _deferred(q, definitions) ? <finish> : <statics>;
  List dependencies = q.c.static_init_deps.getdefault(binding, %());
  foreach (List initializer in definitions)
    dependencies = _func_reads(initializer.cadr(), binding, dependencies);
  foreach (List dependency in dependencies)
    if (dependency in q.pending && _visit(q, dependency) == <finish>)
      area = <finish>;
  _add_calls(q, definitions, area);
  q.state[binding] = area;
  return area;
}

/* A function converted to Func reads a file-static handle that its own
   deferred initializer assigns, so every Func an assignment reads, even
   inside a collection literal, is a dependency. Returns `reads` followed by
   each Func binding `code` reads other than the assigned `binding`. */
static List _func_reads(List code, List binding, List reads) {
  match (code)
    case %(expr ("Func") (ident ?read)):
      return read == binding ? reads : reads.append($(read));
  foreach (Var child in code)
    if (child is <list>) reads = _func_reads(child, binding, reads);
  return reads;
}

static int _deferred(StaticQueue &q, Array definitions) {
  if (!q.deferred_kind) return 0;
  foreach (List initializer in definitions)
    if (_reaches_kind(q.c, initializer.cadr(), q.deferred_kind)) return 1;
  return 0;
}

static int _reaches_kind(Compiler c, List code, Symbol kind) {
  ArrayInt dependencies = _cache_ids(c, code);
  if (!dependencies) return 0;
  int found = 0;
  foreach (int id in dependencies)
    if (c.id_keys[id].car() == kind) { found = 1; break; }
  dependencies.free();
  return found;
}

// reachable cache slots

static ArrayInt _cache_ids(Compiler c, List code) {
  List seen[4096] = { 0 };
  ArrayInt ids = ArrayInt.new();
  _collect_ids(c, code, seen, ids);
  if (!ids) {
    ids.free();
    return NULL;
  }
  return ids;
}

/* Collect dependencies before their users, in first-use source order.
   Cold collection can allocate keys that interface replay never needs; only
   this reachable order chooses emitted slots, leaving semantic ids intact.
   Generated ASTs are canonical DAGs rather than trees, so the direct-mapped
   identity memo avoids repeatedly walking shared subgraphs. A collision only
   replaces one memo entry and may cause harmless extra work. */
static void _collect_ids(Compiler c, List value, List *seen, ArrayInt ids) {
  auto Array pending = [$(value)];
  auto ArrayInt marked = ArrayInt.new();
  marked.block().append(NULL, c.id_keys.len());
  while (pending) {
    Var frame = pending[-1];
    if (frame.is_integer()) {
      ids.push(pending.take_last());
      continue;
    }
    List cursor = frame;
    if (!cursor) {
      pending.take_last();
      continue;
    }
    pending[-1] = cursor.cdr();
    Var current = cursor.car();
    if (current is not <list>) continue;
    List node = current;
    unsigned slot = ((uintptr_t) node >> 4) & 4095;
    if (seen[slot] == node) continue;
    seen[slot] = node;
    match (node)
      case %(cache ?captured_id): {
        int id = captured_id;
        if (marked[id]) continue;
        marked[id] = 1;
        pending.push(id);
        pending.push($(c.id_keys[id]));
        continue;
      }
    pending.push(node);
  }
}

// deferred initializer calls

static void _add_calls(StaticQueue &q, Array definitions, Symbol area) {
  /* Each branch of a conditional group may define the binding. A definition
     runs under the directives that enclose it, since a disabled branch
     defines no helper. */
  foreach (List initializer in definitions) {
    List helper = initializer.caddr(), arms = initializer[3];
    List call = _helper_call(q.c, helper);
    foreach (List statement in Compiler.preproc_within_arms(arms, $(call)))
      q.c.add_init(area, statement);
  }
}

// The helper has type void (void).
static List _helper_call(Compiler c, List helper) {
  List callee = %(expr ((func ((void))) void) (ident $helper));
  return c.rebuild_statement($!{ $callee(); }).cadr();
}

static void _report_cycle(StaticQueue &q) {
  Compiler c = q.c;
  Array notes = [], List first = NULL;
  foreach (List initializer in q.initializers) {
    List binding = initializer.car();
    if (q.state[binding] != <visiting>) continue;
    if (!first) first = binding;
    String name = Ast.binding_spelling(binding);
    if (name) notes.push(%"initializer: $name");
  }
  Token token = NULL;
  Var token_index;
  if (first && c.init_tokens.try_get(first, token_index)) {
    Token tokens = c.tokenizer.tokens;
    token = tokens + token_index.integer();
  }
  $fail.cache_init_cycle(c, token, notes.list_free());
}

// cache slots and values

/* Slot names belong to this region's reachable order. Semantic cache ids
   continue to index the unit's retained literal graph. */
static Map _cache_bindings(Compiler c, ArrayInt ids, String owner) {
  Map bindings = {};
  int slot = 0;
  foreach (int id in ids) {
    String name = owner
      ? c.stable_global(%"cache-slot:$(owner):$slot") : c.fresh_global();
    bindings[id] = c.sym.introduce(name);
    slot++;
  }
  return bindings;
}

/* The static List, String, and Var slot declarations, in that order.
   Prepending bindings keeps each declaration in descending slot order. */
static List _slot_declarations(Compiler c, ArrayInt ids, Map bindings) {
  List lists = %(), strings = %(), vars = %();
  foreach (int id in ids) {
    List binding = bindings[id];
    List bound = %(bind $binding ());
    match (c.id_keys[id]) {
      case %(cons *):   lists = cons(bound, lists);
      case %(string ?): strings = cons(bound, strings);
      case %(var ?):    vars = cons(bound, vars);
    }
  }
  Array declarations = [];
  if (lists)
    declarations.push(%(declare (static "List") (bindings @lists)));
  if (strings)
    declarations.push(%(declare (static "String") (bindings @strings)));
  if (vars)
    declarations.push(%(declare (static "Var") (bindings @vars)));
  return declarations.list_free();
}

/* Mirror only definitions a reachable cache needs, in their original
   conditional arms. A later #undef of the source name leaves the selected
   private spelling available to initialize the constant at the end. */
static void _native_input(Compiler c, List row, int header) {
  (List declaration, List words) = row;
  List key = %(native-declarations $header);
  List names = %(native-inputs $header);
  List inputs = $(declaration);
  foreach (List part in words) {
    (String name, List rows, int used) = part;
    if (used) inputs = %((preproc "#ifdef $name") @inputs (preproc "#endif"));
    if (name in c.fact(names)) continue;
    c.set_fact(names, cons(name, c.fact(names)));
    foreach (List definition in rows) {
      (int offset, String spelling, int conditional) = definition;
      if (spelling) {
        List at = %(native-definition $header $offset);
        c.set_fact(
          at, $(%"#undef $name", %"#define $name $spelling", @(c.fact(at))));
      }
      if (!conditional) break;
    }
  }
  c.set_fact(key, inputs.append(c.fact(key)));
}

static List _cache_initializer(Compiler c, int id, Map bindings, int header) {
  match (c.id_keys[id]) {
    case %(string ?value): {
      if (c.string_definitions) {
        List row = c.fact(%(native-initializer $id));
        if (row) _native_input(c, row, header);
      }
      return _cache_assignment(c, id, value, %("String"), bindings, header);
    }
    case %(var ?value):
      return _cache_assignment(c, id, value, %("Var"), bindings, header);
    case %(!set ?value (cons *)):
      return _cache_assignment(c, id, value, %("List"), bindings, header);
  }
  __builtin_unreachable();
}

static List _cache_assignment(
  Compiler c, int id, List value, List type, Map bindings, int header) {
  List binding = bindings[id];
  List rhs = c.convert_expression(
    _cache_value(c, value, header ? bindings : NULL), type);
  List assignment = _assignment(binding, type, rhs);
  if (!c.permanent_literals || type == %("Var")) return assignment;
  String own = type == %("List") ? "List_try_own" : "String_try_own";
  return %(block $assignment
    (stmnt (expr (int) (call $own (args (expr $type (ident $binding)))))));
}

static List _assignment(List binding, List type, List rhs) =>
  %(stmnt (expr $type (op = (expr $type (ident $binding)) $rhs)));

static List _cache_value(Compiler c, List expr, Map bindings) {
  if (!expr) return NULL;
  match (expr) {
    case %(cons ?captured_head ?captured_tail): {
      List head = _cache_value(c, captured_head, bindings);
      List tail = _cache_value(c, captured_tail, bindings);
      List cons_binding = c.sym.reference(%("cons"), NULL);
      return %(expr ("List")
        (call (expr ((func (("Var") ("List")) "List")) (ident $cons_binding))
              (args $head $tail)));
    }
    case %(string *): return expr;
    case %(cache ?id): {
      List val = c.id_keys[id], reference = expr;
      if (bindings) {
        List binding = bindings[id];
        reference = %(ident $binding);
      }
      match (val) {
        case %(string ?): return %(expr ("String") $reference);
        case %(var ?):    return %(expr ("Var") $reference);
        case %(cons *):   return %(expr ("List") $reference);
      }
      __builtin_unreachable();
    }
  }
  return expr;
}
