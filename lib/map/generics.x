/*  generics.x -- shared Map family operations

    Copyright (c) 2026 Gary William Flake.

    Grouped storage owns probing, growth, deletion, and traversal. This file
    supplies Var hashing and equality plus shared public family operations.
    Iter and Var publication are a separate opt-in expansion.
*/

macro Unit $map.var.family(
  Name $hash, Name $key_equal, Name $value_equal, Name $value_valid
) {
  /* A canonical `String` key carries its hash in its header, which spares
     most lookups the calls through `Var.hash` and `String.hash`. */
  static unsigned $hash(Var *key) {
    unsigned cached = key[0].string_payload().cached_hash();
    return cached ? cached : key[0].hash();
  }

  /* Keys compare by `Var.equal`, which agrees with `Var.hash`, so keys of
     two numeric types stay distinct where `==` would call them equal. */
  static int $key_equal(Var *a, Var *b) {
    if (a[0].same(b[0])) return 1;
    /* `List` and `String` keys are nearly all of what the pool tables
       compare, and unboxing a known tag is one mask and compare where the
       general path decodes the tag twice before reaching the same
       operation. `nil`, the empty `String`, and two keys of different
       kinds unbox as NULL and take the general path unchanged. */
    List alist = a[0], blist = b[0];
    if (alist && blist) return alist == blist;
    String astr = a[0].string_payload(), bstr = b[0].string_payload();
    if (astr && bstr) return astr == bstr;
    return a[0] is not <array> && a[0] is not <map> && a[0].equal(b[0]);
  }

  static int $value_equal(Var *a, Var *b) {
    return a[0] == b[0];
  }

  static void $value_valid(Var *value) {
    if (value[0] is void) raise %(void-op (operation "Map"));
  }
}

/* `$map.scaffold` generates one family's record slot accessors and its
   storage invariant errors, owned by `$reinsert_owner` and `$insert_owner`.
   The storage family takes the four generated names. */
macro Unit $map.entry_slots(
  Type $map, Type $record, Type $key, Type $value, Name $value_field,
  Name $key_at, Name $value_at, Name $reinsert_error, Name $insert_error,
  Literal $reinsert_owner, Literal $insert_owner
) {
  static void $reinsert_error(unsigned capacity) {
    raise %(invariant (operation $($reinsert_owner)) (capacity $capacity));
  }

  static void $insert_error(unsigned capacity) {
    raise %(invariant (operation $($insert_owner)) (capacity $capacity));
  }

  static $key *$key_at($map map, unsigned index) {
    $record *records = map.entries;
    return &records[index].key;
  }

  static $value *$value_at($map map, unsigned index) {
    $record *records = map.entries;
    return &records[index].$value_field;
  }
}

macro Unit $map.scaffold(
  Type $family, Type $record, Type $key, Type $value,
  Name $key_at, Name $value_at, Name $reinsert_error, Name $insert_error,
  Literal $reinsert_owner, Literal $insert_owner
) {
  $map.entry_slots($family, $record, $key, $value, val,
    $key_at, $value_at, $reinsert_error, $insert_error,
    $reinsert_owner, $insert_owner);
}

macro Unit $map.ownership.family(Type $family) {
  /** Acquires the Map's scope for explicitly owned contents.
      Created lazily beneath the record's owner, this scope excludes the
      record and backing Blocks. Stored references remain borrowed unless
      explicitly moved into it. NULL returns NULL.
      Raises: `<alloc-fail>` when creating the scope.
  */
  Scope $family.scope($family map) {
    if ((void *) map == 0) return NULL;
    if (!map.scope) {
      map.scope = Scope_new();
      map.scope.transfer(Scope_owner(map));
    }
    return map.scope;
  }

  /** Moves the record, backing Blocks, and nullable owned contents together.
      Pointers and references remain unchanged. The destination slot acquires
      a scope if empty. NULL maps do nothing.
      Raises: `<bad-arg>` for a NULL destination slot, `<bad-state>` if an
      arena allocation cannot change owners, or `<alloc-fail>` while creating
      the destination scope. These failures leave ownership unchanged.
  */
  void $family.move_to($family map, Scope *destination) {
    if ((void *) map == 0) return;
    x2c_scope_check_move(map, destination);
    x2c_block_check_move(map.entries.block(), destination);
    map.hashes.block().move_to(destination);
    map.entries.block().move_to(destination);
    Scope_move(map, destination);
    map.scope.transfer(*destination);
  }

  $region.effect($family.move_to, %(move));
}

macro Unit $map.typed.operations(
  Type $map, Type $key, Type $value, Name $bad_arg,
  Name $capacity_valid, Expr $zero, Literal $owner, Literal $boxed,
  Name $key_void, Name $value_void
) {
  $map $map.new(void);
  $map $map.new_capacity(unsigned);
  unsigned $map.len($map);
  int $map.try_get($map map, $key key, $value &?out);
  $value $map.get($map, $key);
  $value $map.getindex($map, $key);
  $value $map.getdefault($map, $key, $value);
  $value $map.setdefault($map, $key, $value);
  int $map.contains($map, $key);
  void $map.set($map, $key, $value);
  $value $map.setindex($map, $key, $value);
  int $map.try_del($map map, $key key, $value &?out);
  $value $map.del($map, $key);
  $map $map.copy($map);
  $map $map.merge($map, $map);
  int $map.try_next(
    $map map, unsigned &?cursor, $key &?key, $value &?val);
  int $map.truth($map);
  int $map.equal($map, $map);

  /** Returns a fresh empty map with exactly `capacity` buckets.
      The result and its backing arrays belong to the current `Scope`.
      `capacity` must be a power of two of at least two.
      Raises: `<bad-arg>` for another capacity, or `<alloc-fail>` /
      `<size-limit>` when storage cannot be created.
  */
  $map $map.new_capacity(unsigned capacity) {
    if (!$capacity_valid(capacity)) {
      if ($boxed) raise %(bad-arg (operation "Map.new_capacity")
                         (capacity $capacity));
      (void) $bad_arg($owner);
    }
    $map map = 0;
    return map.new_table(capacity);
  }

  /** Returns a fresh empty map owned by the current `Scope`.
      The initial table has two buckets and grows automatically.
      Raises: `<alloc-fail>` or `<size-limit>` when storage cannot be created.
  */
  $map $map.new(void) {
    $map map = 0;
    return map.new_table(2);
  }

  /** Returns the number of entries, or zero for a null map. */
  unsigned $map.len($map map) {
    return map ? map.used : 0;
  }

  /** Writes the value for `key` to `out` and returns one when present.
      A null map, null `out`, or absent key returns zero without writing.
  */
  int $map.try_get($map map, $key key, $value &?out) {
    return map.try_get_entry(&key, out);
  }

  /** Returns the value for `key`.
      Prefer `try_get` when absence is an ordinary outcome. Boxed families
      return `void` for absence; native families raise `<bad-arg>`.
  */
  $value $map.get($map map, $key key) {
    $value out = $zero;
    if (map.try_get(key, out)) return out;
    if ($boxed) return $zero;
    (void) $bad_arg($owner);
    return $zero;
  }

  /** Returns the value selected by bracket indexing. Bracket reads have the
      same failure behavior as `$map.get`. Prefer bracket indexing in ordinary
      code.
  */
  $value $map.getindex($map map, $key key) {
    return map.get(key);
  }

  /** Returns the value for `key`, or `defval` without inserting it.
      A null map is treated as an empty one.
  */
  $value $map.getdefault($map map, $key key, $value defval) {
    $value out;
    return map.try_get(key, out) ? out : defval;
  }

  /** Returns the value for `key`, inserting `defval` when absent.
      Insertion copies the native key and value fields and invalidates live
      cursors and iterators; an existing-key read does not mutate the table.
      Raises: `<bad-arg>` for a null map, `<void-op>` for a `void` key, or an
      allocation, size, or invariant cause while inserting. Allocation and
      size failures leave the table unchanged.
  */
  $value $map.setdefault($map map, $key key, $value defval) {
    if ((void *) map == 0) (void) $bad_arg($owner);
    if ($key_void(&key)) raise %(void-op (operation $owner));
    int inserted;
    $value *stored = map.get_or_insert(&key, &defval, &inserted);
    return stored[0];
  }

  /** Returns one when `key` is present, or zero for a null map. */
  int $map.contains($map map, $key key) {
    return map && map.find_index(&key) >= 0;
  }

  /** Copies `key` and `val` into the table, replacing an existing value.
      Insertion invalidates live cursors and iterators; replacement does not.
      Raises: `<bad-arg>` for a null map, `<void-op>` for a `void` key or
      value, or an allocation, size, or invariant cause while inserting.
      Allocation and size failures leave the table unchanged.
  */
  void $map.set($map map, $key key, $value val) {
    if ((void *) map == 0) (void) $bad_arg($owner);
    if ($key_void(&key) || $value_void(&val))
      raise %(void-op (operation $owner));
    map.set_entry(&key, &val);
  }

  /** Stores `val` under `key` and returns `val`. Bracket assignments follow
      the same rules as `$map.set` for cursor invalidation and failure.
  */
  $value $map.setindex($map map, $key key, $value val) {
    map.set(key, val);
    return val;
  }

  /** Removes `key`, writes its value to `out`, and returns one when present.
      A null map, null `out`, or absent key returns zero without writing or
      mutation. Successful removal invalidates live cursors and iterators.
  */
  int $map.try_del($map map, $key key, $value &?out) {
    return map.try_del_entry(&key, out);
  }

  /** Removes `key` and returns its value.
      Successful removal invalidates live cursors and iterators.
      Prefer `try_del` when absence is an ordinary outcome. Boxed families
      return `void` for absence; native families raise `<bad-arg>`.
  */
  $value $map.del($map map, $key key) {
    $value out = $zero;
    if (map.try_del(key, out)) return out;
    if ($boxed) return $zero;
    (void) $bad_arg($owner);
  }

  /** Returns a fresh shallow copy in the current `Scope`.
      The result has independent table storage but copies native key and value
      fields. A null input produces a fresh empty map.
      Raises: an allocation, size, or invariant cause while copying.
  */
  $map $map.copy($map map) {
    return map.copy_entries();
  }

  /** Copies every entry of `other` into `map` and returns the destination. If
      both maps contain a key, the value from `other` replaces the existing
      value. A null `other` has no effect. A null destination is replaced with
      a fresh map. If copying fails, a supplied destination keeps the entries
      already copied. A newly created destination is discarded on failure.
      Raises: an allocation, size, or invariant cause while inserting.
  */
  $map $map.merge($map map, $map other) {
    return map.merge_entries(other);
  }

  /** Writes the next bucket's key and value, advances `cursor`, and returns
      one. Initialize the caller-owned cursor to zero. A null argument or
      exhaustion returns zero without changing `key` or `val`. Traversal
      follows bucket order, not insertion order, and structural mutation
      invalidates the cursor.
  */
  int $map.try_next(
    $map map, unsigned &?cursor, $key &?key, $value &?val) {
    return map.try_next_entry(cursor, key, val);
  }

  /** Returns one when `map` contains an entry. */
  int $map.truth($map map) {
    return map.has_entries();
  }

  /** Reports key/value equality independent of bucket and insertion order.
      Two null maps compare equal; a null and a nonnull map compare unequal.
  */
  int $map.equal($map a, $map b) {
    return a.equal_entries(b);
  }

  $region.effect($map.new, %(alloc));
  $region.effect($map.new_capacity, %(alloc));
  $region.effect($map.copy, %(alloc));
  $region.effect($map.len, %(summary 0 ()));
  $region.effect($map.get, %(summary 0 (((element 0) return))));
  $region.effect($map.getindex, %(summary 0 (((element 0) return))));
  $region.effect($map.del, %(summary 0 (((element 0) return))));
  $region.effect($map.set, %(summary 0 ((1 (param 0)) (2 (param 0)))));
  $region.effect($map.setindex,
    %(summary 0 ((2 return) (1 (param 0)) (2 (param 0)))));
  $region.effect($map.setdefault,
    %(summary 0 (((element 0) return) (2 return)
                 (1 (param 0)) (2 (param 0)))));
  $region.effect($map.merge, %(summary 1 ((0 return))));
}

/* Entry comparison, equality, and printing shared by every family. */
macro Unit $map.core.observe(
  Type $map, Type $key, Type $value, Type $entry,
  Name $box_key, Name $box_value,
  Name $compare_key, Name $compare_value
) {
  static int _record_compare(const void *ap, const void *bp) {
    const $entry *a = ap, *b = bp;
    int comparison = $compare_key(a.key, b.key);
    return comparison ? comparison : $compare_value(a.val, b.val);
  }

  static int $map.compare_entries($map a, $map b) {
    if ((void *) a == (void *) b) return 0;
    if (a == NULL) return -1;
    if (b == NULL) return 1;
    unsigned asz = a.used, bsz = b.used;
    if (asz != bsz) return asz < bsz ? -1 : 1;
    if (!asz) return 0;

    Scope scratch = auto Scope.new();
    $entry *arecs = Scope.malloc_in(&scratch, asz * sizeof($entry));
    $entry *brecs = Scope.malloc_in(&scratch, bsz * sizeof($entry));
    unsigned cursor = 0, index = 0;
    $key key;
    $value value;
    while (a.try_next(cursor, key, value))
      arecs[index++] = ($entry) { .key = key, .val = value };
    cursor = 0;
    index = 0;
    while (b.try_next(cursor, key, value))
      brecs[index++] = ($entry) { .key = key, .val = value };

    qsort(arecs, asz, sizeof($entry), _record_compare);
    qsort(brecs, bsz, sizeof($entry), _record_compare);
    for (unsigned i = 0; i < asz; i++) {
      int comparison = _record_compare(arecs + i, brecs + i);
      if (comparison) return comparison;
    }
    return 0;
  }

  static Buffer $map.write_entries($map map, Buffer out, Symbol mode) {
    RenderPath path;
    if (!path.enter(map))
      return out.printf("<map: 0x%012lX>", (long) map);
    defer path.leave();
    out.write("{ ");
    unsigned cursor = 0;
    $key key;
    $value value;
    int first = 1;
    while (map.try_next(cursor, key, value)) {
      if (!first) out.write(", ");
      Var boxed_key = $box_key(key), boxed_value = $box_value(value);
      if (mode == <str>) {
        boxed_key.write_str(out);
        out.write(": ");
        boxed_value.write_str(out);
      }
      else {
        boxed_key.write_repr(out);
        out.write(": ");
        boxed_value.write_repr(out);
      }
      first = 0;
    }
    return out.write(" }");
  }
}

macro Unit $map.typed.observation(Type $map) {
  int $map.compare($map, $map);
  String $map.str($map);
  String $map.repr($map);
  Buffer $map.write_str($map, Buffer);
  Buffer $map.write_repr($map, Buffer);

  /** Compares typed Maps by size and then sorted native key/value contents.
      Identical handles compare equal and NULL sorts first. Neither Map is
      mutated. Comparisons while sorting temporary entries run inside libc
      `qsort` and must return normally. If an Error or another nonlocal exit
      crosses `qsort`, cleanup, memory safety, and container state are not
      guaranteed. Raises: `<alloc-fail>` while creating temporary storage, or
      key/value comparison causes during the final comparison after sorting.
  */
  int $map.compare($map a, $map b) {
    return a.compare_entries(b);
  }

  /** Appends the readable typed-Map representation in bucket order. */
  Buffer $map.write_repr($map map, Buffer out) {
    return map.write_entries(out, <repr>);
  }

  /** Appends the typed-Map display text in bucket order. */
  Buffer $map.write_str($map map, Buffer out) {
    if (!map) return out.write("{ }");
    return map.write_entries(out, <str>);
  }

  /** Returns the typed-Map display String. */
  String $map.str($map map) {
    Buffer out = Buffer.new();
    map.write_str(out);
    return out.str_free();
  }

  /** Returns the readable typed-Map representation. */
  String $map.repr($map map) {
    Buffer out = Buffer.new();
    map.write_repr(out);
    return out.str_free();
  }

  $region.effect($map.write_str, %(summary 0 ((1 return))));
  $region.effect($map.write_repr, %(summary 0 ((1 return))));
}

// Var boxing and the three iterators for a generated map family.
macro Unit $map.typed.iterate(Type $map, Type $key, Type $value,
  Name $unbox, Name $box_key, Name $box_value) {
  Iter $map.iter($map, Iter);
  Iter $map.keys($map, Iter);
  Iter $map.enumerate($map, Iter);
  /* Iter.try_next supplies callback outputs. A null map gets no callback,
     so its iterators start exhausted. */
  static int _step(Iter iter, $key &key, $value &val) {
    $map map = iter.obj.$unbox();
    unsigned cursor = iter.state;
    if (!map.try_next(cursor, key, val)) return 0;
    iter.state = cursor;
    return 1;
  }

  static int _next(Iter iter, Var *out) {
    $key key;
    $value val;
    if (!_step(iter, key, val)) return 0;
    *out = $box_value(val);
    return 1;
  }

  static int _keys_next(Iter iter, Var *out) {
    $key key;
    $value val;
    if (!_step(iter, key, val)) return 0;
    *out = $box_key(key);
    return 1;
  }

  static int _enumerate_next(Iter iter, Var *out) {
    $key key;
    $value val;
    if (!_step(iter, key, val)) return 0;
    Var boxed_key = $box_key(key), boxed_value = $box_value(val);
    *out = List_var(cons(boxed_key, cons(boxed_value, NULL)));
    return 1;
  }

  /** Initializes `dest` as a single-pass iterator over boxed values.
      The caller owns `dest`, and the iterator borrows `map`; both must remain
      live during traversal. A null `dest` returns NULL. Values follow bucket
      order, a null map is exhausted, and structural mutation invalidates the
      iterator.
  */
  Iter $map.iter($map map, Iter dest) {
    if ((void *) map == 0) return Iter_init(dest, void, NULL, 0);
    return Iter_init(dest, map, _next, 0);
  }

  /** Initializes `dest` as a single-pass iterator over keys in bucket order.
      The caller owns `dest`, and the iterator borrows `map`. Both must remain
      live during traversal. A null `dest` returns NULL, and a null map is
      exhausted. Structural mutation invalidates the iterator.

      Each `MapSubInt` pull materializes the key as a canonical `String` with
      `Substring.str`. The result follows its actual owning pool.
      `MapIntInt` and both String-keyed families box keys without allocation.
      Each `MapLongDouble` pull allocates its long key as a `Var` in the
      current `Scope`. The yielded `Var` and anything retaining it must stay
      within that `Scope`.

      Raises: for `MapSubInt`, the causes from `Substring.str` while
      materializing a key. For `MapLongDouble`, `<alloc-fail>` or `<bad-enc>`
      while boxing a key.
  */
  Iter $map.keys($map map, Iter dest) {
    if ((void *) map == 0) return Iter_init(dest, void, NULL, 0);
    return Iter_init(dest, map, _keys_next, 0);
  }

  /** Initializes `dest` to yield canonical `(key value)` `List`s in bucket
      order. The caller owns `dest`, and the iterator borrows `map`. Both must
      remain live during traversal. A null `dest` returns NULL, and a null map
      is exhausted. Structural mutation invalidates the iterator.

      Each step boxes both fields and interns two `List` cells. Each cell
      belongs to the pool owning its canonical match, which may be an ancestor
      pool, or to the current pool when newly allocated. For `MapSubInt`,
      boxing materializes the key as a canonical `String` and boxes the count.
      The key follows its actual owning pool. Each `MapLongDouble` pull
      allocates its long key as a `Var` in the current `Scope`. The yielded
      `List` and anything retaining it must stay within that `Scope`.

      Raises: `<alloc-fail>` or `<size-limit>` while interning the `List`.
      For `MapSubInt`, materializing the key may raise any cause from
      `Substring.str`. For `MapLongDouble`, boxing the key may raise
      `<alloc-fail>` or `<bad-enc>`. Shared causes do not return from the pull.
  */
  Iter $map.enumerate($map map, Iter dest) {
    if ((void *) map == 0) return Iter_init(dest, void, NULL, 0);
    return Iter_init(dest, map, _enumerate_next, 0);
  }

  $region.effect($map.iter, %(summary 0 ((0 (param 1)) (1 return))));
  $region.effect($map.keys, %(summary 0 ((0 (param 1)) (1 return))));
  $region.effect($map.enumerate, %(summary 0 ((0 (param 1)) (1 return))));
}

macro Unit $map.export_table(Type $family, Name $prepare_export) {
  static $family $family.export_context($family map, Context source) {
    if ((void *) map == 0 || !source.owns(map)) return map;
    auto $family staged = $prepare_export(map, source);

    if ((void *) staged != 0) {
      Bytes old_hashes = map.hashes, old_entries = map.entries;
      Scope owner = Scope_owner(map);
      staged.hashes.block().move_to(&owner);
      staged.entries.block().move_to(&owner);
      map.hashes = staged.hashes;
      map.entries = staged.entries;
      map.used = staged.used;
      map.capacity = staged.capacity;
      map.mask = staged.mask;
      old_hashes.free();
      old_entries.free();
      staged.hashes = 0;
      staged.entries = 0;
      staged.free_table();
      staged = NULL;
    }
    source.move_allocation(map);
    source.move_block(map.hashes.block());
    source.move_block(map.entries.block());
    source.move_scope(map.scope);
    return map;
  }
}

macro Unit $map.typed.publish(
  Type $family, Type $key, Type $value, Name $unbox,
  Literal $tag,
  Name $box_key,
  Name $box_value,
  Name $prepare_export
) {
  Var $family.var($family);
  void $family.cleanup($family);
  $family Var.$unbox(Var);
  Iter $family.iter($family, Iter);
  Iter $family.keys($family, Iter);
  Iter $family.enumerate($family, Iter);
  static $family $family.export_context($family, Context);

  /** Boxes `map` with its registered typed-map tag without copying it.
      The typed pointer and `Var` share the same mutable map identity.
  */
  Var $family.var($family map) {
    return Var_new($tag, map);
  }

  /** Returns the typed-map pointer carried by `value`.
      `value` must carry this family's registered tag; the converter does
      not validate the tag before reading its pointer payload.
  */
  $family Var.$unbox(Var value) {
    return ($family) value.pointer();
  }

  $map.typed.iterate($family, $key, $value, $unbox, $box_key, $box_value);

  $map.export_table($family, $prepare_export);

  /** Releases the record and its backing Blocks, borrowing stored values. */
  void $family.cleanup($family map) { map.free_table(); }
  protocol Cleanup($family);
  protocol Iter($family);
  protocol Var($family) tag $tag;

  $region.effect($family.var, %(wrap));
  $region.effect(Var.$unbox, %(wrap));
  $region.effect($family.cleanup, %(free));
}

macro Unit $map.typed.convert(Type $map, Name $unbox) {
  $map Map.$unbox(Map);
  /** Packs `entries` into a fresh typed map in the current `Scope`.
      A null input returns NULL. Each key and value goes through its `Var`
      conversion, and later entries in bucket order replace earlier equal keys.
      The input `Map` is unchanged.
      Raises: any conversion cause, or `<alloc-fail>`, `<size-limit>`, or
      `<invariant>` while inserting.
  */
  $map Map.$unbox(Map entries) {
    if ((void *) entries == 0) return 0;
    $map packed = 0;
    packed = packed.new_table(2);
    $map finished = 0;
    defer if ((void *) finished == 0) packed.free_table();
    unsigned cursor = 0;
    Var key, val;
    while (entries.try_next(cursor, key, val)) packed[key] = val;
    finished = packed;
    return packed;
  }

  $region.effect(Map.$unbox, %(alloc));
}

macro Unit $map.typed.box(Type $map, Type $key, Type $value,
  Name $box_key, Name $box_value) {
  Map $map.map($map);
  /** Returns a fresh ordinary Map containing boxed keys and values.
      A null input returns NULL. The typed Map and its storage are unchanged.
      Raises: any cause from boxing or inserting an entry.
  */
  Map $map.map($map map) {
    if (map == NULL) return NULL;
    Map boxed = {}, finished = NULL;
    defer if ((void *) finished == 0) boxed.cleanup();
    unsigned cursor = 0;
    $key key;
    $value value;
    while (map.try_next(cursor, key, value))
      boxed[$box_key(key)] = $box_value(value);
    finished = boxed;
    return boxed;
  }

  $region.effect($map.map, %(alloc));
}

macro Unit $map.typed.observe(Type $family, Type $key, Type $value,
  Name $box_key, Name $box_value) {
  $map.typed.observation($family);
  $map.typed.box($family, $key, $value, $box_key, $box_value);
}
