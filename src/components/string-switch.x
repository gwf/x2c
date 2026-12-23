/*  string-switch.x -- switches on a String

    A switch on a String selects its case by content. Each label the switch
    owns becomes its index, so the body stays an ordinary integer switch on
    a helper's result. The helper returns the index of the first label equal
    to the selector under ordinary `==`, or 0. Switches on the same type
    with the same labels share one helper. It is static, except for the
    switches in public inline functions, whose bodies the header publishes:
    they share one with external linkage.

    Each definition precedes the definitions that call it: the compiler
    settles whether a linked copy reaches a compile-time operation when the
    copy binds.
*/
#pragma once
#include "rewrite.x"
#include "grammar.x"
#include "ast-rewrite.x"
#include "compiler-meta.x"

/* The linked meta copies include these diagnostics from this owner. */
macro Stmt $report.string_switch_case(Expr $site) =>
  x2c_diagnostic_error_at(
    $site, <xform>, "a case in a String switch takes a string literal",
    "compare computed values with an if chain or match");

macro Stmt $report.string_switch_duplicate(Expr $site) =>
  x2c_diagnostic_error_at(
    $site, <xform>, "duplicate case in a String switch",
    "an earlier case in this switch has an equal label");

/* Whether `type` is the type of a C string literal. `lib/type.x` spells it
   `Type.is_char_pointer_like`, which a component cannot include; see
   `Compiler.prelude_sources`. */
meta static int _string_case_text(Type type) =>
  type ~= %((!or (dim *) (!quote *)) char) ||
  type ~= %((!or (dim *) (!quote *)) const char);

/* Strip grouping and give literal spellings the type Code.format reads. */
meta static Code _string_case_literal(List label) {
  match (label) {
    case %(expr ? $($grouped(?inner))): return _string_case_literal(inner);
    case %(expr ? (literal ?type ?text)) if (_string_case_text(type)):
      return %(expr (* char) (literal (* char) $text));
  }
  return NULL;
}

/* The index of `label` among `labels`. A label equal to an earlier one, or
   one that is no string literal, is reported at `site`, and the translation
   continues to report the rest. */
meta static List _string_case_index(
  List label, Map indices, Array labels, List site) {
  Code literal = _string_case_literal(label);
  if (!literal) {
    $report.string_switch_case(site);
    return label;
  }
  // Capture a native macro at the case before comparing or moving it.
  Code value = label;
  Var key;
  if (literal.format()) key = literal.value().repr();
  else {
    if (site) literal = %(at $(site.cadr()) $literal);
    value = literal.convert(%("String"));
    if (value.format()) key = value.value().repr();
    else key = value;
  }
  if (key in indices) $report.string_switch_duplicate(site);
  else {
    labels.push(value);
    indices[key] = labels.len();
  }
  int index = indices[key];
  return $!int{ $index };
}

/* `node` with each label the switch owns replaced by its index; `site` is
   the innermost origin around it. A nested switch owns its labels, and an
   expression holds none. The root is a statement; rewrite_children visits
   only Lists. */
meta static List _string_cases(
  List node, Map indices, Array labels, List site) {
  if (!node) return node;
  match (node) {
    case %((!or expr switch match) *): return node;
    case %(at ? ?inner):
      return %(at $(node.cadr())
               $(_string_cases(inner, indices, labels, node)));
    case %(case ?label):
      return %(case $(_string_case_index(label, indices, labels, site)));
  }
  List child;
  $ast.rewrite_children(
    node, child, _string_cases(child, indices, labels, site));
}

/* Return a known integer directly. This return belongs to the helper,
   outside the program statements that its rewrite rules see. */
meta static Code _string_case_return(int index) =>
  Code.bound(%(return $($!int{ $index })));

/* The helper shared by switches on `type` with the same `labels`, with
   external linkage when a public inline function holds the switch. */
meta static Code _string_switch_helper(Type type, List labels) {
  String role = _x2c_public_inline_role("string_switch");
  int public = !!role;
  List key = %(string-switch $type $labels $public);
  if (!public) role = "string_switch";
  List name = x2c_binding_for(key, role), s = x2c_binding_fresh("selector");
  List declared = public ? %(int) : %(static int);
  Array tests = [];
  int index = 0;
  foreach (List label in labels)
    tests.push($!{ if ($s == $label) $(_string_case_return(++index)) });
  x2c_place(
    %(unit-support $key),
    $!Unit{ $declared $name($type $s) {
      @(tests.list_free()) $(_string_case_return(0))
    } });
  Type callable = %((func ($type)) int);
  return $!($callable){ $name };
}

$rewrite($switched)
/** Lowers a switch on a String to an integer switch on its selector's
    index among the labels it owns, or declines another switch.
*/
meta Code string_switch_lowering(Code node) {
  if (node ~= $switched(?selector, ?body)) {
    Type type = selector.cadr();
    if (!type.is_named("String")) return node;
    Map indices = {};
    Array labels = [];
    List numbered = _string_cases(body, indices, labels, NULL);
    Code helper = _string_switch_helper(type, labels.list_free());
    return Code.lowered(
      %(switch $($!int{ $helper($selector) }) $numbered));
  }
  return node;
}
