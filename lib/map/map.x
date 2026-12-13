/*  map.x -- hash table mapping `Var` keys to `Var` values

    Copyright (c) 2025 Gary William Flake.

    `Map` uses sixteen-byte control groups and parallel key/value records.
    Full 32-bit hashes share the control Block below 65536 buckets; larger
    tables keep them in that Block's owned storage. Growth reuses hashes
    without invoking key callbacks. Deletion marks a reusable slot;
    insertion cleans tombstones during rebuilding.
    Structural mutation invalidates traversal state. Keys and values are
    stored as `Var` bits; the `Map` does not free pointer-bearing payloads or
    canonical values reachable through them.
*/

#pragma once

#include "error-macros.x"
#include "common.x"
#include "iter.x"
#include "meta.x"
#include "integer-ops.x"

meta static List _set_payload_name(Type type) =>
  x2c_ident("Var_" + type.car().str().lower() + "_payload");

meta static List _set_owner(Type type) => $!( $(type.car().str()) );

module {
  "generics.x",
  "grouped.x",
  "set.x",
}

/** Mutable hash table whose record and backing Blocks share one owner.
    `Map.scope` lazily creates a separate scope for explicitly owned contents.
    `Map.move_to` moves the record, backing storage, and owned contents.
    Stored `Var` bits are shallow and retain no pointee;
    those values must remain valid while the `Map` can read, compare, hash,
    or return them. A valid empty `Map` is allocated and distinct from NULL.
*/
typedef struct Map {
  Scope scope, Bytes hashes, entries;
  unsigned used;
  unsigned capacity;
  unsigned mask;
} *Map;

protocol Cleanup(Map);

#include <stdlib.h>
#include <stdarg.h>
#include <stdio.h>

#include "var/var.x"
#include "exception.x"
#include "scope/scope.x"
#include "block.x"
#include "buffer.x"

// buckets

/* A record holds the key and value; its full hash sits beside the controls.
   Both Vars are shallow copies; insertion never adopts storage reachable
   through them. */
static struct MapRecord {  Var key, val; };

$map.scaffold(
  Map, struct MapRecord, Var, Var,
  _record_key, _record_value, _reinsert_error, _insert_error,
  "Map.reinsert", "Map.insert");

$map.var.family(
  _key_hash, _key_equal, _value_equal, _value_valid);

#include "group-match.h"

/* Full hashes filter lookups and avoid custom callbacks during growth.
   Rebuilds stage both Blocks; deletion leaves a tombstone. */
$map.grouped.rehashed.records(
  struct MapRecord, _key_hash, _record_hash, _remember_hash);
$map.grouped.core.family(
  Map, struct Map, Var, Var, struct MapRecord,
  _key_hash, _key_equal, _value_equal, _value_valid,
  _record_key, _record_value, _reinsert_error, _insert_error,
  _record_hash, _remember_hash, 1, 1);

static int _var_void(Var *v) => (*v) is void;

$map.typed.operations(
  Map, Var, Var, _bad_arg, _capacity_valid, void, "Map", 1,
  _var_void, _var_void);
Var Map.updateindex(Map, Var, Symbol, Var);
Var Map.postfixindex(Map, Var, Symbol);
meta native Map Map.new_capacity(unsigned);
meta native unsigned Map.len(Map);
meta native Var Map.getdefault(Map, Var, Var);
meta native Var Map.setdefault(Map, Var, Var);
meta native void Map.set(Map, Var, Var);
meta native Self Map.copy(Self);
meta native Self Map.merge(Self, Self);

$map.core.observe(Map, Var, Var, struct MapRecord,
  _box_var, _box_var, _compare_var, _compare_var);
$map.typed.observation(Map);
$map.typed.iterate(Map, Var, Var, map, _box_var, _box_var);
meta native Iter Map.keys(Map, Iter);
meta native Iter Map.enumerate(Map, Iter);

/** Merges `other` into `map`, combines colliding values, and returns `map`.
    The borrowed synchronous `combine` receives the destination value first
    and the source value second. Its result replaces the destination value.
    Disjoint keys are copied without invoking `combine`. The callback must
    not structurally mutate either Map. Self-merge combines each value with
    itself once. A null `other` is a no-op; a null destination uses `Map.merge`
    to make a fresh copy without invoking `combine`.
    Completed entries remain if a later callback or insertion fails; the
    failing callback leaves its entry unchanged. A null callback raises
    `<bad-arg>` only when a collision invokes it.
    Raises: causes from `Map.merge`, lookup, `Map.set`, or `Func.apply`.
*/
Self Map.merge_with(Self map, Self other, Func combine) {
  if (!map || !other) return map.merge(other);
  foreach (Var (key, value) in other) {
    Var previous = map[key];
    if (previous is not void) value = combine.apply_values(previous, value);
    map[key] = value;
  }
  return map;
}

/** Applies `op` to the value for `key` and returns the stored result.
    `+` inserts a numeric `rhs` when the key is absent; other updates require
    an existing key. A failing value operation leaves the entry unchanged.
    Raises: `<bad-arg>` for a null map or missing required key, `<void-op>`
    for a void key or value, a cause from `Var.update`, or an allocation,
    size, or invariant cause while inserting.
*/
Var Map.updateindex(Map map, Var key, Symbol op, Var rhs) {
  if (map == NULL) raise %(bad-arg (operation "Map.updateindex"));
  X2CVarNumericInfo info;
  int insert = Var.encoding_valid(rhs) && Var.numeric_info(rhs.tag(), info);
  if (key is void || rhs is void)
    raise %(void-op (operation "Map.updateindex"));
  if (op == <+> && insert) {
    int inserted;
    Var *stored = map.get_or_insert(&key, &rhs, &inserted);
    if (inserted) return rhs;
    return Var.update(stored[0], op, rhs);
  }
  long index = map.find_index(&key);
  if (index < 0) raise %(bad-arg (operation "Map.updateindex") (key $key));
  Var *stored = _record_value(map, (unsigned) index);
  return Var.update(stored[0], op, rhs);
}

/** Applies postfix `++` or `--` and returns the previous value.
    The key must already exist. A failing value operation leaves the entry
    unchanged.
    Raises: `<bad-arg>` for a null map or absent key, `<void-op>` for a void
    key, or a cause from `Var.postfix` for an unsupported value or operation.
*/
Var Map.postfixindex(Map map, Var key, Symbol op) {
  if (map == NULL) raise %(bad-arg (operation "Map.postfixindex"));
  if (key is void) raise %(void-op (operation "Map.postfixindex"));
  long index = map.find_index(&key);
  if (index < 0) raise %(bad-arg (operation "Map.postfixindex") (key $key));
  Var *stored = _record_value(map, (unsigned) index);
  Var old = stored[0], value = old;
  Var.postfix(value, op);
  stored[0] = value;
  return old;
}

/** Looks up `key` by its precomputed hash and returns the value or `void` if
    absent. Use this operation to look up the same key in several `Map`s. Pass
    the result of `Var.hash` for `key` as `key_hash`. Any other hash reports
    the key as absent, as does a null `Map`. All other behavior matches
    `Map.get`.
    Raises: a cause raised by custom key equality. Hashing happens in the
    caller, so a `void` key raises there instead.
*/
meta native Var Map.get_hashed(Map map, Var key, unsigned key_hash) {
  if (map == NULL) return void;
  long index = map.find_hashed(&key, key_hash);
  return index < 0 ? void : *_record_value(map, (unsigned) index);
}

/** Adds exactly `pair_count` key/value pairs to `map` in argument order.
    Arguments alternate `Var` keys and values. A null `Map` returns NULL
    without reading them. Each completed pair remains if a later pair fails.
    Inserting a new key invalidates active traversal; replacing an existing
    value does not.
    Raises: the same causes as `Map.set`.
*/
Self Map.update_n(Self map, unsigned pair_count, ...) {
  if (map == NULL) return NULL;
  va_list ap;
  va_start(ap, pair_count);
  for (unsigned i = 0; i < pair_count; i++) {
    Var key = va_arg(ap, Var), val = va_arg(ap, Var);
    map[key] = val;
  }
  va_end(ap);
  return map;
}

/** Exports every key and value and rebuilds the table under its record owner.
    The borrowed `export_value` callback runs synchronously for each stored
    key and value and may return replacement `Var`s. Rebuilding is required
    because an exported key may hash differently. On success the old backing
    `Block`s are freed and their replacements enter the record owner's scope.
    `Context` owns cycle detection and schedules record, backing storage, and
    owned-content scope moves after recursion.

    A failure while staging leaves the `Map`'s original records, backing
    storage, and recorded `Scope` unchanged. Effects of callbacks that
    already completed, including nested exports, are not rolled back.
    A null `Map`, callback, or `Scope` pointer does nothing.
    Raises: `<alloc-fail>`, `<size-limit>`, or `<invariant>` while rebuilding,
    or any cause from export or key hashing.
*/
void Map.export_to(
  Map map, Context source, VarExportContextFn export_value, Scope *scope) {
  if (map == NULL || !export_value || !scope) return;
  Bytes old_hashes = map.hashes, old_entries = map.entries;

  /* Stage both arrays without publishing either one. A transfer frees the
     staged Blocks and leaves the original table installed; callback effects
     that happened before it remain the caller's responsibility. */
  Scope owner = Scope.owner(map);
  auto Bytes rebuilt_hashes = NULL, rebuilt_entries = NULL;
  auto (&owner) {
    rebuilt_hashes = map.new_controls(map.capacity);
    rebuilt_entries = Bytes.new(sizeof(struct MapRecord));
    rebuilt_entries = rebuilt_entries.append(NULL, map.capacity);
  }
  struct Map exported = *map;
  exported.hashes = rebuilt_hashes;
  exported.entries = rebuilt_entries;
  exported.used = 0;
  foreach (Var (key, val) in map) {
    struct MapRecord record = {
      .key = export_value(key, source),
      .val = export_value(val, source)
    };
    ((Map) &exported).reinsert_unique(record.key.hash(), &record);
  }
  map.hashes = exported.hashes;
  map.entries = exported.entries;
  rebuilt_hashes = NULL;
  rebuilt_entries = NULL;
  old_hashes.free();
  old_entries.free();
}

/** Destroys owned contents and frees the Map's record and backing Blocks.
    Referenced keys and values with independent owners remain unchanged.
    NULL does nothing. Every alias becomes invalid after destruction.
*/
meta native void Map.cleanup(Map value) { value.free_table(); }

static int _capacity_valid(unsigned n) => n >= 2 && !(n & (n - 1));

static void _bad_arg(String owner) {
  raise %(bad-arg (operation $owner));
}

static Var _box_var(Var value) => value;

static int _compare_var(Var a, Var b) => a.compare(b);

$region.effect(Map.cleanup, %(free));
$region.effect(Map.update_n, %(summary 0 ((0 return))));
$region.effect(Map.merge_with, %(summary 1 ((0 return))));

meta String _map_option(List options, String name) {
  Code op = _container_option(options, name);
  return op ? Code.binding_spelling(op) : NULL;
}

meta Code _map_hash(Type key, String custom, Code ptr) {
  if (custom) { Code fn = x2c_ident(custom); return $!($fn($ptr[0])); }
  if (key.is_named("String"))
    return $!(({
      unsigned hash = $ptr[0].hash();
      hash ? hash : ~0u;
    }));
  if (key.is_named("Symbol")) return $!( x2c_hash_word((uintptr_t) $ptr[0]) );
  if (key.is_named("Var") || key.is_named("List") ||
      key.is_named("Array") || key.is_named("Map"))
    return $!( ((Var) $ptr[0]).hash() );
  if (key.numeric() ~= %(long double))
    return $!( $ptr[0] == 0 ? x2c_hash_word(0) :
      x2c_hash_bytes((unsigned) (<ldouble>), $ptr, $var.ldouble.bytes()) );
  Symbol kind = _container_kind(key);
  if (kind == <int>)
    return $!( x2c_hash_word(
      sizeof($key) <= sizeof(unsigned) ? (unsigned) $ptr[0]
                                       : (unsigned long) $ptr[0]) );
  if (kind == <float>)
    return $!( ((Var) ($ptr[0] == 0 ? 0.0 : (double) $ptr[0])).hash() );
  if (Type.resolve_member(key, "hash", 1)) return $!( $ptr[0].hash() );
  if (kind == <pointer>) return $!( x2c_hash_word((uintptr_t) $ptr[0]) );
  x2c_diagnostic_fail(%"map/set key $(key.spelling()) needs hash");
  return NULL;
}

meta Code _map_binary(
  Type type, String custom, String method, Code a, Code b) {
  if (custom) { Code fn = x2c_ident(custom); return $!($fn($a, $b)); }
  if (type.is_named("String") && method == "equal") return $!( $a == $b );
  if (type.is_named("List") || type.is_named("Array") ||
      type.is_named("Map") || type.is_named("Var")) {
    if (method == "equal") return $!( ((Var) $a).equal((Var) $b) );
    return $!( Var.compare((Var) $a, (Var) $b) );
  }
  Code result = _container_binary(type, method, a, b);
  if (!result)
    x2c_diagnostic_fail(%"map/set $(type.spelling()) needs $(method)");
  return result;
}

meta Code _map_equal_ptr(Type type, String custom, int key, Code a, Code b) {
  if (key && !custom && type.is_named("Var"))
    return $!(x2c_typed_map_equal_keys($a[0], $b[0]));
  if (key && !custom && _container_kind(type) == <float>)
    return $!($a[0] == $b[0] || Var.same($a[0], $b[0]));
  if (key && !custom && (type.is_named("Array") || type.is_named("Map")))
    return $!((void *) $a[0] == (void *) $b[0]);
  return _map_binary(type, custom, "equal", $!($a[0]), $!($b[0]));
}

meta Code _map_record_read(int cached, Code record, Code read) {
  Code field = x2c_ident("cached_hash");
  return cached ? $!($record.$field) : $!($read(&$record.key));
}

meta Code _map_record_save(int cached, Code record, Code hash) {
  Code field = x2c_ident("cached_hash");
  return cached ? $!($record.$field = $hash) : $!((void) $hash);
}

meta int _map_type_exports(Type type) =>
  type.is_named("String") || type.is_named("List") || type.is_named("Map") ||
  type.is_named("Array") || type.is_named("Var") ||
  Type.resolve_member(type, "export_context", 2);

meta int _map_exports_without_pool(Type type) =>
  _map_type_exports(type) && !type.is_named("String");

meta Code _map_export(Type type, Code value, Code source) {
  if (!_map_type_exports(type)) return value;
  if (type.is_named("String") || type.is_named("Var") ||
      type.is_named("List") || type.is_named("Map") || type.is_named("Array"))
    return $!( $source.export_nested($value) );
  return $!( $value.export_context($source) );
}

meta List _map_family(
  String name, Type key, Type value, List options, int set, int builtin) {
  String group = set ? "set.family." : "map.family.";
  Type family = $(name);
  String entry = name + (set ? "Entry" : "Record");
  Type storage = $(<struct>, name), row = $(<struct>, entry);
  Code cache = _container_option(options, "cached_hash");
  Code grow = _container_option(options, "grow_tail");
  Code tag = _container_option(options, "tag");
  Code box = _container_option(options, "box");
  int boxed = tag || (box && Code.value(box).truth());
  if (boxed && (!_container_boxable(key) || !_container_boxable(value)))
    x2c_diagnostic_fail(%"map/set $(name) cannot box its element types");
  int cached = cache ? Code.value(cache).truth()
                     : _container_kind(key) == <record>;
  int tail = grow && Code.value(grow).truth();
  Array methods = [];
  if (!builtin)
    methods.push(_container_call("map.family.declare", $(x2c_ident(name))));
  String row_name = cached ? "cached_record" : "record";
  methods.push(
    _container_call(group + row_name, $(x2c_ident(entry), key, value)));
  Code unbox = _container_option(options, "unbox");
  if (!unbox) unbox = x2c_ident(name.lower());
  List core = $(
    family, storage, key, value, row,
    _map_option(options, "hash"), _map_option(options, "equal"),
    _map_option(options, set ? "equal" : "value_equal"),
    x2c_ident(set ? "key" : "val"), cached, tail,
    name + ".reinsert", name + ".insert");
  methods.push(_container_call("map.family.core", core));
  /* A late include stays in the C file before the function bodies.
     typed-map.x includes it once for all built-in families. */
  if (!builtin) methods.push(%(preproc "#include \"group-match.h\""));
  methods.push(_container_call(group + "ops", $(family, key, value, name)));
  if (!set) {
    Symbol kind = _container_kind(value);
    List args = $(family, key, value, name);
    if (kind == <int>) methods.push(_container_call("table.int", args));
    if (kind == <float>) methods.push(_container_call("table.float", args));
    if (kind == <string>) methods.push(_container_call("table.string", args));
    if (boxed) {
      List compare = $(
        family, key, value, row, _map_option(options, "compare_key"),
        _map_option(options, "compare_value"));
      methods.push(_container_call("map.family.observe", compare));
    }
  }
  if (boxed) {
    Symbol symbol = tag ? Code.value(tag) : name.lower().symbol();
    List args = $(family, key, value, row, unbox, symbol);
    if (set)
      args = args.append($(_map_type_exports(key), key.is_named("String")));
    methods.push(_container_call(group + "publish", args));
    if (builtin)
      methods.push(_container_call("map.family.conversions", $(family, unbox)));
    else methods.push(_container_identity(name, symbol));
  }
  else methods.push(_container_call(group + "protocols", $(family)));
  return methods.list_free();
}

/** Reports whether two `Var` keys compare equal under `Map` key rules. */
int x2c_typed_map_equal_keys(Var a, Var b) => _key_equal(&a, &b);

/** Raises `<bad-arg>` for an invalid typed-map operation or null handle. */
void x2c_typed_map_error(String owner) { raise %(bad-arg (operation $owner)); }

/** Raises `<bad-op>` for an unsupported compound update operator. */
void x2c_typed_map_bad_op(Symbol op) { raise %(bad-op (op $op)); }

/** Reports whether `capacity` is a valid power-of-two map capacity. */
int x2c_typed_map_capacity(unsigned capacity) =>
  capacity >= 2 && !(capacity & (capacity - 1));

macro Unit $map.family.declare(Name $name) {
  typedef struct $name {
    Scope scope, Bytes hashes, entries;
    unsigned used, capacity, mask;
  } *$name;
}

macro Unit $map.family.record(Name $name, Type $key, Type $value) {
  struct $name { $key key; $value val; };
}

macro Unit $map.family.cached_record(Name $name, Type $key, Type $value) {
  struct $name { $key key; $value val; unsigned cached_hash; };
}

macro Unit $map.family.core(
  Type $family, Type $storage, Type $key, Type $value, Type $entry,
  Literal $hash_key, Literal $key_eq, Literal $value_eq, Name $value_field,
  Literal $cached,
  Literal $tail, Literal $reinsert_owner, Literal $insert_owner
) {
  static unsigned _hash($key *ptr) =>
    $_map_hash($key, $hash_key, ptr);
  static int _equal_key($key *a, $key *b) =>
    $_map_equal_ptr($key, $key_eq, 1, a, b);
  static int _equal_value($value *a, $value *b) =>
    $_map_equal_ptr($value, $value_eq, 0, a, b);
  static void _valid($value *value) { (void) value; }
  $map.entry_slots(
    $family, $entry, $key, $value, $value_field,
    _key_at, _value_at, _reinsert, _insert,
    $reinsert_owner, $insert_owner);
  static inline unsigned _record_hash($entry *record) =>
    $_map_record_read($cached, record, _hash);
  static inline void _remember($entry *record, unsigned hash) {
    (void) record;
    $_map_record_save($cached, record, hash);
  }
  $map.grouped.core.family(
    $family, $storage, $key, $value, $entry,
    _hash, _equal_key, _equal_value, _valid, _key_at, _value_at,
    _reinsert, _insert, _record_hash, _remember, $tail, 0);
  static $value *$family.value_slot($family map, unsigned index) =>
    _value_at(map, index);
}

macro Unit $map.family.ops(
  Type $family, Type $key, Type $value, Literal $owner) {
  static inline int _key_void($key *k) { (void) k; return 0; }
  static inline int _value_void($value *v) { (void) v; return 0; }
  $map.typed.operations(
    $family, $key, $value, x2c_typed_map_error, x2c_typed_map_capacity,
    ($value){0}, $owner, 0, _key_void, _value_void);
}

macro Unit $map.family.observe(
  Type $family, Type $key, Type $value, Type $entry,
  Literal $key_cmp, Literal $value_cmp) {
  static Var _box_key($key k) => k;
  static Var _box_value($value v) => v;
  static int _key_order($key a, $key b) =>
    $_map_binary($key, $key_cmp, "compare", a, b);
  static int _value_order($value a, $value b) =>
    $_map_binary($value, $value_cmp, "compare", a, b);
  $map.core.observe(
    $family, $key, $value, $entry, _box_key, _box_value,
    _key_order, _value_order);
  $map.typed.observe($family, $key, $value, _box_key, _box_value);
}

macro Unit $map.family.publish(
  Type $family, Type $key, Type $value, Type $entry,
  Name $unbox, Literal $tag) {
  static Var _box_key($key k) => k;
  static Var _box_value($value v) => v;
  static $family _prepare($family map, Context source) {
    if (!$_map_type_exports($key) && !$_map_type_exports($value)) return NULL;
    if (!$_map_exports_without_pool($key) &&
        !$_map_exports_without_pool($value) && !source.pool()) return NULL;
    Scope owner = Scope_owner(map);
    $family staged, result = NULL;
    auto (&owner) staged = map.new_table(map.capacity);
    defer if (result == NULL) staged.free_table();
    unsigned cursor = 0;
    $key key;
    $value val;
    while (map.try_next(cursor, key, val)) {
      key = $_map_export($key, key, source);
      val = $_map_export($value, val, source);
      staged.set(key, val);
    }
    return result = staged;
  }
  $map.typed.publish(
    $family, $key, $value, $unbox, $tag, _box_key, _box_value, _prepare);
  $map.typed.convert($family, $unbox);
}

macro Unit $map.family.protocols(Type $family) {
  void $family.cleanup($family map) { map.free_table(); }
  protocol Cleanup($family);
  protocol Index($family);
  protocol Contains($family);
  protocol Container($family);

  $region.effect($family.cleanup, %(free));
}

macro Unit $map.family.conversions(Type $family, Name $unbox) {
  meta Var $family.var($family);
  meta $family Var.$unbox(Var);
  meta $family Map.$unbox(Map);
}

macro Unit $map.of(Name $name, Type $key, Type $value, Entry @options) {
  @_map_family($name, $key, $value, $options, 0, 0)
}

macro Unit $map.builtin(Name $name, Type $key, Type $value, Entry @options) {
  @_map_family($name, $key, $value, $options, 0, 1)
}

macro Unit $set.of(Name $name, Type $key, Entry @options) {
  @_map_family($name, $key, $key, $options, 1, 0)
}
