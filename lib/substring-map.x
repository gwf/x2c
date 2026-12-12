/*  substring-map.x -- native counts of borrowed String views */

#pragma once
#include "substring.x"
#include "map/map.x"
#include "context.x"

/** A scope-owned table of counts keyed by borrowed `Substr` views.
    Counting copies only the view. Keep each source `String` alive and
    unchanged until the table's last use. Calling `strings()` creates a
    canonical `String` for each distinct key once. A `Context` export preserves
    the table and exports the source `String`s used by its views.
*/
typedef struct MapSubInt {
  Scope scope, Bytes hashes, entries;
  unsigned used, capacity, mask;
} *MapSubInt;

struct MapSubIntRecord { Substr key; int val; unsigned cached_hash; };

$map.scaffold(
  MapSubInt, struct MapSubIntRecord, Substr, int,
  _key, _value, _reinsert_error, _insert_error,
  "MapSubInt.reinsert", "MapSubInt.insert");

#include "group-match.h"

$map.grouped.cached.records(
  struct MapSubIntRecord, _record_hash, _remember_hash);

$map.grouped.core.family(
  MapSubInt, struct MapSubInt, Substr, int,
  struct MapSubIntRecord,
  _hash, _equal_key, _equal_value, _valid,
  _key, _value, _reinsert_error, _insert_error,
  _record_hash, _remember_hash, 0, 0);

$map.typed.publish(
  MapSubInt, Substr, int, mapsubint, <mapsubint>,
  _box_key, _box_value, _prepare_export);

/** Creates an empty count table in the current Scope. */
MapSubInt MapSubInt.new(void) {
  MapSubInt map = NULL;
  return map.new_table(2);
}

/** Creates an empty count table with exactly `capacity` buckets in the current
    Scope.
    The table grows past three-quarters full. Choose enough buckets for the
    expected number of distinct words to avoid resizing.
    Raises: `<bad-arg>` unless `capacity` is a power of two of at least two.
*/
MapSubInt MapSubInt.new_capacity(unsigned capacity) {
  if (capacity < 2 || capacity & (capacity - 1))
    raise %(bad-arg (operation "MapSubInt.new_capacity") (capacity $capacity));
  MapSubInt map = NULL;
  return map.new_table(capacity);
}

/** Adds one occurrence without copying or interning the word's bytes.
    The aggregate count must fit in int.
*/
void MapSubInt.increment(MapSubInt map, Substr word) {
  int one = 1, inserted;
  int *count = map.get_or_insert(&word, &one, &inserted);
  if (!inserted) ++*count;
}

/** Returns the number of entries, or zero for a null map. */
unsigned MapSubInt.len(MapSubInt map) => map ? map.used : 0;

/** Returns the count selected by bracket indexing.
    Raises: `<bad-arg>` for a null map or absent key.
*/
int MapSubInt.getindex(MapSubInt map, Substr key) => map.get(key);

/** Returns the count for `key`.
    Prefer `try_get` or `getdefault` when absence is an ordinary outcome.
    Raises: `<bad-arg>` for a null map or absent key.
*/
int MapSubInt.get(MapSubInt map, Substr key) {
  int out;
  if (map.try_get(key, out)) return out;
  raise %(bad-arg (operation "MapSubInt"));
}

/** Returns the count for `key`, or `defval` without inserting it.
    A null map is treated as an empty one.
*/
int MapSubInt.getdefault(MapSubInt map, Substr key, int defval) {
  int out;
  return map.try_get(key, out) ? out : defval;
}

/** Writes the count for `key` to `out` and returns one when present.
    A null map, null `out`, or absent key returns zero without writing.
*/
int MapSubInt.try_get(MapSubInt map, Substr key, int &?out) =>
  map.try_get_entry(&key, out);

/** Returns one when `key` is present, or zero for a null map. */
int MapSubInt.contains(MapSubInt map, Substr key) =>
  map && map.find_index(&key) >= 0;

/** Copies counts to a Map with canonical String keys in the active pool. */
Map MapSubInt.strings(MapSubInt map) {
  Map result = {};
  unsigned cursor = 0;
  Substr word;
  int count;
  while (map.try_next(cursor, word, count)) result[word.str()] = count;
  return result;
}

/** Yields each unique view and its count without allocating. */
int MapSubInt.try_next(
  MapSubInt map, unsigned &cursor, Substr &word, int &count) =>
  map.try_next_entry(&cursor, &word, &count);

static unsigned _hash(Substr *key) {
  unsigned hash = key[0].hash();
  return hash ? hash : -1;
}

static int _equal_key(Substr *a, Substr *b) => a[0].equal(b[0]);

static int _equal_value(int *a, int *b) => a[0] == b[0];

static void _valid(int *value) { (void) value; }

static Var _box_key(Substr word) => word.str();

static Var _box_value(int count) => count;

/* Adapts a boxed Var key for protocol Var's getindex and contains thunks
   by borrowing its String payload for the lookup without copying. */
static Substr Var.substr(Var value) {
  String text = value.string();
  return (Substr) {text, 0, text.len()};
}

/* Source pointers may change during export, but contents and hashes do not.
   Reuse the table; consecutive views of one text share its export. */
static MapSubInt _prepare_export(MapSubInt map, Context source) {
  unsigned char *controls = map.hashes;
  struct MapSubIntRecord *entries = map.entries;
  String previous = NULL, exported = NULL;
  for (unsigned i = 0; i < map.capacity; ++i) {
    if (controls[i] >= 128) continue;
    Substr *word = &entries[i].key;
    if (word.source != previous) {
      previous = word.source;
      exported = source.export_nested(previous);
    }
    word.source = exported;
  }
  return NULL;
}

$region.effect(MapSubInt.new, %(alloc));
$region.effect(MapSubInt.new_capacity, %(alloc));
$region.effect(MapSubInt.strings, %(alloc));
