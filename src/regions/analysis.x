/*  analysis.x -- function summaries and lifetime analysis */

static macro Stmt $warn.region_contract_mismatch(
  Expr $w, Expr $site, Expr $name, Expr $declared, Expr $inferred,
  Expr $extra) =>
  _warn(
    $w, <region>, $site, NULL,
    %"'$($name)' exceeds its declared region effect",
    %"declared: $($declared.repr()), inferred: $($inferred.repr())",
    @($extra));

// entry points

/** Warns about values that can outlive the region that allocated them.
    `ast` must be the bound and typed top-level unit, before transform
    lowering rewrites its `defer` and region forms. The call adds warnings to
    `c` and does not change `ast`. Under `strict_regions`, findings are
    reported as errors instead of warnings.
*/
void Compiler.check_regions(Compiler c, List ast) {
  Scope.open_arena();
  defer Scope.close();
  Walk w = {
    .c = c, .summaries = {}, .pending = [], .freed = [],
    .strict = c.strict_regions};
  _fixpoint(w, ast);
  int origin = c.origin;
  foreach (List warning in w.warnings) {
    (Symbol code, int at, String message, List notes) = warning;
    c.origin = at;
    if (c.strict_regions) c.report_problem(code, message, NULL, @notes);
    else c.report_warning(code, message, NULL, @notes);
  }
  c.origin = origin;
}

/** Rejects a `meta` function whose body breaks the region lifetime rule,
    including a possible frame escape through raw storage. A compile-time
    call frees its locals when it returns, so an address returned or stored
    into a static, a parameter's object, or an unknown pointer would read
    freed memory. The first finding is reported as an error. `fn` must be
    the bound and typed definition. The walk reads the summaries of the
    `meta` functions installed before `fn` and records the summary of `fn`
    in `meta_regions`.
*/
void Compiler.check_meta_regions(Compiler c, List fn) {
  Scope.open_arena();
  defer Scope.close();
  if (fn ~= %(function ? (bind (binding ? ?(String name)) *) ?)) {
    /* A replaced definition starts again from an empty summary. */
    c.meta_regions[name] = %(0 ());
  }
  Walk w = {
    .c = c, .summaries = c.meta_regions, .pending = [], .freed = [],
    .meta = 1};
  _fixpoint(w, fn);
  if (!w.warnings.len()) return;
  (Symbol code, int at, String message, List notes) = w.warnings[0];
  with (c.origin = at) { c.report_error(code, message, NULL, @notes); }
}

/** Computes one unit's region summaries and findings for an optional
    project audit. `seed` contains prior project-round summaries indexed by
    the emitted names visible in this unit. `effects` adds audit-only native
    contracts; neither input changes ordinary translation. Findings carry
    their function name and are returned without compiler diagnostics.
*/
Map Compiler.audit_regions(
  Compiler c, List ast, Map seed, Map effects, Array findings) {
  Map summaries = seed.copy();
  Scope.open_arena();
  defer Scope.close();
  Walk w = {
    .c = c, .summaries = summaries, .effects = effects,
    .pending = [], .freed = [], .audit = 1};
  _fixpoint(w, ast);
  foreach (List finding in w.warnings) findings.push(finding);
  return w.summaries;
}

// per-unit fixpoint

/* The functions `ast` defines, walked to their final summaries. */
static void _fixpoint(Walk &w, List ast) {
  w.frame = xcalloc(1, sizeof(struct Region));
  w.frame.kind = <frame>;
  Array functions = auto [];
  _collect_functions(w.c, ast, functions);
  foreach (List function in functions)
    if (w.summaries[function.car()] is void)
      w.summaries[function.car()] = %(0 ());
  /* Summaries only grow, and a walk reads no summary but its callees', so
     walking a function again before one of those changes repeats its last
     walk. Each round walks the functions in order, skipping those, until a
     round changes no summary. Each function's last walk then read final
     summaries, and its warnings are the unit's. */
  int count = functions.len();
  Array found = auto [];
  w.readers = {};
  w.stale = ArrayInt.new();
  for (int i = 0; i < count; i++) {
    found.push(NULL);
    w.stale.push(1);
  }
  do {
    w.changed = 0;
    for (w.current = 0; w.current < count; w.current++) {
      if (!w.stale[w.current]) continue;
      w.stale[w.current] = 0;
      w.warnings = [];
      _analyze(w, functions[w.current]);
      found[w.current] = w.warnings;
    }
  } while (w.changed);
  w.warnings = [];
  foreach (Array warnings in found)
    foreach (List warning in warnings) w.warnings.push(warning);
  _verify_contracts(w, functions);
}

/* One row per function: its emitted C name, its parameter bindings in order,
   its body, and its binding identity. */
static void _collect_functions(Compiler c, Var node, Array found) {
  match (node) {
    case %(expr *): break;
    case %(function ? (bind (!set ?binding (binding ? ?))
                             ((fnmod (params *rows)) *))
                    ?body): {
      String name = c.emitted_binding_name(binding);
      Array parameters = [];
      foreach (List row in rows)
        if (row ~= %(param ? (bind ?parameter ?)))
          parameters.push(parameter);
      found.push($(name, parameters.list_free(), body, binding));
    }
    case %(*children):
      foreach (Var child in children) _collect_functions(c, child, found);
  }
}

/* Verifies that every defined function with a declared `(summary ...)`
   contract satisfies `inferred <= declared`. */
static void _verify_contracts(Walk &w, Array functions) {
  foreach (List function in functions) {
    (String name, List parameters, Var body, List binding) = function;
    (void) parameters, (void) body;
    Var declared = w.c.region_effects[name];
    match (declared) case %(summary ?(int owner) ?(List sinks)): {
      (int inferred_owner, List inferred_sinks) = w.summaries[name];
      if (_contract_satisfied(inferred_owner, inferred_sinks, owner, sinks))
        continue;
      int site = _function_origin(w.c, binding);
      Var contract_origin;
      List extra = %();
      if (w.c.region_effect_origins.try_get(name, contract_origin)) {
        int at = contract_origin.int();
        if (!site) site = at;
        List location = at ? w.c.origin_location(at) : NULL;
        if (location) {
          String declared_at =
            %"contract declared at line $(location.assoc(<line>).int())";
          extra = $(declared_at);
        }
      }
      w.function = name;
      List inferred = %(summary $inferred_owner $inferred_sinks);
      $warn.region_contract_mismatch(
        w, site, name, declared, inferred, extra);
    }
  }
}

static int _contract_satisfied(
  int inferred_owner, List inferred_sinks,
  int declared_owner, List declared_sinks) =>
  !(inferred_owner & ~declared_owner) &&
  _sinks_within(inferred_sinks, declared_sinks);

static int _sinks_within(List inferred, List declared) {
  foreach (List row in inferred) {
    if (row in declared) continue;
    if (row ~= %(?src unknown) && $(src, <retained>) in declared) continue;
    if (row ~= %(?src (raw ?idx)) && $(src, %(param $idx)) in declared)
      continue;
    return 0;
  }
  return 1;
}

static int _function_origin(Compiler c, List binding) {
  List span = c.fact(%(definition-span $binding));
  if (span && c.tokenizer) {
    Token tokens = c.tokenizer.tokens;
    return c.record_origin(tokens + span.car().int());
  }
  return 0;
}

/* Walk one body against the current summaries. The walk starts from the
   function's previous summary, so a summary only grows. */
static void _analyze(Walk &w, List function) {
  (String name, List parameters, Var body, List binding) = function;
  (void) binding;
  w.function = name;
  (int fresh, List sinks) = w.summaries[name];
  w.facts = {};
  w.sinks = {};
  w.restored = {};
  w.open = NULL;
  w.jump_targets = NULL;
  w.depth = w.origin = 0;
  w.fresh = fresh;
  foreach (List row in sinks) w.sinks[row] = 1;
  int index = 0;
  foreach (List parameter in parameters) _new_fact(w, parameter, index++);
  _walk(w, body);
  Array rows = [];
  foreach (List row in w.sinks.keys()) rows.push(row);
  List summary = $(w.fresh, rows.sort().list_free()),
       previous = w.summaries[name];
  if (summary == previous) return;
  w.summaries[name] = summary;
  w.changed = 1;
  Var readers;
  if (w.readers.try_get(name, readers))
    foreach (int reader in readers) w.stale[reader] = 1;
}

/* A summary is `(OWNER SINKS)`, where OWNER is a bit set of scoped (1) and
   pooled (2) returned storage. SINKS is a sorted List of `(INDEX TARGET)`
   pairs and a target is <return>, <result>, <static>, <unknown>, <retained>,
   `(param INDEX)`, or `(raw INDEX)`. <result> retains an argument in fresh
   result storage; <return> aliases an argument as the result. <unknown>
   and `(raw INDEX)` record raw C stores; <retained> and `(param INDEX)`
   preserve known retention even through helpers. An `(element INDEX)`
   source selects stored values rather than the parameter handle. */
module List _summary(Walk &w, String callee) {
  match (_effect(w, callee)) {
    case %(wrap): return %(0 ((0 return)));
    case %(alloc pool): return %(2 ());
    case %(alloc *): return %(1 ());
    case %(summary ?owner ?sinks): return $(owner, sinks);
  }
  _read(w, callee);
  Var local = w.summaries[callee];
  return local is void ? %(0 ()) : local;
}

/* Records that the current walk reads the summary of `callee`. */
static void _read(Walk &w, String callee) {
  Var known;
  if (!w.readers.try_get(callee, known)) {
    known = [];
    w.readers[callee] = known;
  }
  Array readers = known;
  int count = readers.len();
  if (!count || readers[count - 1].int() != w.current)
    readers.push(w.current);
}
