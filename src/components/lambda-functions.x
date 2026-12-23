/*  lambda-functions.x -- lambda lowering

    A lambda becomes a static function among the unit's support
    declarations. Its parameters keep their declarators, a bare one is a
    `Var`, and it returns a `Var`: a bare return and the end of a block body
    return none, and an expression body returns its value. A noncapturing
    lambda's value is that function.

    A capturing lambda's function also takes each binding it captures, a
    value as its own type and a reference as a reference. Its value is a
    `Func` that copies each captured value, or the address a reference
    captures, into a context record when the lambda is evaluated, left to
    right. The `Func`'s adapter reads the arguments and calls the function
    with them and the record's fields. A public inline function reaches the
    unit's private record through a bridge function.

    A local or parameter that a lambda shares by reference moves into a
    Scope cell, so it outlives the function that declares it; a function
    rule rewrites each function definition whose lambdas share one.

    Each definition precedes the definitions that call it: the compiler
    settles whether a linked copy reaches a compile-time operation when the
    copy binds.
*/
#pragma once
#include "rewrite.x"
#include "grammar.x"
#include "ast-rewrite.x"
#include "compiler-meta.x"

// rebuilding a body

/* The name of the cell that `cells` maps `binding` to. A cell is unnamed,
   0, until its first use names it, so cells are named in body order. */
meta static List _lambda_cell_name(List binding, Map cells) {
  (Var name, Type type) = cells[binding];
  if (name is <list>) return name;
  List fresh = x2c_binding_fresh("lambda_cell");
  cells[binding] = $(fresh, type);
  return fresh;
}

/* The read `node` makes of a binding that `cells` maps to its cell, through
   that cell, or NULL: a reference reads the cell's address. */
meta static Code _lambda_cell_read(Var node, Map cells) {
  Var cell;
  if (node ~= %(expr ?(Type read) (ident ?binding)) &&
      cells.try_get(binding, cell)) {
    Type type = cell.list().cadr();
    List name = _lambda_cell_name(binding, cells);
    if (read.car() == <&>) return %(expr $read (ident $name));
    Type pointer = cons(<*>, type);
    return %(expr $type
             (parens (expr $type (op * (expr $pointer (ident $name))))));
  }
  return NULL;
}

/* The declaration of the cell `name` that holds a `type` initialized from
   `value`, or that a later assignment fills when `value` is NULL. The cell
   copies a compound literal, so a const cell is initialized, not assigned.
   An array or a brace initializer is the literal's own; any other value is
   converted as the ordinary declaration converts it and held as the one
   element of an array literal, which C initializes from a struct value too.
   The function binds the declaration, so the cell is a local as a `defer`
   sees one; its allocation is a typed quotation. */
meta static Code _lambda_cell(List name, Type type, Code value) {
  Type bytes = %(* void), pointer = cons(<*>, type), literal = type;
  Code allocated = $!($bytes){ Scope_malloc(sizeof($type)) };
  // The cell's own type holds a variable bound that was evaluated once.
  if (type ~= %((dim (expr *)) *)) {
    Code object = %(expr $type (op * (expr $pointer (ident $name))));
    allocated = $!($bytes){ Scope_malloc(sizeof($object)) };
  }
  if (value) {
    if (!(type ~= %((dim *) *)) &&
        !(value ~= %(expr ? (composite ?)))) {
      literal = cons(%(dim $($!int{ 1 })), type);
      value = value.convert(type);
    }
    if (!(value ~= %(expr ? (composite ?))))
      value = %(expr $literal (composite (commas $value)));
    allocated = $!($bytes){
      Scope_memdup((const void *)&($literal)$value, sizeof($type))
    };
  }
  (List base, List modifiers) = pointer.parts();
  return %(declare $base
    (bindings (op = (bind $name $modifiers) $allocated)));
}

/* `type` with each array bound that reads a name taken from `modifiers`, its
   declarator. A Type spells such a name, and the declarator holds the
   binding, whose cell or lifted definition the bound must read. */
meta static Type _lambda_bounds(Type type, List modifiers) {
  Array parts = [], bounds = [];
  foreach (Var modifier in modifiers)
    if (modifier ~= %(dim *)) bounds.push(modifier);
  int index = 0;
  foreach (Var part in type) {
    if (part ~= %(dim *)) {
      if (part ~= %(dim (expr *)) && index < bounds.len() &&
          bounds[index] ~= %(dim ?))
        part = bounds[index];
      index++;
    }
    parts.push(part);
  }
  return parts.list_free();
}

/* The cell declaration of `binding`, declared with `modifiers` and
   initialized from `value`, when `cells` maps it; or NULL. */
meta static Code _lambda_declared_cell(
  List binding, List modifiers, Code value, Map cells) {
  Var cell;
  if (!cells.try_get(binding, cell)) return NULL;
  Type type = _lambda_bounds(cell.list().cadr(), modifiers);
  return _lambda_cell(_lambda_cell_name(binding, cells), type, value);
}

/* The cell declaration of `binding`, initialized with its current value,
   as `_lambda_declared_cell` makes it. */
meta static Code _lambda_copied_cell(List binding, Map cells) {
  Var cell;
  if (!cells.try_get(binding, cell)) return NULL;
  Type type = cell.list().cadr();
  Code value = %(expr $type (ident $binding));
  return _lambda_cell(
    _lambda_cell_name(binding, cells), type, value);
}

/* The bindings that the destructuring declaration `node` declares. */
meta static List _lambda_targets(List node) {
  Array targets = [];
  match (node) {
    case %(dstrdecl (params *params) ?):
      foreach (List param in params)
        if (param ~= %(param ? (bind ?binding ?))) targets.push(binding);
    case %(dstrdecl ? (targets *names) ?): return names;
  }
  return targets.list_free();
}

/* The block items `items`, rebuilt from `original`, each kept unless
   `declaring` holds it. A run of items that `original` holds unchanged is
   kept as one sequence, so the function binds one carrier for the run and
   replacing the cells' names copies no list of it. */
meta static List _lambda_kept_items(
  Array items, List original, Map declaring) {
  Array out = [], run = [];
  foreach (List item in items) {
    if (item === original.car()) run.push(item);
    else {
      if (run.len()) out.push(Code.lowered(%(seq @(run.list()))));
      run.truncate(0);
      out.push(item in declaring ? item : Code.lowered(item));
    }
    original = original.cdr();
  }
  if (run.len()) out.push(Code.lowered(%(seq @(run.list()))));
  return out.list_free();
}

/* Whether `item` names a binding that `cells` maps. */
meta static int _lambda_mentions(Var item, Map cells) {
  List node;
  $ast.walk(item, node)
    if (node.car() === <binding> && node in cells) return 1;
  return 0;
}

/* `node` with each binding it declares that `cells` maps declared as its
   cell: a declarator's cell takes its initializer, and a destructuring
   declaration copies each target into its cell after it. A for initializer
   declares its cells in a block around the loop, preserving its scope and
   leaving continue to run the loop's increment. Only the cells are source
   to bind. The caller supplies rebuilt syntax as a List. */
meta static Code _lambda_declare_cells(List node, Map cells) {
  Array items = [];
  int celled = 0;
  match (node) {
    case %(declare ?base (bindings *bindings)):
      foreach (List item in bindings) {
        Code cell = NULL;
        match (item) {
          case %(bind ?binding ?modifiers):
            cell = _lambda_declared_cell(binding, modifiers, NULL, cells);
          case %(op = (bind ?binding ?modifiers) ?value):
            cell = _lambda_declared_cell(binding, modifiers, value, cells);
        }
        celled |= !!cell;
        items.push(
          cell ? cell : Code.lowered(%(declare $base (bindings $item))));
      }
    case %(dstrdecl *): {
      items.push(Code.lowered(node));
      foreach (List binding in _lambda_targets(node)) {
        Code copy = _lambda_copied_cell(binding, cells);
        if (copy) items.push(copy);
        celled |= !!copy;
      }
    }
    case %(for (decl ?base ?bindings) ?test ?next ?body): {
      Code declaration =
        _lambda_declare_cells(%(declare $base $bindings), cells);
      if (declaration ~= %(seq *initial))
        return %(block @initial
                 $(Code.lowered(%(for () $test $next $body))));
    }
  }
  return celled ? %(seq @(items.list_free())) : node;
}

/* `ast` rebuilt bottom-up with a pending stack, except the body of each
   lambda it holds, which is the lambda's own: a bare return returns `none`
   when that is set, and each read and declaration of a binding that
   `cells` maps uses its cell, recording each rebuilt node that holds a
   cell declaration in `declaring`. A block that holds one keeps its other
   items as they are bound. An unchanged node is kept as it was. */
meta static Var _lambda_rebuild(Var ast, List none, Map cells, Map declaring) {
  Array pending = [ast], modes = [0], done = [];
  while (pending.len()) {
    Var node = pending.take_last();
    int mode = modes.take_last().int();
    if (mode == 1) {
      int first = done.len() - node.list().len(), index = first;
      Array parts = [];
      int changed = 0, declares = 0;
      foreach (Var part in node.list()) {
        changed |= done[index] !== part;
        declares |= cells && done[index] in declaring;
        parts.push(done[index++]);
      }
      done.truncate(first);
      List rebuilt = changed ? parts.list_free() : node;
      Var result = rebuilt;
      if (cells) result = _lambda_declare_cells(rebuilt, cells);
      if (result !== rebuilt || declares) {
        if (result === rebuilt && rebuilt.car() == <block>) {
          List kept = _lambda_kept_items(
            rebuilt.cdr(), node.cdr(), declaring);
          result = cons(<block>, kept);
        }
        if (result ~= %(expr ? (!set ?content
                                 (!or (parens (block *)) (matches ? ? ? ?)))))
          result = %(expr () $content);
        declaring[result] = 1;
      }
      done.push(result);
      continue;
    }
    Code read = cells && !mode ? _lambda_cell_read(node, cells) : NULL;
    if (mode || node is not <list> || node.is_nil()) done.push(node);
    else if (none && node.list() === %(return)) done.push(none);
    else if (read) done.push(read);
    else {
      Array parts = [];
      foreach (Var part in node.list()) parts.push(part);
      int body = node.list().car() == <lambda> ? parts.len() - 1 : -1;
      pending.push(node);
      modes.push(1);
      for (int i = parts.len() - 1; i >= 0; i--) {
        pending.push(parts[i]);
        modes.push(i == body ? 2 : 0);
      }
    }
  }
  return done[0];
}

/* The block `items` with each bare return returning `none`, rebuilt only
   when one returns outside the body of a lambda the items hold. */
meta static List _lambda_returning(List items, List none) {
  List node;
  $ast.walk(items, node) {
    if (node === %(return))
      return _lambda_rebuild(items, none, NULL, NULL);
    if (node.car() == <lambda>) continue;
  }
  return items;
}

/* The block items of the function that runs the lambda body `body`. An
   expression body keeps the origin of the item that holds the lambda, so
   lowering it later reports there. */
meta static List _lambda_items(Code body) {
  // A bare return is a source statement. The implicit fallthrough is
  // already lowered, so a program's return rule sees only the former.
  List none = Ast.return_none(), fallback = %(return $(none.caddr()));
  if (body ~= %(block *items))
    return $(@(_lambda_returning(items, none)), fallback);
  List items = body ~= %(expr (void) ?)
    ? %((stmnt $body) $fallback)
    : %((stmnt (return $(body.convert(%("Var"))))));
  if (x2c_enclosing(<statement>) ~= %(at ?origin ?))
    return %((at $origin $(items.car())) @(items.cdr()));
  return items;
}

/* A lambda's parameters as a function's: a bare one is a `Var`. */
meta static List _lambda_params(List params) {
  Array out = [];
  foreach (List param in params)
    match (param) {
      case %(binding ? ?): out.push(%(param ("Var") (bind $param ())));
      default: out.push(param);
    }
  return out.list_free();
}

/* A capturing lambda's parameters and then its `captures` as its
   function's, given the `reads` of its adapter: a reference parameter
   refers to the type the adapter reads, and a capture has its own type. */
meta static List _lambda_closure_params(
  List params, List reads, List captures) {
  Array out = [];
  foreach (List param in _lambda_params(params)) {
    Type read = reads.car().list().car();
    reads = reads.cdr();
    if (param ~= %(param ? (bind ?binding (& *)))) {
      Type reference = cons(<&>, read.cdr());
      (List base, List modifiers) = reference.parts();
      param = %(param $base (bind $binding $modifiers));
    }
    out.push(param);
  }
  foreach (List capture in captures)
    if (capture ~= %(capture ?binding ?(Type type) ?)) {
      (List base, List modifiers) = type.parts();
      out.push(%(param $base (bind $binding $modifiers)));
    }
  return out.list_free();
}

/* The static function `name` that runs `body` with `params`. The body is
   bound already, so it is not bound again. */
meta static Code _lambda_function(List name, List params, Code body) {
  if (!params) params = %((param (void) (bind () ())));
  List lowered = Code.lowered(%(seq @(_lambda_items(body))));
  return %(function (static "Var") (bind $name ((fnmod (params @params))))
           (block $lowered));
}

$rewrite($lambda_expression)
/** Lifts the noncapturing lambda `node` to a static function, whose name
    is its value.
*/
meta Code lambda_lift(Code node) {
  match (node) case %(expr ?type $($lambda_expression(?body, *params))): {
    List name = _x2c_binding_global(NULL);
    x2c_place(
      %(unit-support), _lambda_function(name, _lambda_params(params), body));
    return Code.bound(%(expr $type (ident $name)));
  }
  return node;
}

// capturing lambdas

/* Capture fields use their ordinal in the record's member namespace. */
meta static List _lambda_member(int index) => $(%"_$index");

/* A reference stores its address, untyped when captured bounds size its
   referent, since a field's type cannot vary. Records keep their native
   bytes because Var cannot carry them; other captures use their Var
   representation. */
meta static Type _lambda_field_type(Type type) {
  if (type ~= %(& * (dim (expr ? (ident (binding ? ?)))) *))
    return %(* void);
  if (type.car() == <&>) return cons(<*>, type.cdr());
  return type.resolve().car() == <struct> ? type : %("Var");
}

/* The record `context`, with a field of each type in `types`, as bound
   code. */
meta static Code _lambda_record(List context, List types) {
  Array fields = [];
  foreach (Type type in types) {
    (List base, List modifiers) = type.parts();
    List name = _lambda_member(fields.len());
    fields.push(%(declare $base (bindings (bind $name $modifiers))));
  }
  return Code.bound(
    %(typedef (static struct $context (fields @(fields.list_free())))
       (bindings (bind $context ()))));
}

/* The adapter `adapter` of the Func `closure` with arguments `argv`, as
   bound code. It reads the arguments of `params` as `reads` says into
   locals and calls `lifted`, whose parameters are `declared`, with them
   and with the field of the `context` record for each of `captures`; a
   reference passes what the address it holds refers to. */
meta static Code _lambda_adapter(
  List adapter, List closure, List argv, List lifted, List context,
  List params, List reads, List captures, List declared) {
  Type pointer = %(* const struct $context);
  List local = x2c_binding_fresh("record");
  Code record = %(expr $pointer (ident $local));
  Array items = [], arguments = [];
  List formals = declared;
  Array signature = [];
  foreach (List read in reads) {
    (Type type, Code value) = read;
    List name = x2c_binding_fresh("argument");
    (List base, List modifiers) = type.parts();
    items.push(
      %(declare $base (bindings (op = (bind $name $modifiers) $value))));
    Code local = %(expr $type (ident $name));
    match (params.car()) {
      case %(param ? (bind ? (& *))):
        arguments.push(%(expr $(type.cdr()) (op * $local)));
      default: arguments.push(local);
    }
    params = params.cdr();
    signature.push(formals.car());
    formals = formals.cdr();
  }
  Code context_read = %(expr (* const void)
    (call (expr ((func (("Func"))) * const void) (ident ("Func_context")))
      (args (expr ("Func") (ident $closure)))));
  items.push(
    %(declare (const struct $context)
       (bindings (op = (bind $local (*))
                      (expr $pointer (cast $pointer $context_read))))));
  int index = 0;
  foreach (List capture in captures) {
    Type type = capture.caddr(), stored = _lambda_field_type(type);
    Code field = %(expr (const @stored)
                    (op -> $record $(_lambda_member(index++))));
    Type resolved = type.resolve();
    if (resolved ~= %((dim *) *) && resolved.is_text())
      field = field.convert(%("String"));
    // An untyped address passes as it is; C gives it the parameter's type.
    if (stored === %(* void)) {
      signature.push(%(param (void) (bind () (*))));
      arguments.push(field);
    }
    else {
      signature.push(formals.car());
      arguments.push(
        type.car() == <&> ? %(expr $(type.cdr()) (op * $field)) : field);
    }
    formals = formals.cdr();
  }
  Code call = %(expr ("Var")
    (call (expr ((func $(signature.list_free())) "Var") (ident $lifted))
      (args @(arguments.list_free()))));
  items.push(%(return $call));
  return Code.bound(
    %(function (static "Var")
       (bind $adapter
         ((fnmod (params (param ("Func") (bind $closure ()))
                         (param (const "FuncArg") (bind $argv (*)))))))
       (block @(items.list_free()))));
}

/* The bridge `bridge` through which a public inline function makes the
   Func of `adapter` and its `context` record, whose fields have `types`.
   The adapter is bound code, so the bridge names it as a typed value. */
meta static Code _lambda_bridge(
  List bridge, List adapter, List context, Code signature, List types) {
  List record = x2c_binding_fresh("record");
  Array parameters = [], fields = [];
  foreach (Type type in types) {
    (List base, List modifiers) = type.parts();
    List field = x2c_binding_fresh("argument");
    parameters.push(%(param $base (bind $field $modifiers)));
    fields.push($!( $field ));
  }
  List declared = parameters.list_free(), values = fields.list_free();
  Code made = $!FuncAdapter{ $adapter };
  return $!Unit{
    Func $bridge(@declared) {
      struct $context $record = { @values };
      return Func.new_context($made, $signature, &$record, sizeof $record);
    }
  };
}

/* The bound value of a capturing lambda: it evaluates its `captures`, left
   to right, into locals, and makes a Func of `adapter` from a `context`
   record of them. */
meta static Code _lambda_value(
  List adapter, List context, Code signature, List captures) {
  Array setup = [], values = [], types = [];
  foreach (List capture in captures)
    if (capture ~= %(capture ? ?(Type type) ?(Code value))) {
      Type stored = _lambda_field_type(type);
      (List base, List modifiers) = stored.parts();
      List local = x2c_binding_fresh("lambda_capture_value");
      if (stored === %(* void))
        value = value.convert(cons(<*>, type.cdr()));
      Code converted = value.convert(stored);
      setup.push(
        %(declare $base
          (bindings (op = (bind $local $modifiers) $converted))));
      values.push(%(expr $stored (ident $local)));
      types.push(stored);
    }
  List initial = values.list_free();
  Code made = NULL;
  /* A public inline body reaches the unit's private record only through
     a bridge. */
  String bridge_role = _x2c_public_inline_role("func_from_capture");
  if (bridge_role) {
    List bridge = _x2c_binding_global(bridge_role);
    x2c_place(
      %(unit-support),
      _lambda_bridge(bridge, adapter, context, signature, types.list_free()));
    made = %(expr ("Func") (call (expr () (ident $bridge)) (args @initial)));
  }
  else {
    List storage = x2c_binding_fresh("lambda_context");
    Type type = %(struct $context);
    Code record = %(expr $type (ident $storage));
    Code initial_record = %(expr $type (composite (commas @initial)));
    setup.push(
      %(declare $type (bindings (op = (bind $storage ()) $initial_record))));
    made = %(expr ("Func") (call "Func_new_context" (args
      (expr () (ident $adapter)) $signature
      (expr (* @type) (op & $record)) (expr ("size_t") (sizeof $record)))));
  }
  return %(expr ("Func")
           (parens (block @(setup.list_free()) (stmnt $made))));
}

$rewrite($lambda_captured)
/** Lifts the capturing lambda `node` to a static function of its
    parameters and captures, and returns a `Func` of a record of the
    captured values and addresses.
*/
meta Code lambda_closure(Code node) {
  match (node)
    case %(expr ? $($lambda_captured(?body, *captures, *params))): {
      if (params == %((param (void) (bind () ())))) params = NULL;
      List lifted = _x2c_binding_global(NULL);
      List adapter = _x2c_binding_global(NULL);
      List closure = x2c_binding_fresh("lambda_closure");
      List argv = x2c_binding_fresh("lambda_argv");
      List context = _x2c_binding_global(NULL);
      List adapted = Code.func_parameters(
        params, %(expr ("Func") (ident $closure)),
        %(expr (* const "FuncArg") (ident $argv)));
      List reads = adapted.cdr();
      Array fields = [];
      foreach (List capture in captures)
        fields.push(_lambda_field_type(capture.caddr()));
      Code record_type = _lambda_record(context, fields.list_free());
      List declared = _lambda_closure_params(params, reads, captures);
      Code function = _lambda_function(lifted, declared, body);
      Code adapter_function = _lambda_adapter(
        adapter, closure, argv, lifted, context, params, reads, captures,
        declared);
      x2c_place(%(unit-support), record_type);
      x2c_place(%(unit-support), function);
      x2c_place(%(unit-support), adapter_function);
      Code value = _lambda_value(adapter, context, adapted.car(), captures);
      return Code.bound(value);
    }
  return node;
}

// shared cells

/* The typed identifier whose object the lvalue `value` names: through
   parentheses, an array element, and a member, since the cell holds the
   whole object; or NULL. */
meta static List _lambda_designated(Var value) {
  for (;;) {
    match (value) {
      case %(expr ? (ident (binding ? ?))): return value;
      case %(expr ? ?inner): value = inner;
      case %(parens ?inner): value = inner;
      case %(index (!set ?base (expr ((dim *) *) ?)) ?): value = base;
      case %(op . ?base *): value = base;
      default: return NULL;
    }
  }
}

/* Each automatic binding of `params` and `items` that a lambda directly
   in `items` shares by reference, mapped to `(CELL TYPE)`: a name for its
   cell and the binding's type. */
meta static Map _lambda_shared(List params, List items) {
  Map declared = {}, shared = {}, cells = {};
  foreach (List param in params)
    if (param ~= %(param ? (bind ?binding *))) declared[binding] = 1;
  List node;
  $ast.walk(items, node) match (node) {
    case %(declare (!set ?base (* static *)) *): continue;
    case %(bind ?binding *): declared[binding] = 1;
    case %(dstrdecl *):
      foreach (List binding in _lambda_targets(node)) declared[binding] = 1;
    case %(lambda *parts): {
      foreach (List part in parts)
        if (part ~= %(captures *rows))
          foreach (List row in rows)
            if (row ~= %(capture ? (& *) (expr ? (op & ?target))) &&
                _lambda_designated(target) ~= %(expr ?type (ident ?binding)))
              shared[binding] = type;
      continue;
    }
  }
  foreach ((List binding, Type type) in shared)
    if (declared.contains(binding)) cells[binding] = $(0, type);
  return cells;
}

$rewrite(%(function ? (bind ? ((fnmod (params *)) *)) (block *)))
/** Moves each local and parameter of the function `node` that a lambda in
    its body shares by reference into a Scope cell, so the binding outlives
    the call: a parameter is copied into its cell at entry, a local is
    declared as its cell, and every read goes through the cell. A lifted
    lambda's function moves its own. The function binds again only its
    cells and the statements that hold them; its other statements are kept
    as they are bound.
*/
meta Code lambda_cells(Code node) {
  match (node)
    case %(function ?type
           (!set ?declarator (bind ? ((fnmod (params *params)) *))) ?): {
      List items = Code.body(node);
      Map cells = _lambda_shared(params, items);
      if (!cells.len()) return node;
      Array entry = [];
      foreach (List param in params)
        if (param ~= %(param ? (bind ?binding *))) {
          Code cell = _lambda_copied_cell(binding, cells);
          if (cell) entry.push(cell);
        }
      Map declaring = {};
      Array body = [];
      foreach (List item in items)
        body.push(
          _lambda_mentions(item, cells)
            ? _lambda_rebuild(item, NULL, cells, declaring) : item);
      List kept = _lambda_kept_items(body, items, declaring);
      return %(function $type $declarator
               (block @(entry.list_free()) @kept));
    }
  return node;
}
