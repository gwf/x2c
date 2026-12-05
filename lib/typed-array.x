/*  typed-array.x -- packed typed `Array`s generated from shared methods

    Copyright (c) 2026 Gary William Flake.

    Typed `Array`s own contiguous native storage over `Block`. Static
    element operations use native pointers. `Var` descriptors and `Iter` box a
    value only when it crosses into `Var`.

    Bracket indexing is raw. `array[index]` is an inline indexed access on
    the concrete element pointer. There is no bounds test and no
    negative-index normalization, so an index outside the elements has the
    same undefined behavior as the equivalent C pointer. Bound loops with
    `len`, and use `try_get` for a checked read.

    Numeric `array[index] += rhs` operates on native values, not a `Var`
    round trip; `ArrayString` uses canonical String concatenation. Integer
    promotions and result conversions follow C, so a shift count is checked
    against the promoted width. Integer division by zero, invalid shifts, and
    unsupported operators still raise the causes `Var.update` raises, before
    changing the element; the boxed path's `<conv-range>` is absent.
*/

#pragma once
#include "x2c.x"
#include "array/array.x"

#include <limits.h>
#include <string.h>

/** A mutable, `Scope`-owned packed `Array` of native `char` elements.
    Assignment shares its storage; `ArrayChar.copy` makes an independent copy.
*/
typedef Block ArrayChar;
/** A mutable, `Scope`-owned packed `Array` of native `short` elements.
    Assignment shares its storage; `ArrayShort.copy` makes an independent copy.
*/
typedef Block ArrayShort;
/** A mutable, `Scope`-owned packed `Array` of native `int` elements.
    Assignment shares its storage; `ArrayInt.copy` makes an independent copy.
*/
typedef Block ArrayInt;
/** A mutable, `Scope`-owned packed `Array` of native `long` elements.
    Assignment shares its storage; `ArrayLong.copy` makes an independent copy.
*/
typedef Block ArrayLong;
/** A mutable, `Scope`-owned packed `Array` of native `float` elements.
    Assignment shares its storage; `ArrayFloat.copy` makes an independent copy.
*/
typedef Block ArrayFloat;
/** A mutable, `Scope`-owned packed `Array` of native `double` elements.
    Assignment shares its storage; `ArrayDbl.copy` makes an independent copy.
*/
typedef Block ArrayDbl;
/** A mutable, `Scope`-owned packed `Array` of canonical `String` pointers.
    Assignment shares its storage; `ArrayString.copy` makes an independent
    shallow copy. Exporting an owned array recanonicalizes its Strings before
    replacing the backing storage while preserving the array's identity.
    Borrowed or outer-owned Strings must outlive the array.
*/
typedef Block ArrayString;

static void _bad_index(String owner, int index, size_t size) {
  raise %(bad-arg (operation $owner) (index $index) (size $size));
}

static void _bad_operation(String owner, Symbol operation) {
  raise %(bad-arg (operation $owner) (action $operation));
}

static void _size_limit(String owner, size_t size) {
  raise %(size-limit (operation $owner) (size $size));
}

static void _bad_step(String owner, int step) {
  raise %(bad-arg (operation $owner) (step $step));
}

static int _compare_char(char a, char b) => (a > b) - (a < b);
static int _compare_short(short a, short b) => (a > b) - (a < b);
static int _compare_int(int a, int b) => (a > b) - (a < b);
static int _compare_long(long a, long b) => (a > b) - (a < b);
static int _compare_float(float a, float b) => Var.compare(a, b);
static int _compare_double(double a, double b) => Var.compare(a, b);
static int _compare_string(String a, String b) => a.compare(b);

static Block _prepare_export(Block array, Context source) {
  (void) array; (void) source;
  return NULL;
}

static ArrayString _prepare_string_export(ArrayString array, Context source) {
  if (!source.pool()) return NULL;
  ArrayString staged = ArrayString.new(), result = NULL;
  defer if (result == NULL) staged.free();
  ((Block) staged).reserve(array.cap);
  String *data = array.bytes;
  for (size_t i = 0; i < array.length; i++) {
    String value = source.export_nested(data[i]);
    ((Block) staged).append(&value, 1);
  }
  return result = staged;
}

$array.core.family(ArrayChar, char);
$array.typed.family(ArrayChar, char, 0, "ArrayChar");
$array.typed.observe(ArrayChar, char, _compare_char);
$array.typed.box(ArrayChar, char, "ArrayChar");
$array.typed.update.integer(ArrayChar, char);
$array.typed.publish(
  ArrayChar, char, arraychar, <arraychar>, _prepare_export);
$array.typed.iterate(ArrayChar, char, arraychar);

$array.core.family(ArrayShort, short);
$array.typed.family(ArrayShort, short, 0, "ArrayShort");
$array.typed.observe(ArrayShort, short, _compare_short);
$array.typed.box(ArrayShort, short, "ArrayShort");
$array.typed.update.integer(ArrayShort, short);
$array.typed.publish(
  ArrayShort, short, arrayshort, <arrayshort>, _prepare_export);
$array.typed.iterate(ArrayShort, short, arrayshort);

$array.core.family(ArrayInt, int);
$array.typed.family(ArrayInt, int, 0, "ArrayInt");
$array.typed.observe(ArrayInt, int, _compare_int);
$array.typed.box(ArrayInt, int, "ArrayInt");
$array.typed.update.integer(ArrayInt, int);
$array.typed.publish(
  ArrayInt, int, arrayint, <arrayint>, _prepare_export);
$array.typed.iterate(ArrayInt, int, arrayint);

$array.core.family(ArrayLong, long);
$array.typed.family(ArrayLong, long, 0L, "ArrayLong");
$array.typed.observe(ArrayLong, long, _compare_long);
$array.typed.box(ArrayLong, long, "ArrayLong");
$array.typed.update.integer(ArrayLong, long);
$array.typed.publish(
  ArrayLong, long, arraylong, <arraylong>, _prepare_export);
$array.typed.iterate(ArrayLong, long, arraylong);

$array.core.family(ArrayFloat, float);
$array.typed.family(ArrayFloat, float, 0.0f, "ArrayFloat");
$array.typed.observe(ArrayFloat, float, _compare_float);
$array.typed.box(ArrayFloat, float, "ArrayFloat");
$array.typed.update.floating(ArrayFloat, float);
$array.typed.publish(
  ArrayFloat, float, arrayfloat, <arrayfloat>, _prepare_export);
$array.typed.iterate(ArrayFloat, float, arrayfloat);

$array.core.family(ArrayDbl, double);
$array.typed.family(ArrayDbl, double, 0.0, "ArrayDbl");
$array.typed.observe(ArrayDbl, double, _compare_double);
$array.typed.box(ArrayDbl, double, "ArrayDbl");
$array.typed.update.floating(ArrayDbl, double);
$array.typed.publish(
  ArrayDbl, double, arraydbl, <arraydbl>, _prepare_export);
$array.typed.iterate(ArrayDbl, double, arraydbl);

$array.core.family(ArrayString, String);
$array.typed.family(ArrayString, String, 0, "ArrayString");
$array.typed.observe(ArrayString, String, _compare_string);
$array.typed.box(ArrayString, String, "ArrayString");
$array.typed.update.string(ArrayString);
$array.typed.publish(
  ArrayString, String, arraystring, <arraystr>,
  _prepare_string_export);
$array.typed.iterate(ArrayString, String, arraystring);

/* Compile-time code reaches the typed-array conversions through these literal
   `meta` prototypes; a family macro cannot emit one. */
meta Var ArrayChar.var(ArrayChar);
meta ArrayChar Var.arraychar(Var);
meta ArrayChar Array.arraychar(Array);
meta Var ArrayShort.var(ArrayShort);
meta ArrayShort Var.arrayshort(Var);
meta ArrayShort Array.arrayshort(Array);
meta Var ArrayInt.var(ArrayInt);
meta ArrayInt Var.arrayint(Var);
meta ArrayInt Array.arrayint(Array);
meta Var ArrayLong.var(ArrayLong);
meta ArrayLong Var.arraylong(Var);
meta ArrayLong Array.arraylong(Array);
meta Var ArrayFloat.var(ArrayFloat);
meta ArrayFloat Var.arrayfloat(Var);
meta ArrayFloat Array.arrayfloat(Array);
meta Var ArrayDbl.var(ArrayDbl);
meta ArrayDbl Var.arraydbl(Var);
meta ArrayDbl Array.arraydbl(Array);
meta Var ArrayString.var(ArrayString);
meta ArrayString Var.arraystring(Var);
meta ArrayString Array.arraystring(Array);
