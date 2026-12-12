/*  meta.x -- the compiler surface a `meta` function calls

    Copyright (c) 2025 Gary William Flake.

    Declares compiler-supplied operations on captured `Code` and semantic
    `Type` values, and the `x2c_` helpers without a captured receiver. Code
    construction uses quotations and canonical Lists; macro values live in
    `macrovalue/macrovalue.x`. The shared declaration-part helpers serve
    both the compiler and a project's meta helper. The language reference
    specifies "Compile-time calls and operations".

    Each compiler operation is a bodyless `meta` prototype. A
    `meta` function that reaches one, directly or through another `meta`
    function, is compile-time only: the compiler emits no run-time form for
    it and diagnoses a run-time call where it is written.

    The library builds it as an optional module, but the prelude's
    `var/var.x` includes it for its own `meta` rows, so every unit sees its
    declarations. Include it explicitly where `meta` functions are written.
    Shared compile-time definitions use ordinary source includes.
*/

#pragma once

#include "array/array.x"
#include "atom.x"
#include "common.x"
#include "list/list.x"
#include "match/match.x"
#include "string/string.x"
#include "symbol.x"
#include "symbolset.x"

/** A macro value for building and recognizing code. Call the macro to build
    code. Use it in a Match `case` to recognize that code and capture the
    macro's parameters.
*/
typedef List Macro;

/** Semantic type syntax with canonical List-pool lifetime. */
typedef List Type;

/* Shared qualifier classification and source spelling are implemented by
   the Type module. */
int Symbol.is_type_qualifier(Symbol symbol);
String Type.spelling(Type type);

/* Consume the qualifiers at the front of one type and report them as a set.
   The cursor advances past them so a caller can walk a pointer chain one
   level at a time. */
inline unsigned _x2c_type_qualifiers(Type &cursor) {
  unsigned found = 0;
  while (cursor.car() is <symbol>) {
    Symbol head = cursor.car();
    switch (head) {
      case <const>:    found |= 1; break;
      case <volatile>: found |= 2; break;
      case <restrict>: found |= 4; break;
      default: return found;
    }
    cursor = cursor.cdr();
  }
  return found;
}

/** Captured code parsed from source or produced by a quotation. */
typedef List Code;

// meta parameter types

/** Describes an argument's type at a `$` call. A `meta` parameter declared
    `TypeInfo` receives `((name N) (kind K) (type T) (fields F) (methods M))`.
    Use `List.assoc` to read a part.
*/
typedef List TypeInfo;

/** Pairs captured syntax with its original source text at a `$` call. A `meta`
    parameter declared `Source` receives `((text T) (file F) (syntax S))`. Both
    `Code.source_text` and `x2c_embed_text` read it directly.
*/
typedef List Source;

/* captured code

   Code properties a body cannot derive by walking the List: its
   type and value, the source the developer wrote, a binding's spelling,
   and the parts of a captured function. Each reaches compiler state the
   code only refers to. */

/** Returns the canonical semantic type of captured code in the current
    expansion. The compiler resolves unbound expressions, name values, and
    untyped quotations in that expansion. It drops qualifiers on the value
    itself and preserves qualifiers on a pointer's target or a function's
    return type.
*/
meta Type Code.type(Code value);

/** Returns the value of captured constant code, including a literal or a
    macro value. Rejects expressions that require runtime evaluation.
*/
meta Var Code.value(Code code);

/** Returns the original source text of `syntax` exactly as it appears in the
    file. This is the text carried by a `Source` argument. Incomplete syntax
    causes the expansion to fail.
*/
meta String Code.source_text(Var syntax);

/** Returns the spelling of a binding. Pass an identifier `String`, identifier
    syntax, or binding syntax. Any other input or an unknown binding causes the
    expansion to fail.
*/
meta String Code.binding_spelling(Var syntax);

/** Returns the function name as spelled in its definition. */
meta String Code.name(Code function);

/** Returns the `Func` signature for a function definition or name. The result
    has the form that `Func.new` accepts, such as `((func ("Var")) "Var")`.
*/
meta List Code.native_signature(Code value);

/** Returns an expression that reads the parameter named `name`. If the
    function has no such parameter, the expansion fails.
*/
meta Code Code.parameter(Code function, String name);

/** Returns a function's parameters as `(NAME TYPE)` rows. Pass function or
    prototype syntax, a captured identifier or binding, an `x2c_ident`, or a
    function name `String`. The name is `""` for unnamed parameters and `...`.
    The result is NULL for a `(void)` parameter list or a non-function.
*/
meta List Code.named_parameters(Var function);

/** Returns the statements in the body of `function`. */
meta List Code.body(Code function);

/** Returns the argument expressions that forward `parameters`, a `params`
    form or the parameters themselves. A `(void)` parameter list produces
    no arguments.
*/
meta List Code.arguments(Code parameters);

/** Tests whether a statement ends in a `return`, a non-returning raise,
    or a call that never returns.
*/
meta int Code.exits(Code statement);

/** Returns the C spelling of a static printf-family format string. A `String`
    literal becomes a C literal. If the format is known only at runtime, the
    result is NULL.
*/
meta String Code.format(Code value);

/** Tests whether the Match pattern expression `pattern` builds the same
    value each time it runs, so it can be prepared once.
*/
meta int Code.is_static_pattern(Code pattern);

/** Returns the value the Match pattern expression `pattern` builds, with
    the Symbol `x2c-dyn` in place of each part computed when it runs.
*/
meta Var Code.pattern_value(Code pattern);

/* lowering code

   What a translator returns: code converted, promoted, or called as the
   compiler would, marked as lowered code, which binding keeps as it is. */

/** Returns the expression with the conversion a destination of type `target`
    would apply.
*/
meta Code Code.convert(Code value, Type target);

/** Promotes a C string literal to a `String` and returns other values
    unchanged. The same promotion applies to a parenthesized literal or a
    conditional with literals in both arms. This is the conversion used for
    method receivers, `foreach` collections, and raise details.
*/
meta Code Code.promoted(Code value);

/** Returns an expression of type `type` that calls the protocol member. Before
    the call, each argument is evaluated once in order and converted to its
    parameter type.
*/
meta Code Code.call_in_order(Code member, List arguments, Type type);

/** Marks bound, typed code so the binder preserves it and skips the search for
    leftover binders. The transform still lowers the code as written, along
    with the surrounding code. Any parts of the original input embedded in the
    rewrite are lowered in place, outside the rule that returned them.

    The compiler first applies the effects in order. A `(cleanup TOKEN PLACED)`
    row replaces TOKEN in `code` with the lowered statements PLACED and marks
    the unit as needing exception support. Pass each effect row as a separate
    argument, or omit them all.
*/
meta Code Code.lowered(Code code, List @effects);

/** Marks bound, typed code for lowering without another binding pass. Use this
    for a translator's result or for placed code. The compiler first applies
    the effects in order. A `(new-name TOKEN ROLE)` row replaces TOKEN in
    `code` with a fresh binding. Pass each effect row as a separate argument,
    or omit them all.
*/
meta Code Code.bound(Code code, List @effects);

/** Returns the signature and argument reads for a `Func` adapter to a `Var`
    function with the lambda's parameters. The result has the form
    `(SIGNATURE (TYPE READ)...)`. SIGNATURE is a constant `List`. For each
    parameter, READ is the expression that reads its argument from `argv`, the
    argument vector of the `Func` `fn`. TYPE is the local variable's type, a
    pointer for a reference.
*/
meta List Code.func_parameters(Code parameters, Code fn, Code argv);

/* registering translators */

/** Registers a translator for code that matches `pattern`. Supply a Match
    pattern or a macro with optional hole patterns. For a macro, recognition
    follows the source views and binding identity rules of a macro-valued case.
    NULL holes use the macro's named captures.

    The compiler tests the pattern against operations of the corresponding
    form. Expression forms include indexed access, assignment, binary, unary
    and postfix operators, member calls by receiver type, calls by callee
    spelling, collection, string and lambda literals, and destructuring
    assignments. Statement rules cover `if`, `while`, `do`, `for`, `return`,
    blocks, expression statements, `switch`, `try`, `raise`, `match`,
    destructuring declarations and protocol conformance. A function pattern
    matches definitions.

    Writing `(!or OP...)` in an operator pattern registers the rule for each
    listed operator. If the pattern gives the operation or an operand the type
    `Var` or an alias of it, the rule applies to dynamic operations. These have
    an operand with `Var` identity and no resolution through a protocol member.
    The compiler presents each operation with type `Var`.

    For a member call, the receiver pattern `(expr MARK *)` can use a field
    keyword Symbol as its type. The rule applies when member lookup fails and
    the receiver's aggregate declares a field with that keyword, such as
    `delegate`.

    A `Unit` macro registers a function rule if its body consists of one
    function definition or just its one `Function` hole. The compiler applies
    function rules to each program function definition once, after binding and
    typing it and before lowering its body. It skips compiler-generated
    definitions, including lifted lambda bodies.

    Program rules also skip code generated by shipped components, such as the
    `String.join` call for an interpolated String or the `Map.update_n` call
    for a Map literal. The compiler still applies program rules to the
    program's expressions inside that code.

    The compiler tries rules with explicit return type and storage before rules
    with holes in those positions. To decline a match, return the input, void,
    or null. The only cost then is the match and the call. A replacement can be
    a function definition to bind or a bound or lowered code-value carrier. The
    compiler lowers the replacement as written and tries the other rules on it.
    It skips the rule that produced the replacement.
*/
meta Code Code.register_rewrite(Code function, List pattern, List holes);

/** Registers block items to follow matching local initializations. */
meta Code Code.register_after_initialization(
  Code function, Macro shape, List holes);

/* semantic types

   The generated-code questions: what a struct holds, how its declaration is
   spelled, what a name resolves to, whether a `Var` holds its values, and
   which operation a member call selects. These properties are recorded in the
   symbol table, so a body cannot derive them from syntax. */

/** Tests named-type ancestry without resolving through the named owner. */
meta int Type.is_named(Type type, String name);

/** Returns the numeric type reached through typedefs, or NULL. */
meta Type Type.numeric(Type type);

/** Tests String ancestry or a canonical char pointer/array type. */
meta int Type.is_text(Type type);

/** Tests whether a `Var` can hold a value of `type`: a numeric scalar or
    enum, Symbol, Var, Atom, String, List, or a typedef of one.
*/
meta int Type.is_value(Type type);

/** Returns the underlying type after resolving typedefs. */
meta Type Type.resolve(Type type);

/** Returns `(BASE MODIFIERS)`, the declaration parts that spell `type` in
    source.
*/
meta List Type.parts(Type type);

/** Returns the type a pointer points to or the element type of an array. */
meta Type Type.element(Type type);

/** Returns the parameter types of the function `type`, or of the function
    a pointer or array `type` refers to.
*/
meta List Type.parameters(Type type);

/** Returns the result type of the function `type`. */
meta Type Type.return_type(Type type);

/** Returns the struct or union tag `type` reaches through typedefs or one
    pointer level, or NULL.
*/
meta Type Type.aggregate(Type type);

/** Returns the named fields of the struct or union `type`, in declaration
    order, each as a `(NAME TYPE)` row. Fails the expansion when `type` is
    not a complete aggregate.
*/
meta List Type.fields(Type type);

/** Returns the resolved type's layout as `(NAME TYPE)` rows, including unnamed
    members.
*/
meta List Type.layout(Type type);

/** Returns the fields declared with a given field keyword, such as `delegate`.
    The result lists the matching fields of the aggregate tag as `(NAME TYPE)`
    rows in declaration order.
*/
meta List Type.marked_fields(Type aggregate, Symbol mark);

/** Returns the members of the enum `type` as `(NAME VALUE)` rows in
    declaration order. An implicit value is nil; a literal value retains
    its spelling, and another value is its expression.
*/
meta List Type.members(Type type);

/** Returns the result of ordinary `.` lookup for `name` on a receiver of type
    `type`. A field gives `(field ACCESS TYPE)` and a method gives
    `(method BINDING SIGNATURE)`. If several imported packages provide the
    method, the result is `(ambiguous PACKAGE...)`. A failed lookup returns
    NULL. Lookup selects methods only when `call` is nonzero, as for a call.
*/
meta List Type.resolve_member(Type type, String name, int call);

/** Returns the selected protocol callable, or null if unavailable in the
    current function. Selection includes explicit protocol adoption.
*/
meta Code Type.protocol_member(Type type, String name);

/** Returns the callable used for a bracket read. Lookup checks the type's own
    `getindex` first, then the selected protocol member. If neither is
    available, the result is null.
*/
meta Code Type.getter(Type type);

/** Returns the runtime helper for a dynamic update to a numeric scalar lvalue.
    For any other type, the result is null.
*/
meta String Type.update_helper(Type type);

/** Returns the generated tag name for the type named `name`, unique to
    this source file.
*/
meta Symbol Type.tag_name(String name);

/** Returns the spelling of the reverse converter from the type named
    `base` to the type named `participant`.
*/
meta String Type.reverse_name(String base, String participant);

/* names

   A quotation's `$name` fills a name with a String, but a name that a
   typed quotation reads, or that a meta function builds, is the checked
   identifier value this returns. */

/** Returns the checked identifier syntax for `spelling`, which the compiler
    resolves where the returned expression is bound. Fails the expansion
    when `spelling` is not an identifier.
*/
meta List x2c_ident(String spelling);

/** Creates a binding that a meta function can declare in placed code and
    reference in its result. The expansion fails if `role` is not an
    identifier.
*/
meta List x2c_binding_fresh(String role);

/** Returns the unit's binding for `key`, creating one for `role` on first use.
    Code placed once for that key and every result that refers to it use the
    same binding. The expansion fails if `role` is not an identifier.
*/
meta List x2c_binding_for(Var key, String role);

/* the invocation site

   Where the macro was written and what is beside it. A macro that reports
   its own diagnostic, or reads a data file next to its source, needs the
   site, which can differ from the compiler's current position. */

/** Returns the file the macro invocation appears in. */
meta String x2c_invocation_file(void);

/** Returns the line the macro invocation appears on. */
meta int x2c_invocation_line(void);

/** Returns the column the macro invocation begins at. */
meta int x2c_invocation_column(void);

/** Reads a file as text and records it as a translation dependency. Pass a
    `String` or a `Source` containing a `String` literal. The compiler resolves
    the path relative to the source file that named it. If the file cannot be
    read, the expansion fails.
*/
meta String x2c_embed_text(Var path);

/** Returns the collected declarations from included files whose paths end in
    `header_suffix`. The suffix must match the whole path or start at a `/`
    boundary. The result contains `(KIND NAME TYPE)` rows in deterministic
    order. Each `KIND` is `<function>`, `<typedef>`, `<struct>`, `<union>`,
    `<enum>`, `<enumerator>`, or `<variable>`. If no matching file was
    collected, the result is NULL.
*/
meta List x2c_header_declarations(String header_suffix);

/* ancestry and placement

   A macro that contributes code beyond its own result asks where it
   stands and places that code where the compiler finishes it. */

/** Returns the innermost enclosing construct of the requested kind, or nothing
    if there is none.

    Use `<declarator>` for the initialized declarator whose initializer
    directly contains the invocation. The result is a declaration with just
    that declarator.

    Use `<statement>` for the enclosing block item or, during lowering, the
    item being lowered. The result is its origin anchor for
    `x2c_diagnostic_fail_at`.

    Use `<function>` for the enclosing function definition. Its body is still
    the empty `(seq)`. Use `<unit>` for a `String` expression of the unit's
    path.
*/
meta Code x2c_enclosing(Symbol what);

/** Places `code` as part of the expansion's transaction.

    Use `%(after-statement)` to place code after the enclosing block item or
    the initialized declarator whose initializer contains the invocation. To
    place code after a declarator, the expansion must supply the complete
    initializer.

    Use `%(block-exit)` to run code on every transfer out of the enclosing
    block after that item or declarator. This has the effect of writing
    `defer code` immediately after it.

    Use `%(function-entry)` at parse or transform time to insert code at the
    entry of the enclosing function. The code runs in placement order after the
    parameters bind and before the first statement. For an invocation in a
    lambda body, placement during parsing targets the function containing the
    lambda. Placement during lowering targets the lambda's own lifted function.

    Use `%(unit-support)` for file-scope support declarations or
    `%(unit-support KEY)` to place them once per KEY. Use `%(unit-init)` for
    unit initialization or `%(unit-init AREA)` to select the `protocol`,
    `prepare`, `statics`, or `finish` area.
*/
meta void x2c_place(List where, Code code);

/* failing

   A macro that checks its argument needs to say what is wrong at the site
   the developer wrote, which no return value can do. */

/** Reports `message` with `notes` at the macro invocation and fails the
    expansion. Pass each String note as an argument, or omit the notes.
    This does not return.
*/
meta void x2c_diagnostic_fail(String message, List @notes);

/** Reports a diagnostic at syntax received by the macro and fails the
    expansion. The diagnostic includes `message` and `notes` under `category`,
    such as `<parse>` or `<type>`. The compiler uses the first position
    recorded in or around `node`, such as a captured statement's position. If
    no position is available, it reports at the macro invocation. This call
    never returns.
*/
meta void x2c_diagnostic_fail_at(
  Var node, Symbol category, String message, List @notes);

/** Reports an error at `node` and lets the expansion continue. The compiler
    locates `node` as in `x2c_diagnostic_fail_at` and reports `message` with
    `notes` under `category`. The translation fails when it finishes.
*/
meta void x2c_diagnostic_error_at(
  Var node, Symbol category, String message, List @notes);

/** Reports `message` with `notes` as a warning where it is raised, and
    returns so the expansion continues.
*/
meta void x2c_diagnostic_warn(String message, List @notes);

// definition hashes

/** Returns a `Map` of definition hashes for functions and initialized
    file-static values defined so far in the unit. Each definition maps to a
    String hash. Hashing starts at the first token after any `meta` marker and
    ends with the body or initializer. The compiler links copies of shipped
    `meta` code and binds a definition to its copy only when the hashes agree.
*/
meta Map x2c_meta_definition_hashes(void);

/* declaration parts

   The compiler and a project's helper both spell a Type as declaration
   syntax, so the one implementation lives here. */

/** Returns the diagnostic for a `type` that names its type with an Atom
    other than a C type keyword, as `%(String)` and `%(* Point)` do, or
    `NULL`. A type name is a String, as in `%("String")` and `%(* "Point")`;
    neither a short Symbol nor a long Atom supplies that representation.
*/
String type_name_error(List type) {
  Var name = type.last();
  if (name is <string>) return NULL;
  Symbol symbol = name;
  if (symbol &&
      (symbol == <*> || _base_keyword(symbol) || symbol.is_type_qualifier()))
    return NULL;
  if (name is not <lsym> && name is not <symbol>) return NULL;
  Array fixed = [];
  for (List rest = type; rest.cdr(); rest = rest.cdr())
    fixed.push(rest.car());
  fixed.push(name.str());
  String wanted = fixed.list_free().repr();
  return %"type name '$(name)' must be a String: write %$(wanted)";
}

/** Returns `(base modifiers)` for reconstructing a declaration of `type`.
    Function modifiers hold parameter syntax, and modifier order retains C
    declarator precedence.
*/
List type_declaration_parts(List type) {
  // A rest parameter's Type is one marker, not modifiers on its container.
  if (type ~= %(.... *)) return %($type ());
  List base = type_base_suffix(type);
  if (!base) return %($type ());
  List reversed = %(), qualifiers = %();
  for (List rest = type; rest !== base; rest = rest.cdr())
    reversed = cons(rest.car(), reversed);
  while (reversed && Symbol.is_type_qualifier(reversed.car())) {
    qualifiers = cons(reversed.car(), qualifiers);
    reversed = reversed.cdr();
  }
  Array syntax = [];
  foreach (Var item in reversed.reverse()) syntax.push(_modifier_syntax(item));
  return $(qualifiers.append(base), syntax.list_free());
}

/** Returns the suffix of `type` that begins at its typedef name or base
    keyword, sharing `type`, or `NULL` when it has none.
*/
List type_base_suffix(List type) {
  for (; type; type = type.cdr()) {
    Var head = type.car();
    if (head is <string> || _base_keyword(head))
      return type;
  }
  return NULL;
}

static int _base_keyword(Symbol symbol) {
  switch (symbol) {
    case <typedef>: case <struct>: case <union>: case <enum>: case <unqual>:
    case <int>: case <long>: case <short>: case <char>: case <signed>:
    case <unsigned>: case <void>: case <float>: case <double>: return 1;
    default: return 0;
  }
}

/* A function modifier's parameter types become parameter declarations. */
static Var _modifier_syntax(Var modifier) {
  if (modifier ~= %(func ?(List parameters))) {
    Array params = [];
    foreach (List parameter in parameters) {
      List (base, modifiers) = type_declaration_parts(parameter);
      params.push(%(param $base (bind () $modifiers)));
    }
    return %(fnmod (params @(params.list_free())));
  }
  return modifier;
}

/** Appends a base type's modifiers, preserving the initializer. */
List declarator_append_modifiers(List declarator, List modifiers) {
  if (!modifiers) return declarator;
  match (declarator) {
    case %(bind ?binding ?mods):
      return %(bind $binding (@(mods) @modifiers));
    case %(op = ?binding ?initializer):
      return %(op = $(declarator_append_modifiers(binding, modifiers))
               $initializer);
  }
  return declarator;
}

/** Constructs a declaration with the type modifiers on its bindings. */
List Macro.declaration(Type specifiers, List rows);
