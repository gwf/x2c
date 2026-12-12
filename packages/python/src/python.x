/*  python.x -- the CPython extension that holds the x2c runtime

    Copyright (c) 2026 Gary William Flake.

    One copy of the runtime serves a Python process. `load` opens a module
    image that `x2c build --kind module` linked against this extension and
    returns a callable for each of its functions.
*/

#include "python-raw.h"
#include "x2c.x"
#include "atom.x"
#include "block.x"
#include "native-module.x"
#include "substring-map.x"
#include "typed-array.x"
#include "typed-map.x"
#include <limits.h>
#include <pthread.h>
#include <stdlib.h>
#include <string.h>

// x2c reads the type here, so a `defer` that releases an object needs no
// `setjmp` frame.
typedef struct _object PyObject;

module {
  "regions.x",
  "values.x",
  "calls.x",
}

// types

static PyType_Slot handle_slots[] = {
  { Py_tp_dealloc, _handle_dealloc },
  { Py_tp_repr, _handle_repr },
  { Py_tp_richcompare, _handle_compare },
  { Py_tp_hash, _handle_hash },
  { 0, NULL } };
static PyType_Spec handle_spec = {
  "x2c.Handle", sizeof(Handle), 0,
  Py_TPFLAGS_DEFAULT | Py_TPFLAGS_DISALLOW_INSTANTIATION, handle_slots };

static PyType_Slot storage_slots[] = {
  { Py_tp_dealloc, _storage_dealloc },
  { Py_bf_getbuffer, _storage_buffer },
  { 0, NULL } };
static PyType_Spec storage_spec = {
  "x2c.Storage", sizeof(Storage), 0,
  Py_TPFLAGS_DEFAULT | Py_TPFLAGS_DISALLOW_INSTANTIATION, storage_slots };

static PyMemberDef callable_members[] = {
  { "__vectorcalloffset__", Py_T_PYSSIZET, 0, Py_READONLY, NULL },
  { "__dictoffset__", Py_T_PYSSIZET, 0, Py_READONLY, NULL },
  { NULL, 0, 0, 0, NULL } };
static PyMethodDef callable_methods[] = {
  { "__reduce__", _callable_reduce, METH_NOARGS, NULL },
  { NULL, NULL, 0, NULL } };
static PyType_Slot callable_slots[] = {
  { Py_tp_dealloc, _callable_dealloc },
  { Py_tp_repr, _callable_repr },
  { Py_tp_call, PyVectorcall_Call },
  { Py_tp_members, callable_members },
  { Py_tp_methods, callable_methods },
  { 0, NULL } };
static PyType_Spec callable_spec = {
  "x2c.Function", sizeof(Callable), 0,
  Py_TPFLAGS_DEFAULT | Py_TPFLAGS_HAVE_VECTORCALL |
    Py_TPFLAGS_DISALLOW_INSTANTIATION,
  callable_slots };

static int _types_initialize(PyObject *module) {
  Callable probe;
  callable_members[0].offset =
    (char *) &probe.vectorcall - (char *) &probe;
  callable_members[1].offset = (char *) &probe.dict - (char *) &probe;
  handle_type = PyType_FromSpec(&handle_spec);
  storage_type = PyType_FromSpec(&storage_spec);
  callable_type = PyType_FromSpec(&callable_spec);
  if (!handle_type || !storage_type || !callable_type) return -1;
  if (PyModule_AddObjectRef(module, "Handle", handle_type) ||
      PyModule_AddObjectRef(module, "Function", callable_type))
    return -1;
  return 0;
}

// module functions

/* Python passes the classes results are made of: Error, Symbol, and
   Record. */
static PyObject *_configure(PyObject *self, PyObject *arguments) {
  PyObject *error, *symbol, *record;
  if (!PyArg_ParseTuple(arguments, "OOO", &error, &symbol, &record))
    return NULL;
  Py_XDECREF(error_class);
  Py_XDECREF(symbol_class);
  Py_XDECREF(record_class);
  error_class = Py_NewRef(error);
  symbol_class = Py_NewRef(symbol);
  record_class = Py_NewRef(record);
  return Py_NewRef(Py_None);
}

/* load(path, plans) opens a module image and returns `(functions,
   refused)`: a callable for each function that has a plan and a Python
   form, and the reason for each that has a plan and no Python form.
   What the bindings keep is stored for the process, whatever call is
   running. */
static PyObject *_load(PyObject *self, PyObject *arguments) {
  const char *path;
  PyObject *plans;
  if (!PyArg_ParseTuple(arguments, "sO!", &path, &PyDict_Type, &plans))
    return NULL;
  PyObject *functions = PyDict_New(), *refused = PyDict_New();
  Caller t = _caller();
  Pool previous = x2c_pool_exchange(Pool.root());
  Scope.push(&kept);
  int failed = 0;
  try {
    NativeModule module = NativeModule.load(String.new(path));
    foreach (String name in module.names()) {
      PyObject *plan = PyDict_GetItemString(plans, name);
      if (!plan) continue;
      String refusal = NULL;
      Binding b = _bind(module[name], name, plan, module.targets, refusal);
      PyObject *entry = b
        ? _callable_new(b.function, b) : _text_to_py(refusal);
      defer Py_DECREF(entry);
      if (PyDict_SetItemString(b ? functions : refused, name, entry))
        _python_failed();
    }
  }
  catch %(?code *detail): {
    _fail(t, code, detail);
    failed = 1;
  }
  Scope.pop();
  x2c_pool_exchange(previous);
  if (!failed) return Py_BuildValue("(NN)", functions, refused);
  Py_DECREF(functions);
  Py_DECREF(refused);
  return NULL;
}

/* classify(signature, crossings, records) returns why a function has no
   Python form, or None. `signature` is the report's signature as nested
   tuples of str and Symbol; `records` holds the record types that have
   map conversions. */
static PyObject *_classify(PyObject *self, PyObject *arguments) {
  PyObject *signature, *plan, *records, *answer = NULL;
  int parsed = PyArg_ParseTuple(
    arguments, "OO!O", &signature, &PyTuple_Type, &plan, &records);
  if (!parsed) return NULL;
  Caller t = _caller();
  Frame frame = {0};
  try {
    _enter(t, &frame, NULL);
    String refusal = NULL;
    Binding b = _sketch((List) _list(signature).pointer(), plan, refusal);
    if (b) {
      defer _binding_free(b);
      for (unsigned at = 0; at <= b.fixed && !refusal; at++) {
        Slot *slot = at < b.fixed ? &b.slots[at] : &b.result;
        if (slot->kind != <record>) continue;
        PyObject *record = _text_to_py(slot->record);
        defer Py_DECREF(record);
        int known = PySequence_Contains(records, record);
        if (known < 0) _python_failed();
        if (!known) refusal = _no_record(slot->record);
      }
    }
    answer = refusal ? _text_to_py(refusal) : Py_NewRef(Py_None);
  }
  catch %(?code *detail): _fail(t, code, detail);
  if (t.frame == &frame) _leave(t, &frame);
  return answer;
}

static void _close(void) {
  closed = 1;
}

static PyMethodDef core_methods[] = {
  { "configure", _configure, METH_VARARGS, NULL },
  { "load", _load, METH_VARARGS, NULL },
  { "classify", _classify, METH_VARARGS, NULL },
  { NULL, NULL, 0, NULL } };
static struct PyModuleDef core_module = {
  PyModuleDef_HEAD_INIT, "_core", NULL, -1, core_methods };

PyMODINIT_FUNC PyInit__core(void) {
  x2c_initialize();
  _regions_initialize();
  kept = Scope.new_named("python-modules");
  callback_signature = $($(<func>, $($(<....>, "List"))), "Var");
  PyObject *module = PyModule_Create(&core_module);
  if (!module || _types_initialize(module)) return NULL;
  Py_AtExit(_close);
  return module;
}
