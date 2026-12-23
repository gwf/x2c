/*  conversions.x -- destination conversion and crossing checks */

static keyword loop $private.loop;

/* explicit converter calls

   A converter call that repeats the conversion its destination already
   performs draws a warning. */

/** Reports `parsed` when it is the explicit converter call resolved last
    and `target` performs the same conversion on its receiver. Sharing the
    C type of the result does not select the same method. `context` is 0
    for a typed destination, 1 for an interpolation hole, which displays
    every value through `Var.str`, and 2 for a printf-family value, which
    the format converts when it is a Var.
*/
void Compiler.check_explicit_converter(
  Compiler c, List parsed, Type target, int context) {
  _check_noted_converter(
    c, c.protocol_helpers.getdefault("explicit-converter", %()), parsed,
    target, context);
}

/** Converts a C string literal to `String` where no C meaning applies: as a
    method receiver, a `foreach` collection, or a raise detail. Parentheses
    and a conditional whose arms are both literals count as the literal; any
    other expression is returned unchanged.
*/
List Compiler.promote_string_literal(Compiler c, List expr) =>
  _is_raw_string_literal(expr) ? c.convert_expression(expr, %("String"))
                                    : expr;

/* destination conversion

   A resolved value converts to the type its destination declares. C
   performs every conversion this section returns unchanged. */

/** Converts a resolved interpolation segment to `String` when available.
    A missing `String` conversion is expected: the transform boxes that segment
    to `Var` and renders it at runtime.

    A declared numeric converter keeps its formatting; other numeric segments
    use `Var.str`. A segment statically spelled `Var` uses `Var.str` for every
    runtime tag. An ordinary `String` destination uses `Var.as_string`, which
    returns NULL for `void` and `Null`.
*/
List Compiler.convert_segment_to_string(Compiler c, List expr) {
  Type type = expr.cadr().type().canonicalize();
  if (c.sym.is_var_type(type))
    return %(expr ("String") (call "Var_str" (args $expr)));
  if (!c.sym.resolve_numeric_type(type))
    return c.convert_expression(expr, %("String"));
  List converted = c.converter_call(expr, type, %("String"));
  if (converted) return converted;
  List boxed = c.convert_expression(expr, %("Var"));
  return %(expr ("String") (call "Var_str" (args $boxed)));
}

/** Adds operations to convert a resolved expression AST to `target`.
    The result may contain converter, boxing, unboxing, `Func`, reference, or
    composite-literal operations. Returns the original expression when C
    performs the conversion implicitly; an unsupported x2c conversion reports
    a type error through `c`. Synthesized operations may add generated
    bindings or immutable literal entries to compiler state.
*/
List Compiler.convert_expression(Compiler c, List expr, Type target) {
  if (!target) return expr;
  // Captured Func lambdas wait for reference-cell rewriting.
  expr = _adapt_lambda_value(c, expr, target);
  Type type = expr.cadr();
  Type declared_source = type, declared_target = target;
  if (type) type = type.canonicalize();
  target = target.canonicalize();
  int type_is_var = c.sym.is_var_type(type);
  int target_is_var = c.sym.is_var_type(target);
  List lifted = _lift_func_value(c, expr, type, target);
  if (lifted) return lifted;
  if (expr ~= %(expr ? (composite ?)))
    return _compound_literal(c, expr, target);
  List conditional = _convert_conditional_arms(c, expr, declared_target);
  if (conditional) return conditional;
  if (expr ~= %(expr ? (!or (parens ?) (commas *) (op ? ? ? ?))) &&
      c.sym.is_string_type(type) &&
      (target_is_var || c.sym.is_string_type(target)))
    expr = _convert_string_conditionals(c, expr);
  _check_null_reference(c, expr, target);
  if (!type) return _convert_untyped(c, expr, declared_target, target_is_var);
  _check_qualifiers(c, type, target, declared_source, declared_target);
  if (type == target || (type_is_var && target_is_var)) return expr;
  _check_reference_value(c, type, target);
  if (_integer_literal_kind(expr, NULL) == <zero> &&
      c.sym.resolve_key(target).is_pointer())
    return expr;
  _check_object_pointer(c, type, target, type_is_var);
  List converted = _convert_known_value(
    c, expr, type, target, type_is_var, target_is_var);
  if (converted) return converted;
  if (c.sym.resolve_numeric_type(type) &&
      c.sym.resolve_numeric_type(target))
    return expr; // allow implicit numeric conversions
  _check_native_crossing(
    c, expr, type, target, declared_source, declared_target);
  // Everything reaching here is delegated to C: a typedef alias, array or
  // function decay, varargs, a system-header type the collector never
  // sees.  The report_error calls above cover every conversion x2c
  // refuses.
  return expr;
}

// converter calls

/** The call to the converter that `type`, or the first of its typedef names
    that declares one, provides for `target`, applied to `expr`, or NULL
    when none declares one.
*/
List Compiler.converter_call(Compiler c, List expr, Type type, Type target) {
  if (!(type ~= %(?)) || !(target ~= %(?))) return NULL;
  List owners = type.is_bare_typedef_name()
              ? _typedef_names(c, type).list_free() : $(type);
  foreach (Type owner in owners) {
    if (owner == target) return NULL;
    int declared = 0;
    List converted = _converter_owned_call(c, expr, owner, target, declared);
    if (converted || declared) return converted;
  }
  return NULL;
}

/** The global builtin boxers and scalar formatters only observe their
    arguments. A custom converter or a shadowed callee may change state.
*/
int Compiler.is_builtin_converter_call(Compiler c, List expr) {
  if (expr ~= %(expr ?result (call ?callee (args ?argument)))) {
    Type target = result, source = argument.cadr();
    if (!source || !(source ~= %(?)) || !(target ~= %(?))) return 0;
    if (!source.fixed_var_tag() ||
        !(target == %("Var") ||
          (source.scalar_tag() && target == %("String"))))
      return 0;
    List binding = NULL;
    String spelling = NULL;
    if (callee is <string>) spelling = callee;
    else if (callee ~= %(expr ? (ident ?bound))) {
      binding = bound;
      spelling = Ast.binding_spelling(binding);
    }
    if (spelling != _converter_name(source, target)) return 0;
    Type declared = NULL;
    return !binding ||
      binding == c.sym.resolve_global($(spelling), declared);
  }
  return 0;
}

// destination conversion and crossing checks

static void _check_noted_converter(
  Compiler c, List noted, List parsed, Type target, int context) {
  if (!noted || !parsed || !target) return;
  (List call, String method, List location) = noted;
  if (call != parsed) return;
  // A qualified target, such as `const char *`, is a different crossing.
  if (target.declared() != target.canonicalize() ||
      call.cadr().type().canonicalize() != target.canonicalize())
    return;
  List receiver = NULL;
  match (call) case %(expr ? $($called(?, %(?first *)))): receiver = first;
  Type source = receiver ? receiver.cadr() : NULL;
  if (!source) return;
  int source_is_var = c.sym.is_var_type(source);
  /* A hole and a format render a Var through `Var.str`, so there `.str()`
     repeats the crossing. A String destination displays any value but
     `void`, while `Var.string` reads the payload and raises for another
     tag: a different operation, never redundant, and `.str()` there asks
     for the display of `void` too. A destination with a payload reader
     takes NULL for another tag, while its explicit reader raises. */
  if (source_is_var && context != 0 && method != "str") return;
  if (source_is_var && context == 0 &&
      (method == "str" || c.sym.is_string_type(target) ||
       _payload_reader(c, target)))
    return;
  /* A Var reaches a numeric scalar other than Symbol through `Var.convert`
     and then a read. `Var.int` already converts, and a raw reader such as
     `Var.integer` skips the conversion, so either call differs. */
  if (source_is_var && target !== %("Symbol") &&
      c.sym.resolve_numeric_type(target))
    return;
  if (context == 2 && !source_is_var) return;
  // A declared crossing to String calls `str`, not a reader like `string`.
  if (!source_is_var && method != "str" && c.sym.is_string_type(target))
    return;
  int implicit = _implicit_converter(
    c, receiver, source, target, source_is_var);
  if (!implicit || _defines_crossing(c, source, target)) return;
  c.protocol_helpers.del("explicit-converter");
  $warn.expressions_call_redundant(c, location, method, target, context);
}

static int _implicit_converter(
  Compiler c, List receiver, Type source, Type target,
  int source_is_var) =>
  source_is_var || c.sym.is_var_type(target) ||
  c.sym.resolve_key(source) == c.sym.resolve_key(target) ||
  !!c.converter_call(receiver, source, target);

/* The function being defined may be the implicit crossing itself, as a
   `Var.row` converter is for a `Row` destination; its explicit calls are how
   the crossing is written, not a repetition of it. */
static int _defines_crossing(Compiler c, Type source, Type target) {
  if (!c.fn_name || !(source ~= %(?)) || !(target ~= %(?))) return 0;
  String from = source.car().str(), to = target.car().str();
  return c.fn_name == %"$(from)_$(to.lower())" ||
    c.fn_name == %"$(from)_str" || c.fn_name == %"$(from)_var";
}

/* The reader that crosses a `Var` to `target` and yields NULL for another
   tag, when the runtime declares one, as a callee; or NULL. */
static List _payload_reader(Compiler c, Type target) =>
  target ~= %(?)
    ? _var_reader(c, %"Var_$(target.car().str().lower())_payload", target)
    : NULL;

/* The global function `reader` from one `Var` to `target`, as a callee, or
   NULL. */
static List _var_reader(Compiler c, String reader, Type target) {
  Type readertype = NULL;
  List binding = c.sym.resolve_global($(reader), readertype);
  if (!binding || !readertype || readertype.car() is not <list>) return NULL;
  List function = readertype.car();
  (Var function_tag, List parameters) = function;
  if (function_tag != <func> || !parameters || parameters.cdr() ||
      !List.equal(parameters.car(), %("Var")) ||
      readertype.cdr() != target)
    return NULL;
  return %(expr $readertype (ident $binding));
}

static List _converter_owned_call(
  Compiler c, List expr, Type owner, Type target, int &declared) {
  String typename = owner.car().str();
  String convfuncname = _converter_name(owner, target);
  Type cvrtrtype = NULL;
  List converter_binding = c.sym.resolve_global(
    $(convfuncname), cvrtrtype);
  declared = !!converter_binding || !!cvrtrtype;
  List callee = %(expr $cvrtrtype (ident $converter_binding));
  List argument = expr.cadr() == owner
    ? expr : %(expr $owner $expr);
  /* A return typedef may name the same declared type as the target. The
     relaxed form still takes one source argument and must return that type;
     a lowercased method name alone does not establish the result type. */
  if (cvrtrtype != %((func ($owner)) @target) &&
      (!(cvrtrtype ~= %((func (($typename))) ?)) ||
       c.sym.normalize_declared_type(cvrtrtype.cdr()) !=
         c.sym.normalize_declared_type(target)))
    return NULL;
  Macro called = $called;
  List call = c.rebuild_expression(target, called(callee, $(argument)));
  return _converted_temporary(c, call, owner, target);
}

/* A package converter uses the package spelling of the external owner. */
static String _converter_name(Type owner, Type target) {
  String typename = owner.car().str(), targetedname = target.car().str();
  String prefix = "";
  int split = targetedname.find("__");
  if (split > 0) {
    prefix = targetedname[0:split + 2];
    targetedname = targetedname[split + 2:];
  }
  return targetedname == "String"
    ? %"$prefix$(typename)_str"
    : %"$prefix$(typename)_$(targetedname.lower())";
}

/* A converter's result exists only for the operator that asked for it.
   Only a conversion from a number is known to be fresh; a converter from a
   handle type may return storage its source still owns. */
static List _converted_temporary(
  Compiler c, List call, Type owner, Type target) {
  if (c.sym.resolve_numeric_type(owner) &&
      c.resolve_protocol_member(target, "discard")) {
    if (call ~= $called(%(expr ? (ident (!set ?binding (*)))), *arguments))
      _note_fresh_callee(c, binding);
  }
  return call;
}

// C string literals

module int _is_raw_string_literal(List expr) {
  match (expr) {
    case %(expr ? $($grouped(?inner))):
      return _is_raw_string_literal(inner);
    case %(expr ? (literal ?type ?)):
      return Type.is_char_pointer_like(type);
    case %(expr ? (op ? ? ?ontrue ?onfalse)):
      return _is_raw_string_literal(ontrue) &&
             _is_raw_string_literal(onfalse);
  }
  return 0;
}

/* Follow the value of a String expression to a mixed conditional. Its
   raw literal still needs String storage at a String or Var destination.
   Leave preceding side effects and native C destinations alone. */
static List _convert_string_conditionals(Compiler c, List expr) {
  match (expr) {
    case %(expr ?type (op ?op ?condition ?ontrue ?onfalse)): {
      List yes = _convert_string_arm(c, ontrue, type);
      List no = _convert_string_arm(c, onfalse, type);
      if (yes != ontrue || no != onfalse)
        return %(expr $type (op $op $condition $yes $no));
    }
    case %(expr ?type $($grouped(?inner))): {
      List value = Ast.without_origin(inner);
      List converted = _convert_string_conditionals(c, value);
      if (converted != value)
        return %(expr $type (parens $(Ast.rewrap_origin(inner, converted))));
    }
    case %(expr ?type (commas *before ?last)): {
      List converted = _convert_string_conditionals(c, last);
      if (converted != last) return %(expr $type (commas @before $converted));
    }
    case %(block *before ?last): {
      match (Ast.without_origin(last)) case %(stmnt ?value): {
        List converted = _convert_string_conditionals(c, value);
        if (converted != value) {
          List tail = Ast.rewrap_origin(last, %(stmnt $converted));
          return %(block @before $tail);
        }
      }
    }
  }
  return expr;
}

static List _convert_string_arm(Compiler c, List arm, Type type) =>
  _is_raw_string_literal(arm) ? c.convert_expression(arm, type)
                              : _convert_string_conditionals(c, arm);

/* Only one conditional arm runs; convert each arm when C cannot convert
   the result as a whole. */
static List _convert_conditional_arms(
  Compiler c, List expr, Type declared_target) {
  if (expr ~= %(expr ? (op ?operator ?condition ?ontrue ?onfalse))) {
    Type true_type = ontrue.cadr(), false_type = onfalse.cadr();
    int unknown_value = !true_type && !false_type &&
      (c.sym.is_var_type(declared_target) ||
       c.sym.is_named_value_type(declared_target, "Func"));
    if (unknown_value || ontrue.list() ~= %(expr ? (composite *)) ||
        onfalse.list() ~= %(expr ? (composite *)) ||
        (true_type != false_type &&
         !(c.sym.resolve_numeric_type(true_type) &&
           c.sym.resolve_numeric_type(false_type)))) {
      List converted_true = c.convert_expression(ontrue, declared_target);
      List converted_false = c.convert_expression(onfalse, declared_target);
      if (converted_true != ontrue || converted_false != onfalse)
        return %(expr $declared_target
          (op $operator $condition $converted_true $converted_false));
    }
  }
  return NULL;
}

/* A generic selection has no x2c type; each association owns its
   destination conversion because only one association runs. */
static List _convert_generic_arms(
  Compiler c, List expr, Type declared_target) {
  if (expr ~= %(expr () (generic ?control *associations))) {
    Array converted = [];
    int changed = 0;
    foreach (List association in associations)
      if (association ~= %(association ?selector ?value)) {
        List result = c.convert_expression(value, declared_target);
        if (result != value) changed = 1;
        converted.push(%(association $selector $result));
      }
    if (changed)
      return %(expr $declared_target
               (generic $control @(converted.list_free())));
    converted.free();
    return expr;
  }
  return NULL;
}

static List _convert_untyped(
  Compiler c, List expr, Type declared_target, int target_is_var) {
  List generic = _convert_generic_arms(c, expr, declared_target);
  if (generic) return generic;
  match (expr) case %(expr () $($grouped(?inner))): {
    List converted = c.convert_expression(inner, declared_target);
    return converted == inner ? expr
      : %(expr $declared_target (parens $converted));
  }
  if (target_is_var) {
    if (expr ~= %(expr () (ident (binding ? "NULL"))))
      return %(expr ("Var") (call "Var_null" (args)));
    if (!c.macro_holes && expr ~= %(expr () ?))
      $fail.expressions_var_unresolved(c, NULL, expr);
  }
  if (c.sym.is_named_value_type(declared_target, "Func") &&
      !_null_literal(expr) && expr ~= %(expr () (ident (binding ? ?))))
    $fail.expressions_func_unresolved(c, NULL);
  return expr;
}

/* A lambda adapts to the callback type its destination declares, without
   the destination's own qualifiers. Only a typedef name is resolved:
   resolving a spelled type would drop the qualifiers inside it, such as a
   `const` result. */
static List _adapt_lambda_value(Compiler c, List expr, Type target) {
  Type type = expr.cadr();
  if (!type.is_function()) return expr;
  List lowered = c.lower_lambda_expr(expr);
  if (lowered == expr) return expr;
  Type callback = target.type_from_ast();
  callback = _x2c_type_unqualified(callback);
  if (callback.is_bare_typedef_name()) callback = c.sym.resolve_key(callback);
  return c.adapt_lambda_arg(lowered, callback);
}

static List _lift_func_value(
  Compiler c, List expr, Type type, Type target) {
  Type func_type = c.sym.resolve_key(%("Func"));
  if (c.sym.resolve_key(target) == func_type) {
    List lifted = c.lift_func_expression(expr);
    if (lifted != expr) return lifted;
  }
  if (type && c.sym.resolve_key(type) == func_type &&
      target.is_pointer() && target.dereference().is_function()) {
    $fail.expressions_func_callback(c, NULL);
  }
  return NULL;
}

/* A brace that stays a native initializer outside a declaration becomes a
   compound literal of the destination, because C accepts a bare brace only
   as an initializer. An anonymous struct or union has no spelling for that
   literal. */
static List _compound_literal(Compiler c, List composite, Type target) {
  List converted = c.convert_initializer(composite, target, NULL);
  if (converted ~= %(expr ?type (composite *))) {
    if (Type.tag(type) ~= %((gensym *)))
      $fail.expressions_brace_anonymous(c, NULL);
    return %(expr $type (cast $type $converted));
  }
  return converted;
}

static List _convert_known_value(
  Compiler c, List expr, Type type, Type target,
  int type_is_var, int target_is_var) {
  List reference = _convert_reference(c, expr, type, target);
  if (reference) return reference;
  if (type ~= %((!or (dim *) (!quote *)) char) &&
      (target_is_var || c.sym.is_string_type(target))) {
    List string = _raw_string_to_string(c, expr);
    if (target_is_var)
      return %(expr ("Var") (call "String_var" (args $string)));
    return %(expr $target $(string.caddr()));
  }
  if (type_is_var && !target_is_var) {
    List reader = _read_var(c, expr, type, target);
    if (reader) return reader;
  }
  if (!type_is_var && target_is_var) {
    List declared = _declared_var_converter(c, expr, type);
    if (declared) return declared;
  }
  List converted = c.converter_call(expr, type, target);
  if (converted) return converted;
  if (!type_is_var && target_is_var) return _box_var(c, expr, type);
  return NULL;
}

/* A native macro, or one its body names, may have several definitions in
   one unit. Read those at the use, before a cached literal or a switch
   helper moves it. Returns NULL when only C can expand the word there.
   `expanding` holds the macros whose bodies enclose the word. */
static String _literal_word(
  Compiler c, String word, List expanding, List &native) {
  Var stored;
  if (word in expanding || !c.string_definitions.try_get(word, stored))
    return word;
  List location = c.origin_location(c.origin);
  int position = location ? location.assoc(<position>) : c.token.pos;
  List rows = stored;
  while (rows && rows.car().car().int() > position) rows = rows.cdr();
  expanding = cons(word, expanding);
  if (rows) {
    (int offset, String spelling, int conditional) = rows.car();
    if (conditional && (c.runtime_literals || c.shallow)) return word;
    if (!conditional && spelling)
      return _literal_words(c, spelling, expanding, native);
    if (conditional && _word_changes(c, word, {}))
      return _conditional_word(c, rows, expanding, native);
  }
  return _word_changes(c, word, {}) ? NULL : word;
}

/* C selects among conditional definitions through a private macro that
   mirrors them with the words their bodies have at the use. */
static String _conditional_word(
  Compiler c, List rows, List expanding, List &native) {
  Array arms = [], List nested = NULL;
  foreach (List row in rows) {
    (int offset, String spelling, int conditional, int changed,
     List words) = row;
    if (spelling)
      spelling = _literal_words(c, spelling, expanding, nested);
    if (!spelling && words) return NULL;
    arms.push($(offset, spelling, conditional));
    if (!conditional) break;
  }
  List selected = arms.list_free();
  String path = Compiler.portable_path(c.canonical_path(c.filename));
  String name = c.stable_global(%(literal $path $selected).repr());
  // Only the selected arm needs the macros its spelling names.
  foreach (List part in nested)
    if (native.assoc(part.car()) is void)
      native = cons($(part.car(), part.cadr(), 0), native);
  if (native.assoc(name) is void)
    native = cons($(name, selected, 1), native);
  return name;
}

/* Whether the definition of `word`, or of a macro its bodies reach, differs
   between two places in the unit. */
static int _word_changes(Compiler c, String word, Map seen) {
  Var stored;
  if (word in seen || !c.string_definitions.try_get(word, stored)) return 0;
  seen[word] = 1;
  List rows = stored;
  if (rows.car().cadddr().int()) return 1;
  foreach (List row in rows)
    foreach (String part in row[4])
      if (_word_changes(c, part, seen)) return 1;
  return 0;
}

static String _literal_words(
  Compiler c, String text, List expanding, List &native) {
  // Preserve every escape boundary in an adjacent string literal.
  Array words = [];
  for (Token token = Compiler.scan_directive(text); token.type != <eof>;
       token = Token.skip_trivia(token + 1)) {
    String word = token.text;
    if (token.type == <ident>)
      word = _literal_word(c, word, expanding, native);
    if (!word) return NULL;
    words.push(word);
  }
  return " ".join(words.list_free());
}

static String _literal_at_use(Compiler c, String text, List &native) {
  if (text[0] == '"' && scan_c_string(text) == text.len()) return text;
  return _literal_words(c, text, NULL, native);
}

/* The cache reads a private constant. Its definition follows the native
   directives, after C has selected every word of the literal. */
static List _native_string_input(Compiler c, List literal, List native) {
  List key = %(native-input $literal);
  List stored = c.fact(key);
  if (stored) return stored;
  List input = c.sym.introduce(c.stable_global(key.repr()));
  List declaration = %(declare (static const char)
    (bindings (op = (bind $input (const *)) $literal)));
  stored = _string_value(c, %(expr (* const char) (ident $input)));
  c.set_fact(key, stored);
  if (stored ~= %(expr ? (cache ?id)))
    c.set_fact(%(native-initializer $id), $(declaration, native));
  return stored;
}

static List _string_value(Compiler c, List expr) {
  List value = %(expr ("String") (call "String_new" (args $expr)));
  if (c.runtime_literals) return value;
  return %(expr ("String") $(c.cache(%(string $value))));
}

/* Promote raw string expressions while caching only exact literal leaves.
   Parentheses and conditional arms retain their evaluation structure; a
   dynamic leaf still calls String_new each time it is selected. */
static List _raw_string_to_string(Compiler c, List expr) {
  match (expr) {
    case %(expr (!or (* char) ((dim *) char))
        (literal (!or (* char) ((dim *) char)) ?text)): {
      if (c.string_definitions) {
        List native = NULL;
        String spelling = _literal_at_use(c, text, native);
        if (!spelling)
          return %(expr ("String") (call "String_new" (args $expr)));
        if (spelling != text)
          expr = %(expr (* char) (literal (* char) $spelling));
        if (native) return _native_string_input(c, expr, native);
      }
      return _string_value(c, expr);
    }
    case %(expr (!or (* char) ((dim *) char))
        $($grouped(?inner))):
      // A statement expression's block converts as one dynamic value.
      if (inner ~= %(expr *)) {
        List converted = _raw_string_to_string(c, inner);
        return %(expr ("String") (parens $converted));
      }
    case %(expr (!or (* char) ((dim *) char))
        (op ? ?condition ?ontrue ?onfalse)): {
      List converted_true = _raw_string_to_string(c, ontrue);
      List converted_false = _raw_string_to_string(c, onfalse);
      return %(expr ("String")
               (op ? $condition $converted_true $converted_false));
    }
  }

  return %(expr ("String") (call "String_new" (args $expr)));
}

static List _convert_reference(
  Compiler c, List expr, Type type, Type target) {
  // T -> &T: pass the address of an addressable value.
  if (_takes_reference(c, type, target)) {
    if (!_is_addressable(c, expr))
      $fail.expressions_ref_address(c, NULL);
    return %(expr $target (op & (parens $expr)));
  }
  if (type.car() == <&> && target.is_optional_reference() &&
      cdr(type) === cdr(target))
    return %(expr $target $expr);
  if (cdr(type) == cdr(target) && type.car() == <&> && target.car() == <*>)
    return %(expr $target $expr);
  if (type.car() == <&> && cdr(type) === target)
    return %(expr $target (op * (parens $expr)));
  return NULL;
}

// Var crossings

static List _read_var(Compiler c, List expr, Type type, Type target) {
  /* A destination spelled `struct T` or `union T` converts as the typedef
     that names the same aggregate. */
  Type named = target.is_aggregate() ? _tag_typedef(c, target) : NULL;
  if (named) {
    List converted = c.convert_expression(expr, named);
    return %(expr $target $(converted.caddr()));
  }
  if (target === %("Symbol"))
    return %(expr $target (call "Var_symbol" (args $expr)));
  Type scalar_target = c.sym.resolve_numeric_type(target);
  if (scalar_target) {
    Symbol tag = scalar_target.scalar_tag();
    if (!tag && scalar_target.is_enum()) tag = <i32>;
    String wide = _wide_reader(tag);
    if (wide) return %(expr $target (call $wide (args $expr (error-site))));
    String extractor = scalar_target.var_numeric_extractor();
    if (extractor) {
      String tagsym = %"$((unsigned long) tag)";
      List converted = %(expr ("Var") (call "Var_convert_at" (args
        $expr (expr ("Symbol") $tagsym) (error-site))));
      return %(expr $target (call $extractor (args $converted)));
    }
  }
  List reader = _var_checked_reader(c, expr, type, target);
  if (reader) return reader;
  /* A Var reaching `Var *` almost always meant its address; unboxing a
     stored Var pointer must be spelled. */
  if (target.is_pointer() && c.sym.is_var_type(target.dereference()))
    $fail.expressions_var_address(c, NULL, target);
  if (target.is_pointer())
    return %(expr $target (call "Var_pointer" (args $expr)));
  if (target.is_typedef_name() || target.is_aggregate()) {
    /* Unknown system typedefs have no proven pointer payload reader, and a
       struct or union that no typedef names has no reader at all. */
    Type resolved = c.sym.resolve_key(target);
    if (resolved.is_pointer())
      return %(expr $target (call "Var_pointer" (args $expr)));
    $fail.expressions_var_convert(c, NULL, target);
  }
  return NULL;
}

/* Converting to a wide family boxes the result in the active Scope, so a
   wide target reads through its site-carrying reader, which does not. */
static String _wide_reader(Symbol tag) {
  switch (tag) {
    case <long>:    return "Var_long_at";
    case <ulong>:   return "Var_ulong_at";
    case <llong>:   return "Var_long_long_at";
    case <ullong>:  return "Var_ulong_long_at";
    case <ldouble>: return "Var_long_double_at";
  }
  return NULL;
}

/* A built-in payload has an exact tag-checked reader, and a Var(T)
   participant declares its own reverse converter. Either takes the crossing
   ahead of the unchecked pointer payload. An alias with neither reads
   through its nearest ancestor that has one, so an alias of `String` checks
   the tag exactly as `String` does. */
static List _var_checked_reader(
  Compiler c, List expr, Type type, Type target) {
  List owners = target.is_bare_typedef_name()
              ? _typedef_names(c, target).list_free() : $(target);
  foreach (Type owner in owners) {
    List reader = _var_exact_reader(c, expr, owner);
    if (!reader) reader = c.converter_call(expr, type, owner);
    if (reader)
      return owner == target ? reader : %(expr $target $(reader.caddr()));
  }
  return NULL;
}

/* The exact reader for a built-in Var payload is `Var.<target>_payload`,
   or `Var.<target>` when there is none: it checks the tag and yields NULL
   for any other kind. A `String` destination instead reads
   `Var.as_string`: the payload, the display text of another value, or NULL
   for `void`. `Var.pointer` checks nothing, so trying it first let a
   List-valued Var read as a String. Only a raw native pointer with no typed
   Var reader should still take that path. */
static List _var_exact_reader(Compiler c, List expr, Type target) {
  if (!(target ~= %(?))) return NULL;
  String name = target.car().str().lower();
  List callee = NULL;
  if (target == %("String")) callee = _var_reader(c, "Var_as_string", target);
  else {
    callee = _payload_reader(c, target);
    if (!callee) callee = _var_reader(c, %"Var_$name", target);
  }
  if (!callee) return NULL;
  Macro called = $called;
  return c.rebuild_expression(target, called(callee, $(expr)));
}

/* A declared T.var converter owns custom boxing before tag based boxing. */
static List _declared_var_converter(
  Compiler c, List expr, Type type) {
  Type converter_type = type;
  String converter = converter_type.var_converter();
  if (!converter) {
    c.sym.var_tag_for_type(type, converter_type);
    converter = converter_type.var_converter();
  }
  if (!converter) return NULL;
  String typename = converter_type.car().str(), Type cvrtrtype = NULL;
  List converter_binding = c.sym.resolve_global($(converter), cvrtrtype);
  if (cvrtrtype === %((func (($typename))) "Var")) {
    List argument = type == converter_type
      ? expr : %(expr $converter_type $expr);
    List callee = %(expr $cvrtrtype (ident $converter_binding));
    Macro called = $called;
    return c.rebuild_expression(%("Var"), called(callee, $(argument)));
  }
  $fail.expressions_var_loss(c, NULL, type);
}

static List _box_var(Compiler c, List expr, Type type) {
  Type tagged_type = NULL;
  Symbol tag = c.sym.var_tag_for_type(type, tagged_type);
  if (!tag && tagged_type && tagged_type.is_enum()) tag = <i32>;
  if (tag) {
    String box = NULL;
    switch (tag) {
      case <long>: box = "Var_box_long"; break;
      case <ulong>: box = "Var_box_ulong"; break;
      case <llong>: box = "Var_box_long_long"; break;
      case <ullong>: box = "Var_box_ulong_long"; break;
      case <ldouble>: box = "Var_box_long_double"; break;
    }
    if (box) return %(expr ("Var") (call $box (args $expr)));
    String tagsymnumstr = %"$((unsigned long) tag)";
    return %(expr ("Var") (call "Var_new" (args
                (expr ("Symbol") $tagsymnumstr) $expr)));
  }
  // Conversion runs after parsing; a NULL token anchors the statement.
  $fail.expressions_var_loss(c, NULL, type);
}

// conversion checks

static void _check_null_reference(
  Compiler c, List expr, Type target) {
  if (target.car() != <&>) return;
  if (_integer_literal_kind(expr, NULL) == <zero> || expr ~=
    %(expr () (ident (binding ? "NULL"))))
    $fail.expressions_ref_null(c, NULL, target);
}

/* Same-address conversions must keep qualifiers, including void pointers. */
static void _check_qualifiers(
  Compiler c, Type type, Type target, Type source, Type destination) {
  int take_reference = _takes_reference(c, type, target);
  Type qualified = take_reference ? source.reference() : source;
  if ((take_reference || type == target || cdr(type) == cdr(target) ||
       (type.is_pointer() && target.is_pointer() &&
        (destination.base_type() === %(void) ||
         source.base_type() === %(void)))) &&
      qualified.discards_qualifiers(destination)) {
    $fail.expressions_qualifier_dropped(c, NULL, source, destination);
  }
}

static void _check_reference_value(
  Compiler c, Type type, Type target) {
  /* An unchecked optional reference forwards only to another optional
     reference or a pointer. */
  if (type.is_optional_reference() &&
      (target.car() == <&> || !c.sym.resolve_key(target).is_pointer()))
    $fail.expressions_optional_ref_unchecked(c, NULL);
  if (target.is_reference() && !type.is_reference() &&
      !_takes_reference(c, type, target))
    $fail.expressions_ref_lvalue(c, NULL, type, target);
}

/* A reference takes an lvalue of its referenced type, which may be spelled
   by its typedef name or by its struct or union tag. */
static int _takes_reference(Compiler c, Type type, Type target) {
  if (!target.is_reference()) return 0;
  Type referenced = cdr(target);
  return type === referenced ||
    (type.is_aggregate_tag() && c.sym.resolve_key(referenced) === type) ||
    (referenced.is_aggregate_tag() && c.sym.resolve_key(type) === referenced);
}

/* An object pointer takes an address, not a value of its pointee type, even
   when that type is itself a pointer such as String or List. C converts a
   void pointer to any object pointer. */
static void _check_object_pointer(
  Compiler c, Type type, Type target, int type_is_var) {
  if (target.car() != <*> || type_is_var) return;
  Type source = c.sym.resolve_key(type);
  if (!source || source.is_array() || source.is_function()) return;
  if (!source.is_pointer() ||
      (source == c.sym.resolve_key(cdr(target)) &&
       source.base_type() !== %(void)))
    $fail.expressions_pointer_address(c, NULL, type, target);
}

/* C accepts null pointer constants, pointer decay, and opaque system types.
   Reject only a proven nonzero integer, unrelated known pointers, or two
   typedef names that share a C representation without a declared crossing. */
static void _check_native_crossing(
  Compiler c, List expr, Type type, Type target,
  Type declared_source, Type declared_target) {
  if (!c.sym.same_rest_convention(type, target))
    c.report_error(
      <type>, "incompatible rest calling convention", NULL);
  String integer = _not_null_pointer_constant(c, expr);
  if (integer && c.sym.resolve_key(target).is_pointer())
    $fail.expressions_pointer_integer(c, NULL, integer, target);
  if (_unrelated_pointers(c, type, target))
    $fail.expressions_pointer_unrelated(
      c, NULL, declared_source, declared_target);
  if (declared_source.is_bare_typedef_name() &&
      declared_target.is_bare_typedef_name() &&
      declared_source != declared_target &&
      c.sym.resolve_key(declared_target).is_pointer() &&
      !c.sym.resolve_key(declared_source).is_array() &&
      c.sym.resolve_key(declared_source).base_type() !== %(void) &&
      !(declared_target in _typedef_names(c, declared_source)) &&
      !(declared_source in _typedef_names(c, declared_target))) {
    $fail.expressions_typedef_crossing(
      c, NULL, declared_source, declared_target);
  }
}

/* Report whether two types point at provably different things.  Every
   level of both chains is resolved through the typedef table first, so a
   spelling difference, Ast against List or Pool against struct Pool *, is
   not a difference here. */
static int _unrelated_pointers(Compiler c, Type source, Type target) {
  source = c.sym.resolve_key(source);
  target = c.sym.resolve_key(target);
  if (!source.is_pointer() || !target.is_pointer()) return 0;
  loop {
    source = c.sym.resolve_key(source.cdr());
    target = c.sym.resolve_key(target.cdr());
    if (source == target) return 0;
    if (!source.is_pointer() || !target.is_pointer())
      return _known_level(source) && _known_level(target);
  }
}

/* A pointer pointee differs from any known non-pointer pointee, as an
   Array, a `struct Array *`, differs from a `const char *const *`. */
static int _known_level(Type type) =>
  type.is_pointer() || _known_pointee(type);

/* Pointee types that establish a pointer-type difference: a named struct,
   union, or enum, or a builtin scalar.  void is excluded because C converts
   it, and a function, an array, or a name the resolver left untouched is
   excluded because the compiler lacks enough type information to compare
   it. */
static int _known_pointee(Type type) {
  if (type === %(void)) return 0;
  return type.is_aggregate_tag() || type.is_enum_tag() || !!type.scalar();
}

/* A proven nonzero operand yields its short spelling; unknown forms yield
   NULL. C11 6.3.2.3p3 requires an integer constant expression with value zero,
   not just the token 0. x2c does not fold constants, so this recognizes
   only syntactically decidable forms. A wrong guess would reject legal C. */
static String _not_null_pointer_constant(Compiler c, List expr) {
  match (expr) {
    case %(expr ? $($grouped(?inner))):
      return _not_null_pointer_constant(c, inner);
    // sizeof is an integer constant expression, but never a zero-valued
    // one: no type in C has size zero.
    case %(expr ? $($sizeof_grouped(?operand))):
      return "sizeof";
    case %(expr ? $($sizeof_expression(?operand))):
      return "sizeof";
    // Unary minus or plus over a nonzero literal is still nonzero.  The
    // pattern has a fixed length, so a binary use of the same operator,
    // which would need folding, does not match it.
    case %(expr ? (op ?oper ?operand)): {
      Symbol op = oper;
      if (op != <-> && op != <+>) return NULL;
      String inner = NULL;
      if (_integer_literal_kind(operand, inner) != <nonzero>) return NULL;
      return %"$op$inner";
    }
    // A variable is never a permitted operand of an integer constant
    // expression, so an integral one cannot spell a null pointer even when
    // it happens to hold zero at run time.  Enumerations are excluded
    // because an enum constant and a variable of enum type are spelled
    // identically here, and a zero-valued enum constant *is* a null pointer
    // constant.
    case %(expr ?type (ident (binding ? ?name))): {
      Type vartype = c.sym.resolve_numeric_type(type);
      if (!vartype || vartype.is_enum() || !vartype.is_integral()) return NULL;
      return name;
    }
  }
  String spelling = NULL;
  if (_integer_literal_kind(expr, spelling) != <nonzero>) return NULL;
  return spelling;
}

/* Reports whether an expression is certainly a zero integer literal,
   certainly a nonzero one, or neither.  Parentheses are unwrapped because
   they are the one wrapper that folds away without evaluation, and
   `out_text` receives the spelling when there is one.

   The tokenizer already accepted the spelling and Type.numeric_literal
   already turned its prefix and suffix into the node's own type, so what
   remains here is whether its value is zero. For a float, a name, or an enum
   constant, this returns <unknown>; the null-pointer guard below emits no
   diagnostic when the result is unknown. */
static Symbol _integer_literal_kind(List expr, String &?out_text) {
  match (expr) {
    case %(expr ? $($grouped(?inner))):
      return _integer_literal_kind(inner, out_text);
    case %(expr ? (literal ?ltype ?text)): {
      String spelling = text, Type type = ltype;
      unsigned long long value;
      // A character constant is integral too, but it is not spelled in
      // digits, and '\0' is a null pointer constant.
      if (!type.integer_literal_magnitude(spelling, value)) return <unknown>;
      if (out_text) out_text = spelling;
      return value ? <nonzero> : <zero>;
    }
  }
  return <unknown>;
}

module int _null_literal(List expr) =>
  _integer_literal_kind(expr, NULL) == <zero> ||
  expr ~=
    %(expr ? (ident (binding ? "NULL")));

/* An explicit converter call, `value.str()` or `value.var()`, is the most
   recent one parsed from source tokens, kept with its spelling and
   location. A destination parser compares the expression it just parsed
   against it, so nested calls and calls bound from constructed syntax never
   match. An argument list keeps the note left after each argument, since
   its destinations are known only once the call resolves. A converter takes
   only its receiver and is named for its result: the result spelled in
   lower case, or `str` for String. */
module void _note_explicit_converter(
  Compiler c, List call, String method, Token origin) {
  Type result = call.cadr();
  if (!(result ~= %(?))) return;
  if (call ~= $called(?callee, ?argument)) {
    if (callee ~= %(expr ? (ident ?binding)) &&
        Compiler.supplies_native_meta(Ast.binding_spelling(binding))) return;
    String spelled = result.car().str().lower();
    if (method != spelled && (method != "str" || result !== %("String")))
      return;
    c.protocol_helpers["explicit-converter"] =
      $(call, method, c.token_location(origin));
  }
}

/* Each argument of a call spelled in source is checked against its declared
   parameter type. A method receiver selects the method and is not a
   destination, and a call the compiler builds for an operator is not a
   destination the source spelled. */
module void _check_converter_args(
  Compiler c, List result, int method, List notes) {
  List callee = NULL, params = NULL, arguments = NULL, supplied = NULL;
  if (result ~= $called(?function, *values)) {
    callee = function;
    supplied = values;
    arguments = method ? cdr(values) : values;
    if (callee ~= %(expr ((func ?declared) *) ?))
      params = method ? cdr(declared) : declared;
  }
  List n = notes;
  for (List p = params, a = arguments; p && a;
       p = Type.rest_container(car(p)) ? p : cdr(p), a = cdr(a),
       n = cdr(n)) {
    if (car(p) is not <list> || car(a) is not <list>) continue;
    List param = car(p), argument = car(a);
    Type expected = param.car() == <param> ? param.type_from_ast() : param;
    Type container = expected.rest_container();
    if (container == %("Map")) break;
    if (container) {
      expected = %("Var");
      if (argument ~= %(expr ? (splice ?value)))
        argument = value, expected = %("List");
    }
    _check_noted_converter(c, car(n), argument, expected, 0);
  }
  /* A static printf-family format converts each Var value it consumes. The
     family's positions count the receiver a method call spells before the
     dot, which `arguments` has already dropped. A format the printf
     component cannot read leaves those values as written. */
  const PrintfFn *info = _printf_family(callee);
  if (!info || !c.printf_static_format(supplied[info.fmt_arg])) return;
  int first = info.first_arg - method, index = 0;
  for (List a = arguments, n = notes; a; a = cdr(a), n = cdr(n))
    if (index++ >= first && car(a) is <list>)
      _check_noted_converter(c, car(n), car(a), car(a).list().cadr(), 2);
}

module inline int _is_string_like(Compiler c, List expr) {
  if (!expr) return 0;
  Type type = expr.cadr();
  return c.sym.is_string_type(type) ||
         type.is_char_pointer_like();
}
