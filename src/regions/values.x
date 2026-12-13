/*  values.x -- storage identities and allocation owners */

module Var Fact.var(Fact fact) => Var.new(<p48>, fact);
module Fact Var.fact(Var value) => value.pointer();
static protocol Var(Fact) as void *;

// store targets

/* The sink a store through `base` reaches. A struct local is its own
   storage; a pointer local reaches the storage it was given, and a pointer
   taken with `&x` reaches `x`. */
module Symbol _sink_of(Fact base, int through, Fact &target) {
  if (through && base && base.points) {
    base = base.points;
    through = 0;
  }
  int own = base && base.param < 0 && !base.born;
  target = through && own ? NULL : base;
  return !through && own ? <local> : <heap>;
}

// births and summaries

/* The region fresh storage an expression makes is born in, with `born`
   set; NULL with `born` set is the caller's active region. A mixed
   Scope/Pool result keeps its Pool region in `other`. `type` is the
   declared type a compound literal initializes, or NULL for its own. */
module Region _birth(
  Walk &w, Var value, Type type, int &born, Region &other,
  Acquired &acquired) {
  List arguments = NULL;
  String callee = _callee_of(w.c, value, arguments);
  born = 1;
  other = NULL;
  acquired = NULL;
  match (callee ? _effect(w, callee) : void) {
    case %(alloc slot): return _allocate_in(w, _slot(w, arguments.car()));
    case %(alloc pool): return _pooled(w, born);
    case %(alloc final) if (w.meta): return w.frame;
    case %(alloc *): return _active(w);
    case %(free pool): return _pooled(w, born);
  }
  match (_under_casts(value)) {
    case $lambda_captured(?body, *captures, *params):
      return _captured_birth(w, captures, born, other, acquired);
  }
  match (_unwrap(value)) {
    case %(cons *): return _pooled(w, born);
    case $($array_value(*items)):
      return _active(w);
    case $($map_value(*rows)):
      return _active(w);
    // A native (Array){0} initializes a null handle. Empty braces allocate.
    case %(composite (commas ?item)) if (_empty(item)): break;
    case %(composite *)
      if (_value_class(w, type ? type : _expression_type(value)) ==
          <container>):
      return _active(w);
    // Lowering calls the sliced type's getslice.
    case %(slice (expr (?(String name)) ?) *):
      return _summary_birth(w, %"$(name)_getslice", born, other);
  }
  if (callee) return _summary_birth(w, callee, born, other);
  born = 0;
  return NULL;
}

static Region _summary_birth(
  Walk &w, String callee, int &born, Region &other) {
  int owner = _summary(w, callee).car().int();
  if (owner == 3) {
    born = owner;
    other = _innermost(w, <pool>);
    return _active(w);
  }
  if (owner & 2) return _pooled(w, born);
  if (owner & 1) return _active(w);
  born = 0;
  return NULL;
}

/* A pool value remains pooled even without a local bracket: a caller may
   open one around a helper call. */
static Region _pooled(Walk &w, int &born) {
  Region pool = _innermost(w, <pool>);
  born = 2;
  return pool;
}

/* Keep the first captured value with an owner. A reference to a local
   also borrows its cell. Moving the Func leaves each cell where the
   local was declared, even when another capture supplied the owner. */
static Region _captured_birth(
  Walk &w, List captures, int &born, Region &other, Acquired &acquired) {
  Fact first = NULL;
  List cells = NULL;
  foreach (List capture in captures)
    match (capture) case %(capture ? ?(Type type) ?captured): {
      Var place = _address_of(captured);
      Fact fact = _fact_of(w, place is void ? captured : place, NULL);
      if (!fact) continue;
      if (type.is_reference() && place is not void) {
        Region cell = _storage(w, fact.declared);
        if (cell) cells = cons((void *) cell, cells);
      }
      if (!first && (fact.born || fact.region || fact.other ||
                     _cleanup(fact.acquired)))
        first = fact;
    }
  if (first) {
    if (first.born) born = first.born;
    other = first.other;
    acquired = first.acquired;
  }
  /* Keep the captured value's cleanup first at equal depth. Give the
     closure its own list so it adds no cleanup to that value. */
  if (cells)
    acquired = acquired.append($(Scope.memdup(&cells, sizeof cells)));
  return first ? first.region : _active(w);
}

/* What a destination of `type` receives from `value`: fresh storage when it
   boxes or converts the value into new storage, otherwise the value's own
   facts or those of the argument a call hands back. */
module Fact _received(Walk &w, Var value, Type type, List &?named) {
  if (_boxes(w, type, value)) return _box(w);
  Fact fact = _value_fact(w, value, named);
  return fact ? fact : _returned_argument(w, value, named);
}

/* The argument a callee hands back as its result, when that argument is a
   parameter or region-born, so the result keeps its identity. A parameter
   that boxes or converts its argument hands back the storage the call
   made. */
static Fact _returned_argument(Walk &w, Var value, List &?named) {
  List arguments = NULL;
  String callee = _callee_of(w.c, value, arguments);
  List types = _parameter_types(value);
  match (_unwrap(value)) {
    case %(getindex ?base ?index): {
      Type receiver = _expression_type(base);
      List resolved = w.c.resolve_protocol_member(receiver, "getindex");
      if (resolved) {
        callee = Ast.binding_spelling(resolved.car());
        arguments = $(base, index);
        Type signature = resolved.cadr();
        types = signature.car().list().cadr();
      }
    }
  }
  if (!callee) return NULL;
  foreach (List row in _summary(w, callee).cadr()) {
    (Var source, Var target) = row;
    int elements = 0, index = _argument_index(source, elements);
    if (target != <return> || index >= arguments.len()) continue;
    Type type = NULL;
    Var argument = _passed(types, arguments, index, type);
    Fact fact = _boxes(w, type, argument) ? _box(w)
                                          : _fact_of(w, argument, named);
    if (fact && elements) return _element_fact(w, fact);
    if (fact && (fact.param >= 0 || fact.born || fact.region || fact.other ||
                 _cleanup(fact.acquired)))
      return fact;
  }
  return NULL;
}

/* Element reads retain the allocation owner, not a deferred release of
   the container handle. Summaries keep this distinction for parameters. */
module Fact _element_fact(Walk &w, Fact fact) {
  if (fact.element) return fact;
  Fact element = _new_fact(w, NULL, fact.param);
  *element = *fact;
  element.element = 1;
  element.region = fact.allocation;
  element.acquired = NULL;
  return element;
}

/* An element source is one parameter index, never a nested access path. */
module int _argument_index(Var source, int &elements) {
  if (source ~= %(element ?index)) {
    elements = 1;
    return index;
  }
  return source;
}

/* The box or converted value a destination makes is fresh storage of the
   active region. */
static Fact _box(Walk &w) {
  Fact box = _new_fact(w, NULL, -1);
  box.born = 1;
  box.region = _active(w);
  box.allocation = box.region;
  return box;
}

// facts and regions

/* What is known about a value that is returned, stored, or passed on. A
   local C array there decays to the address of its first element, which
   is the function's own storage. */
module Fact _value_fact(Walk &w, Var value, List &?named) {
  Fact fact = _fact_of(w, value, named);
  Type type = _expression_type(value);
  if (!fact || fact.param >= 0 || !type || !type.is_array()) return fact;
  match (_unwrap(value)) case %(ident *fields):
    return _borrow(w, value, named);
  return fact;
}

/* Accepts `&local` or a `Scope *` local. */
module Fact _slot(Walk &w, Var argument) {
  Fact fact = _fact_of(w, _address_of(argument), NULL);
  if (fact) return fact;
  fact = _fact_of(w, argument, NULL);
  return fact && fact.points ? fact.points : fact;
}

module Fact _base(Walk &w, Var place, int &through) {
  through = 1;
  match (_unwrap(place)) {
    case %(op (!quote ->) ?base ?): {
      Fact fact = _fact_of(w, base, NULL);
      if (!fact) fact = _base(w, base, through);
      through = 1;
      return fact;
    }
    case %(op (!quote .) ?base ?):
      return _base(w, base, through);
    case %(op (!quote *) ?base):
      return _fact_of(w, base, NULL);
    case $($indexed(%(!set ?base (expr ?type ?)), ?)):
      return _indexed_base(w, base, type, through);
    case %(getindex (!set ?base (expr ?type ?)) ?):
      return _indexed_base(w, base, type, through);
    case %(ident ?binding): {
      through = 0;
      return _fact_of(w, place, NULL);
    }
    /* A compound literal is storage of the block the store is in. */
    case %(composite *): {
      through = 0;
      return _new_fact(w, NULL, -1);
    }
  }
  return NULL;
}

/* The local a store target's storage belongs to. `through` is zero when
   the store writes the local itself and one when it writes storage the
   local reaches. */
static Fact _indexed_base(Walk &w, List base, Type type, int &through) {
  Fact fact = _fact_of(w, base, NULL);
  if (!fact) {
    /* An inline array belongs to its containing object. A pointer field
       names separate storage; its object's identity does not describe the
       untracked pointee. */
    if (type.is_array()) return _base(w, base, through);
    through = 1;
    return NULL;
  }
  /* A C array local owns its elements; a parameter is a pointer. */
  through = !type.is_array() || fact.param >= 0;
  return fact;
}

/* The storage `&place` borrows. A local, a parameter, or a compound
   literal is this function's own storage; a place reached through a
   pointer is storage that pointer holds. `named` is the local the place
   is part of. */
static Fact _borrow(Walk &w, Var place, List &?named) {
  int through = 0;
  Fact base = _fact_of(w, place, named);
  if (!base) base = _base(w, place, through);
  if (!base) return NULL;
  if (named)
    if (!named) named = _root(place);
  Fact borrow = _new_fact(w, NULL, -1);
  borrow.points = base;
  borrow.place = _unwrap(place);
  borrow.region = through ? base.region : w.frame;
  borrow.other = through ? base.other : NULL;
  borrow.born = through ? base.born : 0;
  if (through && !base.empty) borrow.acquired = _acquired(base);
  if (through) borrow.param = base.param;
  return borrow;
}

/* What is known about the local an expression names or the storage an
   address borrows, through the `Var` wrappers that pass their argument
   through and either arm of `?:`, preferring an arm with a region. */
module Fact _fact_of(Walk &w, Var expression, List &?named) {
  Var inner = _unwrap(expression);
  match (inner) {
    case %(ident (!set ?binding (binding ? ?))): {
      if (named) named = binding;
      Var found = w.facts[binding];
      return found is void ? NULL : found;
    }
    case %(op (!quote &) ?place):
      return _borrow(w, place, named);
    case %(op (!quote ?) ? ?yes ?no): {
      List yes_name = NULL, no_name = NULL;
      Fact fact = _fact_of(w, yes, yes_name);
      Fact other = _fact_of(w, no, no_name);
      if (other && (!fact ||
          ((other.region || other.other || _cleanup(other.acquired)) &&
           !fact.region && !fact.other && !_cleanup(fact.acquired)))) {
        fact = other;
        yes_name = no_name;
      }
      if (!fact) return NULL;
      if (named) named = yes_name;
      return fact;
    }
  }
  List arguments = NULL;
  String callee = _callee_of(w.c, inner, arguments);
  if (!callee || _effect(w, callee) != %(wrap)) return NULL;
  return _fact_of(w, arguments.car(), named);
}

/* The local a place is part of, or NULL. */
module List _root(Var place) {
  while (1)
    match (_unwrap(place)) {
      case %(ident (!set ?binding (binding ? ?))): return binding;
      case %(op ? ?base *): place = base;
      case $($indexed(?base, ?selector)): place = base;
      case %(getindex ?base ?): place = base;
      default: return NULL;
    }
}

module Fact _new_fact(Walk &w, List binding, int param) {
  Fact fact = xmalloc(sizeof(struct Fact));
  *fact = (struct Fact) {.depth = w.depth, .origin = w.origin, .param = param};
  if (binding) {
    fact.declared = _current_scope(w);
    w.facts[binding] = fact;
  }
  return fact;
}

module int _closed(Region region) {
  if (!region) return 0;
  Region cleanup = _cleanup(region.acquired);
  return region.closed || (cleanup && cleanup.closed);
}

/* The first cleanup that can end the value: an ended registration, or
   the innermost registration that still owns it. */
module Region _cleanup(Acquired acquired) {
  Region first = NULL;
  foreach (void *cell in acquired) {
    List *cleanups = cell;
    foreach (void *entry in *cleanups) {
      Region region = entry;
      if (!region.kind) continue;
      if (region.closed) return region;
      if (!first || region.depth > first.depth) first = region;
    }
  }
  return first;
}

/* A known empty handle has no identity to share with another empty slot. */
module int _empty(Var value) {
  match (_unwrap(value)) {
    case %(ident (binding ? "NULL")): return 1;
    case %(literal ?ltype ?text): {
      Type type = ltype;
      unsigned long long number;
      return type.integer_literal_magnitude(text, number) && !number;
    }
  }
  return 0;
}

/* `fact` now belongs to `region`, or to an owner outside this function. */
module void _move(Fact fact, Region region) {
  fact.allocation = region;
  fact.region = region;
  fact.other = NULL;
  fact.born = 0;
  fact.param = -1;
}

module Region _open_region(Walk &w, Symbol kind, Fact slot) {
  Region region = xmalloc(sizeof(struct Region));
  *region = (struct Region) {kind, w.depth, w.origin, 0, slot, w.open};
  return w.open = region;
}

module Region _innermost(Walk &w, Symbol kind) {
  Region region = w.open;
  while (region && (region.closed || region.kind != kind))
    region = region.outer;
  return region;
}

/* Recording a declaration beside a pushed slot does not fill the slot.
   Only an allocation, including a shared cell, uses its storage. */
static Region _current_scope(Walk &w) {
  Region region = w.open;
  while (region && (region.closed ||
         (region.kind != <scope> && region.kind != <slot>)))
    region = region.outer;
  return region;
}

static Region _storage(Walk &w, Region region) {
  return region && region.kind == <slot>
    ? _allocate_in(w, region.slot) : region;
}

static Region _active(Walk &w) => _storage(w, _current_scope(w));

/* An allocation fills an empty Scope slot. A deferred destroy may already
   own that slot, but a copy of its earlier NULL did not acquire this Scope. */
module Region _allocate_in(Walk &w, Fact slot) {
  Region owner = _owner(w, slot);
  if (owner) {
    slot.empty = 0;
    owner.acquired = _acquired(slot);
  }
  return owner;
}

module Acquired _acquired(Fact fact) {
  if (!fact.acquired) fact.acquired = $(xcalloc(1, sizeof(List)));
  return fact.acquired;
}

module Acquired _join_acquired(Acquired left, Acquired right) {
  if (!left || left == right) return right;
  foreach (Var identity in right)
    if (!(identity in left)) left = cons(identity, left);
  return left;
}

/* The region a Scope local's own storage forms. It ends at `Scope.destroy`
   or at the block end of a deferred destroy; until one is seen, the
   storage can outlive the function, so its values report only a read after
   the end. A caller's or static slot has none. */
module Region _owner(Walk &w, Fact slot) {
  if (!slot || slot.param >= 0) return NULL;
  if (!slot.owner) {
    slot.owner = xmalloc(sizeof(struct Region));
    *slot.owner = (struct Region) {<local>, slot.depth, slot.origin};
  }
  return slot.owner;
}

// canonical forms the pass reads

/* Removes casts and parentheses, retaining the final typed expression. */
module Var _under_casts(Var value) {
  while (1) {
    match (value) {
      case %(expr ? (parens ?inner)): value = inner;
      case %(expr ? (cast ? ?inner)): value = inner;
      case %(parens ?inner): value = inner;
      case %(cast ? ?inner): value = inner;
      default: return value;
    }
  }
}

/* A declarator initializer shares the operator but is not an assignment. */
module List _source_assignment(Var value) {
  match (value) {
    case $($assigned(%(bind *), ?)): return NULL;
    case $($assigned(?target, ?stored)): return $(target, stored);
  }
  return NULL;
}

/* The place `&place` names, or void. */
module Var _address_of(Var value) {
  match (_unwrap(value))
    case %(op (!quote &) ?place): return place;
  return void;
}

/* The C name a call names directly, or NULL for a call through a value.
   A conversion the resolver already inserted, such as the box of a wide
   number in a List literal, names its runtime function by spelling.
   `arguments` omits the marker an empty argument list parses to. */
module String _callee_of(Compiler c, Var value, List &arguments) {
  match (_source_call(_unwrap(value))) case %(?function ?rows): {
    arguments = rows;
    return _direct_name(c, function);
  }
  return NULL;
}

module String _direct_name(Compiler c, Var function) {
  if (function is <string>) return function;
  while (1)
    match (function) {
      case %(expr ?(List type) (ident ?binding))
        if (type.type().is_function()): return c.emitted_binding_name(binding);
      case %(expr ? $($grouped(?inner))): function = inner;
      default: return NULL;
    }
}

module List _binding_of(Var value) {
  match (_unwrap(value)) case %(ident (!set ?binding (binding ? ?))):
    return binding;
  return NULL;
}

/* Direct calls retain their callee's resolved signature. */
module List _parameter_types(Var call) {
  match (_source_call(_unwrap(call)))
    case %((expr ((func ?parameters) *) ?) *): return parameters;
  return NULL;
}

/* The parser's empty argument marker represents no arguments. */
module List _source_call(Var value) {
  match (value)
    case $($called(?callee, *rows)): {
      if (rows ~= %((expr ? ()))) rows = NULL;
      return $(callee, rows);
    }
  return NULL;
}

/* The storage an expression names, without the wrappers that keep it. */
module Var _unwrap(Var value) {
  while (1)
    match (value) {
      case %(expr ? ?inner): value = inner;
      case %(cast ? ?inner): value = inner;
      case $Macro.content_pattern($grouped, %(?inner)): value = inner;
      default: return value;
    }
}

/* The argument a call passes at `index`, and the type it passes it as. A
   reference parameter receives the address of the object its argument
   names, as `&object` passes it to a pointer; an argument that is itself
   a reference is already that address. */
module Var _passed(List types, List arguments, int index, Type &type) {
  Var argument = arguments[index];
  Var declared = types[index];
  /* The Type destination maps other value tags to nil. */
  type = declared;
  if (!type.is_reference()) return argument;
  Type given = _expression_type(argument);
  if (given.is_reference()) return argument;
  Type object = cdr(type);
  type = object.reference();
  return %(expr $type (op & $argument));
}

/* Whether a destination of `type` copies `value` rather than keeping it: a
   canonical destination, or a `Var`, which boxes a C string as a fresh
   String. */
module int _copies(Walk &w, Type type, Var value) {
  if (_value_class(w, type) == <canonical>) return 1;
  if (!type || !w.c.sym.is_var_type(type)) return 0;
  Type source = _expression_type(value);
  return source.is_char_pointer_like();
}

/* Whether a destination of `type` makes fresh storage from `value`. A `Var`
   boxes a number of one of the five wide families, which do not fit beside
   the tag. Another type converts a value of another named type through the
   converter the transform inserts, which allocates when the runtime table
   says so, as `List_array` does for an `Array` given a `List`. A `Var` value
   is read through its payload instead. */
static int _boxes(Walk &w, Type type, Var value) {
  Type given = _expression_type(value);
  if (w.c.sym.is_var_type(type))
    return w.c.sym.var_tag_for_type(given, NULL) in
      %(long ulong llong ullong ldouble);
  if (!type || !given || given == type || !given.is_typedef_name() ||
      w.c.sym.is_var_type(given))
    return 0;
  List arguments = NULL;
  List call = w.c.converter_call(
    value, given.canonicalize(), type.canonicalize());
  return call && _effect(w, _callee_of(w.c, call, arguments)) == %(alloc);
}

/* A canonical type's values belong to their pool; a container type's
   compound literal allocates. */
module Symbol _value_class(Walk &w, Type type) {
  Symbol tag = w.c.sym.var_tag_for_type(type, NULL);
  if (tag in %(string list symbol)) return <canonical>;
  return tag in %(map array block buffer) ? <container> : 0;
}

/* Whether `value` or a destination of `type` is a number: an integer,
   floating, or enum type. A number holds no address the program can follow
   without a cast back, so no storage facts propagate with it. A wide number
   that a `Var` destination boxes is fresh storage instead. */
module int _number(Walk &w, Type type, Var value) {
  if (_boxes(w, type, value)) return 0;
  Type given = _expression_type(value);
  return (type && w.c.sym.resolve_numeric_type(type)) ||
         (given && w.c.sym.resolve_numeric_type(given));
}

module List _expression_type(Var value) {
  match (value) case %(expr ?type ?): return type;
  return NULL;
}
