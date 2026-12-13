/*  ffi.x -- scoped native handles and synchronous C callback errors */

#pragma once
#include "cleanup.x"
#include "meta.x"

/** Retains the first Error until the native call returns to its caller. */
typedef struct FfiBoundary {
  Scope values;
  Pool pool;
  Symbol cause;
  List detail;
} FfiBoundary;

/** Captures the calling thread's storage before entering native code. */
FfiBoundary FfiBoundary.begin(void) {
  Scope *slot = Scope.top();
  if (!*slot) *slot = Scope.new();
  return (FfiBoundary) {.values = *slot, .pool = Pool.current()};
}

/** Raises the captured Error after the native library returns. */
void FfiBoundary.reraise(FfiBoundary &boundary) {
  if (boundary.cause) Error.raise(boundary.cause, boundary.detail);
}

/** Runs a callback body on the calling thread. A caught Error returns
    `failure` to C and remains available to `boundary.reraise()`. */
macro Stmt $ffi.callback(Expr $boundary, Expr $failure, Stmt $body) {
  using $b;
  {
    FfiBoundary *$b = &($boundary);
    if ($b.cause) return $failure;
    try $body
    catch %(?cause *detail): {
      $b.cause = cause;
      $b.detail = Error.snapshot_in(detail, &$b.values, $b.pool);
      return $failure;
    }
  }
}

macro Unit $ffi.methods(
  Type $name, Type $native, Expr $release, Name $drop) {
  void $name.close($name handle) {
    if (handle && handle.value) {
      $release(handle.value);
      handle.value = NULL;
    }
  }

  static void $drop(void *record) {
    $name handle = record;
    handle.close();
  }

  $name $name.wrap($native value) {
    defer if (value) $release(value);
    $name handle = Scope.malloc_finalized(sizeof(*handle), $drop);
    handle.value = value;
    value = NULL;
    return handle;
  }

  $native $name.native($name handle) => handle ? handle.value : NULL;
  $name $name.free($name handle) {
    handle.close();
    return NULL;
  }
  void $name.cleanup($name handle) { handle.close(); }
  protocol Cleanup($name);
  $region.effect($name.wrap, %(summary 1 ((0 result))));
  $region.effect($name.close, %(summary 0 ()));
  $region.effect($name.free, %(summary 0 ()));
  $region.effect($name.cleanup, %(free));
}

meta static List _ffi_payload_name(Type type) =>
  x2c_ident("Var_" + type.car().str().lower() + "_payload");

meta static List _ffi_owner(Type type) => $!( $(type.car().str()) );

macro Unit $ffi.box(Type $name, Name $unbox) {
  Var $name.var($name handle) => Var.new($var.tag($name), handle);
  $name $_ffi_payload_name($name)(Var value) =>
    value.tag() == $var.tag($name) ? ($name) value.pointer() : NULL;
  $name Var.$unbox(Var value) {
    Symbol source = value.tag();
    if (source != $var.tag($name))
      raise %(no-convert (source $source) (target $($_ffi_owner($name))));
    return ($name) value.pointer();
  }
  protocol Var($name);
  $region.effect($name.var, %(wrap));
  $region.effect($_ffi_payload_name($name), %(wrap));
  $region.effect(Var.$unbox, %(wrap));
}

meta List _ffi_handle_methods(
  String name, Type native, Code release, List boxing) {
  List args = $($(name), native, release, x2c_binding_for(%(ffi-drop $name), "drop"));
  List result = $("x2c.template", "ffi.methods", args);
  if (!boxing) return result;
  if (boxing.len() != 1 || Code.value(boxing.car()) != 1)
    x2c_diagnostic_fail("ffi.handle: optional boxing argument must be 1");
  List box = $($(name), x2c_ident(name.lower()));
  return $(result, $("x2c.template", "ffi.box", box));
}

/** Wraps a native pointer in a scope-finalized record. The release function
    must accept a live native pointer and return without raising. Pass 1
    as the fourth argument to adopt Var. */
macro Unit $ffi.handle(
  Name $name, Type $native, Expr $release, Literal @boxing) {
  typedef struct $name { $native value; } *$name;
  @_ffi_handle_methods($name, $native, $release, $boxing)
}
