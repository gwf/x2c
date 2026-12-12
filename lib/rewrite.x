/*  rewrite.x -- pattern registration for compiler rewrites */
#pragma once
#include "meta.x"
#include "macrovalue/macrovalue.x"

/** Registers the decorated translator with its pattern and hole patterns. */
meta Code register_rewrite(Code function, Code pattern, List holes) {
  Macro shape = pattern.value();
  Array patterns = [];
  foreach (Code hole in holes) patterns.push(hole.value());
  return function.register_rewrite(shape, patterns.list_free());
}

/** Registers a translator for a macro with its hole patterns or for a Match
    pattern.
    The compiler tests the full pattern at the operations selected by its form,
    as described in `Code.register_rewrite`. User translators run in
    registration order before builtin defaults. To decline a rewrite, return
    void, null, or the input itself.
*/
macro Decorator $rewrite(Unit $function, Expr $pattern, Expr @holes) {
  @register_rewrite($function, $pattern, $holes)
}
