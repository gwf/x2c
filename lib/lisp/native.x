/*  native.x -- Lisp native

    Copyright (c) 2026 Gary William Flake.
*/

/* native targets

   `bind` resolves a name through the callback targets below, then through
   the table `lisp-targets.x` builds. That unit includes the optional modules
   the evaluator binds, which the implicit prelude must not carry, so this
   C-only declaration reaches its table without entering the x2c interface. */

$lisp.native.declarations();

$x2c.foreign.alias(lisp_native_targets)
static Map _library_targets(void);
static macro Expression $lisp.callback.target.map() => $_x2c_target_map(%(
  (_list_map (as List_map))
  (_list_filter (as List_filter))
  (_list_any (as List_any))
  (_list_all (as List_all))
  (_list_map2 (as List_map2))
  (_list_sort_by (as List_sort_by))
  (_list_sort_with (as List_sort_with))
  (_list_zip_with (as List_zip_with))
  (_list_foldl (as List_foldl))
  (_list_find (as List_find))
  (_array_map (as Array_map))
  (_array_map2 (as Array_map2))
  (_array_sort_by (as Array_sort_by))
  (_array_sort_with (as Array_sort_with))
  (_array_foldl (as Array_foldl))
  (_array_find (as Array_find))
  (_string_map (as String_map))
  (_string_filter (as String_filter))
  // Iterator operations are declared `meta` in iter.x and adopted with
  // `meta protocol` in protocols.x, which generates their `_into` targets.
  // One that takes a callback binds here through its adapter.
  (_iter_init (as Iter_init))
  (_iter_map_into (as Iter_map_into))
  (_iter_filter_into (as Iter_filter_into))
  (_iter_zip_with_into (as Iter_zip_with_into))
  (_iter_map2_into (as Iter_map2_into))
  (_iter_scan_into (as Iter_scan_into))
  (_iter_any (as Iter_any))
  (_iter_all (as Iter_all))
  (_iter_foldl (as Iter_foldl))
  (_iter_find (as Iter_find))
  (_predicate_list_filter (as Lisp_List_filter))
  (_predicate_list_any (as Lisp_List_any))
  (_predicate_list_all (as Lisp_List_all))
  (_predicate_list_find (as Lisp_List_find))
  (_predicate_array_find (as Lisp_Array_find))
  (_predicate_string_filter (as Lisp_String_filter))
  (_predicate_iter_filter (as Lisp_Iter_filter))
  (_predicate_iter_any (as Lisp_Iter_any))
  (_predicate_iter_all (as Lisp_Iter_all))
  (_predicate_iter_find (as Lisp_Iter_find))
));

static Map callback_targets = $lisp.callback.target.map();

module Func _native_target(String name) {
  Var target;
  if (!callback_targets.try_get(name, target) &&
      !_library_targets().try_get(name, target)) return NULL;
  return (Func) target.pointer();
}

// callback targets

/* Generate fixed forwarding functions for the legacy collection bindings.
   Their native Func adapters check all arguments in prototype order before
   adapting the callback, including when a host invokes a binding directly. */
static macro Unit $lisp.one(
  Name $name, Name $target, Type $result, Type $first, Name $adapt) {
  static $result $name($first a, Var fn) => $target(a, $adapt(fn));
}

static macro Unit $lisp.two(
  Name $name, Name $target, Type $result, Type $first, Type $next, Name $adapt
) {
  static $result $name($first a, $next b, Var fn) =>
    $target(a, b, $adapt(fn));
}

static macro Unit $lisp.iterator(Name $name, Name $target, Name $adapt) {
  static Iter $name(Iter iter, Var fn, Iter dest) =>
    $target(iter, $adapt(fn), dest);
}

static macro Unit $lisp.iterator2(
  Name $name, Name $target, Type $next, Name $adapt) {
  static Iter $name(Iter iter, $next b, Var fn, Iter dest) =>
    $target(iter, b, $adapt(fn), dest);
}

$lisp.one(_list_map, List_map, List, List, _unary_callback);
$lisp.one(_list_filter, List_filter, List, List, _unary_callback);
$lisp.one(_list_any, List_any, int, List, _unary_callback);
$lisp.one(_list_all, List_all, int, List, _unary_callback);
$lisp.two(_list_map2, List_map2, List, List, List, _binary_callback);
$lisp.one(_list_sort_by, List_sort_by, List, List, _unary_callback);
$lisp.one(_list_sort_with, List_sort_with, List, List, _binary_callback);
$lisp.two(_list_zip_with, List_zip_with, List, List, List, _binary_callback);
$lisp.two(_list_foldl, List_foldl, Var, List, Var, _binary_callback);
$lisp.one(_list_find, List_find, Var, List, _unary_callback);
$lisp.one(_array_map, Array_map, Array, Array, _unary_callback);
$lisp.two(_array_map2, Array_map2, Array, Array, Array, _binary_callback);
$lisp.one(_array_sort_by, Array_sort_by, Array, Array, _unary_callback);
$lisp.one(_array_sort_with, Array_sort_with, Array, Array, _binary_callback);
$lisp.two(_array_foldl, Array_foldl, Var, Array, Var, _binary_callback);
$lisp.one(_array_find, Array_find, Var, Array, _unary_callback);
$lisp.one(_string_map, String_map, String, String, _unary_callback);
$lisp.one(_string_filter, String_filter, String, String, _unary_callback);
$lisp.iterator(_iter_map_into, Iter_map, _unary_callback);
$lisp.iterator(_iter_filter_into, Iter_filter, _unary_callback);
$lisp.iterator2(_iter_zip_with_into, Iter_zip_with, Iter, _binary_callback);
$lisp.iterator2(_iter_map2_into, Iter_map2, Iter, _binary_callback);
$lisp.iterator2(_iter_scan_into, Iter_scan, Var, _binary_callback);
$lisp.one(_iter_any, Iter_any, int, Iter, _unary_callback);
$lisp.one(_iter_all, Iter_all, int, Iter, _unary_callback);
$lisp.two(_iter_foldl, Iter_foldl, Var, Iter, Var, _binary_callback);
$lisp.one(_iter_find, Iter_find, Var, Iter, _unary_callback);

/* A Lisp call gets fresh Iter storage from `C.iterator.call`. Only a
   callable argument needs this session's Func bridge. */
static Iter _iter_init(
  Iter destination, Var object, Var callable, Var state) {
  if (!destination) return NULL;
  /* A lazy pull callback outlives this region; Iter retains it in aux. */
  Func callback = _binary_callback_for(callable, "Lisp iterator callback");
  if (callback) callback.move(&x2c_lisp_active.scope);
  destination.init(object, callback ? _iter_next : NULL, state);
  destination.aux = callback;
  return destination;
}

static int _iter_next(Iter iter, Var *out) =>
  iter.aux.apply_values(iter, Var.new(<var*>, out)).int();

static Func _binary_callback(Var callable) =>
  _binary_callback_for(callable, "Lisp callback");

static Func _binary_callback_for(Var callable, String operation) {
  void *owner = _callback_owner(callable, operation);
  if (!owner) return NULL;
  return %!(Var left, Var right) => {
    Lisp session = _callback_session(owner, operation);
    return _apply_values(session, callable, $(left, right));
  };
}

static Func _unary_callback(Var callable) {
  void *owner = _callback_owner(callable, "Lisp callback");
  if (!owner) return NULL;
  return %!(Var value) => {
    Lisp session = _callback_session(owner, "Lisp callback");
    return _apply_values(session, callable, $(value));
  };
}

/* The x2c bindings above preserve native Var truth. Lisp surface calls adapt
   predicate results through Lisp truth before native collection code observes
   them, so nil and void are false while every other value remains true. */
static List _predicate_list_filter(List values, Var callable) =>
  values.filter(_predicate_callback(callable));

static int _predicate_list_any(List values, Var callable) =>
  values.any(_predicate_callback(callable));

static int _predicate_list_all(List values, Var callable) =>
  values.all(_predicate_callback(callable));

static Var _predicate_list_find(List values, Var callable) =>
  values.find(_predicate_callback(callable));

static Var _predicate_array_find(Array values, Var callable) =>
  values.find(_predicate_callback(callable));

static String _predicate_string_filter(String value, Var callable) =>
  value.filter(_predicate_callback(callable));

static Iter _predicate_iter_filter(Iter iter, Var callable) =>
  iter.filter(_predicate_callback(callable), Iter.new());

static int _predicate_iter_any(Iter iter, Var callable) =>
  iter.any(_predicate_callback(callable));

static int _predicate_iter_all(Iter iter, Var callable) =>
  iter.all(_predicate_callback(callable));

static Var _predicate_iter_find(Iter iter, Var callable) =>
  iter.find(_predicate_callback(callable));

static Func _predicate_callback(Var callable) {
  void *owner = _callback_owner(callable, "Lisp callback");
  if (!owner) return NULL;
  return %!(Var value) => {
    Lisp session = _callback_session(owner, "Lisp callback");
    return lisp_truth(_apply_values(session, callable, $(value)));
  };
}

/* callbacks

   A native operation that takes a Func, such as `List.map`, calls an
   interpreted callable through a Func whose context holds the session and
   the callable. A callback runs only inside the session that made it.
   Ordinary lambda adapters decode arguments before the body checks its
   session, in parameter order. */

/* A callback snapshots its owner and callable. The opaque session is
   captured as a pointer; its storage still belongs to the session. */
static void *_callback_owner(Var callable, String operation) {
  if (callable.is_nil()) return NULL;
  if (!x2c_lisp_active) $error.callback.absent(operation);
  return x2c_lisp_active;
}

static Lisp _callback_session(void *owner, String operation) {
  if (!x2c_lisp_active || x2c_lisp_active != owner)
    $error.callback.wrong(operation);
  return owner;
}
