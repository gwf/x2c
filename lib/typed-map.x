/*  typed-map.x -- typed `Map`s generated from shared storage

    Copyright (c) 2026 Gary William Flake.

    These optional families store keys and values in native record fields.
    Their static operations do not box through `Var`. Separate methods provide
    `Var` conversion and `Iter` traversal.
*/

#pragma once
#include "x2c.x"
#include "error-macros.x"

#include <stdlib.h>
#include <string.h>
#include "map/map.x"
#include "integer-ops.x"
#include "substring.x"

// representation

/** A mutable, `Scope`-owned map from native `int` keys to `int` values.
    Keys and values are copied into native entry fields; assignment shares the
    map, while `MapIntInt.copy` makes an independent table. Compound indexed
    updates support arithmetic, remainder, bitwise, and shift operators, plus
    postfix increment and decrement.
*/
typedef struct MapIntInt {
  Scope scope, Bytes hashes, entries;
  unsigned used;
  unsigned capacity;
  unsigned mask;
} *MapIntInt;

/** A mutable, `Scope`-owned map from native `long` keys to `double` values.
    Keys and values are copied into native entry fields; assignment shares the
    map, while `MapLongDouble.copy` makes an independent table. Compound
    indexed updates support `+`, `-`, `*`, and `/`, plus postfix increment and
    decrement.
*/
typedef struct MapLongDouble {
  Scope scope, Bytes hashes, entries;
  unsigned used;
  unsigned capacity;
  unsigned mask;
} *MapLongDouble;

/** A mutable, `Scope`-owned map from canonical `String`s to canonical
    `String`s.
    The native entry fields borrow the supplied `String` pointers. When
    exporting a map owned by a `Context`, the runtime first recanonicalizes the
    `String`s owned by that `Context` in the destination pool. It then moves
    the map. Borrowed or outer-owned `String`s keep their existing pool
    lifetime and must outlive the map. Concatenation is the only compound
    indexed update. Postfix updates are unsupported.
*/
typedef struct MapStringString {
  Scope scope, Bytes hashes, entries;
  unsigned used;
  unsigned capacity;
  unsigned mask;
} *MapStringString;

/** A mutable, `Scope`-owned map from canonical `String` keys to native `int`
    values. Exporting an owned map rebuilds it with destination-canonical keys
    before replacing its storage. Compound indexed updates support arithmetic,
    remainder, bitwise, and shift operators, plus postfix increment and
    decrement.
*/
typedef struct MapStringInt {
  Scope scope, Bytes hashes, entries;
  unsigned used;
  unsigned capacity;
  unsigned mask;
} *MapStringInt;

$map.builtin(MapIntInt, int, int, tag: <mapintint>, grow_tail: 1);
$map.builtin(MapLongDouble, long, double, tag: <maplongdou>);
$map.builtin(MapStringString, String, String, tag: <mapstrings>, grow_tail: 1);
$map.builtin(MapStringInt, String, int, tag: <mapstrint>, cached_hash: 1);

static String *_string_int_key(MapStringInt m, unsigned index) {
  struct MapStringIntRecord *records = m.entries;
  return &records[index].key;
}

#include "group-match.h"

$grouped.finder(
  MapStringInt, Substr, struct MapStringIntRecord, find_substr,
  _string_int_key, _equal_substr, 0);

/** Adds `count` to the value for `key` using the view's borrowed bytes for
    lookup.
    Only a missing key requires conversion to a canonical String. The map never
    retains the view. Integer addition and insertion follow `updateindex`.
*/
int MapStringInt.add_substr(MapStringInt m, Substr key, int count) {
  if ((void *) m == NULL) x2c_typed_map_error("MapStringInt");
  unsigned hash = key.hash();
  if (!hash) hash = -1;
  long index = m.find_substr(&key, hash);
  if (index >= 0)
    return _update_int(m.value_slot(index), <+>, count);
  return m.updateindex(key, <+>, count);
}

static int _equal_substr(String *stored, Substr *key) {
  if (stored[0].len() != key.length) return 0;
  return !key.length ||
    memcmp(stored[0], (const char *) key.source + key.offset, key.length) == 0;
}

static int _update_int(int *slot, Symbol op, int rhs) {
  $integer.update(int, slot, op, rhs);
}
