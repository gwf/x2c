/*  bracket-access.x -- bracket access policy

    Array and Map mutation uses typed helpers. Generated families preserve
    mixed numeric operands. Other participants use indexing members. Each
    operand is evaluated once, in order. Admission resolves the getter.
*/

#pragma once
#include "rewrite.x"
#include "grammar.x"
#include "compiler-meta.x"
#include "integer-ops.x"

/* diagnostics

   The linked meta copies include these diagnostics from this owner. */
macro Stmt $fail.access_read(Expr $site, Expr $type) =>
  x2c_diagnostic_fail_at(
    $site, <xform>,
    %"type $($type.spelling()) does not support bracket indexing");

macro Stmt $fail.access_string_store(Expr $site) {
  {
    String note = "String is immutable: use the copy-producing "
                  "String.withindex, or bind a char * to write a "
                  "transient String.malloc buffer";
    x2c_diagnostic_fail_at(
      $site, <xform>, "String does not support bracket assignment",
      note);
  }
}

macro Stmt $fail.access_store(Expr $site, Expr $type) =>
  x2c_diagnostic_fail_at(
    $site, <xform>,
    %"type $($type.spelling()) does not support bracket assignment",
    "use an explicit copy-producing method where available");

macro Stmt $fail.access_update(Expr $site, Expr $type, Expr $value) {
  {
    String what = $value ? "compound assignment" : "increment or decrement";
    x2c_diagnostic_fail_at(
      $site, <xform>,
      %"type $($type.spelling()) does not support indexed $what");
  }
}

macro Stmt $fail.access_operand(Expr $site, Expr $op, Expr $type) {
  {
    String message = $op == <+>
      ? "indexed += requires a numeric, Var, or String operand"
      : "indexed compound assignment requires a numeric or Var operand";
    x2c_diagnostic_fail_at(
      $site, <xform>, message, %"right type: $($type.spelling())");
  }
}

// collection forms

macro Expression $x2c.collection.store(Expr $base, Expr $key, Expr $value) =>
  $base[$key] = $value;
macro Expression $x2c.collection.increment(Expr $base, Expr $key) =>
  ++$base[$key];
macro Expression $x2c.collection.decrement(Expr $base, Expr $key) =>
  --$base[$key];
macro Expression $x2c.collection.postincrement(Expr $base, Expr $key) =>
  $base[$key]++;
macro Expression $x2c.collection.postdecrement(Expr $base, Expr $key) =>
  $base[$key]--;

meta static int _collection_family(Code base) {
  Type type = base.type();
  return type.is_named("Array") ? 1 : type.is_named("Map") ? 2 : 0;
}

// participants

$rewrite($indexed)
/** Calls the getter bracket admission selected. */
meta Code access_read(Code code) {
  if (code ~= $indexed(?base, ?key)) {
    Type type = base.cadr(), result = code.cadr();
    Code getter = type.getter();
    if (!getter)
      $fail.access_read(NULL, type);
    return $!($result){ $getter($base, $key) };
  }
  return code;
}

/* Stores through the participant's `setindex` member. String is immutable
   and interned, so an in-place bracket write would mutate shared storage
   and leave its cached header hash stale. A raw write bypasses that
   invariant, while generic setindex returns a copy that this assignment
   would discard. */
meta static Code _participant_store(
  Code code, Code base, Code key, Code value) {
  Type type = base.cadr();
  if (type.is_named("String"))
    $fail.access_string_store(NULL);
  Code setter = type.protocol_member("setindex");
  if (!setter)
    $fail.access_store(NULL, type);
  return setter.call_in_order($(base, key, value), code.cadr());
}

/* Arithmetic uses the original operand type. Only the stored result
   converts to the element type. */
meta static Code _numeric_result(
  Type element, Type operand, Symbol op, List slot, List rhs) {
  if (<float> in element || <double> in element ||
      <float> in operand || <double> in operand) {
    switch (op) {
      case <+>: return $!( $slot[0] + $rhs );
      case <->: return $!( $slot[0] - $rhs );
      case <*>: return $!( $slot[0] * $rhs );
      case </>: return $!( $slot[0] / $rhs );
      default: return $!(({
        raise %(bad-types (op $($op)));
        $slot[0];
      }));
    }
  }
  // A shift promotes only its left operand. Other operations use the
  // width and signedness of the usual arithmetic conversions.
  Type promoted = op == <"<<"> || op == <">>"> ? %(int) : operand;
  return $!(({
    unsigned long long raw;
    int bits = 8 * sizeof($slot[0] + ($promoted) 0);
    $integer.checked_step(raw, $op, $slot[0], $rhs, bits,
      ($element) 0 + ($promoted) 0 - 1 > 0);
    raw;
  }));
}

/* Only a generated updateindex and its own slot operation opt in. An
   alias can override updateindex while inheriting the slot operation.
   Evaluate every operand before the array or map can return a pointer. */
meta static Code _mixed_update(
  Type signature, Type element, Code base, Code key, Symbol op, Code value) {
  // A typedef can supply its own getter with a different result type.
  if (signature.return_type() != element) return NULL;
  Type input = value.type();
  Type scalar = element.numeric(), operand = input.numeric();
  if (!scalar || operand == scalar) return NULL;
  String helper = !operand && input.is_named("Var")
    ? scalar.update_helper() : NULL;
  if (!operand && !helper) return NULL;
  List params = signature.parameters();
  Type family = params.car(), index = params.cadr();
  int map = !family.is_named("Block");
  List args = map ? $(family, index, %(* int), %(* "Var")) : $(family, index);
  if (family.resolve_member("_x2c_update_slot", 1) ~=
      %(method ?at ((func $args) * @element))) {
    List slot = x2c_binding_fresh("slot"), rhs = x2c_binding_fresh("rhs");
    Code update;
    // The scalar Var helper converts and stores only the completed result.
    if (helper) {
      operand = %("Var");
      Code apply = x2c_ident(helper);
      update = $!($element){ $apply($slot, $op, $rhs) };
    }
    else {
      Code result = _numeric_result(scalar, operand, op, slot, rhs);
      update = $!( $slot[0] = ($element) $result );
    }
    if (map && op == <+>) {
      // A missing key already holds the converted Var seed. Assigning the
      // conditional to an element preserves narrow and typedef result types.
      Code seed = helper ? $!( &$rhs ) : $!( NULL );
      Code first = helper ? $!( $slot[0] ) : $!( $slot[0] = ($element) $rhs );
      return $!(({
        $family target = $base;
        $index i = $key;
        $operand $rhs = $value;
        int inserted;
        $element *$slot = $at(target, i, &inserted, $seed);
        $element result;
        result = inserted ? ($first) : ($update);
      }));
    }
    List extra = map ? $($!(NULL), $!(NULL)) : NULL;
    return $!(({
      $family target = $base;
      $index i = $key;
      $operand $rhs = $value;
      $element *$slot = $at(target, i, @extra);
      $update;
    }));
  }
  return NULL;
}

/* Updates through the participant's `updateindex` member, or through
   `postfixindex` without a `value`. */
meta static Code _participant_update(
  Code code, Code base, Code key, Symbol op, Code value) {
  Type type = base.cadr();
  Code member = type.protocol_member(value ? "updateindex" : "postfixindex");
  if (!member)
    $fail.access_update(NULL, type, value);
  if (value) {
    Code update = _mixed_update(
      member.type(), code.cadr(), base, key, op, value);
    if (update) return update;
  }
  List operation = $!Symbol{ $op };
  List arguments = value
    ? $(base, key, operation, value) : $(base, key, operation);
  return member.call_in_order(arguments, code.cadr());
}

$rewrite($x2c.collection.store)
/** Selects the adopted collection setter for indexed assignment, or a
    participant's `setindex` member.
*/
meta Code access_store(Code code) {
  if (code ~= $x2c.collection.store(?base, ?key, ?value)) {
    Code receiver = base;
    Code setter = _collection_family(base)
      ? receiver.type().protocol_member("setindex") : NULL;
    if (setter) return $!Var{ $setter($base, $key, $value) };
    return _participant_store(code, base, key, value);
  }
  return code;
}

/* A collection's typed update after checking its operand, or a
   participant's `updateindex` member. */
meta static Code _access_update(
  Code code, Code base, Code key, Code value, Symbol op) {
  int family = _collection_family(base);
  if (!family || !base.type().protocol_member("updateindex"))
    return _participant_update(code, base, key, op, value);
  Type type = value.type();
  if (!type.is_named("Var") && !type.numeric() &&
      !(op == <+> && type.is_text())) {
    $fail.access_operand(NULL, op, type);
  }
  if (family == 1) return $!Var{ Array_updateindex($base, $key, $op, $value) };
  return $!Var{ Map_updateindex($base, $key, $op, $value) };
}

$rewrite(%(expr ? (op (!or <+=> <-=> (!quote *=) </=> <%=> <"<<="> <">>=">
  <&=> <^=> <|=>) (expr ? (index ? ?)) ?)))
/** Selects collection compound updates and checks accepted operands, or a
    participant's `updateindex` member.
*/
meta Code access_update(Code code) {
  if (code ~= %(expr ? (op ?(Symbol op) $($indexed(?base, ?key)) ?value)))
    return _access_update(
      code, base, key, value, _x2c_operator_row(op).car());
  return code;
}

/* Adds or subtracts one: a collection boxes it, and a participant's member
   converts the integer to its operand. */
meta static Code _access_step(Code code, Code base, Code key, Symbol op) {
  if (!_collection_family(base))
    return _participant_update(code, base, key, op, $!int{ 1 });
  return _access_update(code, base, key, $!int{ 1 }, op);
}

$rewrite($x2c.collection.increment)
$rewrite($x2c.collection.decrement)
/** Stores and returns the incremented or decremented element. */
meta Code access_prefix(Code code) {
  match (code) {
    case $x2c.collection.increment(?base, ?key):
      return _access_step(code, base, key, <+>);
    case $x2c.collection.decrement(?base, ?key):
      return _access_step(code, base, key, <->);
  }
  return code;
}

$rewrite($x2c.collection.postincrement)
$rewrite($x2c.collection.postdecrement)
/** Stores the updated element and returns its previous value. */
meta Code access_postfix(Code code) {
  Code base, key;
  Symbol op;
  match (code) {
    case $x2c.collection.postincrement(?b, ?k):
      { base = b; key = k; op = <++>; }
    case $x2c.collection.postdecrement(?b, ?k):
      { base = b; key = k; op = <-->; }
    default: return code;
  }
  int family = _collection_family(base);
  if (!family || !base.type().protocol_member("postfixindex"))
    return _participant_update(code, base, key, op, NULL);
  if (family == 1) return $!Var{ Array_postfixindex($base, $key, $op) };
  return $!Var{ Map_postfixindex($base, $key, $op) };
}
