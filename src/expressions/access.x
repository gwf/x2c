/*  access.x -- indexing and member lookup */

static keyword loop $private.loop;

// indexing and slices

/* Resolves the exact nominal getter shared by bracket admission and lowering.
    A collection getter's own body uses the inherited implementation instead.
*/
List _x2c_nominal_getindex(Compiler c, Type type) {
  if (!type.is_typedef_name()) return NULL;
  if (type ~= %(?(String nominal))) {
    String source = %"$(nominal)_getindex";
    if (source == c.fn_name && _collection_index_type(c, type)) return NULL;
    Type signature = c.sym.get($(source));
    if (signature ~= %((func ($type ?)) *))
      return $(c.sym.reference($(source), NULL), signature);
  }
  return NULL;
}

// member completion

/** Returns sorted visible field and method names that resolve on `receiver`
    through `access`.
*/
List Compiler.postfix_completions(Compiler c, Type receiver, Symbol access) {
  Map seen = {};
  Array names = auto [], accepted = [];
  Type fields = c.sym.resolve_key(receiver);
  if (fields.is_pointer()) fields = fields.dereference();
  _completion_fields(c, fields, seen, names, {});
  if (access == <.>) _completion_methods(c, receiver, seen, names);
  names.sort();
  foreach (String name in names) {
    List resolution = c.resolve_postfix_member(
      receiver, $(name), access, 1, NULL);
    if (resolution ~= %((!or field method) ? ?)) accepted.push(name);
  }
  return accepted.list_free();
}

// member lookup

/** Resolves one field or method selection without consuming parser tokens.
    `field` is a single-name `List` and `access` is `.` or `->`. The result is
    a `(field access type)`, `(method binding signature)`, or `(ambiguous ...)`
    row, or NULL when no member is visible. Method lookup is enabled only by
    `call_context` and records the selected binding in `c.sym`. Optional
    `binding` receives the selected field or method identity, or NULL.
*/
List Compiler.resolve_postfix_member(
  Compiler c, Type receiver_type, List field, Symbol access,
  int call_context, List &?binding) {
  if (binding) binding = NULL;
  if (receiver_type.is_optional_reference())
    $fail.expressions_optional_ref_access(c, c.token);
  Type type = receiver_type.canonicalize();
  if (access == <"->">)
    return _field_member(c, receiver_type, field, <"->">, binding);
  int hops = 0, tagged = 0;
  while (type) {
    if (call_context && _method_owner(type)) {
      List method = _method_member(c, receiver_type, type, field);
      if (method) {
        if (binding) match (method)
          case %(method ?selected ?): binding = selected;
        return method;
      }
    }
    if (type.is_pointer())
      return _field_member(c, receiver_type, field, <"->">, binding);
    if (type.is_aggregate()) {
      List member = _field_member(c, receiver_type, field, <.>, binding);
      if (member || !call_context) return member;
    }
    type = _next_method_type(c, type, hops, tagged);
  }
  return NULL;
}

// indexing and member lookup

static int _collection_index_type(Compiler c, Type type) =>
  c.sym.is_named_value_type(type, "List") || c.sym.is_string_type(type) ||
  c.sym.is_array_type(type) || c.sym.is_map_type(type);

/* A field inherits its containing object's qualifiers, not its pointer's. */
static List _field_member(
  Compiler c, Type receiver, List field, Symbol access, List &?binding) {
  Type object = access == <"->">
    ? c.sym.normalize_declared_type(receiver).dereference() : receiver;
  Type declared = c.sym.lookup_field(object, field, binding);
  return declared ? %(field $access $declared) : NULL;
}

static List _method_member(
  Compiler c, Type receiver_type, Type type, List field) {
  String method = %"$(type.base_type().car())_$(field.car())";
  Type signature = c.sym.get($(method));
  List binding = signature
    ? NULL : _package_static_method(c, method, signature);
  int rejected =
    c.protocol_rejects_direct_member(type, field.car().str());
  if (signature && !rejected) {
    if (!binding) binding = c.sym.reference($(method), NULL);
    signature = _receiver_relative_signature(
      c, binding, signature, receiver_type);
    return %(method $binding $signature);
  }
  List imported = rejected ? NULL : _imported_method(c, method, receiver_type);
  if (imported) return imported;
  List resolved = c.exact_protocol_member(type, field.car().str());
  if (!resolved) return NULL;
  (List method_binding, Type method_signature) = resolved;
  return %(method $method_binding $method_signature);
}

/* A static method on a package type takes the source spelling of its
   owner. Ordinary lookup applies the current file's visibility rules. */
static List _package_static_method(
  Compiler c, String method, Type &signature) {
  if (!c.package) return NULL;
  String source = method.remove_prefix(%"$(c.package)__");
  if (source == method) return NULL;
  Type declared = NULL;
  List binding = c.sym.lookup($(source), declared);
  if (!declared.is_function() || !c.sym.is_file_static(binding)) return NULL;
  signature = declared;
  return binding;
}

/* Find a method that an imported package adds to an external receiver. The
   package names are sorted so an ambiguous call reports deterministically. */
static List _imported_method(Compiler c, String method, Type receiver) {
  List packages = c.imported_providers(method);
  if (!packages) return NULL;
  if (packages.cdr()) return cons(<ambiguous>, packages);

  String spelling = %"$(packages.car())__$method";
  Type signature = c.sym.get_exact($(spelling));
  List binding = c.sym.reference($(spelling), NULL);
  signature = _receiver_relative_signature(c, binding, signature, receiver);
  return %(method $binding $signature);
}

static Type _receiver_relative_signature(
  Compiler c, List binding, Type signature, Type receiver) {
  String spelling = Ast.binding_spelling(binding);
  if (!spelling) return signature;
  Type relative = c.sym.get_exact(%(self $spelling));
  if (!relative) return signature;
  Type base = receiver.canonicalize().base_type();
  if (!base || base.len() != 1) return signature;
  return relative.search_replace(<self>, base.car());
}

static void _completion_fields(
  Compiler c, Type type, Map seen, Array names, Map visited) {
  type = c.sym.resolve_key(type);
  if (!type || !type.is_aggregate_tag() || type in visited) return;
  visited[type] = 1;
  List order = c.sym.field_order(type);
  foreach (List row in order ? order.cdr() : NULL) {
    String name = row.car();
    if (name) _completion_add(seen, names, name);
    else _completion_fields(c, row.cadr(), seen, names, visited);
  }
}

static void _completion_methods(
  Compiler c, Type receiver, Map seen, Array names) {
  Type type = receiver.canonicalize();
  int hops = 0, tagged = 0;
  while (type) {
    if (_method_owner(type)) {
      String owner = type.base_type().car();
      _completion_owner_methods(c, %"$(owner)_", seen, names);
      foreach (String name in c.protocol_member_names(type))
        _completion_add(seen, names, name);
    }
    type = _next_method_type(c, type, hops, tagged);
  }
}

static int _method_owner(Type type) =>
  !type.is_aggregate() && (type.is_typedef_name() || type.is_builtin());

/* Lookup and completion follow the same typedef owner from an aggregate. */
static Type _next_method_type(Compiler c, Type type, int &hops, int &tagged) {
  if (type.is_pointer()) return NULL;
  if (type.is_aggregate()) return !tagged++ ? _tag_typedef(c, type) : NULL;
  return c.sym.next_typedef(type, hops).canonicalize();
}

/* A receiver spelled `struct T` or `union T` reaches the methods of the
   typedef that names the same aggregate: `T` itself, as the usual
   `typedef struct T {...} T;` declares, or else the only typedef declared
   directly as that aggregate. */
module Type _tag_typedef(Compiler c, Type aggregate) {
  if (aggregate ~= %(? ?(String tag))) {
    Type name = $(tag), declared = c.sym.get(%(typedef $tag));
    if (declared && c.sym.resolve_key(declared) == aggregate) return name;
  }
  return c.sym.sole_typedef(aggregate);
}

/* Functions named `Owner_name`, or `package__Owner_name` for an imported
   package, among the visible symbols. */
static void _completion_owner_methods(
  Compiler c, String prefix, Map seen, Array names) {
  foreach (List row in c.sym.visible_symbols()) {
    (String spelling, Var raw) = row;
    if (raw is not <list>) continue;
    Type signature = raw;
    /* Only function Types contribute method names. */
    if (!signature.is_function()) continue;
    if (spelling.startswith(prefix))
      _completion_add(seen, names, spelling.remove_prefix(prefix));
    foreach (String (package, _) in c.package_roots) {
      String imported = %"$(package)__$prefix";
      if (spelling.startswith(imported))
        _completion_add(seen, names, spelling.remove_prefix(imported));
    }
  }
}

static void _completion_add(Map seen, Array names, String name) {
  if (!name || name in seen) return;
  seen[name] = 1;
  names.push(name);
}

/* Dynamic update helpers take a writable native address rather than leaving
   those requirements for the C assignment operator to check. */
module void _check_dynamic_target(Compiler c, List target, Token origin) {
  match (target) {
    case %(expr ? (getindex ? ?)): return;
    case %(expr ? $($grouped(?inner))):
      return _check_dynamic_target(c, inner, origin);
  }
  Type type = c.sym.normalize_declared_type(target.cadr());
  if (_x2c_type_const(type)) $fail.expressions_dynamic_const(c, origin);
  if (!_is_addressable(c, target))
    $fail.expressions_dynamic_address(c, origin);
}

/** Reports whether `binding`, read as `type`, is an enumerator: a constant
    of its enum rather than an object. An included header's enumerator is
    known by its enum's member list.
*/
int Compiler.names_enumerator(Compiler c, List binding, Type type) {
  if (%(enum-value $binding) in c.semantic_binding_facts()) return 1;
  if (!type.is_enum() || c.sym.binding_is_local(binding)) return 0;
  Type definition = c.sym.get(%(@type "enumerators"));
  return definition.has_enumerator(Ast.binding_spelling(binding));
}

module int _is_addressable(Compiler c, List expression) {
  match (expression) {
    case %(expr ?type (ident ?binding)): {
      Map facts = c.semantic_binding_facts();
      Type declared = facts[%(type $binding)];
      return !(%(lambda-snapshot $binding) in facts) &&
             !c.names_enumerator(binding, type) &&
             !(declared ~= %(* register *));
    }
    case %(expr ? $($indexed(?receiver, ?selector))):
      return !c.sym.normalize_declared_type(receiver.cadr()).is_array() ||
             _is_addressable(c, receiver);
    case %(expr ? (op (!quote *) ?operand)): return 1;
    case %(expr ? (op (!quote ->) ?receiver ?field)): return 1;
    // A compound literal is an lvalue (C 6.5.2.5).
    case %(expr ? (cast ? (expr ? (composite *)))): return 1;
    case %(expr ? $($grouped(?base))):
      return _is_addressable(c, base);
    case %(expr ? (op . ?base ?)):
      return _is_addressable(c, base);
  }
  return 0;
}

module List _resolve_indexed(
  Compiler c, List receiver, List selector, Token origin) {
  receiver = c.resolve_expression(receiver, origin);
  selector = c.resolve_expression(selector, origin);
  Type receiver_type = receiver.cadr();
  if (receiver_type.is_optional_reference())
    $fail.expressions_optional_ref_index(c, origin);
  if (_deferred_receiver(receiver) || _deferred_receiver(selector))
    return %(expr (<macro-expr>) (index $receiver $selector));
  List resolved = _postfix_index_expression(c, receiver, selector);
  if (resolved) return resolved;
  // A field of a foreign struct has no x2c type; C indexes it alone.
  if (!receiver_type &&
      receiver ~= %(expr () (op (!or . ->) * *)))
    return %(expr () (index $receiver $selector));
  if (receiver ~= %(expr () (ident ?binding)))
    $fail.expressions_receiver_unresolved(
      c, origin, Ast.binding_spelling(binding));
  $fail.expressions_index_unsupported(c, origin, receiver_type);
}

static List _postfix_index_expression(Compiler c, List expr, List index) {
  Type type = expr.cadr(), element = type.dereference();
  if (element) return %(expr $element (index $expr $index));
  type = type.canonicalize();
  if (!type.is_typedef_name()) return NULL;
  return _typedef_index(c, expr, index, type);
}

static List _typedef_index(Compiler c, List expr, List index, Type type) {
  int collection = _collection_index_type(c, type);
  List resolved = _x2c_nominal_getindex(c, type);
  if (!resolved && collection)
    resolved = c.resolve_protocol_member(type, "getindex");
  Type signature = resolved ? resolved.cadr() : NULL;
  // The result type may span several elements, as a pointer's does.
  if (signature ~= %((func (!set ?params (?receiver ?))) *) &&
      (collection || receiver == type))
    return _getindex_expression(c, expr, index, params, signature.cdr());
  return _native_index(c, expr, index, type);
}

/* The matched getter signature supplies its two-parameter List and its
   result type. */
static List _getindex_expression(
  Compiler c, List expr, List index, List params, Type rtype) {
  Type key = params.cadr(), supplied = index.cadr();
  if (key.is_integral() && c.sym.is_named_value_type(supplied, "Symbol"))
    $fail.expressions_index_symbol(c, c.token);
  return %(expr $rtype (getindex $expr $index));
}

static List _native_index(Compiler c, List expr, List index, Type type) {
  Type native = _index_native_type(c, expr.cadr());
  Type shape = native.canonicalize();
  // A boxable handle to a record has no C array reading.
  if (shape.is_pointer() && shape.dereference().is_aggregate() &&
      type.var_tag())
    $fail.expressions_index_missing(c, c.token, type);
  // A typedef of a plain C pointer indexes as that pointer; `String` and
  // its aliases keep their protocol reading.
  if (shape.is_array() ||
      (shape.is_pointer() && !c.sym.is_string_type(type)))
    return %(expr $(native.dereference()) (index $expr $index));
  return NULL;
}

// Resolve the outer aliases without reducing the indexed element type.
static Type _index_native_type(Compiler c, Type native) {
  int hops = 0;
  loop {
    Type key = native.canonicalize();
    if (!key.is_bare_typedef_name() && !key.is_typedef()) break;
    Type next = c.sym.next_typedef(key, hops);
    if (!next) break;
    native = next.qualify(native);
  }
  return native;
}

module List _getindex(Resolve &r, List receiver, List selector) =>
  %(expr $(r.type)
    (getindex $(r.c.resolve_expression(receiver, r.origin))
              $(r.c.resolve_expression(selector, r.origin))));

module List _slice(Resolve &r, List slice) {
  (List receiver, List start, List stop, List step) = slice.cdr();
  receiver = r.c.resolve_expression(receiver, r.origin);
  if (start) start = r.c.resolve_expression(start, r.origin);
  if (stop) stop = r.c.resolve_expression(stop, r.origin);
  if (step) step = r.c.resolve_expression(step, r.origin);
  List operation = %(slice $receiver $start $stop $step);
  if (r.type === %(<macro-expr>))
    operation = r.c.anchor_origin(operation, r.origin);
  return %(expr $(receiver.cadr()) $operation);
}

module List _member(Resolve &r, Var operator, List receiver, List field) {
  receiver = r.c.resolve_expression(receiver, r.origin);
  Type receiver_type = receiver.cadr();
  List resolution = r.c.resolve_postfix_member(
    receiver_type, field, operator, 0, NULL);
  if (resolution ~= %(field ?access ?field_type))
    return %(expr $field_type (op $access $receiver $field));
  Type type = _deferred_receiver(receiver) ? %(<macro-expr>) : NULL;
  return %(expr $type (op $operator $receiver $field));
}

module void _report_method_ambiguity(
  Compiler c, Type receiver, String member, List packages, Token origin) {
  Array notes = [];
  foreach (String package in packages) notes.push(%"package: '$package'");
  String type = _member_type_name(receiver);
  $fail.expressions_method_packages(
    c, origin, type, member, notes.list_free());
}

/* A method's receiver in a diagnostic: its aggregate tag or its leading
   word. */
static String _member_type_name(Type type) {
  Type base = type.base_type();
  Var (head, name) = base;
  return base.is_aggregate_tag() ? name.str() : head.str();
}
