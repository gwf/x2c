/*  flows.x -- value escapes and diagnostic findings */

static macro Stmt $warn.region_use_ended(
  Expr $f, Expr $site, Expr $subject, Expr $region) =>
  _warn(
    (*$f.w), <region>, $site, $f.named,
    %"$($subject) is used after the region that allocated it ended",
    @(_opened((*$f.w), $region)));

static macro Stmt $warn.region_local_escape(
  Expr $f, Expr $site, Expr $subject, Expr $exit) {
  String message =
    %"$($subject) can outlive the local storage it points into when $($exit)";
  _warn(
    (*$f.w), <region>, $site, $f.named, message,
    "local storage ends when the function returns");
}

static macro Stmt $warn.region_escape(
  Expr $f, Expr $site, Expr $subject, Expr $exit, Expr $region) =>
  _warn(
    (*$f.w), <region>, $site, $f.named,
    %"$($subject) can outlive the region it was allocated in when $($exit)",
    @(_opened((*$f.w), $region)));

static alias reason_returned to "returned";
static alias reason_static_store to "stored into a static";
static alias reason_local to "assigned to a local declared outside the region";
static alias reason_pointer to "stored through an unknown pointer";
static alias reason_parameter to "stored through a parameter";
static alias reason_other to "stored into an object of another region";
static alias reason_outer to "stored into an object of an outer region";

// flows

/* One value on its way to a sink: its recorded properties as `fact`,
   and the local it names as `named`. */
static typedef struct Flow {
  Walk *w;
  Var value;
  Type type;
  Symbol sink;
  Fact fact;
  List named;
} Flow;

/* `value` reaches `sink` through a destination of `type`: <return>,
   <static>, <local> for the local `target`, or <heap> for the storage
   `target` reaches, or an unknown pointer when `target` is NULL. <raw>
   describes a C store without a retaining contract. A canonical
   destination copies. A parameter adds the sink to this function's summary;
   any other value reports when either possible owner can end first.
   Returns whether it reported. */
module int _flow(Walk &w, Var value, Type type, Symbol sink, Fact target) =>
  _flow_selected(w, value, type, sink, target, 0);

module int _flow_selected(
  Walk &w, Var value, Type type, Symbol sink, Fact target, int elements) {
  if (_number(w, type, value)) return 0;
  match (_unwrap(value))
    case %(op (!quote ?) ? ?yes ?no):
      return _flow_selected(w, yes, type, sink, target, elements) ||
             _flow_selected(w, no, type, sink, target, elements);
  List named = NULL;
  Fact fact = _received(w, value, type, named);
  if (fact && elements) fact = _element_fact(w, fact);
  int born = 0, Region other = NULL;
  Acquired acquired = fact ? fact.acquired : NULL;
  Region region = fact ? fact.region
                       : _birth(w, value, NULL, born, other, acquired);
  if (!fact && !born) return 0;
  Flow flow = {&w, value, type, sink, fact, named};
  Region cleanup = _cleanup(acquired);
  if (fact && fact.param >= 0) {
    _sink_parameter(w, fact, sink, target);
    return cleanup && _check(flow, target, cleanup, 1, 1);
  }
  if (fact) {
    born = fact.born;
    other = fact.other;
  }
  return _owners(flow, target, region, other, born) ||
         (cleanup && _check(flow, target, cleanup, 1, 1));
}

static void _sink_parameter(Walk &w, Fact fact, Symbol sink, Fact target) {
  Var row = sink;
  if (sink in %(heap raw)) {
    if (!target) row = sink == <raw> ? <unknown> : <retained>;
    else if (target.param >= 0)
      row = sink == <raw> ? %(raw $(target.param))
                          : %(param $(target.param));
    else if (target.born) row = <result>;
    else row = target.region || target.other ? void : <return>;
  }
  if (sink != <local> && row is not void)
    w.sinks[$(fact.element ? %(element $(fact.param)) : fact.param, row)] = 1;
}

static int _owners(
  Flow &f, Fact target, Region region, Region other, int born) {
  int reported = 0;
  for (int choice = 0; choice < (born == 3 ? 2 : 1); choice++) {
    Region owner = choice ? other : region, int kind = born;
    if (born == 3) kind = choice ? 2 : 1;
    if (owner && target && target.born == 3 && f.sink in %(heap raw)) {
      struct Fact pooled = *target;
      pooled.region = target.other;
      pooled.born = 2;
      reported |= _check(f, target, owner, kind, !reported);
      reported |= _check(f, &pooled, owner, kind, !reported);
    }
    else
      reported |= _check(f, target, owner, kind, !reported);
  }
  return reported;
}

static int _check(Flow &f, Fact target, Region region, int born, int report) {
  if (_copies((*f.w), f.type, f.value) && !(born & 2) &&
      (!region || region.kind != <pool>))
    return 0;
  if (!region) {
    if (f.sink == <return>) f.w.fresh |= born;
    return 0;
  }
  Region cleanup = _cleanup(region.acquired);
  if (cleanup && _check(f, target, cleanup, 1, report)) return 1;
  if (region.closed) {
    if (report) {
      String subject = _subject((*f.w), f.value, f.named, f.fact);
      $warn.region_use_ended(f, f.w.origin, subject, region);
    }
    return 1;
  }
  if (region.kind == <local>) return 0;
  String exit = _exit_reason(f, target, region);
  if (!exit) return 0;
  if (report) {
    String subject = _subject((*f.w), f.value, f.named, f.fact);
    // lint: allow one-statement-braces ST-1: macro emits declaration and call
    if (region == f.w.frame) {
      $warn.region_local_escape(f, f.w.origin, subject, exit);
    }
    else
      $warn.region_escape(f, f.w.origin, subject, exit, region);
  }
  return 1;
}

static String _exit_reason(Flow &f, Fact target, Region region) {
  switch (f.sink) {
    case <return>: return reason_returned;
    case <static>: return reason_static_store;
    case <local>:
      return target.depth < region.depth
        ? reason_local : NULL;
    default:
      /* A raw store records possible escape, not retention after return.
         Audit, meta, and strict walks check the frame escape. */
      if (f.sink == <raw> && region == f.w.frame &&
          !f.w.audit && !f.w.meta && !f.w.strict &&
          (!target || target.param >= 0))
        return NULL;
      if (!target) return reason_pointer;
      if (target.param >= 0) return reason_parameter;
      if (target.region == region) return NULL;
      if (_cleanup(target.acquired) == region ||
          (target.region && _cleanup(target.region.acquired) == region))
        return NULL;
      // Every region a function opens ends before its own storage.
      if (target.region)
        return region == f.w.frame ? NULL : reason_other;
      return reason_outer;
  }
}

// warnings

module void _warn(
  Walk &w, Symbol code, int origin, List binding, String message,
  List @notes) {
  if (Compiler.generated_scope(Ast.binding_spelling(binding))) {
    String note = w.c.macro_local_note(w.c.fact(%(macro-local $binding)));
    if (note) notes = notes ? notes.append($(%"($note)")) : $(note);
  }
  w.warnings.push(
    w.audit ? $(w.function, code, origin, message, notes)
            : $(code, origin, message, notes));
}

static List _opened(Walk &w, Region region) {
  List location = w.c.origin_location(region.origin);
  return %("region opened at line $(location.assoc(<line>).int())");
}

/* How a warning names the value that leaves: a local by its name, and an
   address by the local it borrows from. A callee may hand back the address
   it was given or one inside it. */
module String _subject(Walk &w, Var value, List named, Fact fact) {
  if (_under_casts(value) ~= $Ast.lambda_pattern())
    return "a closure";
  if (!named) return "a fresh allocation";
  String name = _local_name(w, named);
  Var own = w.facts[named];
  if (own is not void && own.pointer() == fact) return name;
  List arguments = NULL;
  if (_callee_of(w.c, value, arguments)) return %"an address from $name";
  if ((fact ? fact.place : NULL) ~= %(ident *))
    return %"the address of $name";
  return %"an address inside $name";
}

module String _local_name(Walk &w, List binding) {
  String name = w.c.source_binding_name(binding);
  return name ? %"'$name'" : "a generated local";
}
