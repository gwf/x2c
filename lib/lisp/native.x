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
  (_iter_init (as Iter_init))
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

static macro Expression $lisp.unary.targets() => $_x2c_target_map(%(
  (List_map) (List_filter) (List_any)
  (List_all) (List_sort_by) (List_find)
  (Array_map) (Array_sort_by) (Array_find)
  (String_map) (String_filter) (Iter_map (as Iter_map_into))
  (Iter_filter (as Iter_filter_into)) (Iter_any) (Iter_all)
  (Iter_find)
));

static macro Expression $lisp.binary.targets() => $_x2c_target_map(%(
  (List_map2) (List_sort_with) (List_zip_with)
  (List_foldl) (Array_map2) (Array_sort_with)
  (Array_foldl) (Iter_zip_with (as Iter_zip_with_into))
  (Iter_map2 (as Iter_map2_into))
  (Iter_scan (as Iter_scan_into)) (Iter_foldl)
));

static Map callback_targets = _callback_targets();

static Map _callback_targets(void) {
  Map targets = $lisp.callback.target.map();
  _fixed_targets(targets, $lisp.unary.targets(), 1);
  _fixed_targets(targets, $lisp.binary.targets(), 2);
  return targets;
}

/* A collection binding accepts the original Lisp callable and supplies a
   fixed-arity Func to its native operation. Retained iterator callbacks
   expose that signature and validate arguments from left to right. */
static typedef struct FixedCallback {
  Func target;
  int slot, arity, count;
} FixedCallback;

static void _fixed_targets(Map targets, Map native, int arity) {
  foreach ((String name, Func target) in native) {
    List signature = target.signature();
    List params = signature.car().list().cadr();
    int slot = params.index(%("Func"));
    FixedCallback call = { target, slot, arity, params.len() };
    auto Array types = params.array();
    types[slot] = %("Var");
    List exposed = types;
    targets[name] = Func.new_context(
      _apply_fixed, %((func $exposed) @(signature.cdr())), &call, sizeof call);
  }
}

static Var _apply_fixed(Func binding, const FuncArg *argv) {
  const FixedCallback *call = binding.context();
  FuncArg args[call->count];
  memcpy(args, argv, sizeof args);
  Var value = x2c_func_value_argument(binding, argv, call->slot, <var>);
  Func callback = call->arity == 1 ? _unary_callback(value)
                                   : _binary_callback(value);
  args[call->slot] = FuncArg.value(callback);
  return call->target.apply(call->count, args);
}

module Func _native_target(String name) {
  Var target;
  if (!callback_targets.try_get(name, target) &&
      !_library_targets().try_get(name, target)) return NULL;
  return (Func) target.pointer();
}

// callback targets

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
