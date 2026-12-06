/*  algorithms.x -- native standard algorithms for Lisp sessions

    Copyright (c) 2026 Gary William Flake.

    `etc/init.xlisp` binds these operations in every session. They preserve
    Lisp's nil-only false value and report `<bad-types>` for invalid list,
    `String`, or `List` operands.
*/

#include "x2c.x"
#include "lisp/lisp.x"

/* Returns the value of the last argument, or nil without arguments. */
Var lisp_begin(List values) => lisp_last(values);

/* Returns the last element of `values`, or nil when it is nil. */
Var lisp_last(Var values) {
  if (_nil(values)) return values;
  while (!_nil(lisp_cdr(values))) values = lisp_cdr(values);
  return lisp_car(values);
}

/* Returns the first tail of `values` whose head is `Var.equal` to `value`,
   or nil. */
Var lisp_member(Var value, Var values) {
  while (!_nil(values) && !lisp_car(values).equal(value))
    values = lisp_cdr(values);
  return values;
}

/* Concatenates its list arguments; the last is shared, not copied. */
Var lisp_append(List lists) {
  if (!lists) return %();
  List reversed = List.reverse(lists);
  Var result = reversed.car();
  foreach (Var left in reversed.cdr()) result = _append2(left, result);
  return result;
}

/* Returns true when `value` is nil and nil otherwise. */
Var lisp_not(Var value) => _truth(_nil(value));

/* `null?`, the same test as `not` under its own identity. */
Var lisp_null(Var value) => _truth(_nil(value));

Var lisp_sub(Var a, Var b) => a.binary(<->, b);

Var lisp_mul(Var a, Var b) => a.binary(<*>, b);

Var lisp_div(Var a, Var b) => a.binary(</>, b);

Var lisp_mod(Var a, Var b) => a.binary(<%>, b);

Var lisp_caar(Var v) => lisp_car(lisp_car(v));

Var lisp_cdar(Var v) => lisp_cdr(lisp_car(v));

Var lisp_cddr(Var v) => lisp_cdr(lisp_cdr(v));

Var lisp_caaar(Var v) => lisp_car(lisp_car(lisp_car(v)));

Var lisp_caadr(Var v) => lisp_car(lisp_car(lisp_cdr(v)));

Var lisp_cadar(Var v) => lisp_car(lisp_cdr(lisp_car(v)));

Var lisp_caddr(Var v) => lisp_car(lisp_cdr(lisp_cdr(v)));

Var lisp_cdaar(Var v) => lisp_cdr(lisp_car(lisp_car(v)));

Var lisp_cdadr(Var v) => lisp_cdr(lisp_car(lisp_cdr(v)));

Var lisp_cddar(Var v) => lisp_cdr(lisp_cdr(lisp_car(v)));

Var lisp_cdddr(Var v) => lisp_cdr(lisp_cdr(lisp_cdr(v)));

/* Returns the bindings of `pat` against `input`, or nil when `input` is
    not a `List` or does not match.
*/
Var lisp_match(Var input, Var pat) {
  if (input is not <list>) return %();
  List list = input;
  return list.match(pat);
}

/* Returns the value bound to `name` in match `bindings`. */
Var lisp_bound(Var bindings, Var name) =>
  lisp_cadr(lisp_assoc(name, bindings));

/* Returns the first pair in `pairs` whose head is `Var.equal` to `key`, or
   nil. Elements that are not pairs are skipped. */
Var lisp_assoc(Var key, Var pairs) {
  for (; !_nil(pairs); pairs = lisp_cdr(pairs)) {
    Var pair = lisp_car(pairs);
    if (pair is <list> && !pair.is_nil() && lisp_car(pair).equal(key))
      return pair;
  }
  return %();
}

Var lisp_cadr(Var v) => lisp_car(lisp_cdr(v));

/* Replaces `input` when its root matches `pat`; otherwise replaces every
   matching sublist.
*/
Var lisp_search_replace(Var input, Var pat, Var template) {
  List list = _list(input, "search-replace");
  if (_nil(list.match(pat))) return list.search_replace(pat, template);
  return lisp_match_replace(list, pat, template);
}

/* Returns the binders of `pat` in order, repeats included. */
Var lisp_binders(Var pat) {
  if (pat is not <list>) {
    if (_nil(lisp_binder(pat))) return %();
    return Var.cons(pat, NULL);
  }
  List reversed = NULL;
  for (Var parts = pat; !_nil(parts); parts = lisp_cdr(parts)) {
    List binders = lisp_binders(lisp_car(parts));
    foreach (Atom binder in binders) reversed = cons(binder, reversed);
  }
  return reversed.reverse();
}

/* Returns true when `value` is a pattern binder: a symbol spelled `?`
    or `*` followed by at least one character.
*/
Var lisp_binder(Var value) {
  if (value.kind() != <symbol> && value.tag() != <lsym>) return %();
  String name = value.str();
  return _truth(name.len() > 1 && (name[0] == '?' || name[0] == '*'));
}

/* Returns `let` rows binding each of `binders` to its value in the match
    bindings named by `bindings`.
*/
Var lisp_binder_lets(Var bindings, Var binders) {
  List reversed = NULL;
  for (; !_nil(binders); binders = lisp_cdr(binders)) {
    Var name = lisp_car(binders);
    reversed = cons(%($name (bound $bindings (quote $name))), reversed);
  }
  return reversed.reverse();
}

/* Concatenates its `String` arguments; no arguments gives "". */
Var lisp_string_append_all(List strings) {
  Var text = %"";
  foreach (Var s in strings)
    text = lisp_string_append(text, _string(s, "string-append"));
  return text;
}

/* Map callbacks receive values and preserve their keys. String callbacks
   receive bytes, as String.map and String.filter do. */
Var lisp_map_items(Func callback, Var items) {
  switch (items.tag()) {
    case <list>: return items.list().map(callback);
    case <array>: return items.array().map(callback);
    case <string>: return items.string().map(callback);
    case <map>: {
      Map result = {};
      foreach ((Var key, Var value) in items.map())
        result[key] = callback.apply_value(value);
      return result;
    }
  }
  raise %(bad-types (operation "map") (actual $(items.tag())));
}

Var lisp_filter_items(Func callback, Var items) {
  Func keep = %!(Var v) => lisp_truth(callback.apply_value(v));
  switch (items.tag()) {
    case <list>: return items.list().filter(keep);
    case <string>: return items.string().filter(keep);
    case <array>: {
      Array result = [];
      foreach (Var value in items.array())
        if (keep.apply_value(value)) result.push(value);
      return result;
    }
    case <map>: {
      Map result = {};
      foreach ((Var key, Var value) in items.map())
        if (keep.apply_value(value)) result[key] = value;
      return result;
    }
  }
  raise %(bad-types (operation "filter") (actual $(items.tag())));
}

Var lisp_fold_items(Func callback, Var initial, Var items) {
  if (!(items.tag() in %(list array map string)))
    raise %(bad-types (operation "foldl") (actual $(items.tag())));
  struct Iter storage;
  return items.iter(&storage).foldl(initial, callback);
}

static int _nil(Var value) => value == %();

static Var _append2(Var left, Var right) {
  List items = NULL;
  for (; !_nil(left); left = lisp_cdr(left))
    items = cons(lisp_car(left), items);
  if (!items) return right;
  List tail = _list(right, "append");
  foreach (Var value in items) tail = cons(value, tail);
  return tail;
}

static List _list(Var value, String operation) {
  if (value is not <list>)
    raise %(bad-types (operation $operation) (actual $(value.tag()))
                       (want list));
  return value;
}

static Var _truth(int x) {
  if (x) return <true>;
  return %();
}

static String _string(Var value, String operation) {
  if (value is not <string>)
    raise %(bad-types (operation $operation) (actual $(value.tag()))
                       (want string));
  return value;
}
