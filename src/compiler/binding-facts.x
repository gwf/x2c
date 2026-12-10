/*  binding-facts.x -- binding facts

   Facts about bindings share one map, keyed by rows such as
   `(emitted BINDING)` and `(completion BINDING)`. */

/** Returns a binding's selected emitted spelling.

    A binding without an explicit emission rename uses its identity spelling.
*/
String Compiler.emitted_binding_name(Compiler c, List binding) {
  Var renamed;
  Map facts = c.semantic_binding_facts();
  if (facts.try_get(%(emitted $binding), renamed)) return renamed;
  return Ast.binding_spelling(binding);
}

/** Returns the source spelling for display, or NULL for an unnamed or
    compiler-generated binding without a source spelling.
*/
String Compiler.source_binding_name(Compiler c, List binding) {
  String name = Ast.binding_spelling(binding);
  Var source;
  if (c.semantic_binding_facts().try_get(%(source-spelling $binding), source))
    name = source;
  if (!Compiler.generated_scope(name)) return name;
  List local = c.fact(%(macro-local $binding));
  // A using hole keeps its private identity during binding. The fresh row
  // (definition binder spelling exposed) still names it for display.
  name = local ? local.caddr().str() : NULL;
  return Compiler.generated_scope(name) ? NULL : name;
}

// optional reference facts

/** Marks the optional references that `condition` proves present after an
    `if` whose arm for the other outcome cannot fall through. A missing `no`
    arm falls through.
*/
void Compiler.settle_condition(Compiler c, List condition, List yes, List no) {
  _settle(c, c.proven_references(condition, 1), no);
  _settle(c, c.proven_references(condition, 0), yes);
}

/** Marks the optional references that `condition` proves present for an
    operand that runs only when `condition` has truth `holds`. Returns the
    facts to restore after the operand.
*/
List Compiler.assume_condition(Compiler c, List condition, int holds) {
  List before = c.present_references();
  foreach (List binding in c.proven_references(condition, holds))
    c.mark_reference_present(binding);
  return before;
}

/** Records a nonnull optional parameter for the current lexical path. */
void Compiler.mark_reference_present(Compiler c, List binding) {
  List present = c.present_references();
  if (!(binding in present))
    c.set_fact(%(present-references), cons(binding, present));
}

/** Restores the optional-reference facts saved before a lexical path. */
void Compiler.restore_reference_presence(Compiler c, List before) {
  if (before === c.present_references()) return;
  if (before) c.set_fact(%(present-references), before);
  else c.drop_fact(%(present-references));
}

/** Returns the optional references proven present in this lexical path. */
List Compiler.present_references(Compiler c) =>
  c.fact(%(present-references));

/** Returns the optional-reference parameters that `condition` proves the
    caller supplied when it has truth `holds`. Direct truth and null tests
    prove presence, and `&&` and `||` combine their operands' proofs.
*/
List Compiler.proven_references(Compiler c, List condition, int holds) {
  match (condition) {
    case %(expr ? $($grouped(?inner))):
      return c.proven_references(inner, holds);
    case %(expr ? (op ! ?operand)):
      return c.proven_references(operand, !holds);
    case %(expr ? (op (!or ?op && ||) ?left ?right)):
      return _junction(c, op, left, right, holds);
    case %(expr ? (op (!or ?op == !=) ?left ?right)):
      return _null_comparison(c, op, left, right, holds);
    case %(expr (opt-ref *) (ident ?binding)):
      if (holds &&
          %(optional-reference-param $binding) in c.semantic_binding_facts())
        return %($binding);
  }
  return NULL;
}

// condition proofs

static void _settle(Compiler c, List proven, List other_arm) {
  if (proven && Ast.reference_guard_exits(other_arm))
    foreach (List binding in proven) c.mark_reference_present(binding);
}

/* A conjunction keeps its operands' proofs when it holds and a disjunction
   when it fails, the only outcomes that require every operand's result.
   proven_references selects Symbol operators and expression List operands. */
static List _junction(
  Compiler c, Symbol op, List left, List right, int holds) {
  if (holds != (op == <&&>)) return NULL;
  return c.proven_references(left, holds).append(
    c.proven_references(right, holds));
}

/* A comparison with a null literal tests the other operand; `==` inverts
   the outcome that proves presence. */
static List _null_comparison(
  Compiler c, Symbol op, List left, List right, int holds) {
  List operand = right;
  if (_null_literal(right)) operand = left;
  else if (!_null_literal(left)) return NULL;
  return c.proven_references(operand, op == <==> ? !holds : holds);
}

static int _null_literal(List expr) {
  match (expr) {
    case %(expr ? $($grouped(?inner))):
      return _null_literal(inner);
    case %(expr ? (ident (binding ? "NULL"))): return 1;
    case %(expr ? (literal ?ltype ?text)): {
      Type type = ltype, String spelling = text;
      unsigned long long value;
      return type.integer_literal_magnitude(spelling, value) && !value;
    }
  }
  return 0;
}
