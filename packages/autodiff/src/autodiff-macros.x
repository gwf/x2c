#pragma once

#include "x2c.x"
#include "meta.x"

/*  autodiff-macros.x -- dual-number families for forward-mode differentiation

    Copyright (c) 2026 Gary William Flake.

    `$ad.dual` gives one caller-declared struct the arithmetic of a dual
    number: `value` carries the primal and `tangent` carries its derivative
    along one direction. Every operation is an ordinary protocol row, so a
    dual value uses `+ - * / <` and dotted calls such as `x.sin()` directly.

    The scalar type is a hole. Instantiating the family over its own result
    makes the next order of derivative a distinct C type, so a nested
    derivative cannot confuse its perturbation with an outer one.

    `$ad.forward()` and `$ad.reverse()` decorate a `double` function and emit
    a sibling next to it: `f_dot` carries a tangent through the same
    statements, and `f_grad` records the forward sweep on a typed array tape
    and accumulates adjoints in reverse. Both read the typed AST, so `int`
    control flow is copied and only `double` arithmetic is differentiated.
    The transformations are meta functions. Their per-unit state is
    `meta static`: one registry per mode records the functions differentiated
    so far, so a later function can call their siblings, and a struct holds
    the reverse derivation in progress.
*/

/** Generates the dual-number members of `$D` over the scalar type `$S`.

    `$D` is a complete typedef `struct { $S value; $S tangent; }` declared
    before the invocation. `$d` names the `Var` converters (`Var.$d`,
    `$S.$d`) and `$tag` is the fresh Var tag. The remaining holes spell the
    scalar primitives the family lifts: for `double` they are the C library
    functions, and for a dual scalar they are that family's methods.
*/
macro Unit $ad.dual(
  Type $D, Name $d, Literal $tag, Type $S,
  Expr $sin, Expr $cos, Expr $exp, Expr $log, Expr $sqrt, Expr $tanh
) {
  Var $D.var($D value) {
    $D *boxed = xmalloc(sizeof($D));
    *boxed = value;
    return Var.new($tag, boxed);
  }

  $D Var.$d(Var value) => *($D *) value.pointer();

  $D $S.$d($S value) {
    $D result = { value };
    return result;
  }

  $D $D.add($D a, $D b) {
    $D result = { a.value + b.value, a.tangent + b.tangent };
    return result;
  }

  $D $D.sub($D a, $D b) {
    $D result = { a.value - b.value, a.tangent - b.tangent };
    return result;
  }

  $D $D.mul($D a, $D b) {
    $D result = {
      a.value * b.value, a.tangent * b.value + a.value * b.tangent
    };
    return result;
  }

  $D $D.div($D a, $D b) {
    $D result = {
      a.value / b.value,
      (a.tangent * b.value - a.value * b.tangent) / (b.value * b.value)
    };
    return result;
  }

  $D $D.neg($D a) {
    $D result = { -a.value, -a.tangent };
    return result;
  }

  int $D.compare($D a, $D b) =>
    a.value < b.value ? -1 : a.value > b.value;

  $D $D.sin($D a) {
    $D result = { $sin(a.value), $cos(a.value) * a.tangent };
    return result;
  }

  $D $D.cos($D a) {
    $D result = { $cos(a.value), -($sin(a.value) * a.tangent) };
    return result;
  }

  $D $D.exp($D a) {
    $S value = $exp(a.value);
    $D result = { value, value * a.tangent };
    return result;
  }

  $D $D.log($D a) {
    $D result = { $log(a.value), a.tangent / a.value };
    return result;
  }

  $D $D.sqrt($D a) {
    $S value = $sqrt(a.value);
    $D result = { value, a.tangent / (value + value) };
    return result;
  }

  $D $D.tanh($D a) {
    $S value = $tanh(a.value);
    $D result = { value, a.tangent - a.tangent * value * value };
    return result;
  }

  $D $D.fabs($D a) {
    $S zero = 0.0;
    $D result = { a.value, a.tangent };
    if (a.value < zero) {
      result.value = -a.value;
      result.tangent = -a.tangent;
    }
    return result;
  }

  /* exp(b log a): defined for a positive base, unlike C `pow`. */
  $D $D.pow($D a, $D b) {
    $S logarithm = $log(a.value);
    $S value = $exp(b.value * logarithm);
    $D result = {
      value,
      value * (b.tangent * logarithm + b.value * a.tangent / a.value)
    };
    return result;
  }

  protocol Var($D);
}

/* Source forms recognized by the differentiation passes. */

macro Expression $ad.form.reference(Name $name) =>
  $name;

macro Expression $ad.form.grouped(Expr $value) =>
  ($value);

macro Expression $ad.form.casted(Type $type, Expr $value) =>
  ($type) $value;

macro Expression $ad.form.called(Expr $callee, Expr @args) =>
  $callee(@args);

macro Expression $ad.form.selected(Expr $test, Expr $yes, Expr $no) =>
  $test ? $yes : $no;

macro Expression $ad.form.added(Expr $left, Expr $right) =>
  $left + $right;

macro Expression $ad.form.subtracted(Expr $left, Expr $right) =>
  $left - $right;

macro Expression $ad.form.multiplied(Expr $left, Expr $right) =>
  $left * $right;

macro Expression $ad.form.divided(Expr $left, Expr $right) =>
  $left / $right;

macro Expression $ad.form.commas(Expr $left, Expr $right) =>
  $left, $right;

macro Expression $ad.form.negated(Expr $value) =>
  -$value;

macro Expression $ad.form.positive(Expr $value) =>
  +$value;

macro Expression $ad.form.assigned_form(Expr $target, Expr $value) =>
  $target = $value;

macro Expression $ad.form.add_assigned(Expr $target, Expr $value) =>
  $target += $value;

macro Expression $ad.form.sub_assigned(Expr $target, Expr $value) =>
  $target -= $value;

macro Expression $ad.form.mul_assigned(Expr $target, Expr $value) =>
  $target *= $value;

macro Expression $ad.form.div_assigned(Expr $target, Expr $value) =>
  $target /= $value;

macro Expression $ad.form.mod_assigned(Expr $target, Expr $value) =>
  $target %= $value;

macro Expression $ad.form.pre_inc(Expr $target) =>
  ++$target;

macro Expression $ad.form.pre_dec(Expr $target) =>
  --$target;

macro Expression $ad.form.post_inc(Expr $target) =>
  $target++;

macro Expression $ad.form.post_dec(Expr $target) =>
  $target--;

macro Stmt $ad.form.block(Stmt @items) {
  { @items }
}

macro Stmt $ad.form.if(Expr $condition, Stmt $yes) {
  if ($condition) $yes
}

macro Stmt $ad.form.if_else(Expr $condition, Stmt $yes, Stmt $no) {
  if ($condition) $yes else $no
}

macro Stmt $ad.form.while(Expr $condition, Stmt $body) {
  while ($condition) $body
}

macro Stmt $ad.form.do(Stmt $body, Expr $condition) {
  do $body while ($condition)
}

macro Stmt $ad.form.for(Expr $init, Expr $condition, Expr $step, Stmt $body) {
  for ($init; $condition; $step) $body
}

macro Stmt $ad.form.return(Expr $value) {
  return $value;
}

macro Stmt $ad.form.statement(Expr $value) {
  $value;
}

macro Stmt $ad.form.break() {
  break;
}

macro Stmt $ad.form.continue() {
  continue;
}

macro Stmt $ad.form.empty() {
  ;
}

macro Stmt $ad.form.declaration(Type $type, DeclaratorRow @rows) {
  $type @rows;
}

macro Unit $ad.form.function(Type $spec, Name $name, Param $params, Stmt @items) {
  $spec $name($params) { @items }
}


meta void ad_fail(String message, Var form) {
  x2c_diagnostic_fail("ad: " + message, form.repr());
}

meta int ad_mutates(Var form) {
  if (!form.is(<list>)) return 0;
  List node = form;
  match (node) {
    case $ad.form.assigned_form(?target, ?value): return 1;
    case $ad.form.add_assigned(?target, ?value): return 1;
    case $ad.form.sub_assigned(?target, ?value): return 1;
    case $ad.form.mul_assigned(?target, ?value): return 1;
    case $ad.form.div_assigned(?target, ?value): return 1;
    case $ad.form.mod_assigned(?target, ?value): return 1;
    case $ad.form.pre_inc(?target): return 1;
    case $ad.form.pre_dec(?target): return 1;
    case $ad.form.post_inc(?target): return 1;
    case $ad.form.post_dec(?target): return 1;
    case %(op ?op (expr ? ?) *rest):
      if (%(= += -= *= /= %= ++ --).contains(op)) return 1;
    case %(postfix ?op *rest):
      if (%(++ --).contains(op)) return 1;
  }
  foreach (Var child, node) if (ad_mutates(child)) return 1;
  return 0;
}

meta List ad_pure(List e) {
  if (ad_mutates(e)) ad_fail("assignment inside an expression", e);
  return e;
}

/* Syntax constructors shared by the forward and reverse transformations. */

meta List ad_zero(void) => $!double{ 0.0 };

meta List ad_one(void) => $!double{ 1.0 };

meta int ad_is_zero(List e) => e.equal(ad_zero());

meta int ad_is_one(List e) => e.equal(ad_one());

meta List ad_neg(List a) {
  if (ad_is_zero(a)) return a;
  return $!( -$a );
}

meta List ad_add(List a, List b) {
  if (ad_is_zero(a)) return b;
  if (ad_is_zero(b)) return a;
  return $!( $a + $b );
}

meta List ad_sub(List a, List b) {
  if (ad_is_zero(b)) return a;
  if (ad_is_zero(a)) return ad_neg(b);
  return $!( $a - $b );
}

meta List ad_mul(List a, List b) {
  if (ad_is_zero(a)) return a;
  if (ad_is_zero(b)) return b;
  if (ad_is_one(a)) return b;
  if (ad_is_one(b)) return a;
  return $!( $a * $b );
}

meta List ad_div(List a, List b) {
  if (ad_is_zero(a)) return a;
  if (ad_is_one(b)) return a;
  return $!( $a / $b );
}

meta int ad_is_double(List e) => !!e.match(%(expr (double) ?));

meta int ad_is_double_spec(List type) {
  return type.equal($!Type{ double }) || type.equal($!Type{ const double });
}

meta String ad_dot(String name) => name + "_dot";

/* Each source variable has one derivative binding in the generated sibling. */
meta Map ad_derivatives(List names) {
  Map bindings = {};
  foreach (Var name, names) bindings[name] = x2c_binding_fresh("derivative");
  return bindings;
}

meta List ad_id(Var name) {
  List ident = name.is(<list>) ? name.list() : x2c_ident(name);
  return $!( $ident );
}

meta Var ad_unbind(Var form) {
  if (!form.is(<list>)) return form;
  List items = form;
  if (!items) return items;
  match (items) {
    case %(binding ? ?name): return $(name);
    case %(at ? ?node): return ad_unbind(node);
  }
  return items.map(%!(Var part) => ad_unbind(part));
}

meta Var ad_var_name(List e) {
  match (e) {
    case $ad.form.reference(?name): return Code.binding_spelling(name);
  }
  return %();
}

meta List ad_set(Var name, List value) {
  return $!{ $(ad_id(name)) = $value; };
}

/* Math primitive derivatives. */

meta List ad_call(String name, List args) {
  return $!( $(x2c_ident(name))(@args) );
}

meta List ad_call1(String name, List a) => ad_call(name, $(a));

meta List ad_select(List test, List a, List b) {
  return $!( $test ? $a : $b );
}

meta List ad_less(List a, List b) => $!( $a < $b );

meta List ad_less_eq(List a, List b) => $!( $a <= $b );

meta List ad_square(List a) => ad_mul(a, a);

meta List ad_recip(List e) => ad_div($!double{ 1.0 }, e);

meta List ad_plus_one(List e) => ad_add($!double{ 1.0 }, e);

meta List ad_minus_one(List e) => ad_sub($!double{ 1.0 }, e);

meta List ad_sum_squares(List a) {
  return ad_add(ad_square(a[0]), ad_square(a[1]));
}

/* Build only the requested partial of a known math primitive. Callers pass
   its typed arguments and their zero-based position; an unknown name has no
   primitive derivative. */
meta List ad_partial(String name, int i, List a) {
  List (x, y) = a;
  switch (name) {
    case "sin": return ad_call("cos", a);
    case "cos": return ad_neg(ad_call("sin", a));
    case "tan": return ad_recip(ad_square(ad_call("cos", a)));
    case "asin":
      return ad_recip(ad_call1("sqrt", ad_minus_one(ad_square(x))));
    case "acos":
      return ad_neg(ad_recip(ad_call1("sqrt", ad_minus_one(ad_square(x)))));
    case "atan": return ad_recip(ad_plus_one(ad_square(x)));
    case "atan2":
      return i == 0
        ? ad_div(y, ad_sum_squares(a))
        : ad_neg(ad_div(x, ad_sum_squares(a)));
    case "sinh": return ad_call("cosh", a);
    case "cosh": return ad_call("sinh", a);
    case "tanh": return ad_minus_one(ad_square(ad_call("tanh", a)));
    case "asinh":
      return ad_recip(ad_call1("sqrt", ad_plus_one(ad_square(x))));
    case "acosh":
      return ad_recip(ad_call1("sqrt",
        ad_sub(ad_square(x), $!double{ 1.0 })));
    case "atanh": return ad_recip(ad_minus_one(ad_square(x)));
    case "exp":
    case "expm1": return ad_call("exp", a);
    case "exp2":
      return ad_mul(ad_call("exp2", a), $!double{ 0.6931471805599453 });
    case "log": return ad_recip(x);
    case "log2":
      return ad_recip(ad_mul(x, $!double{ 0.6931471805599453 }));
    case "log10":
      return ad_recip(ad_mul(x, $!double{ 2.302585092994046 }));
    case "log1p": return ad_recip(ad_plus_one(x));
    case "sqrt": return ad_div($!double{ 0.5 }, ad_call("sqrt", a));
    case "cbrt":
      return ad_recip(ad_mul($!double{ 3.0 }, ad_square(ad_call("cbrt", a))));
    case "hypot": return ad_div(i == 0 ? x : y, ad_call("hypot", a));
    case "fabs":
      return ad_select(ad_less(x, $!double{ 0.0 }),
        $!double{ -1.0 }, $!double{ 1.0 });
    case "fmin":
      return i == 0
        ? ad_select(ad_less_eq(x, y), $!double{ 1.0 }, $!double{ 0.0 })
        : ad_select(ad_less(y, x), $!double{ 1.0 }, $!double{ 0.0 });
    case "fmax":
      return i == 0
        ? ad_select(ad_less_eq(y, x), $!double{ 1.0 }, $!double{ 0.0 })
        : ad_select(ad_less(x, y), $!double{ 1.0 }, $!double{ 0.0 });
    case "pow":
      return i == 0
        ? ad_mul(y, ad_call("pow",
          $(x, ad_sub(y, $!double{ 1.0 }))))
        : ad_mul(ad_call("pow", a), ad_call1("log", x));
  }
  return %();
}

/* The functions each mode has differentiated in this unit, newest first. A
   later function can call their siblings. */
meta static List ad_forward_siblings = %();
meta static List ad_reverse_siblings = %();

/* Adds a decorated function's name to one mode's registry. */
meta List ad_register(List registry, List fn) {
  match (fn) {
    case $ad.form.function(?spec, ?identity, *params, *items): {
      List type = spec;
      if (type.last() != <double>) ad_fail("function must return double", fn);
      return $(Code.binding_spelling(identity), @registry);
    }
  }
  return registry;
}

/* The chain rule over a primitive's arguments. */
meta List ad_call_tangent(
  String name, List ftype, List args, Map names) {
  List unbound = ad_unbind(args);
  List partial = ad_partial(name, 0, unbound);
  if (partial) {
    List total = ad_zero();
    int i = 0;
    foreach (List argument, args) {
      List da = ad_tangent(argument, names);
      if (!ad_is_zero(da)) {
        List term = ad_select($!( $da == 0.0 ),
          ad_zero(), ad_mul(da, ad_partial(name, i, unbound)));
        total = ad_add(total, term);
      }
      i++;
    }
    return total;
  }
  if (name in ad_forward_siblings) {
    List ptypes = ((List) ftype[0])[1];
    Array out = auto [];
    foreach (List argument, args) {
      out.push(ad_unbind(argument));
      if (((List) ptypes.car()).equal($!Type{ double }))
        out.push(ad_tangent(argument, names));
      ptypes = ptypes.cdr();
    }
    return ad_call(ad_dot(name), out);
  }
  ad_fail("call to a function without a derivative", name);
}

/* The tangent of an expression, given the names being differentiated. */
meta List ad_tangent(List e, Map names) {
  if (!ad_is_double(e)) return ad_zero();
  match (e) {
    case %(expr ? (literal ? ?)): return ad_zero();
    case $ad.form.reference(?identity): {
      Var n = ad_var_name(e);
      if (n)
        if (n in names) return ad_id(names[n]);
      return ad_zero();
    }
    case $ad.form.grouped(?a): return ad_tangent(a, names);
    case $ad.form.casted(?type, ?a): return ad_tangent(a, names);
    case $ad.form.negated(?a):   return ad_neg(ad_tangent(a, names));
    case $ad.form.positive(?a):   return ad_tangent(a, names);
    case $ad.form.called(?callee, *cargs): {
      Var name = ad_var_name(callee);
      if (!name) ad_fail("unsupported expression", e);
      return ad_call_tangent(name, Code.type(callee), cargs, names);
    }
    case $ad.form.selected(?c, ?a, ?b): {
      return ad_select(ad_unbind(ad_pure(c)),
        ad_tangent(a, names), ad_tangent(b, names));
    }
    case $ad.form.added(?a, ?b):
      return ad_add(ad_tangent(a, names), ad_tangent(b, names));
    case $ad.form.subtracted(?a, ?b):
      return ad_sub(ad_tangent(a, names), ad_tangent(b, names));
    case $ad.form.multiplied(?a, ?b):
      return ad_add(ad_mul(ad_tangent(a, names), ad_unbind(b)),
                    ad_mul(ad_unbind(a), ad_tangent(b, names)));
    case $ad.form.divided(?a, ?b): {
      List da = ad_tangent(a, names);
      List db = ad_tangent(b, names);
      List ua = ad_unbind(a);
      List ub = ad_unbind(b);
      return ad_div(ad_sub(ad_mul(da, ub), ad_mul(ua, db)), ad_mul(ub, ub));
    }
    case %(expr ? (op ? ? ?)): ad_fail("unsupported operator", e);
  }
  ad_fail("unsupported expression", e);
}

/* An assignment, compound assignment, or step, normalised to (name rhs). */
meta List ad_step(List e, Var op, List target) {
  Var n = ad_var_name(target);
  if (!n) return %();
  List one = ad_is_double(target) ? $!double{ 1.0 } : $!int{ 1 };
  Type type = Code.type(target);
  List rhs = op == <+> ? $!($type){ $target + $one }
                      : $!($type){ $target - $one };
  return $(n, rhs);
}

meta List ad_update(List e) {
  match (e) {
    case $ad.form.pre_inc(?target):      return ad_step(e, <+>, target);
    case $ad.form.pre_dec(?target):      return ad_step(e, <->, target);
    case $ad.form.post_inc(?target): return ad_step(e, <+>, target);
    case $ad.form.post_dec(?target): return ad_step(e, <->, target);
    case $ad.form.assigned_form(?target, ?rhs): {
      Var n = ad_var_name(target);
      if (!n) return %();
      return $(n, rhs);
    }
    case $ad.form.add_assigned(?target, ?rhs): {
      Type t = Code.type(target);
      Var n = ad_var_name(target);
      if (!n) return %();
      return $(n, $!($t){ $target + $rhs });
    }
    case $ad.form.sub_assigned(?target, ?rhs): {
      Type t = Code.type(target);
      Var n = ad_var_name(target);
      if (!n) return %();
      return $(n, $!($t){ $target - $rhs });
    }
    case $ad.form.mul_assigned(?target, ?rhs): {
      Type t = Code.type(target);
      Var n = ad_var_name(target);
      if (n) return $(n, $!($t){ $target * $rhs });
    }
    case $ad.form.div_assigned(?target, ?rhs): {
      Type t = Code.type(target);
      Var n = ad_var_name(target);
      if (n) return $(n, $!($t){ $target / $rhs });
    }
  }
  return %();
}

meta List ad_fwd_decl(List declarator, Map names) {
  match (declarator) {
    case %(op = (bind (binding ? ?name) ()) ?init):
      return $!{ double $(names[name]) = $(ad_tangent(ad_pure(init), names)); };
    case %(bind (binding ? ?name) ()):
      return $!{ double $(names[name]) = 0.0; };
  }
  ad_fail("unsupported declarator", declarator);
}

meta List ad_fwd_update(List s, List update, Map names) {
  if (!update) return $(ad_unbind(ad_pure(s)));
  (Var n, List rhs) = update;
  ad_pure(rhs);
  if (!(n in names)) return $(ad_unbind(s));
  List tangent = ad_set(names[n], ad_tangent(rhs, names));
  return $(tangent, ad_unbind(s));
}

/* One source item can contribute several generated statements. */
meta List ad_fwd_items(List items, Map names) {
  List out = %();
  foreach (List item, items) out = %(@out @(ad_fwd_item(item, names)));
  return out;
}

meta List ad_fwd_body(List s, Map names) {
  match (s) {
    case $ad.form.block(*items):
      return $!{ { @(ad_fwd_items(items, names)) } };
  }
  return $!{ { @(ad_fwd_item(s, names)) } };
}

meta List ad_fwd_declaration(List s, List type, List decls, Map names) {
  List original = ad_unbind(s);
  if (s.car() == <decl>) {
    Macro statement = macro Stmt(Decl $decl) { $decl; };
    original = statement(original);
  }
  List out = $(original);
  if (!ad_is_double_spec(type)) { ad_pure(s); return out; }
  foreach (List d, decls)
    out = $(@out, ad_fwd_decl(d, names));
  return out;
}

meta List ad_fwd_item(List s, Map names) {
  match (s) {
    case %(at ? ?node): return ad_fwd_item(node, names);
    case $ad.form.declaration(?type, *decls): {
      return ad_fwd_declaration(s, type, decls, names);
    }
    case %(decl ?type (bindings *decls)):
      return ad_fwd_declaration(s, type, decls, names);
    case $ad.form.statement(?e): return ad_fwd_update(s, ad_update(e), names);
    case $ad.form.if(?c, ?then):
      return $($!{ if ($(ad_unbind(ad_pure(c)))) $(ad_fwd_body(then, names)) });
    case $ad.form.if_else(?c, ?then, ?alt):
      return $($!{ if ($(ad_unbind(ad_pure(c))))
        $(ad_fwd_body(then, names)) else $(ad_fwd_body(alt, names)) });
    case $ad.form.while(?c, ?body):
      return $($!{ while ($(ad_unbind(ad_pure(c))))
        $(ad_fwd_body(body, names)) });
    case $ad.form.do(?body, ?c):
      return $($!{ do $(ad_fwd_body(body, names))
        while ($(ad_unbind(ad_pure(c)))); });
    case $ad.form.for(?init, ?c, ?step, ?body):
      return ad_fwd_for(init, c, step, body, names);
    case $ad.form.block(*items):
      return $($!{ { @(ad_fwd_items(items, names)) } });
    case $ad.form.return(?e): {
      return $($!{ return $(ad_tangent(ad_pure(e), names)); });
    }
    case $ad.form.empty(): return %();
    case $ad.form.break(): return $(s);
    case $ad.form.continue(): return $(s);
  }
  ad_fail("unsupported statement", s);
}

/* A declarator's name, for the declared-double scan. */
meta List ad_declarator_names(List decls) {
  Array names = auto [];
  foreach (List d, decls) {
    match (d) {
      case %(op = (bind (binding ? ?n) ()) ?): names.push(n);
      case %(bind (binding ? ?n) ()): names.push(n);
    }
  }
  return names;
}

/* Every plain double declaration in the body is differentiated too; any
   other double identifier is a constant. This pair walks the whole
   tree, so it stays recursive; concatenating once per node, which is what a
   loop would do here, costs more than the recursion it replaces. */
meta List ad_declared_doubles(Var form) {
  if (!form.is(<list>)) return %();
  List items = form;
  if (!items) return %();
  match (items) {
    case $ad.form.declaration(?type, *decls): {
      if (ad_is_double_spec(type)) return ad_declarator_names(decls);
      return %();
    }
    case %(decl ?type (bindings *decls)): {
      if (ad_is_double_spec(type)) return ad_declarator_names(decls);
      return %();
    }
  }
  return ad_declared_join(items);
}

meta List ad_declared_join(List items) {
  if (!items) return %();
  List head = ad_declared_doubles(items.car());
  List tail = ad_declared_join(items.cdr());
  return %(@head @tail);
}

/* Param and DeclaratorRow are hole kinds, not standalone macro results. */
meta Var ad_param_double_name(List param) {
  match (param) {
    case %(param (double) (bind (binding ? ?name) ())): return name;
  }
  return %();
}

/* Every double parameter is a name to differentiate. */
meta List ad_param_doubles(List params) {
  Array names = auto [];
  foreach (List param, params) {
    Var name = ad_param_double_name(param);
    if (name) names.push(name);
  }
  return names;
}

/* A double parameter is followed by its tangent. */
meta List ad_fwd_params(List params, Map tangents) {
  Array out = auto [];
  foreach (List param, params) {
    Var name = ad_param_double_name(param);
    if (name) {
      out.push($!Param{ double $(x2c_ident(name)) });
      out.push($!Param{ double $(tangents[name]) });
    } else out.push(ad_unbind(param));
  }
  return out;
}

meta List ad_forward(List fn) {
  ad_forward_siblings = ad_register(ad_forward_siblings, fn);
  match (fn) {
    case $ad.form.function(?spec, ?identity, *params, *source_items): {
      String name = Code.binding_spelling(identity);
      List params_doubles = ad_param_doubles(params);
      List body_doubles = ad_declared_doubles(source_items);
      Map tangents = auto ad_derivatives(%(@params_doubles @body_doubles));
      Type result = spec;
      String dot = ad_dot(name);
      List parameters = ad_fwd_params(params, tangents);
      List items = ad_fwd_items(source_items, tangents);
      List one = $!Unit{ $result $dot(@parameters) { @items } };
      return $(one);
    }
  }
  ad_fail("expected a function definition", fn);
}


/* --- reverse mode ------------------------------------------------------- */

/* The reverse derivation in progress. The gradient template's helpers
   expand after `ad_reverse_with` returns, so `ad_reverse_prepare` starts
   each derivation and `ad_reverse_finish` completes it. */
meta static struct AdState {
  List checkpoint;  /* the checkpoint block size, or empty */
  List locals;      /* `(name type)` for each local, newest first */
  int exit_code;    /* the last exit code assigned */
  List loop_step;   /* the innermost loop's step, which `continue` runs */
  Var function;     /* the function's name, for diagnostics */
  Var tape, result, seed, code, reverse;  /* the template's names */
  List returns, writes;  /* exit paths and final gradient stores */
} ad_state = { 0 };

meta String ad_grad(Var name) => name + "_grad";

meta List ad_stmnt(List e) => $!{ $e; };

meta List ad_accum(Var name, List value) {
  return $!{ $(ad_id(name)) += $value; };
}

meta List ad_cast(Type type, List e) {
  return $!( ($type) $e );
}

macro Stmt $ad.local(Type $type, Name $name, Expr $initial) {
  $type $name = $initial;
}

meta List ad_zero_of(List type) {
  if (ad_is_double_spec(type)) return ad_zero();
  return $!int{ 0 };
}

meta Var ad_local(List type, Var name) {
  foreach (List prior, ad_state.locals)
    if (prior[0] == name) ad_fail("duplicate local name", name);
  List entry = $(name, type);
  ad_state.locals = $(entry, @(ad_state.locals));
  return name;
}

meta Var ad_fresh(List type) =>
  ad_local(type, x2c_binding_fresh("temporary"));

meta List ad_code(void) {
  ad_state.exit_code += 1;
  return $!double{ $(ad_state.exit_code) };
}

meta List ad_local_type(Var name) {
  foreach (List entry, ad_state.locals)
    if (entry[0] == name) return entry[1];
  ad_fail("assignment to an undeclared name", name);
}

meta List ad_push(List e) {
  return ad_stmnt(ad_call("ArrayDbl_push", $(ad_id(ad_state.tape), e)));
}

meta List ad_pop(void) {
  return ad_call("ArrayDbl_take_last", $(ad_id(ad_state.tape)));
}

meta List ad_restore(Var name, List type) {
  if (ad_is_double_spec(type)) return ad_set(name, ad_pop());
  return ad_set(name, ad_cast(type, ad_pop()));
}

/* An item's forward statements, its reverse statements, and one entry per
   exit inside it. */
meta List ad_triple(List fwd, List rev, List exits) {
  return $(fwd, rev, exits);
}

meta List ad_none(void) => %(() () ());

meta List ad_fwd_of(List t) => t[0];

meta List ad_rev_of(List t) => t[1];

meta List ad_exits_of(List t) => t[2];

meta List ad_exit(Var code, Var kind, List pruned) {
  return $(code, kind, pruned);
}

meta Var ad_exit_code(List x) => x[0];

meta Var ad_exit_kind(List x) => x[1];

meta List ad_exit_pruned(List x) => x[2];

meta List ad_with_pruned(List x, List pruned) {
  return ad_exit(ad_exit_code(x), ad_exit_kind(x), pruned);
}

/* An exit inside item i has run items 1..i-1 completely, so its pruned
   reverse gains everything already reversed. */
meta List ad_move_exits(List exits, List rev) {
  Array out = auto [];
  foreach (List x, exits)
    out.push(ad_with_pruned(x, %(@(ad_exit_pruned(x)) @rev)));
  return out;
}

meta List ad_sequence(List triples) {
  List fwd = %();
  List rev = %();
  List exits = %();
  foreach (List t, triples) {
    exits = %(@exits @(ad_move_exits(ad_exits_of(t), rev)));
    fwd = %(@fwd @(ad_fwd_of(t)));
    rev = %(@(ad_rev_of(t)) @rev);
  }
  return ad_triple(fwd, rev, exits);
}

/* --- adjoints ----------------------------------------------------------- */

meta List ad_call_adjoint(
  String name, List ftype, List args, List seed, Map names) {
  List unbound = ad_unbind(args);
  if (ad_partial(name, 0, unbound)) {
    List out = %();
    int i = 0;
    foreach (List argument, args) {
      List partial = ad_partial(name, i, unbound);
      out = %(@out @(ad_adjoint(argument,
        ad_mul(seed, partial), names)));
      i++;
    }
    return out;
  }
  if (name in ad_reverse_siblings) {
    List ptypes = ((List) ftype[0])[1];
    List slots = ad_grad_slots(ptypes, args);
    Var value = ad_fresh($!Type{ double });
    Array addresses = auto [];
    foreach (List slot, slots)
      addresses.push($!( &$(ad_id(slot[0])) ));
    List out = $(ad_set(value,
      ad_call(ad_grad(name), %(@unbound @addresses))));
    foreach (List slot, slots)
      out = %(@out @(ad_adjoint(slot[1],
        ad_mul(seed, ad_id(slot[0])), names)));
    return out;
  }
  ad_fail("call to a function without a gradient", name);
}

meta List ad_binary_adjoint(
  Var o, List x, List y, List seed, Map names) {
  List a = ad_unbind(x);
  List b = ad_unbind(y);
  if (o == <+>) {
    List da = ad_adjoint(x, seed, names);
    List db = ad_adjoint(y, seed, names);
    return %(@da @db);
  }
  if (o == <->) {
    List da = ad_adjoint(x, seed, names);
    List db = ad_adjoint(y, ad_neg(seed), names);
    return %(@da @db);
  }
  if (o == <*>) {
    List da = ad_adjoint(x, ad_mul(seed, b), names);
    List db = ad_adjoint(y, ad_mul(seed, a), names);
    return %(@da @db);
  }
  if (o == </>) {
    List da = ad_adjoint(x, ad_div(seed, b), names);
    List db =
      ad_adjoint(y, ad_neg(ad_div(ad_mul(seed, a), ad_mul(b, b))), names);
    return %(@da @db);
  }
  ad_fail("unsupported operator", o);
}

/* The adjoint statements for `e` scaled by `seed`. */
meta List ad_adjoint(List e, List seed, Map names) {
  if (!ad_is_double(e)) return %();
  match (e) {
    case %(expr ? (literal ? ?)): return %();
    case $ad.form.reference(?identity): {
      Var n = ad_var_name(e);
      if (n)
        if (n in names) return $(ad_accum(names[n], seed));
      return %();
    }
    case $ad.form.grouped(?a): return ad_adjoint(a, seed, names);
    case $ad.form.casted(?type, ?a): return ad_adjoint(a, seed, names);
    case $ad.form.negated(?a):
      return ad_adjoint(a, ad_neg(seed), names);
    case $ad.form.positive(?a):   return ad_adjoint(a, seed, names);
    case $ad.form.selected(?c, ?a, ?b): {
      List then = ad_adjoint(a, seed, names);
      List alt = ad_adjoint(b, seed, names);
      return $($!{ if ($(ad_unbind(ad_pure(c)))) { @then } else { @alt } });
    }
    case $ad.form.called(?callee, *cargs): {
      Var name = ad_var_name(callee);
      if (!name) ad_fail("unsupported expression", e);
      return ad_call_adjoint(name, Code.type(callee), cargs, seed, names);
    }
    case $ad.form.added(?a, ?b):
      return ad_binary_adjoint(<+>, a, b, seed, names);
    case $ad.form.subtracted(?a, ?b):
      return ad_binary_adjoint(<->, a, b, seed, names);
    case $ad.form.multiplied(?a, ?b):
      return ad_binary_adjoint(<*>, a, b, seed, names);
    case $ad.form.divided(?a, ?b):
      return ad_binary_adjoint(</>, a, b, seed, names);
    case %(expr ? (op ?o ? ?)): ad_fail("unsupported operator", o);
  }
  ad_fail("unsupported expression", e);
}

/* --- statements --------------------------------------------------------- */

meta List ad_rev_assign(Var name, List rhs, Map names) {
  List type = ad_local_type(name);
  List fwd = $(ad_push(ad_id(name)), ad_set(name, ad_unbind(ad_pure(rhs))));
  if (ad_is_double_spec(type))
    if (name in names) {
      List back = ad_adjoint(rhs, ad_id(ad_state.seed), names);
      return ad_triple(fwd,
        $(
          ad_restore(name, type), ad_set(ad_state.seed, ad_id(names[name])),
          ad_set(names[name], ad_zero()), @back), %());
    }
  return ad_triple(fwd, $(ad_restore(name, type)), %());
}

meta List ad_rev_decl(List type, List d, Map names) {
  if (<const> in type)
    ad_fail("const locals are not supported in reverse mode", d);
  match (d) {
    case %(op = (bind (binding ? ?n) ()) ?init): {
      ad_local(type, n);
      return ad_rev_assign(n, init, names);
    }
    case %(bind (binding ? ?n) ()): {
      ad_local(type, n);
      return ad_none();
    }
  }
  ad_fail("unsupported declarator", d);
}

meta List ad_rev_decls(List type, List decls, Map names) =>
  decls.map(%!(List d) => ad_rev_decl(type, d, names));

meta List ad_rev_items(List items, Map names) =>
  items.map(%!(List item) => ad_rev_item(item, names));

meta List ad_rev_block(List items, Map names) {
  return ad_sequence(ad_rev_items(items, names));
}

meta List ad_rev_body(List s, Map names) {
  match (s) {
    case $ad.form.block(*items): return ad_rev_block(items, names);
  }
  return ad_rev_item(s, names);
}

/* Record the branch after its body when the reverse sweep needs to select
   an arm. Early exits carry their own reverse statements. */
meta List ad_rev_if(List c, List then, List alt, Map names) {
  List t = ad_rev_body(then, names);
  List e = alt ? ad_rev_body(alt, names) : ad_none();
  List taken = ad_fwd_of(t), other = ad_fwd_of(e), back = %();
  if (ad_rev_of(t) || ad_rev_of(e)) {
    taken = $(@taken, ad_push($!double{ 1.0 }));
    other = $(@other, ad_push($!double{ 0.0 }));
    back = $($!{ if ($(ad_pop()) != 0.0)
      { @(ad_rev_of(t)) } else { @(ad_rev_of(e)) } });
  }
  List condition = ad_unbind(ad_pure(c));
  List branch = other ? $!{ if ($condition) { @taken } else { @other } }
                      : $!{ if ($condition) { @taken } };
  return ad_triple($(branch), back, %(@(ad_exits_of(t)) @(ad_exits_of(e))));
}

meta List ad_code_is(Var code) {
  return $!( $(ad_id(ad_state.code)) == $(code) );
}

/* The dispatch after popping one region's exit code. */
meta List ad_dispatch(List normal, List exits) {
  List chain = $!{ { @normal } };
  foreach (List x, exits.reverse())
    chain = $!{ if ($(ad_code_is(ad_exit_code(x))))
      { @(ad_exit_pruned(x)) } else $chain };
  return chain;
}

meta int ad_is_loop_exit(List x) {
  Var kind = ad_exit_kind(x);
  return kind == <break> || kind == <continue>;
}

meta List ad_loop_exits(List exits, int want) =>
  exits.filter(%!(List x) => ad_is_loop_exit(x) == want);

meta List ad_return_exits(List exits) =>
  exits.filter(%!(List x) => ad_exit_kind(x) == <return>);

meta List ad_count(Var n, Var op) {
  List value = ad_id(n);
  return op == <+> ? $!{ $value = $value + 1; }
                   : $!{ $value = $value - 1; };
}

meta List ad_countdown(Var n, List dispatch) {
  return $!{ while ($(ad_id(n)) > 0) { @dispatch } };
}

/* `continue` also runs the step, so its pruned reverse begins with the
   step's reverse. */
meta List ad_pruned_exit(List x, List s) {
  if (ad_exit_kind(x) != <continue>) return x;
  return ad_with_pruned(x, %(@(ad_rev_of(s)) @(ad_exit_pruned(x))));
}

/* One iteration: count, body, step, then the exit code. */
meta List ad_pruned_exits(List exits, List s) =>
  exits.map(%!(List x) => ad_pruned_exit(x, s));

meta List ad_loop_parts(
  List c, List body, List step, Map names, Var first) {
  List saved = ad_state.loop_step;
  ad_state.loop_step = %();
  List s = step ? ad_rev_item(step, names) : ad_none();
  ad_state.loop_step = ad_fwd_of(s);
  List b = ad_rev_body(body, names);
  if (first)
    b = ad_sequence($(ad_rev_assign(first, $!int{ 0 }, names), b));
  ad_state.loop_step = saved;
  Var n = ad_fresh($!Type{ int });
  List own = ad_loop_exits(ad_exits_of(b), 1);
  List through = ad_loop_exits(ad_exits_of(b), 0);
  List iteration = $(
    ad_count(n, <+>), @(ad_fwd_of(b)), @(ad_fwd_of(s)),
    ad_push($!double{ 0.0 }));
  List pruned = ad_pruned_exits(own, s);
  List normal = %(@(ad_rev_of(s)) @(ad_rev_of(b)));
  List dispatch = $(
    ad_set(ad_state.code, ad_pop()), ad_dispatch(normal, pruned),
    ad_count(n, <->));
  return $(n, iteration, dispatch, through, ad_unbind(ad_pure(c)));
}

meta List ad_through_exits(List exits, Var n, List dispatch) {
  Array out = auto [];
  foreach (List x, exits)
    out.push(ad_with_pruned(x, $(
      @(ad_exit_pruned(x)), ad_count(n, <->), ad_countdown(n, dispatch))));
  return out;
}

meta List ad_rev_loop(
  List init, List c, List step, List body, Map names, Var first) {
  List head = init ? ad_rev_item(init, names) : ad_none();
  (Var n, List iteration, List dispatch, List through, List condition) =
    ad_loop_parts(c, body, step, names, first);
  List fwd = $($!{
    $(ad_set(n, $!int{ 0 }))
    while ($condition) { @iteration }
    $(ad_push(ad_id(n)))
  });
  List rev = $(ad_restore(n, $!Type{ int }), ad_countdown(n, dispatch));
  List exits = ad_through_exits(through, n, dispatch);
  List loop = ad_triple(fwd, rev, exits);
  return ad_sequence($(head, loop));
}

meta List ad_rev_assign_update(List e, Map names) {
  List update = ad_update(e);
  if (update) return ad_rev_assign(update[0], update[1], names);
  return ad_triple($(ad_stmnt(ad_unbind(ad_pure(e)))), %(), %());
}

meta List ad_rev_item(List s, Map names) {
  match (s) {
    case %(at ? ?node): return ad_rev_item(node, names);
    case $ad.form.declaration(?type, *decls):
      return ad_sequence(ad_rev_decls(type, %(@decls), names));
    case %(decl ?type (bindings *decls)):
      return ad_sequence(ad_rev_decls(type, %(@decls), names));
    case $ad.form.statement(?e): {
      List update = ad_update(e);
      if (update) return ad_rev_assign(update[0], update[1], names);
      return ad_triple($(ad_unbind(ad_pure(s))), %(), %());
    }
    case %(expr ? ?):
      return ad_rev_assign_update(s, names);
    case $ad.form.if(?c, ?then):      return ad_rev_if(c, then, %(), names);
    case $ad.form.if_else(?c, ?then, ?alt): return ad_rev_if(c, then, alt, names);
    case $ad.form.while(?c, ?body):
      return ad_loop(%(), c, %(), body, names, %());
    case $ad.form.do(?body, ?c): return ad_rev_do(body, c, names);
    case $ad.form.for(?init, ?c, ?step, ?body):
      return ad_loop(init, c, step, body, names, %());
    case $ad.form.block(*items):     return ad_rev_block(items, names);
    case $ad.form.break(): {
      List code = ad_code();
      return ad_triple($(ad_push(code), s), %(),
                       $(ad_exit(code, <break>, %())));
    }
    case $ad.form.continue(): {
      List code = ad_code();
      List step = ad_state.loop_step;
      return ad_triple($(@step, ad_push(code), s), %(),
                       $(ad_exit(code, <continue>, %())));
    }
    case $ad.form.return(?e): {
      List code = ad_code();
      Var reverse = ad_state.reverse;
      List back = ad_adjoint(e, $!double{ 1.0 }, names);
      return ad_triple(
        $($!{
          $(ad_set(ad_state.result, ad_unbind(ad_pure(e))))
          $(ad_push(code))
          goto $reverse;
        }), %(),
        $(ad_exit(code, <return>, back)));
    }
    case $ad.form.empty(): return ad_none();
  }
  ad_fail("unsupported statement in reverse mode", s);
}

/* --- the emitted sibling ------------------------------------------------ */

meta List ad_output_slots(List params) {
  Array slots = auto [];
  foreach (Var name, ad_param_doubles(params))
    slots.push($(name, x2c_binding_fresh("gradient")));
  return slots;
}

meta List ad_grad_params(List params, List slots) {
  Array output = auto [];
  foreach (List slot, slots) output.push($!Param{ double *$(slot[1]) });
  return %(@(ad_unbind(params)) @output);
}

meta List ad_param_locals(List params) {
  Array locals = auto [];
  foreach (List param, params) {
    match (param) {
      case %(param ?type (bind (binding ? ?n) ())): {
        locals.push($(n, type));
        continue;
      }
    }
    ad_fail("unsupported parameter", param);
  }
  return locals;
}

meta List ad_param_names(List params) {
  Array names = auto [];
  foreach (List param, params) {
    match (param) {
      case %(param ? (bind (binding ? ?n) ?)): {
        names.push(n);
        continue;
      }
    }
    ad_fail("unsupported parameter", param);
  }
  return names;
}

macro Stmt $ad.write_slot(Name $gradient, Name $value) {
  *$gradient = $value;
}

meta List ad_hoisted(List locals, List params) =>
  locals.filter(%!(List entry) => !(entry[0] in params));

meta List ad_declare_locals(List locals) {
  Array out = auto [];
  foreach (List entry, locals) {
    List type = entry[1];
    out.push($ad.local(type, entry[0], ad_zero_of(type)));
  }
  return out;
}

meta List ad_declare_bars(List names, Map bars) {
  Array out = auto [];
  foreach (Var name, names)
    out.push($ad.local($!Type{ double }, bars[name], ad_zero()));
  return out;
}

meta List ad_write_slots(List slots, Map bars) {
  Array out = auto [];
  foreach (List slot, slots)
    out.push($ad.write_slot(slot[1], bars[slot[0]]));
  return out;
}

meta List ad_reverse_prepare(
  List params, List slots, List items, List checkpoint, Var name,
  Var tape, Var result, Var seed, Var code, Var reverse) {
  ad_state.checkpoint = checkpoint;
  ad_state.locals = ad_param_locals(params);
  ad_state.exit_code = 0;
  ad_state.loop_step = %();
  ad_state.function = name;
  ad_state.tape = tape;
  ad_state.result = result;
  ad_state.seed = seed;
  ad_state.code = code;
  ad_state.reverse = reverse;
  List inputs = ad_param_doubles(params);
  List declared = ad_declared_doubles(items);
  List names = %(@inputs @declared);
  Map derivatives = auto ad_derivatives(names);
  List sweep = ad_rev_block(items, derivatives);
  List returns = ad_return_exits(ad_exits_of(sweep));
  foreach (List exit, ad_exits_of(sweep))
    if (ad_exit_kind(exit) != <return>)
      ad_fail("break or continue outside a loop", ad_state.function);
  if (!returns) ad_fail("function has no return", ad_state.function);
  ad_state.returns = returns;
  ad_state.writes = ad_write_slots(slots, derivatives);
  List hoisted =
    ad_hoisted(ad_state.locals.reverse(), ad_param_names(params));
  List decls = ad_declare_locals(hoisted);
  List bars = ad_declare_bars(names, derivatives);
  return %(@decls @bars @(ad_fwd_of(sweep)));
}

meta List ad_reverse_finish(void) {
  return $(ad_dispatch(%(), ad_state.returns), @(ad_state.writes));
}

macro Unit $ad.gradient(
  Type $spec, Name $name, Type $tape_type, Name $tape_new,
  Expr $params, Expr $slots, Expr $items, Expr $checkpoint, Name $function
) {
  using $tape, $result, $seed, $code, $reverse;
  $spec $name(@ad_grad_params($params, $slots)) {
    $tape_type $tape = $tape_new();
    double $result = 0.0, $seed = 0.0, $code = 0.0;
    @ad_reverse_prepare($params, $slots, $items, $checkpoint, $function,
                        $tape, $result, $seed, $code, $reverse)
    $reverse:
    $code = $tape.take_last();
    @ad_reverse_finish()
    $tape.free();
    return $result;
  }
}

meta List ad_reverse_with(List fn, List checkpoint) {
  ad_reverse_siblings = ad_register(ad_reverse_siblings, fn);
  match (fn) {
    case $ad.form.function(?spec, ?identity, *params, *items): {
      String name = Code.binding_spelling(identity);
      List slots = ad_output_slots(params);
      List one = $ad.gradient(spec, ad_grad(name), $!Type{ ArrayDbl },
                              "ArrayDbl_new", params, slots, items,
                              checkpoint, name);
      return $(one);
    }
  }
  ad_fail("expected a function definition", fn);
}


meta List ad_fwd_clause(List e, Map names) {
  if (!e) return e;
  match (e) {
    case $ad.form.commas(*prefix, ?last): {
      List items = $(@prefix, last);
      List out = ad_fwd_clause(items.car(), names);
      foreach (List item, items.cdr())
        out = $!( $out, $(ad_fwd_clause(item, names)) );
      return out;
    }
  }
  List update = ad_update(e);
  if (!update) return ad_unbind(ad_pure(e));
  (Var n, List rhs) = update;
  ad_pure(rhs);
  if (!(n in names)) return ad_unbind(e);
  List tangent = ad_tangent(rhs, names);
  return $!( $(ad_id(names[n])) = $tangent, $(ad_unbind(e)) );
}

meta List ad_fwd_for(
  List init, List c, List step, List body, Map names) {
  List condition = ad_unbind(ad_pure(c));
  List tail = ad_fwd_clause(step, names);
  List inside = ad_fwd_body(body, names);
  match (init) {
    case %(decl ?type (bindings *decls)): {
      if (ad_is_double_spec(type))
        return $($!{ {
          @(ad_fwd_item(init, names))
          for (; $condition; $tail) $inside
        } });
      return $($!{ for ($(ad_unbind(init)); $condition; $tail) $inside });
    }
  }
  return $($!{ for ($(ad_fwd_clause(init, names)); $condition; $tail) $inside });
}


meta List ad_grad_slots(List ptypes, List args) {
  if (!args) return %();
  List rest = ad_grad_slots(ptypes.cdr(), args.cdr());
  if (((List) ptypes.car()).equal($!Type{ double })) {
    Var slot = ad_fresh($!Type{ double });
    return %(($slot $(args.car())) @rest);
  }
  return rest;
}

meta List ad_assigned(Var form, List acc) {
  if (!form.is(<list>)) return acc;
  List node = form;
  List update = ad_update(node);
  if (update && !(update.car() in acc))
    return ad_assigned(node.cdr(), $(update.car(), @acc));
  foreach (Var child, node) acc = ad_assigned(child, acc);
  return acc;
}

meta List ad_declared_names(Var form, List acc) {
  if (!form.is(<list>)) return acc;
  List node = form;
  match (node) {
    case $ad.form.declaration(?type, *decls):
      return %(@(ad_declarator_names(decls)) @acc);
    case %(decl ? (bindings *decls)):
      return %(@(ad_declarator_names(decls)) @acc);
  }
  foreach (Var child, node) acc = ad_declared_names(child, acc);
  return acc;
}

meta List ad_items(List body) {
  match (body) { case $ad.form.block(*items): return items; }
  return $(body);
}

meta List ad_rev_checkpoint(
  List init, List c, List step, List body, Map names, Var first) {
  List head = init ? ad_rev_item(init, names) : ad_none();
  (Var n, List iteration, List dispatch, List through, List condition) =
    ad_loop_parts(c, body, step, names, first);
  List inner = ad_declared_names($(body, step), %());
  Array changed = auto [];
  foreach (Var name, ad_assigned($(body, step), %()))
    if (!(name in inner)) changed.push(name);
  if (first) changed.push(first);
  Var total = ad_fresh($!Type{ int });
  Var blocks = ad_fresh($!Type{ int });
  Var remaining = ad_fresh($!Type{ int });
  Var replay = ad_fresh($!Type{ int });
  List size = ad_state.checkpoint;
  Array snapshot = auto [];
  List recover = %();
  foreach (Var name, changed) {
    snapshot.push(ad_push(ad_id(name)));
    recover = $(ad_restore(name, ad_local_type(name)), @recover);
  }
  if (through) ad_fail("a checkpointed loop cannot contain return", body);
  List snapshots = snapshot;
  List reset = first ? $(ad_set(first, $!int{ 0 })) : %();
  List fwd = $($!{
    $(ad_set(total, $!int{ 0 }))
    $(ad_set(blocks, $!int{ 0 }))
    for (; $condition; $(ad_unbind(step))) {
      if ($(ad_id(total)) % $size == 0) {
        @snapshots
        $(ad_count(blocks, <+>))
      }
      $(ad_count(total, <+>))
      @reset
      @(ad_unbind(ad_items(body)))
    }
    $(ad_push(ad_id(total)))
    $(ad_push(ad_id(blocks)))
  });
  List rev = $($!{
    $(ad_restore(blocks, $!Type{ int }))
    $(ad_restore(total, $!Type{ int }))
    while ($(ad_id(blocks)) > 0) {
      @recover
      $(ad_set(remaining, ad_sub(ad_id(total),
        ad_mul(ad_sub(ad_id(blocks), $!int{ 1 }), size))))
      $(ad_set(replay, $!int{ 0 }))
      $(ad_set(n, $!int{ 0 }))
      while ($(ad_id(replay)) < $(ad_id(remaining))) {
        $(ad_count(replay, <+>))
        @iteration
      }
      $(ad_countdown(n, dispatch))
      $(ad_set(total, $!( $(ad_id(total)) - $(ad_id(remaining)) )))
      $(ad_count(blocks, <->))
    }
  });
  return ad_sequence($(head, ad_triple(fwd, rev, %())));
}

meta List ad_loop(
  List init, List c, List step, List body, Map names, Var first) {
  if (ad_state.checkpoint)
    return ad_rev_checkpoint(init, c, step, body, names, first);
  return ad_rev_loop(init, c, step, body, names, first);
}

meta List ad_rev_do(List body, List c, Map names) {
  Var first = ad_fresh($!Type{ int });
  List head = ad_triple($(ad_set(first, $!int{ 1 })), %(), %());
  List condition = $!int{ $(ad_id(first)) || $c };
  List loop = ad_loop(%(), condition, %(), body, names, first);
  return ad_sequence($(head, loop));
}

meta List ad_reverse(List fn) => ad_reverse_with(fn, %());

meta List ad_checkpoint(List fn, List block) =>
  ad_reverse_with(fn, block);

/** Emits `NAME_dot` beside a `double` function. Each `double` parameter
    is followed by its tangent. The result is the directional derivative.
    Statements, `if`, loops, casts, the supported math primitives, and
    calls to earlier `$ad.forward()` functions are supported; anything else
    is a diagnostic at the invocation.
*/
macro Decorator $ad.forward(Unit $fn) {
  $fn
  @ad_forward($fn)
}

/** Emits `NAME_grad` beside a `double` function. After the original
    parameters it takes a `double *` output for each `double` input. It
    returns the primal value and writes its partials to those outputs. The
    unit must include `typed-array.x` for the tape. Every local is hoisted, so
    names must be unique within the function. Loops, `break`, `continue`,
    and `return` anywhere in the body replay from recorded exit codes.
*/
macro Decorator $ad.reverse(Unit $fn) {
  $fn
  @ad_reverse($fn)
}

/** Like `$ad.reverse()`, but every loop runs without recording and pushes a
    snapshot of the variables it assigns once per `$block` iterations; the
    reverse sweep replays each block from its snapshot with recording and
    then reverses it. Tape memory is bounded by one block plus one snapshot
    per block, and the loop runs twice. A checkpointed loop cannot contain
    `return`.
*/
macro Decorator $ad.checkpoint(Unit $fn, Literal $block) {
  $fn
  @ad_checkpoint($fn, $block)
}

/** Emits both `NAME_dot` and `NAME_grad`. Decorators cannot stack when each
    produces several items, so this is the spelling for a function that
    needs both derivatives.
*/
macro Decorator $ad.both(Unit $fn) {
  $fn
  @ad_forward($fn)
  @ad_reverse($fn)
}
