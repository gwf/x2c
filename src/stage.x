/*  stage.x -- the values crossing between meta code and the program

    Copyright (c) 2026 Gary William Flake.

    This file owns what crosses between meta code and the program: the
    arguments a `$` call passes, evaluated from constants, captured syntax,
    and other `$` calls; the literal code a result becomes; and the rule
    that a function reaching a compiler operation has no runtime form. A
    unit's `meta` group and its emission are in `meta-group.x`; the
    compiler's side of the project helper is in `meta-helper-client.x`.
*/
#pragma once
#include "compiler/compiler.x"

#include "grammar.x"
#include "type.x"
#include "var/var.x"
#include "string/string.x"
#include "encoding.x"
#include "scan.x"
#include "datum.x"
#include <limits.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

// diagnostics

static macro Stmt $fail.stage_argument_constant(Expr $c, Expr $site) {
  $c.report_error(
    <macro>,
    "explicit meta call cannot be resolved",
    $site, "an argument must be a constant, captured syntax, or a meta call");
}

static macro Stmt $fail.stage_function_only(
  Expr $c, Expr $site, Expr $name) {
  $c.report_error(
    <macro>,
    %"'$($name)' can only be called at compile time",
    $site, "reason: it reaches a compiler operation, so no unit emits a",
    "definition for it; call it from a macro or another meta", "function");
}

/** Evaluates a nested `$` call among a call's arguments. */
static typedef Var (*MetaCall)(Compiler c, List expression, Token site);

/** Returns a staging layout for a struct or fixed-size array, or NULL
    when its fields have no compile-time data representation.
*/
List Compiler.meta_pod_struct(Compiler c, Type type) {
  if (!type || c.sym.is_var_type(type)) return NULL;
  Type record = c.sym.resolve_key(type);
  if (record.is_array()) {
    Var count = c.meta_integer(record.car().list().cadr());
    if (!count.is_integer() || count.integer() < 1 ||
        !_pod_field(c, record.cdr()))
      return NULL;
    return %(elements $count $(record.cdr()));
  }
  if (!record || record.car() != <struct>) return NULL;
  List fields = c.sym.field_order(record);
  int unnamed = 0;
  foreach (List row in fields.cdr()) {
    if (!row.car()) unnamed = 1;
    else if (!_pod_field(c, row.cadr())) return NULL;
  }
  return unnamed ? _promoted_fields(c, fields.cdr()) : fields;
}

/* C exposes the names of an anonymous struct directly in its enclosing
   record. Padding has no value to stage. A union has no active-field tag. */
static List _promoted_fields(Compiler c, List fields) {
  Array members = auto [];
  while ((fields = Compiler.next_initializer_field(fields))) {
    List row = fields.car();
    fields = fields.cdr();
    if (row.car()) members.push(row);
    else {
      List nested = c.meta_pod_struct(row.cadr());
      if (!nested || nested.car() != <fields>) return NULL;
      foreach (List member in nested.cdr()) members.push(member);
    }
  }
  return cons(<fields>, members.list());
}

/** Enumerates a fixed array only when a staged value needs its elements. */
List Compiler.meta_pod_members(List shape) {
  if (shape.car() == <fields>) return shape.cdr();
  Array members = [];
  long count = shape.cadr().integer();
  for (long i = 0; i < count; i++) members.push($(i, shape.caddr()));
  return members.list_free();
}

static int _pod_field(Compiler c, Type type) =>
  c.meta_pod_scalar(type) || _meta_handle(c, type) ||
  c.meta_pod_struct(type);

/** Returns the arithmetic type for an enum, bit-field or boolean. */
Type Compiler.meta_pod_scalar(Compiler c, Type type) {
  if (type.is_bitfield()) type = type.cdr();
  if (c.sym.is_named_value_type(type, "Symbol")) return NULL;
  Type scalar = c.sym.resolve_key(type);
  if (scalar.is_enum()) return %(long long);
  if (scalar === %("bool") || scalar === %("_Bool")) return %(int);
  return c.sym.resolve_numeric_type(type);
}

/** Returns the value of a constant integral initializer or array extent. */
Var Compiler.meta_integer(Compiler c, List expression) {
  match (expression) {
    case %(expr ? (ident (?name))):
      return _enum_number(c, c.sym.lookup($(name), NULL));
    case %(expr ? (ident ?binding)): return _enum_number(c, binding);
    case %(expr ? $($grouped(?inner))): return c.meta_integer(inner);
    case %(expr ? (op (!or ?operator - + ~) ?inner)): {
      Var value = c.meta_integer(inner);
      if (!value.is_integer()) return void;
      if (operator == <->) return value.binary(<*>, -1);
      if (operator == <~>) return value.binary(<^>, -1);
      return value;
    }
    case %(expr ? (op ?operator ?left ?right)): {
      Var a = c.meta_integer(left), b = c.meta_integer(right);
      if (a.is_integer() && b.is_integer()) return a.binary(operator, b);
      return void;
    }
    case %(?(String spelling)):
      return Type.numeric_literal_value(%(int), spelling);
  }
  return expression ? c.folded_constant(expression) : void;
}

static Var _enum_number(Compiler c, List binding) {
  match (c.fact(%(enum-value $binding))) {
    case %(first): return 0;
    case %(next ?previous): {
      Var base = _enum_number(c, previous);
      return base.is_integer() ? base.binary(<+>, 1) : void;
    }
    case %(value ?value): return c.meta_integer(value);
  }
  return void;
}

static String _meta_handle(Compiler c, Type type) {
  foreach (String name in %("String" "Symbol" "List" "Array" "Map" "Var"))
    if (c.sym.is_named_value_type(type, name)) return name;
  return NULL;
}

// arguments of a `$` call

/** Returns the value the argument expression `node` of a `$` call passes to
    a parameter of type `want`, or of no declared type when `want` is NULL:
    a constant, captured syntax, or the result of another `$` call, which
    `call` evaluates. Captured literal syntax reaches a parameter that is not
    syntax as the literal's value, a `TypeInfo` parameter as the description
    of its type, and a `Source` parameter with its source text. Anything
    else is reported at `site`.
*/
Var Compiler.meta_argument(
  Compiler c, List node, Type want, Token site, MetaCall call) {
  Var value = void;
  if (want && node ~= %(expr ? (meta-cap ?captured))) {
    if (c.sym.is_named_value_type(want, "TypeInfo"))
      return MetaContext.type_description(captured);
    if (c.sym.is_named_value_type(want, "Source"))
      return MetaContext.source_description(captured);
  }
  match (node) {
    case %(expr ? (cast ? (expr ? (composite (commas *items)))))
      if (c.meta_pod_struct(want)):
        return _pod_argument(c, want, items, site, call);
    case %(expr ? (composite (commas *items)))
      if (c.meta_pod_struct(want)):
        return _pod_argument(c, want, items, site, call);
    case %(expr ? (meta-cap ?captured)):
      value = _captured_value(c, captured, want);
    case %(expr ? $($grouped(?inner))):
      return c.meta_argument(inner, want, site, call);
    case %(expr ? (macro-value ?definition)):
      return c.meta_argument(
        c.capture_macro_value(definition), want, site, call);
    case %(expr ? (meta-call *)): value = call(c, node, site);
    /* Negation multiplies, so a negated zero keeps its sign. */
    case %(expr ?type (op - ?operand)):
      value = c.meta_argument(operand, type, site, call).binary(<*>, -1);
    /* A constant applies an operator that has a compound assignment or a
       protocol member. The comparisons, which have only a member, compare
       in the operands' widest numeric type. */
    case %(expr ? (op ?(Symbol operator) ?left ?right)): {
      Symbol compound = operator.compound_assignment();
      if (compound || Compiler.operator_member(operator) ||
          Compiler.derived_member(operator)) {
        Type common = NULL;
        if (!compound) {
          Type a = c.sym.resolve_numeric_type(left.list().cadr());
          Type b = c.sym.resolve_numeric_type(right.list().cadr());
          if (a && b) common = a.widest(b);
        }
        value = c.meta_argument(left, common, site, call).binary(
          operator, c.meta_argument(right, common, site, call));
      }
    }
    default: value = c.folded_constant(node);
  }
  if (value is void) value = _name_syntax(c, node, site);
  return _scalar_value(c, value, want);
}

/* The initializer cursor handles positional, designated and elided braces. */
static List _pod_argument(
  Compiler c, Type type, List items, Token site, MetaCall call) {
  Var record = _pod_zero(c, type);
  foreach (List row in c.initializer_rows(type, items, NULL)) {
    List cases = row.cadr();
    (List condition, List path, Type target, List input) = cases.car();
    if (!target) $fail.stage_argument_constant(c, site);
    Var member = _pod_input(c, input, target, site, call);
    if (c.sym.is_var_type(target)) member = member is void ? %() : $(member);
    record = _pod_replaced(c, record, path.reverse(), member);
  }
  return record;
}

static Var _pod_input(
  Compiler c, List node, Type type, Token site, MetaCall call) {
  match (node) {
    case %(expr ? (literal ?literal ?(String spelling)))
      if (Type.is_char_pointer_like(literal) &&
          c.sym.resolve_key(type).is_array()):
        return _pod_bytes(c, type, spelling, site);
    case %(expr ("Var") (literal ? "void")): return void;
    case %(expr ? (array *items)): {
      Array array = [];
      foreach (List item in items)
        array.push(_pod_input(c, item, NULL, site, call));
      return array;
    }
    case %(expr ? (map *entries)): {
      Map map = {};
      foreach (List entry in entries) {
        Var key = _pod_input(c, entry.cadr(), NULL, site, call);
        map[key] = _pod_input(c, entry.caddr(), NULL, site, call);
      }
      return map;
    }
    case %(expr ? (ident ?binding)): {
      Var value = _enum_number(c, binding);
      if (value.is_integer()) return value;
    }
  }
  return c.meta_argument(node, type, site, call);
}

static List _pod_bytes(Compiler c, Type type, String spelling, Token site) {
  Block bytes = auto Block.new(1);
  if (!_string_bytes(bytes, spelling)) $fail.stage_argument_constant(c, site);
  int count = c.meta_pod_struct(type).cadr().integer();
  if (bytes.length > count)
    c.report_error(<macro>, "string initializer exceeds the array bound", site);
  Array values = [];
  Type element = c.sym.resolve_key(type).cdr();
  int unsigned_chars =
    c.sym.resolve_key(element).scalar() === %(unsigned char);
  const unsigned char *data = bytes.bytes;
  for (int i = 0; i < count; i++) {
    unsigned char ch = i < (int) bytes.length ? data[i] : 0;
    values.push(unsigned_chars ? (Var) ch : (Var) (char) ch);
  }
  return values.list_free();
}

static Var _pod_zero(Compiler c, Type type) {
  List fields = c.meta_pod_struct(type);
  if (fields) {
    Array values = fields.car() == <fields> ? ["x2c.record"] : [];
    foreach (List field in Compiler.meta_pod_members(fields))
      values.push(_pod_zero(c, field.cadr()));
    return values.list_free();
  }
  if (c.sym.is_var_type(type)) return $(Var.null());
  if (c.sym.is_named_value_type(type, "List")) return %();
  if (c.sym.is_named_value_type(type, "Symbol")) return (Symbol) 0;
  if (_meta_handle(c, type)) return Var.null();
  return _scalar_value(c, 0, c.meta_pod_scalar(type));
}

/* Anonymous subobject steps share the enclosing field list. An explicit
   brace for a whole anonymous member replaces its contiguous field values. */
static Var _pod_replaced(Compiler c, Var record, List path, Var member) {
  if (!path) return member;
  List frame = path.car();
  Array values = record.list();
  int index = 0;
  if (frame.cadr() == <index>)
    index = c.meta_integer(frame.caddr()).integer();
  else {
    List fields = c.meta_pod_struct(frame.car()).cdr();
    while (!frame.caddr()) {
      if (!path.cdr()) {
        List group = c.meta_pod_struct(frame[3]).cdr();
        if (!group) return values.list_free();
        index = _pod_position(fields, group.car().list().car());
        foreach (Var value in member.list().cdr()) values[index++] = value;
        return values.list_free();
      }
      path = path.cdr();
      frame = path.car();
    }
    index = _pod_position(fields, frame.caddr());
  }
  values[index] = _pod_replaced(c, values[index], path.cdr(), member);
  return values.list_free();
}

/* Field zero holds the record marker. */
static int _pod_position(List fields, Var name) {
  int index = 1;
  foreach (List field in fields) {
    if (field.car() == name) break;
    index++;
  }
  return index;
}

// folded constants

/** Returns the value of the folded constant `node`, or void when part of it
    is only known at run time. Literal folding hoists a constant into the
    compiler cache and leaves `(cache ID)`, a graph of ids over `cons`,
    `var` and `string` leaves.
*/
Var Compiler.folded_constant(Compiler c, Var node) {
  match (node) {
    case %(cache ?(int id)): return _cached_constant(c, c.id_keys[id]);
    case %(cons ?head ?tail):
      return cons(c.folded_constant(head), c.folded_constant(tail));
    case %(nil): return %();
  }
  return _constant_leaf(c, node);
}

/** Returns the value of a String or character literal from its source
    `spelling`, quotes included. C string pieces decode before joining, and
    the String ends at its first NUL. Returns void for unresolved native
    macro words. Character literals retain their ordinary `char` result.
*/
Var Compiler.literal_text_value(String spelling) {
  int len = spelling.len();
  if (len >= 2 && spelling[0] == '"') {
    Block text = auto Block.new(1);
    if (!_string_bytes(text, spelling)) return void;
    return String.new_len(text.bytes, text.length);
  }
  if (len >= 3 && spelling[0] == '\'') {
    if (scan_c_character(spelling) != len) return void;
    Block text = auto Block.new(1);
    _literal_piece(text, spelling + 1, len - 2);
    const char *data = text.bytes;
    return (char) (text.length ? data[0] : 0);
  }
  return void;
}

/* Adjacent C literals contribute every decoded byte, including NUL. */
static int _string_bytes(Block text, String spelling) {
  int length = spelling.len();
  for (int i = 0; i < length;) {
    if (spelling[i] != '"') return 0;
    int size = scan_c_string(spelling + i);
    if (size < 0) return 0;
    _literal_piece(text, spelling + i + 1, size - 2);
    i += size;
    while (i < length && isspace((unsigned char) spelling[i])) i++;
  }
  return 1;
}

static void _literal_piece(Block text, char *at, int length) {
  for (int i = 0; i < length;) {
    int value = (unsigned char) at[i], width = 1;
    int universal = at[i] == '\\' &&
      (at[i + 1] == 'u' || at[i + 1] == 'U');
    if (at[i] == '\\') width = scan_c_escape_value(at + i, value);
    i += width;
    if (value < 0) continue;
    if (universal && value > 0x7f) {
      Buffer encoded = auto Buffer.new();
      encoded.write_code_point(value);
      text.append(encoded.content.bytes, encoded.len());
    }
    else {
      unsigned char byte = value;
      text.push(&byte);
    }
  }
}

// values in code

/** Returns literal code for a compile-time `value`, preserving `declared`
    when supplied. An Array or Map, at any depth, becomes a literal that
    builds a fresh collection on every execution; other data comes from the
    literal cache. A cycle or a collection held twice is reported at `site`.
    Returns NULL for code Lists or values without a literal representation.
*/
List Compiler.meta_value_expression(
  Compiler c, Type declared, Var value, Token site) {
  List fields = value is <list> && declared
    ? c.meta_pod_struct(declared) : NULL;
  if (fields) {
    int array = fields.car() == <elements>;
    _refuse(c, value, site);
    List members = array ? value.list() : value.list().cdr();
    Array initial = [];
    foreach (List field in Compiler.meta_pod_members(fields)) {
      Type type = field.cadr();
      Var member = members.car();
      List code;
      if (c.sym.is_var_type(type))
        code = member.is_nil() ? $!Var{ void }
          : c.meta_value_expression(type, member.list().car(), site);
      else {
        Type scalar = c.meta_pod_scalar(type);
        if (c.sym.resolve_key(type).is_enum())
          scalar = Macro.number_type(member);
        code = member.is_null() ? $!int{ 0 }
          : c.meta_value_expression(scalar ? scalar : type, member, site);
      }
      initial.push(array ? code : %(dotinit ($(field.car())) $code));
      members = members.cdr();
    }
    return c.pod_literal(declared, initial.list_free());
  }
  if (value is not <list>) _refuse(c, value, site);
  Type type = declared ? declared : Macro.number_type(value);
  if (value is <list> && c.sym.is_named_value_type(declared, "Macro")) {
    List expression = c.macro_value_literal(value);
    return %(expr ("Macro") $(expression.caddr()));
  }
  if (c.sym.is_var_type(type)) type = %("Var");
  else c.sym.var_tag_for_type(type, type);
  if ((value.is_integer() || value.is_floating()) && type !== %("Var"))
    return _number_literal(c, declared, type, value);
  Type kind = NULL;
  if (value is <array>) kind = %("Array");
  else if (value is <map>) kind = %("Map");
  else if (value is <list>) kind = %("List");
  // Without a declared type, a List result is code; an Array or Map is data.
  if (declared ? type === %("Var") || type === kind
      : kind && kind !== %("List"))
    return _data_literal(c, declared, value, site);
  if (value is <string>) return _string_literal(c, declared, type, value);
  if (value is <symbol> && (!declared || type === %("Symbol")))
    return %(expr ("Symbol") (literal ("Symbol")
                  $(value.symbol().str()) $(value.symbol())));
  return NULL;
}

/** Makes a C99 compound literal from native field initializers. */
List Compiler.pod_literal(Compiler c, Type type, List values) {
  List initializer = %(expr () (composite (commas @values)));
  return c.sym.resolve_key(type).is_array()
    ? initializer : %(expr $type (cast $type $initializer));
}

// compile-time-only functions

/** Refuses a run-time call to a `meta` function this compiler derived
    compile-time only.

    Such a function reaches a `Meta` operation, so it exists only inside a
    compiler and the unit emits no definition for it. Unchecked, the call
    reaches the linker as an undefined symbol, which names the C spelling
    and not the source. Another `meta` function may call it: calling one is
    what makes the caller compile-time only too, so a body being parsed
    under the marker is left alone.
*/
void Compiler.check_meta_call(Compiler c, List callee, Token origin) {
  if (c.meta_body || !c.meta_comptime.len()) return;
  if (callee ~= %(
        expr ? (ident (binding ? ?name))) &&
      name is <string> && name in c.meta_comptime)
    $fail.stage_function_only(c, origin, name);
}

/** Returns whether `fn` is a `meta` function this compiler recorded as
    compile-time only, whose runtime form the unit does not emit.
*/
int Compiler.meta_is_comptime_only(Compiler c, List fn) {
  if (fn ~= %(function ? (bind (binding ? ?(String name)) *) ?))
    return name in c.meta_comptime;
  return 0;
}

// the values crossing between meta code and the program

/* Captured syntax passes as itself, except that a constant reaching a
   parameter that is neither `Var` nor `List` passes as its value. */
static Var _captured_value(Compiler c, Var captured, Type want) {
  if (!want || c.sym.is_var_type(want) ||
      c.sym.is_named_value_type(want, "List"))
    return captured;
  Var literal = captured is <list> ? _constant_leaf(c, captured) : void;
  if (literal is void || literal is <list>) return captured;
  return literal;
}

/* A name that is not a constant, such as a template's own local, passes as
   its syntax. The caller supplies expression syntax; anything other than a
   name is reported at `site`. */
static List _name_syntax(Compiler c, List node, Token site) {
  if (node ~= %(expr ? (ident ?))) return node;
  $fail.stage_argument_constant(c, site);
}

/* A number passed to a numeric parameter takes the parameter's type. */
static Var _scalar_value(Compiler c, Var value, Type want) {
  Type numeric = want ? c.sym.resolve_numeric_type(want) : NULL;
  Symbol tag = numeric ? numeric.scalar_tag() : 0;
  if (tag && (value.is_integer() || value.is_floating()))
    return value.convert(tag);
  return value;
}

static Var _cached_constant(Compiler c, List key) {
  match (key) {
    case %(cons ?head ?tail):
      return cons(c.folded_constant(head), c.folded_constant(tail));
    case %(var ?value):    return _constant_leaf(c, value);
    case %(string ?value): return _constant_leaf(c, value);
    case %(nil): return %();
  }
  return key;
}

/* The value of one folded leaf, or void when it is only known at run
   time. */
static Var _constant_leaf(Compiler c, List expr) {
  match (expr) {
    case %(expr ? $($grouped(?inner))):
      return _constant_leaf(c, inner);
    case %(expr ?type (cast ? ?inner)):
      return _cast_constant(c, type, inner);
    case %(expr ? (!set ?node (cache ?))): return c.folded_constant(node);
    case %(expr ? (!set ?node (expr ? (cache ?)))):
      return c.folded_constant(node);
    case %(expr ? (nil)):                       return %();
    case %(expr ? (expr ? (nil))):              return %();
    case %(expr ? (literal ? ? ?symbol)): return symbol;
    case %(expr ("String") $($called(
        %(expr ? (ident (binding ? "String_add"))),
        %(?left ?right)))):
      return _joined_constant(c, left, right);
    case %(expr ("String") (call "String_new" (args ?inner))):
      return _constant_leaf(c, inner);
    case %(expr ("Var") $($called(
        %(expr ? (ident (binding ? "int_var"))),
        %(?inner)))):
      return _constant_leaf(c, inner);
    case %(expr ("String") (literal ? ?text))
      if (text is <string>): return text;
    case %(expr (* char) (literal ? ?text))
      if (text is <string>):
      return Compiler.literal_text_value(text);
    case %(expr ?type (literal ? ?text))
      if (text is <string>):
      return ((Type) type).numeric_literal_value(text);
  }
  if (expr && expr.car() == <expr>) return void;
  return expr;
}

/* The type comes from a canonical cast expression's semantic Type slot. */
static Var _cast_constant(Compiler c, Type type, List inner) {
  Var constant = _constant_leaf(c, inner);
  if (constant is void) return void;
  Symbol tag = type.scalar_tag();
  return tag ? constant.convert(tag) : constant;
}

static Var _joined_constant(Compiler c, Var left, Var right) {
  Var a = c.folded_constant(left), b = c.folded_constant(right);
  if (a is void || b is void) return void;
  return a.string().add(b);
}

static List _string_literal(
  Compiler c, Type declared, Type type, String value) {
  if (!declared || type === $!Type{ char * })
    return %(expr (* char) (literal (* char) $(((Var) value).repr())));
  if (type !== %("String")) return NULL;
  List literal = %(expr ("String") (literal ("String") $value));
  return %(expr $declared $(c.cache(%(string $literal))));
}

// number literals

/* A number becomes a literal of its scalar type, or NULL when the type has
   none. */
static List _number_literal(Compiler c, Type declared, Type type, Var value) {
  type = c.sym.resolve_numeric_type(type);
  Symbol tag = type ? type.scalar_tag() : 0;
  if (!tag) return NULL;
  return Macro.number_literal(
    declared ? declared : type, type, value.convert(tag));
}

// data literals

/* Data code for `value`, converted to `declared` when there is one. */
static List _data_literal(Compiler c, Type declared, Var value, Token site) {
  if (value is <list>) _refuse(c, value, site);
  List expression = _data_form(c, value);
  return expression && declared
    ? c.convert_expression(expression, declared) : expression;
}

/* Reports at `site` a result that cannot become data in the program. */
static void _refuse(Compiler c, Var value, Token site) {
  Map marks = auto {};
  List problem = Var.independent_data_problem(value, marks);
  if (problem) c.report_error(<macro>, problem.car(), site, @(problem.cadr()));
}

/* Builds the parser's form of one data value, which
   `Var.independent_data_problem` accepted. Immutable values come from the
   literal cache; each Array or Map becomes a literal that builds a fresh
   collection every time it runs. */
static List _data_form(Compiler c, Var value) {
  if (value.is_null())
    return %(expr ("Var") (call "Var_null" (args)));
  if (_immutable(value)) {
    if (value is <list>) return c.cache_literal_list(value);
    return %(expr ("Var") $(c.cache_literal_var(value)));
  }
  if (value is <list>) return _list_form(c, value);
  if (value is <array>) return _array_form(c, value);
  if (value is not <map>) return NULL;
  return _map_form(c, value);
}

static List _list_form(Compiler c, List value) {
  List tail = %(nil);
  foreach (Var item in value.reverse()) {
    List head = _data_form(c, item);
    if (!head) return NULL;
    tail = %(expr ("List") (cons $head $tail));
  }
  return tail;
}

static List _array_form(Compiler c, Array value) {
  Array items = auto [];
  foreach (Var item in value) {
    List code = _data_form(c, item);
    if (!code) return NULL;
    items.push(code);
  }
  return %(expr ("Array") (array @(items.list())));
}

static List _map_form(Compiler c, Map map) {
  auto Array keys = [], entries = [];
  foreach (Var (key, item) in map) keys.push(key);
  // Cache ids and emission must not depend on bucket layout.
  foreach (Var key in keys.sort()) {
    List key_code = _data_form(c, key);
    List value_code = key_code ? _data_form(c, map[key]) : NULL;
    if (!value_code) return NULL;
    entries.push(%(map-entry $key_code $value_code));
  }
  return %(expr ("Map") (map @(entries.list())));
}

/* Strings, atoms, numbers, and Lists that hold only such values. */
static int _immutable(Var value) {
  if (value is <list>) {
    foreach (Var item in value.list()) if (!_immutable(item)) return 0;
    return 1;
  }
  return value is <string> || value.is_atom() ||
    value.is_integer() || value.is_floating();
}
