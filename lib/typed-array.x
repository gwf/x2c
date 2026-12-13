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

/** Computes the promoted integer result for a mixed packed array update.
    Both arguments carry their original bits. The caller converts the
    result to the element type only after the operation succeeds.
*/
inline unsigned long long x2c_packed_integer_result(
  Symbol op, unsigned long long lhs, unsigned long long rhs, int bits,
  int unsigned_value) {
  unsigned long long raw;
  $integer.checked_step(raw, op, lhs, rhs, bits, unsigned_value);
  return raw;
}

$array.builtin(ArrayChar, char, tag: <arraychar>);
$array.builtin(ArrayShort, short, tag: <arrayshort>);
$array.builtin(ArrayInt, int, tag: <arrayint>);
$array.builtin(ArrayLong, long, tag: <arraylong>);
$array.builtin(ArrayFloat, float, tag: <arrayfloat>);
$array.builtin(ArrayDbl, double, tag: <arraydbl>);
$array.builtin(ArrayString, String, tag: <arraystr>);
