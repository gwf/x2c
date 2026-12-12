/*  values.x -- x2c values as Python objects and back

    Numbers, text, and collections are copied. The elements of a large
    numeric typed array that a call allocates and returns move to Python and
    are shared through the buffer protocol. Every other object crosses as a
    handle.
*/

/* A value x2c owns, held by Python. It stays valid while its home lives;
   one lent to a Python function ends when that function returns. */
module typedef struct Handle {
  PyObject ob_base;
  Var value;
  // The declared type of a pointer that has no Var tag, or NULL.
  String type;
  Home home;
  int live;
} Handle;

/* The elements of a numeric typed array, exported as a buffer. */
module typedef struct Storage {
  PyObject ob_base;
  // Holds the elements' allocation and nothing else.
  Scope scope;
  void *data;
  ssize_t count, width, bytes;
  const char *format;
} Storage;

// failures

/* Carries the Python exception now set through the x2c frames between
   here and the call's boundary, which sets it again. */
module void _python_failed(void) {
  Caller t = _caller();
  Py_XDECREF(t.pending);
  t.pending = PyErr_GetRaisedException();
  raise %(py-error);
}

/* A new reference or other nonnull result of a CPython call. */
module void *_made(void *result) {
  if (!result) _python_failed();
  return result;
}

module void _refuse(PyObject *kind, const char *message) {
  PyErr_SetString(kind, message);
  _python_failed();
}

module void _unexpected(const char *expected, PyObject *o) {
  PyErr_Format(
    PyExc_TypeError, "x2c expected %s, not %R", expected, Py_TYPE(o));
  _python_failed();
}

// x2c to Python

/* Returns a new reference to the Python form of `v`. */
module PyObject *_to_py(Var v) {
  switch (v.tag()) {
    case <i32>: case <long>: case <llong>: case <i8>: case <i16>:
    case <i48>: case <u8>: case <u16>: case <u32>: case <u48>: {
      long n = v.integer();
      return _made(PyLong_FromLong(n));
    }
    case <ulong>: case <ullong>: {
      unsigned long n = v.ulong_value();
      return _made(PyLong_FromUnsignedLong(n));
    }
    case <f64>: case <f32>: case <ldouble>: case <nan>: case <+inf>:
    case <-inf>: {
      double d = v.floating();
      return _made(PyFloat_FromDouble(d));
    }
    case <string>: return _text_to_py((String) v.pointer());
    case <void>: return Py_NewRef(Py_None);
  }
  if (v.is_null()) return Py_NewRef(Py_None);
  if (v.is_atom()) return _symbol_to_py(v);
  if (Py_EnterRecursiveCall(" while converting an x2c value"))
    _python_failed();
  defer Py_LeaveRecursiveCall();
  switch (v.tag()) {
    case <list>: return _list_to_py((List) v.pointer());
    case <array>: return _array_to_py((Array) v.pointer());
    case <map>: return _map_to_py((Map) v.pointer());
    case <bytes>: {
      Block block = Bytes.block(v.pointer());
      return _made(PyBytes_FromStringAndSize(block.bytes, block.length));
    }
    case <block>: {
      Block block = v.pointer();
      if (block && block.width != 1) break;
      const char *data = block ? block.bytes : NULL;
      return _made(PyBytes_FromStringAndSize(data, block ? block.length : 0));
    }
    case <arraychar>: case <arrayshort>: case <arrayint>:
    case <arraylong>: case <arrayfloat>: case <arraydbl>:
      return _numbers_copy(v.tag(), (Block) v.pointer());
    case <arraystr>: return _strings_to_py((ArrayString) v.pointer());
    case <mapsubint>: return _counts_to_py((MapSubInt) v.pointer());
    case <mapstrint>: return _tally_to_py((MapStringInt) v.pointer());
    case <mapintint>: return _map_to_py((MapIntInt) v.pointer());
    case <maplongdou>: return _map_to_py((MapLongDouble) v.pointer());
    case <mapstrings>: return _map_to_py((MapStringString) v.pointer());
    case <func>: return _callable_new((Func) v.pointer(), NULL);
  }
  return _handle_new(v, NULL);
}

module PyObject *_text_to_py(String text) {
  if (!text) return _made(PyUnicode_FromStringAndSize(NULL, 0));
  const char *bytes = text;
  ssize_t length = text.len();
  return _made(PyUnicode_DecodeUTF8(bytes, length, "surrogateescape"));
}

static PyObject *_symbol_to_py(Var v) {
  PyObject *spelling = _text_to_py(v.str());
  defer Py_DECREF(spelling);
  return _made(PyObject_CallFunctionObjArgs(symbol_class, spelling, NULL));
}

module PyObject *_list_to_py(List items) {
  ssize_t count = items.len(), at = 0;
  PyObject *out = _made(PyTuple_New(count));
  int complete = 0;
  defer if (!complete) Py_DECREF(out);
  foreach (Var item in items) PyTuple_SetItem(out, at++, _to_py(item));
  complete = 1;
  return out;
}

static PyObject *_array_to_py(Array items) {
  ssize_t count = items ? items.len() : 0, at = 0;
  PyObject *out = _made(PyList_New(count));
  int complete = 0;
  defer if (!complete) Py_DECREF(out);
  if (items)
    foreach (Var item in items) {
      if (at == count) break;
      PyList_SetItem(out, at++, _to_py(item));
    }
  // A conversion that reached Python may have shortened the Array.
  while (at < count) PyList_SetItem(out, at++, Py_NewRef(Py_None));
  complete = 1;
  return out;
}

module PyObject *_map_to_py(Map map) {
  PyObject *out = _made(PyDict_New());
  int complete = 0;
  defer if (!complete) Py_DECREF(out);
  if (map)
    foreach ((Var key, Var value) in map) {
      PyObject *k = _to_py(key);
      defer Py_DECREF(k);
      PyObject *v = _to_py(value);
      defer Py_DECREF(v);
      if (PyDict_SetItem(out, k, v)) _python_failed();
    }
  complete = 1;
  return out;
}

/* A record's map as a Record, and each record nested in it likewise. */
module PyObject *_record_to_py(Map fields) {
  PyObject *plain = _made(PyDict_New());
  defer Py_DECREF(plain);
  foreach ((Var key, Var value) in fields) {
    PyObject *k = _to_py(key);
    defer Py_DECREF(k);
    PyObject *v = value.tag() == <map>
      ? _record_to_py((Map) value.pointer()) : _to_py(value);
    defer Py_DECREF(v);
    if (PyDict_SetItem(plain, k, v)) _python_failed();
  }
  return _made(PyObject_CallFunctionObjArgs(record_class, plain, NULL));
}

static PyObject *_strings_to_py(ArrayString items) {
  ssize_t count = items ? items.len() : 0;
  PyObject *out = _made(PyList_New(count));
  int complete = 0;
  defer if (!complete) Py_DECREF(out);
  for (ssize_t at = 0; at < count; at++)
    PyList_SetItem(out, at, _text_to_py(items[at]));
  complete = 1;
  return out;
}

static PyObject *_counts_to_py(MapSubInt counts) {
  PyObject *out = _made(PyDict_New());
  int complete = 0;
  defer if (!complete) Py_DECREF(out);
  if (counts)
    foreach ((Substr word, int count) in counts) {
      PyObject *k = _substr_to_py(&word);
      defer Py_DECREF(k);
      PyObject *v = _made(PyLong_FromLong(count));
      defer Py_DECREF(v);
      if (PyDict_SetItem(out, k, v)) _python_failed();
    }
  complete = 1;
  return out;
}

static PyObject *_tally_to_py(MapStringInt counts) {
  PyObject *out = _made(PyDict_New());
  int complete = 0;
  defer if (!complete) Py_DECREF(out);
  if (counts)
    foreach ((String word, int count) in counts) {
      PyObject *k = _text_to_py(word);
      defer Py_DECREF(k);
      PyObject *v = _made(PyLong_FromLong(count));
      defer Py_DECREF(v);
      if (PyDict_SetItem(out, k, v)) _python_failed();
    }
  complete = 1;
  return out;
}

module PyObject *_substr_to_py(Substr *view) {
  const char *bytes = view->source;
  ssize_t length = view->length;
  if (!bytes) return _made(PyUnicode_FromStringAndSize(NULL, 0));
  return _made(
    PyUnicode_DecodeUTF8(bytes + view->offset, length, "surrogateescape"));
}

// numeric typed arrays

/* The struct-module code of a typed array's element. */
static const char *_number_format(Symbol tag) {
  switch (tag) {
    case <arraychar>: return "b";
    case <arrayshort>: return "h";
    case <arrayint>: return "i";
    case <arraylong>: return "l";
    case <arrayfloat>: return "f";
  }
  return "d";
}

/* A result with fewer bytes is copied. More bytes are never part of the
   region's arena, so their allocation can leave the region. */
static const size_t MOVED_BYTES = 8192;

/* A memoryview of a function's result. It takes over the elements of a large
   array that the call allocated in its own region, because nothing else can
   reach that array once the call ends. It copies any other array, whose
   owner may still change it. */
module PyObject *_numbers_to_py(Symbol tag, Block block) {
  Frame *f = _caller().frame;
  if (!block || block.length * block.width < MOVED_BYTES || f->home ||
      Scope.owner(block) != f->base)
    return _numbers_copy(tag, block);
  PyObject *object =
    _made(PyType_GenericAlloc((PyTypeObject *) storage_type, 0));
  defer Py_DECREF(object);
  Storage *storage = (Storage *) object;
  Scope.move((unsigned char *) block.bytes - sizeof(Block), &storage->scope);
  storage->data = block.bytes;
  storage->count = block.length;
  storage->width = block.width;
  storage->bytes = block.length * block.width;
  storage->format = _number_format(tag);
  return _made(PyMemoryView_FromObject(object));
}

static PyObject *_numbers_copy(Symbol tag, Block block) {
  const char *data = block ? block.bytes : NULL;
  ssize_t bytes = block ? block.length * block.width : 0;
  PyObject *copy = _made(PyByteArray_FromStringAndSize(data, bytes));
  defer Py_DECREF(copy);
  PyObject *view = _made(PyMemoryView_FromObject(copy));
  defer Py_DECREF(view);
  return _made(PyObject_CallMethod(view, "cast", "s", _number_format(tag)));
}

module int _storage_buffer(PyObject *self, Py_buffer *view, int flags) {
  Storage *storage = (Storage *) self;
  void *data = storage->data;
  if (PyBuffer_FillInfo(view, self, data, storage->bytes, 0, flags))
    return -1;
  view->itemsize = storage->width;
  if (flags & PyBUF_FORMAT) view->format = (char *) storage->format;
  if (flags & PyBUF_ND) view->shape = (Py_ssize_t *) &storage->count;
  if ((flags & PyBUF_STRIDES) == PyBUF_STRIDES)
    view->strides = (Py_ssize_t *) &storage->width;
  return 0;
}

module void _storage_dealloc(PyObject *self) {
  _caller();
  Scope.destroy(((Storage *) self)->scope);
  _object_free(self);
}

// handles

/* Wraps `v`, a pointer declared as `type` when that is known. During a
   call the handle joins the call's home. A handle made for a Python
   function's argument is lent: x2c may free its target when that function
   returns. */
module PyObject *_handle_new(Var v, String type) {
  Caller t = _caller();
  PyObject *object =
    _made(PyType_GenericAlloc((PyTypeObject *) handle_type, 0));
  Handle *handle = (Handle *) object;
  handle->value = v;
  handle->type = type;
  handle->live = 1;
  int complete = 0;
  defer if (!complete) Py_DECREF(object);
  if (t.lent) _lend(t, object);
  else {
    handle->home = _frame_home(t);
    handle->home.refs++;
  }
  complete = 1;
  return object;
}

/* The value of the handle `o`, whose storage the running call now shares. */
module Var _handle_value(PyObject *o) {
  Handle *handle = (Handle *) o;
  if (!handle->live)
    _refuse(PyExc_ReferenceError, "the x2c handle has ended");
  return handle->value;
}

module void _handle_dealloc(PyObject *self) {
  Handle *handle = (Handle *) self;
  _release(handle->home);
  _object_free(self);
}

module PyObject *_handle_repr(PyObject *self) {
  Handle *handle = (Handle *) self;
  const char *type = handle->type
    ? handle->type : Symbol.str(handle->value.tag());
  void *target = handle->value.pointer();
  return PyUnicode_FromFormat(
    "<x2c.Handle %s %p%s>", type, target, handle->live ? "" : " ended");
}

/* Two handles are equal when they hold one x2c object. */
module PyObject *_handle_compare(PyObject *self, PyObject *other, int op) {
  if ((op != Py_EQ && op != Py_NE) ||
      !PyObject_TypeCheck(other, (PyTypeObject *) handle_type))
    return Py_NewRef(Py_NotImplemented);
  Handle *a = (Handle *) self, *b = (Handle *) other;
  int same = a->value.tag() == b->value.tag() &&
             a->value.pointer() == b->value.pointer();
  return PyBool_FromLong(same == (op == Py_EQ));
}

module Py_hash_t _handle_hash(PyObject *self) {
  void *target = ((Handle *) self)->value.pointer();
  Py_hash_t hash = (Py_hash_t) ((uintptr_t) target >> 3);
  return hash == -1 ? -2 : hash;
}

/* Ends an object's hold on its home. Python may drop the last reference
   on a thread that has made no call, and no Error may leave a slot. */
module void _release(Home home) {
  if (!home) return;
  _caller();
  try _home_release(home);
  catch %(? *): {}
}

module void _object_free(PyObject *self) {
  PyObject *type = (PyObject *) Py_TYPE(self);
  PyObject_Free(self);
  Py_DECREF(type);
}

// Python to x2c

/* Returns the x2c form of `o`, chosen by its Python type. */
module Var _from_py(PyObject *o) {
  if (o == Py_None) return Var.null();
  if (PyUnicode_Check(o)) {
    if (PyObject_TypeCheck(o, (PyTypeObject *) symbol_class))
      return Atom.intern(_text(o));
    return _text(o);
  }
  if (PyLong_Check(o)) return _integer_var(o);
  if (PyFloat_Check(o)) {
    double d = PyFloat_AsDouble(o);
    return d;
  }
  if (PyObject_TypeCheck(o, (PyTypeObject *) handle_type)) {
    Handle *handle = (Handle *) o;
    _frame_meets(_caller(), handle->home);
    return _handle_value(o);
  }
  if (Py_EnterRecursiveCall(" while converting a value for x2c"))
    _python_failed();
  defer Py_LeaveRecursiveCall();
  if (PyTuple_Check(o)) return _list(o);
  if (PyList_Check(o)) return _array(o);
  if (PyDict_Check(o)) return _map(o);
  if (PyObject_CheckBuffer(o)) return _bytes(o);
  if (PyCallable_Check(o)) return _function(o);
  _unexpected("a value x2c can hold", o);
  return Var.null();
}

/* The smallest of int, long, and unsigned long that holds `o`. */
static Var _integer_var(PyObject *o) {
  long long n = PyLong_AsLongLong(o);
  if (n == -1 && PyErr_Occurred()) {
    PyErr_Clear();
    unsigned long big = PyLong_AsUnsignedLong(o);
    if (big == (unsigned long) -1 && PyErr_Occurred()) _python_failed();
    return big;
  }
  if (n < INT_MIN || n > INT_MAX) {
    long wide = n;
    return wide;
  }
  int small = (int) n;
  return small;
}

/* The canonical String of a str. A str that UTF-8 cannot encode keeps its
   surrogate escapes; one with a NUL has no String. */
module String _text(PyObject *o) {
  if (!PyUnicode_Check(o)) _unexpected("str", o);
  ssize_t length = 0;
  const char *bytes = PyUnicode_AsUTF8AndSize(o, (Py_ssize_t *) &length);
  PyObject *encoded = NULL;
  defer Py_XDECREF(encoded);
  if (!bytes) {
    PyErr_Clear();
    encoded =
      _made(PyUnicode_AsEncodedString(o, "utf-8", "surrogateescape"));
    bytes = PyBytes_AsString(encoded);
    length = PyBytes_Size(encoded);
  }
  if (length > INT_MAX)
    _refuse(PyExc_OverflowError, "str is too long for an x2c String");
  if (memchr(bytes, 0, length))
    _refuse(PyExc_ValueError, "an x2c String cannot hold a null character");
  _caller().interned += length;
  return x2c_string_from_bytes(bytes, (int) length);
}

module Var _list(PyObject *o) {
  if (PyList_Check(o)) {
    List copied = (Array) _array(o).pointer();
    return copied;
  }
  if (!PyTuple_Check(o)) _unexpected("tuple or list", o);
  List out = NULL;
  for (ssize_t at = PyTuple_Size(o); at-- > 0;) {
    PyObject *item = PyTuple_GetItem(o, at);
    out = cons(_from_py(item), out);
  }
  return out;
}

module Var _array(PyObject *o) {
  if (!PyList_Check(o) && !PyTuple_Check(o))
    _unexpected("list or tuple", o);
  Array out = Array.new();
  ssize_t count = PySequence_Size(o);
  for (ssize_t at = 0; at < count; at++) {
    PyObject *item = _made(PySequence_GetItem(o, at));
    defer Py_DECREF(item);
    out.push(_from_py(item));
  }
  return out;
}

/* A dict is read from a snapshot: converting a key or value can run
   Python code that changes the dict. */
module Var _map(PyObject *o) {
  if (!PyDict_Check(o)) _unexpected("dict", o);
  PyObject *keys = _made(PyDict_Keys(o));
  defer Py_DECREF(keys);
  PyObject *values = _made(PyDict_Values(o));
  defer Py_DECREF(values);
  Map out = Map.new();
  ssize_t count = PyList_Size(keys);
  for (ssize_t at = 0; at < count; at++) {
    Var key = _from_py(PyList_GetItem(keys, at));
    out[key] = _from_py(PyList_GetItem(values, at));
  }
  return out;
}

module Var _bytes(PyObject *o) => Bytes.var(_block(o).bytes);

/* Copies the bytes that the buffer `o` exports. */
module Block _block(PyObject *o) {
  Py_buffer view;
  if (PyUnicode_Check(o)) _unexpected("bytes", o);
  if (PyObject_GetBuffer(o, &view, PyBUF_SIMPLE)) _python_failed();
  defer PyBuffer_Release(&view);
  const void *data = view.buf;
  ssize_t size = view.len;
  Block block = Block.new(1);
  if (size) block.append(data, size);
  return block;
}

// typed collections from Python

static Block _numbers_new(Symbol tag) {
  switch (tag) {
    case <arraychar>: return (Block) ArrayChar.new();
    case <arrayshort>: return (Block) ArrayShort.new();
    case <arrayint>: return (Block) ArrayInt.new();
    case <arraylong>: return (Block) ArrayLong.new();
    case <arrayfloat>: return (Block) ArrayFloat.new();
  }
  return (Block) ArrayDbl.new();
}

/* Whether a buffer of struct-module code `given` can fill the array. */
static int _number_fits(Symbol tag, const char *given, size_t width) {
  if (!given) given = "B";
  while (*given == '@' || *given == '=' || *given == '<') given++;
  if (!*given || given[1]) return 0;
  int real = *given == 'f' || *given == 'd';
  if (tag == <arrayfloat> || tag == <arraydbl>) return real;
  if (strchr("bhilqn", *given)) return 1;
  return width == 1 && strchr("Bc", *given);
}

/* A new typed array filled from a buffer of matching elements, copied at
   once, or from a sequence of numbers. */
module Var _numbers(Symbol tag, PyObject *o) {
  Block block = _numbers_new(tag);
  size_t width = block.width;
  if (PyObject_CheckBuffer(o)) {
    Py_buffer view;
    if (PyObject_GetBuffer(o, &view, PyBUF_FORMAT | PyBUF_C_CONTIGUOUS))
      _python_failed();
    defer PyBuffer_Release(&view);
    const char *given = view.format;
    size_t size = view.itemsize, bytes = view.len;
    const void *data = view.buf;
    if (size != width || !_number_fits(tag, given, width))
      _unexpected("a buffer of this array's element type", o);
    if (bytes) block.append(data, bytes / width);
    return Var.new(tag, block);
  }
  if (PyUnicode_Check(o) || PyDict_Check(o))
    _unexpected("a sequence of numbers", o);
  ssize_t count = PySequence_Size(o);
  if (count < 0) _python_failed();
  block.reserve(count);
  for (ssize_t at = 0; at < count; at++) {
    PyObject *item = _made(PySequence_GetItem(o, at));
    defer Py_DECREF(item);
    _number_push(tag, block, item);
  }
  return Var.new(tag, block);
}

static void _number_push(Symbol tag, Block block, PyObject *item) {
  switch (tag) {
    case <arraydbl>: {
      double d = _real(item);
      block.push(&d);
      return;
    }
    case <arrayfloat>: {
      float f = (float) _real(item);
      block.push(&f);
      return;
    }
    case <arraylong>: {
      long n = _whole(item, LONG_MIN, LONG_MAX);
      block.push(&n);
      return;
    }
    case <arrayint>: {
      int n = (int) _whole(item, INT_MIN, INT_MAX);
      block.push(&n);
      return;
    }
    case <arrayshort>: {
      short n = (short) _whole(item, SHRT_MIN, SHRT_MAX);
      block.push(&n);
      return;
    }
  }
  char c = (char) _whole(item, CHAR_MIN, CHAR_MAX);
  block.push(&c);
}

module double _real(PyObject *o) {
  double d = PyFloat_AsDouble(o);
  if (d == -1.0 && PyErr_Occurred()) _python_failed();
  return d;
}

/* The int `o`, which must lie in `low` through `high`. */
module long _whole(PyObject *o, long low, long high) {
  long n = PyLong_AsLong(o);
  if (n == -1 && PyErr_Occurred()) _python_failed();
  if (n < low || n > high)
    _refuse(PyExc_OverflowError, "int is out of range for the x2c type");
  return n;
}

module Var _strings(PyObject *o) {
  if (PyUnicode_Check(o) || PyDict_Check(o))
    _unexpected("a sequence of str", o);
  ArrayString out = ArrayString.new();
  ssize_t count = PySequence_Size(o);
  if (count < 0) _python_failed();
  for (ssize_t at = 0; at < count; at++) {
    PyObject *item = _made(PySequence_GetItem(o, at));
    defer Py_DECREF(item);
    out.push(_text(item));
  }
  return out;
}

/* Fills the collection `tag` names from a dict, read from a snapshot. */
module Var _typed_map(Symbol tag, PyObject *o) {
  if (!PyDict_Check(o)) _unexpected("dict", o);
  PyObject *keys = _made(PyDict_Keys(o));
  defer Py_DECREF(keys);
  PyObject *values = _made(PyDict_Values(o));
  defer Py_DECREF(values);
  ssize_t count = PyList_Size(keys);
  Var out = _typed_map_new(tag);
  for (ssize_t at = 0; at < count; at++) {
    PyObject *key = PyList_GetItem(keys, at);
    PyObject *value = PyList_GetItem(values, at);
    switch (tag) {
      case <mapintint>: {
        MapIntInt map = out.pointer();
        int k = (int) _whole(key, INT_MIN, INT_MAX);
        map.set(k, (int) _whole(value, INT_MIN, INT_MAX));
        break;
      }
      case <maplongdou>: {
        MapLongDouble map = out.pointer();
        long k = _whole(key, LONG_MIN, LONG_MAX);
        map.set(k, _real(value));
        break;
      }
      case <mapstrings>: {
        MapStringString map = out.pointer();
        String k = _text(key);
        map.set(k, _text(value));
        break;
      }
      case <mapstrint>: {
        MapStringInt map = out.pointer();
        String k = _text(key);
        map.set(k, (int) _whole(value, INT_MIN, INT_MAX));
        break;
      }
    }
  }
  return out;
}

static Var _typed_map_new(Symbol tag) {
  switch (tag) {
    case <mapintint>: return MapIntInt.new();
    case <maplongdou>: return MapLongDouble.new();
    case <mapstrings>: return MapStringString.new();
  }
  return MapStringInt.new();
}
