/*  calls.x -- x2c functions as Python callables and Python callables as Func

    A binding records how each argument of one Func crosses. The driver's
    function report supplies the Var tag the compiler gave each parameter;
    a Func that reaches Python as a value has no report and converts each
    argument by its Python type.
*/

/* How one fixed parameter is filled. */
module typedef struct Slot {
  Symbol kind, tag;
  // A by-value record's type name and its `from_map` function.
  String record;
  Func pack;
  // The declared type of a pointer that has no Var tag, when the plan
  // gives it; "void *" takes any such pointer.
  String type;
} Slot;

module typedef struct Binding {
  Func function;
  String name;
  unsigned fixed;
  // Whether a `List @rest` parameter takes the arguments past `fixed`.
  int rest;
  Slot *slots;
  Slot result;
} *Binding;

/* A Func that Python can call. One made for a Func value owns its
   binding; one lent to a Python function ends when that function returns. */
module typedef struct Callable {
  PyObject ob_base;
  vectorcallfunc vectorcall;
  PyObject *dict;
  Binding binding;
  Home home;
  int owned;
} Callable;

/* The Python callable behind a Func. */
static typedef struct Callback { PyObject *callable; } Callback;

// binding

/* Plans a call of `signature` without a Func. `plan` is the function
   report's crossings, result first, or NULL. Returns NULL with `refusal`
   set when a value has no Python form. */
module Binding _sketch(List signature, PyObject *plan, String &refusal) {
  List parameters = signature.car().cadr();
  if (parameters === %((void))) parameters = NULL;
  Binding b = calloc(1, sizeof(struct Binding));
  b.slots = calloc(parameters.len() + 1, sizeof(Slot));
  int complete = 0;
  defer if (!complete) _binding_free(b);
  unsigned at = 0;
  foreach (List type in parameters) {
    if (type.car() == <....>) {
      refusal = "named rest parameters";
      if (!(type.cdr() === %("List"))) return NULL;
      b.rest = 1;
      break;
    }
    refusal = _slot(&b.slots[at], plan, at + 1, type);
    if (refusal) return NULL;
    at++;
  }
  b.fixed = at;
  refusal = _slot(&b.result, plan, 0, signature.cdr());
  if (refusal) return NULL;
  if (b.result.kind == <text>) b.result.kind = 0;
  complete = 1;
  return b;
}

/* Binds `function` for Python. `targets` holds the module's functions,
   which supply the map conversions of its records. */
module Binding _bind(
  Func function, String name, PyObject *plan, Map targets,
  String &refusal) {
  Binding b = _sketch(function.signature(), plan, refusal);
  if (!b) return NULL;
  b.function = function;
  b.name = name;
  refusal = NULL;
  for (unsigned at = 0; at < b.fixed && !refusal; at++) {
    Slot *slot = &b.slots[at];
    if (slot->kind != <record>) continue;
    slot->pack = _record_function(targets, slot->record, "from_map");
    if (!slot->pack) refusal = _no_record(slot->record);
  }
  if (b.result.kind == <record> && !refusal) {
    b.result.pack = _record_function(targets, b.result.record, "to_map");
    if (!b.result.pack) refusal = _no_record(b.result.record);
  }
  if (!refusal) return b;
  _binding_free(b);
  return NULL;
}

module void _binding_free(Binding b) {
  free(b.slots);
  free(b);
}

module String _no_record(String record) =>
  %"record type $record has no map conversion";

static Func _record_function(Map targets, String record, String suffix) {
  Var found;
  if (!targets || !targets.try_get(%"$(record)_$suffix", found)) return NULL;
  return (Func) found;
}

/* Fills `slot` for a value of `type`, whose crossing is item `at` of
   `plan`. Returns why the value has no Python form, or NULL. */
static String _slot(Slot *slot, PyObject *plan, unsigned at, List type) {
  Symbol crossing = plan ? _planned(slot, plan, at) : _guessed(type);
  slot->tag = crossing;
  switch (crossing) {
    case <struct>: {
      if (type === %("Substr") || type === %("Substring")) {
        slot->kind = <substr>;
        return NULL;
      }
      Var name = type.car();
      if (name is not <string> || type.cdr()) return "unnamed record type";
      slot->record = (String) name.pointer();
      slot->kind = <record>;
      return NULL;
    }
    case <i8>: case <u8>: case <i16>: case <u16>: case <i32>: case <u32>:
    case <i48>: case <u48>: case <long>: case <ulong>: case <llong>:
    case <ullong>:
      slot->kind = <integer>;
      return NULL;
    case <bool>:
      slot->kind = <bool>;
      slot->tag = <i32>;
      return NULL;
    case <f32>: case <f64>: case <ldouble>:
      slot->kind = <floating>;
      return NULL;
    case <string>: case <symbol>: case <var>: case <list>: case <array>:
    case <map>: case <bytes>: case <block>: case <func>: case <void>:
      slot->kind = crossing;
      return NULL;
    case <arraychar>: case <arrayshort>: case <arrayint>: case <arraylong>:
    case <arrayfloat>: case <arraydbl>:
      slot->kind = <numbers>;
      return NULL;
    case <arraystr>:
      slot->kind = <strings>;
      return NULL;
    case <mapintint>: case <maplongdou>: case <mapstrings>:
    case <mapstrint>:
      slot->kind = <tmap>;
      return NULL;
    case <mapsubint>: return at ? "MapSubInt parameter" : NULL;
    case <reference>: return "reference parameter";
    case <p48>: {
      if (type.car() != <*>) break;
      if (type === $(<*>, <const>, <char>)) {
        slot->kind = <text>;
        return NULL;
      }
      if (type === $(<*>, <char>)) return "mutable char * parameter";
      Var target = type.cadr();
      if (target is <list> && ((List) target).car() == <func>)
        return "function pointer parameter";
      break;
    }
    default:
      slot->kind = <handle>;
      return NULL;
  }
  slot->kind = <pointer>;
  return NULL;
}

/* Item `at` of the plan: the report's crossing, then for a pointer with
   no Var tag a space and its declared type. A by-value record is
   `(struct)` there, which no Var tag spells, and a `bool`, which crosses
   as an int, is `bool`. */
static Symbol _planned(Slot *slot, PyObject *plan, unsigned at) {
  PyObject *item = PyTuple_GetItem(plan, at);
  const char *text = item ? PyUnicode_AsUTF8AndSize(item, NULL) : NULL;
  if (!text) _python_failed();
  if (!strcmp(text, "(struct)")) return <struct>;
  if (!strcmp(text, "bool")) return <bool>;
  const char *type = strchr(text, ' ');
  if (!type) return Symbol.new(text);
  slot->type = String.new(type + 1);
  return Symbol.new_len(text, (int) (type - text));
}

/* The crossing of a type the bridge knows by its spelling. Any other type
   converts by the Python value it meets. */
static Symbol _guessed(List type) {
  if (type === %(void)) return <void>;
  if (type === %(int)) return <i32>;
  if (type === %(long)) return <long>;
  if (type === %(double)) return <f64>;
  if (type === %("String")) return <string>;
  if (type === %("List")) return <list>;
  return <var>;
}

// arguments

static Var _argument(Slot *slot, PyObject *o) {
  switch (slot->kind) {
    case <var>: return _from_py(o);
    case <integer>: return _integer(slot->tag, o);
    case <bool>: {
      int truth = PyObject_IsTrue(o);
      if (truth < 0) _python_failed();
      return truth;
    }
    case <floating>: return _floating(slot->tag, o);
    case <string>: return _text(o);
    case <symbol>: {
      Symbol symbol;
      if (!Symbol.try_new(_text(o), symbol))
        _refuse(PyExc_ValueError, "the text is not an x2c Symbol spelling");
      return symbol;
    }
    case <list>: return _list(o);
    case <array>: return _array(o);
    case <map>: return _map(o);
    case <bytes>: return _bytes(o);
    case <block>: {
      if (PyObject_TypeCheck(o, (PyTypeObject *) handle_type)) break;
      return Var.new(<block>, _block(o));
    }
    case <text>: {
      String text = _text(o);
      const char *bytes = text ? (const char *) text : "";
      return Var.new(<p48>, (void *) bytes);
    }
    case <numbers>: return _numbers(slot->tag, o);
    case <strings>: return _strings(o);
    case <tmap>: return _typed_map(slot->tag, o);
    case <func>: return _function(o);
    case <record>: {
      FuncArg fields[1] = { FuncArg.value(_map(o)) };
      return slot->pack.apply(1, fields);
    }
    case <substr>: {
      String text = _text(o);
      Substr *view = Scope.malloc(sizeof(Substr));
      *view = (Substr) { .source = text, .length = text.len() };
      return Var.new(<p48>, view);
    }
  }
  if (!PyObject_TypeCheck(o, (PyTypeObject *) handle_type))
    _unexpected("an x2c handle", o);
  Handle *handle = (Handle *) o;
  _frame_meets(_caller(), handle->home);
  Var value = _handle_value(o);
  Symbol wanted = slot->kind == <pointer> ? <p48> : slot->tag;
  if (value.tag() != wanted || !_pointer_fits(slot, handle)) {
    const char *expected = slot->kind == <pointer> && slot->type
      ? slot->type : Symbol.str(wanted);
    PyErr_Format(
      PyExc_TypeError, "x2c expected a %s handle, not %R", expected, o);
    _python_failed();
  }
  return value;
}

/* Whether a pointer parameter may take the handle. A pointer with no Var
   tag is known only by its declared type, which must be the parameter's;
   `void *` takes any. */
static int _pointer_fits(Slot *slot, Handle *handle) {
  if (slot->kind != <pointer> || !slot->type) return 1;
  if (slot->type.equal("void *")) return 1;
  return handle->type && slot->type.equal(handle->type);
}

/* An int as the exact tag the parameter declares, so the adapter converts
   nothing. */
static Var _integer(Symbol tag, PyObject *o) {
  switch (tag) {
    case <ulong>: case <ullong>: {
      unsigned long long n = PyLong_AsUnsignedLongLong(o);
      if (n == (unsigned long long) -1 && PyErr_Occurred()) _python_failed();
      if (tag == <ullong>) return n;
      unsigned long same = n;
      return same;
    }
    case <long>: return _whole(o, LONG_MIN, LONG_MAX);
    case <llong>: {
      long long n = _whole(o, LONG_MIN, LONG_MAX);
      return n;
    }
    case <i8>: {
      signed char n = (signed char) _whole(o, SCHAR_MIN, SCHAR_MAX);
      return n;
    }
    case <u8>: {
      unsigned char n = (unsigned char) _whole(o, 0, UCHAR_MAX);
      return n;
    }
    case <i16>: {
      short n = (short) _whole(o, SHRT_MIN, SHRT_MAX);
      return n;
    }
    case <u16>: {
      unsigned short n = (unsigned short) _whole(o, 0, USHRT_MAX);
      return n;
    }
    case <u32>: {
      unsigned n = (unsigned) _whole(o, 0, UINT_MAX);
      return n;
    }
  }
  int n = (int) _whole(o, INT_MIN, INT_MAX);
  return n;
}

static Var _floating(Symbol tag, PyObject *o) {
  double d = _real(o);
  if (tag == <f32>) {
    float f = (float) d;
    return f;
  }
  if (tag == <ldouble>) {
    long double l = d;
    return l;
  }
  return d;
}

// results

static PyObject *_result(Binding b, Var value) {
  switch (b.result.kind) {
    case <void>: return Py_NewRef(Py_None);
    case <bool>: return _made(PyBool_FromLong(value.integer() != 0));
    case <pointer>:
      if (value.is_null()) return Py_NewRef(Py_None);
      return _handle_new(value, b.result.type);
    case <string>: return _text_to_py((String) value.pointer());
    case <list>: return _list_to_py((List) value.pointer());
    case <numbers>:
      return _numbers_to_py(b.result.tag, (Block) value.pointer());
    case <substr>: return _substr_to_py((Substr *) value.pointer());
    case <record>: {
      FuncArg record[1] = { FuncArg.value(value) };
      return _record_to_py((Map) b.result.pack.apply(1, record).pointer());
    }
  }
  return _to_py(value);
}

// calling x2c

/* The home a call runs in: the callable's own, or the first handle among
   its arguments. */
static Home _call_home(Callable *callable, PyObject *const *args, ssize_t n) {
  if (callable->home) return callable->home;
  for (ssize_t at = 0; at < n; at++) {
    if ((PyObject *) Py_TYPE(args[at]) != handle_type) continue;
    Handle *handle = (Handle *) args[at];
    if (handle->home) return handle->home;
  }
  return NULL;
}

module PyObject *_call(
  PyObject *self, PyObject *const *args, size_t nargsf, PyObject *kwnames) {
  Callable *callable = (Callable *) self;
  Binding b = callable->binding;
  ssize_t count = PyVectorcall_NARGS(nargsf);
  if (!b) {
    PyErr_SetString(PyExc_ReferenceError, "the x2c function has ended");
    return NULL;
  }
  if (kwnames && PyTuple_Size(kwnames)) {
    PyErr_Format(
      PyExc_TypeError, "%s() takes no keyword arguments",
      (const char *) b.name);
    return NULL;
  }
  if (count < b.fixed || (count > b.fixed && !b.rest)) {
    PyErr_Format(
      PyExc_TypeError, "%s() takes %s%u arguments (%zd given)",
      (const char *) b.name, b.rest ? "at least " : "", b.fixed, count);
    return NULL;
  }
  Caller t = _caller();
  Frame frame = {0};
  PyObject *result = NULL;
  try {
    _enter(t, &frame, _call_home(callable, args, count));
    result = _run(t, b, args, count);
    _leave(t, &frame);
  }
  catch %(?code *detail): {
    Py_CLEAR(result);
    _fail(t, code, detail);
  }
  if (t.frame == &frame) _abandon(t, &frame);
  if (!t.frame) Py_CLEAR(t.pending);
  return result;
}

/* Converts the arguments, calls the function, and converts its result. */
static PyObject *_run(
  Caller t, Binding b, PyObject *const *args, ssize_t count) {
  FuncArg argv[count + 1];
  for (ssize_t at = 0; at < count; at++)
    argv[at] = FuncArg.value(
      at < b.fixed ? _argument(&b.slots[at], args[at]) : _from_py(args[at]));
  Var returned = b.function.apply((unsigned) count, argv);
  Frame *f = t.frame;
  if (f->home && f->entered && !f->claimed)
    _spend_boxes(t, b, argv, returned);
  return _result(b, returned);
}

/* Ends a call that an Error stopped, whose exception is already set. */
static void _abandon(Caller t, Frame *f) {
  try _leave(t, f);
  catch %(?code *detail): _fail(t, code, detail);
}

/* Gives up the boxes that carried wide numbers to and from a typed
   function. The adapter has unboxed them, and the result's box lasts until
   the call ends. A call in a home needs this, because a home's storage does
   not end with the call. */
static void _spend_boxes(
  Caller t, Binding b, const FuncArg *argv, Var returned) {
  Scope home = t.frame->base;
  for (unsigned at = 0; at < b.fixed; at++) {
    Var sent = argv[at].data.value;
    if (_number_slot(&b.slots[at]) && sent.wide_owner() == home)
      sent.move_wide_to(&t.spent);
  }
  if (_number_slot(&b.result) && returned.wide_owner() == home)
    returned.move_wide_to(&t.spent);
}

static int _number_slot(Slot *slot) =>
  slot->kind == <integer> || slot->kind == <floating>;

/* Sets the Python exception for an Error that reached the boundary: the
   Python exception it carried, or `x2c.Error(cause, detail)`. */
module void _fail(Caller t, Var code, List detail) {
  if (t.pending && code == <py-error>) {
    PyErr_SetRaisedException(t.pending);
    t.pending = NULL;
    return;
  }
  PyErr_Clear();
  try {
    PyObject *cause = _to_py(code);
    defer Py_DECREF(cause);
    PyObject *fields = _list_to_py(detail);
    defer Py_DECREF(fields);
    PyObject *arguments = _made(PyTuple_Pack(2, cause, fields));
    defer Py_DECREF(arguments);
    PyErr_SetObject(error_class, arguments);
  }
  catch %(? *): {
    Py_CLEAR(t.pending);
    PyErr_SetString(error_class, %($code @detail).repr());
  }
}

// callables

/* A callable for `function`. With no `binding`, it is a Func value: it
   gets a binding of its own and shares the life of the running call's
   home, or of the Python function it is an argument of. */
module PyObject *_callable_new(Func function, Binding binding) {
  Caller t = _caller();
  String refusal = NULL;
  int owned = !binding;
  if (!function) return Py_NewRef(Py_None);
  if (owned) binding = _bind(function, "function", NULL, NULL, refusal);
  if (!binding) _refuse(PyExc_TypeError, refusal);
  PyObject *object =
    PyType_GenericAlloc((PyTypeObject *) callable_type, 0);
  if (!object) {
    if (owned) _binding_free(binding);
    _python_failed();
  }
  Callable *callable = (Callable *) object;
  callable->vectorcall = _call;
  callable->binding = binding;
  callable->owned = owned;
  if (!owned) return object;
  int complete = 0;
  defer if (!complete) Py_DECREF(object);
  if (t.lent) _lend(t, object);
  else if (t.frame) {
    callable->home = _frame_home(t);
    callable->home.refs++;
  }
  complete = 1;
  return object;
}

module void _callable_dealloc(PyObject *self) {
  Callable *callable = (Callable *) self;
  if (callable->owned && callable->binding) _binding_free(callable->binding);
  Py_CLEAR(callable->dict);
  _release(callable->home);
  _object_free(self);
}

module PyObject *_callable_repr(PyObject *self) {
  Callable *callable = (Callable *) self;
  Binding b = callable->binding;
  return PyUnicode_FromFormat(
    "<x2c function %s>", b ? (const char *) b.name : "ended");
}

/* Pickles a module's function by its qualified name. */
module PyObject *_callable_reduce(PyObject *self, PyObject *unused) =>
  PyObject_GetAttrString(self, "__qualname__");

// calling Python

/* A Func that calls the Python callable `o`. It lives in the running
   call's Scope, or in the home of the handle it is passed with. */
module Var _function(PyObject *o) {
  if ((PyObject *) Py_TYPE(o) == callable_type) {
    Callable *callable = (Callable *) o;
    if (!callable->binding)
      _refuse(PyExc_ReferenceError, "the x2c function has ended");
    _frame_meets(_caller(), callable->home);
    return callable->binding.function;
  }
  if (!PyCallable_Check(o)) _unexpected("a callable", o);
  Callback *callback = Scope.malloc_finalized(sizeof(Callback), _forget);
  callback->callable = Py_NewRef(o);
  return Func.new_context(
    _python_call, callback_signature, &callback, sizeof(callback));
}

static void _forget(void *storage) {
  Callback *callback = storage;
  if (!closed) Py_DECREF(callback->callable);
}

/* The adapter of every Python callable: its one rest List holds the
   arguments. Handles made for them end when the callable returns. */
static Var _python_call(Func fn, const FuncArg *argv) {
  Callback *const *callback = fn.context();
  Caller t = pthread_getspecific(caller_key);
  if (!t || !t.frame)
    raise %(bad-state (operation "python-function")
                      (reason "called outside a call from Python"));
  PyObject **outer = t.lent, *lent = NULL, *arguments = NULL;
  defer {
    t.lent = outer;
    if (lent) _lent_end(lent);
    Py_XDECREF(arguments);
  }
  t.lent = &lent;
  arguments = _list_to_py((List) argv[0].data.value.pointer());
  t.lent = outer;
  PyObject *result =
    _made(PyObject_CallObject((*callback)->callable, arguments));
  defer Py_DECREF(result);
  return _from_py(result);
}

/* Adds `object` to what the Python function about to run is lent. */
module void _lend(Caller t, PyObject *object) {
  PyObject **lent = t.lent;
  if (!*lent) *lent = _made(PyList_New(0));
  if (PyList_Append(*lent, object)) _python_failed();
}

static void _lent_end(PyObject *lent) {
  for (ssize_t at = PyList_Size(lent); at-- > 0;) {
    PyObject *object = PyList_GetItem(lent, at);
    if ((PyObject *) Py_TYPE(object) == handle_type)
      ((Handle *) object)->live = 0;
    else {
      Callable *callable = (Callable *) object;
      if (callable->owned && callable->binding)
        _binding_free(callable->binding);
      callable->binding = NULL;
    }
  }
  Py_DECREF(lent);
}
